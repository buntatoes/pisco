// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Post-deploy regression gate for the Pisco / Vodka / Bitters / Tonic stack.
//
// Runs:
//   1. Unit and contract test suites across pisco, vodka, bitters, and tonic (Go + Zig).
//   2. Architecture gates: cross-repo profile parity and Tier-1 Core zero-leak static lint.
//   3. Deployed binary ABI and artifact sync checks (zero AVX-512 zmm, GLIBC <= 2.31,
//      3-way libvodka_ntdll.so sync, Bitters DLL sync).
//   4. Live smoke launches via deployed Pisco. The default gate is the two canaries,
//      9 Kings and Balatro. Deep Rock Galactic and Phasmophobia run with --bringup.
//      The rest of the catalog runs with --all. Headless Weston is the default;
//      pass --visible to show windows. Steam libraries come from libraryfolders.vdf
//      and appmanifest_*.acf.

package main

import (
	"bufio"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"
)

type gameSpec struct {
	Slug             string
	Name             string
	AppID            string
	RelExe           string
	Tier             string // "core", "bringup", or "catalog"
	SuccessPatterns  []string
	RequiredPatterns []string
	FailPatterns     []string
	TimeoutSec       int
	MinRunSec        float64
	ProbePixels      bool
	MinMeanLuma      int
	MinNonBlackPct   int
	MinColorBuckets  int
	MinPresentIndex  int
	MinProbeFrame    int
	MinSwapWidth     int
	MinSwapHeight    int
	LaunchEnv        []string
	Notes            string
	AbsExe           string
	SteamLib         string
}

type frameProbeSample struct {
	Frame       int
	MeanLuma    int
	NonBlackPct int
	BrightPct   int
	Buckets     int
	FrameDraws  int
	RawLine     string
}

var frameProbeRe = regexp.MustCompile(`bitters-frame-probe #(\d+):.*mean_luma=(\d+)\s+nonblack_pct=(\d+)\s+bright_pct=(\d+)\s+buckets=(\d+)\s+frame_draws=(\d+)`)

func parseFrameProbe(line string) (frameProbeSample, bool) {
	m := frameProbeRe.FindStringSubmatch(line)
	if len(m) != 7 {
		return frameProbeSample{}, false
	}
	f, _ := strconv.Atoi(m[1])
	l, _ := strconv.Atoi(m[2])
	nb, _ := strconv.Atoi(m[3])
	br, _ := strconv.Atoi(m[4])
	bk, _ := strconv.Atoi(m[5])
	dr, _ := strconv.Atoi(m[6])
	return frameProbeSample{
		Frame:       f,
		MeanLuma:    l,
		NonBlackPct: nb,
		BrightPct:   br,
		Buckets:     bk,
		FrameDraws:  dr,
		RawLine:     line,
	}, true
}

func probeMeetsGate(s frameProbeSample, g gameSpec) bool {
	if g.MinProbeFrame > 0 && s.Frame < g.MinProbeFrame {
		return false
	}
	return s.MeanLuma >= g.MinMeanLuma && s.NonBlackPct >= g.MinNonBlackPct && s.Buckets >= g.MinColorBuckets
}

var presentIndexRe = regexp.MustCompile(`bitters-present-gpu #(\d+):`)
var swapSizeRe = regexp.MustCompile(`vodka-gl: SwapBuffers #\d+ hdc=0x[0-9a-fA-F]+ win=0x[0-9a-fA-F]+ \((\d+)x(\d+)\)`)

func parsePresentIndex(line string) (int, bool) {
	m := presentIndexRe.FindStringSubmatch(line)
	if len(m) != 2 {
		return 0, false
	}
	n, err := strconv.Atoi(m[1])
	if err != nil {
		return 0, false
	}
	return n, true
}

func presentIndexIs(line string, frame int) bool {
	n, ok := parsePresentIndex(line)
	return ok && n == frame
}

func presentClearsMinimum(index, minFrame int) bool {
	return minFrame > 0 && index >= minFrame
}

func parseSwapSize(line string) (int, int, bool) {
	m := swapSizeRe.FindStringSubmatch(line)
	if len(m) != 3 {
		return 0, 0, false
	}
	w, errW := strconv.Atoi(m[1])
	h, errH := strconv.Atoi(m[2])
	if errW != nil || errH != nil {
		return 0, 0, false
	}
	return w, h, true
}

type checkResult struct {
	Category string  `json:"category"`
	Name     string  `json:"name"`
	Passed   bool    `json:"passed"`
	Skipped  bool    `json:"skipped,omitempty"`
	Duration float64 `json:"duration_sec"`
	Detail   string  `json:"detail"`
}

var commonCrashPatterns = []string{
	`vodka-seh: unhandled`,
	`compileDxbcToSpirv failed`,
	`Segmentation fault`,
	`SIGSEGV`,
	`panic:`,
}

var ignoreExeSubstrs = []string{
	"unins", "crash", "redist", "dxsetup", "vcredist",
	"ue4prereq", "ueprereq", "dotnet", "easyanticheat_eos_setup",
	"battleye", "unitycrashhandler", "zfgamebrowser", "cef",
	"setup", "addoninstaller", "vconsole2",
}

var ignoredAppIDs = map[string]bool{
	"228980":  true, // Steamworks Common Redistributables
	"1070560": true, // Steam Linux Runtime 1.0
	"1161040": true, // Proton BattlEye Runtime
	"1391110": true, // Steam Linux Runtime 2.0
	"1493710": true, // Proton Experimental
	"1826330": true, // Proton EasyAntiCheat Runtime
	"3658110": true, // Proton 10.0
	"4183110": true, // Steam Linux Runtime 4.0
	"4628710": true, // Proton 11.0
}

// Known Steam titles. Default live gate is the core canaries. Bring-up titles
// run with --bringup. Catalog titles run with --all.
func defaultKnownGames() []gameSpec {
	return []gameSpec{
		{Slug: "9kings", Name: "9 Kings", AppID: "2784470", RelExe: "9 Kings/9Kings.exe", Tier: "core", FailPatterns: commonCrashPatterns, TimeoutSec: 25, MinRunSec: 4, ProbePixels: true, MinMeanLuma: 30, MinNonBlackPct: 50, MinColorBuckets: 20, MinPresentIndex: 30, MinProbeFrame: 2, Notes: "Unity 6 IL2CPP D3D11"},
		{Slug: "balatro", Name: "Balatro", AppID: "2379780", RelExe: "Balatro/Balatro.exe", Tier: "core", RequiredPatterns: []string{`vodka-gl: createWglContext OK`, `vodka-gl: SwapBuffers #`}, FailPatterns: []string{`vodka-seh: unhandled`, `Segmentation fault`, `panic:`}, TimeoutSec: 18, MinRunSec: 4, MinSwapWidth: 640, MinSwapHeight: 480, Notes: "Love2D OpenGL"},
		{Slug: "drg", Name: "Deep Rock Galactic", AppID: "548430", RelExe: "Deep Rock Galactic/FSD/Binaries/Win64/FSD-Win64-Shipping.exe", Tier: "bringup", SuccessPatterns: []string{`bitters-present-gpu #120:`}, FailPatterns: commonCrashPatterns, TimeoutSec: 30, MinRunSec: 4, ProbePixels: true, MinMeanLuma: 25, MinNonBlackPct: 50, MinColorBuckets: 50, Notes: "UE 4.27 D3D11"},
		{Slug: "phasmophobia", Name: "Phasmophobia", AppID: "739630", RelExe: "Phasmophobia/Phasmophobia.exe", Tier: "bringup", SuccessPatterns: []string{`Loaded Level: Main Menu`}, FailPatterns: append(append([]string{}, commonCrashPatterns...), `RenderTexture\.Create failed: format unsupported for random writes`, `Curl error 6: getaddrinfo\(\) thread failed to start`), TimeoutSec: 45, MinRunSec: 4, ProbePixels: true, MinMeanLuma: 25, MinNonBlackPct: 50, MinColorBuckets: 40, Notes: "Unity 6 IL2CPP D3D11"},

		// Full Steam library catalog
		{Slug: "cuphead", Name: "Cuphead", AppID: "268910", RelExe: "Cuphead/Cuphead.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d9|vodka-pe`}, FailPatterns: commonCrashPatterns, TimeoutSec: 22, MinRunSec: 4, Notes: "Unity"},
		{Slug: "amongus", Name: "Among Us", AppID: "945360", RelExe: "Among Us/Among Us.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|vodka-pe`}, FailPatterns: commonCrashPatterns, TimeoutSec: 20, MinRunSec: 4, Notes: "Unity IL2CPP"},
		{Slug: "castlecrashers", Name: "Castle Crashers", AppID: "204360", RelExe: "CastleCrashers/castle.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d9|vodka-pe`}, FailPatterns: commonCrashPatterns, TimeoutSec: 18, MinRunSec: 4, Notes: "32-bit D3D9"},
		{Slug: "ds3", Name: "DARK SOULS III", AppID: "374320", RelExe: "DARK SOULS III/Game/DarkSoulsIII.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:`}, FailPatterns: commonCrashPatterns, TimeoutSec: 25, MinRunSec: 4, Notes: "FromSoftware D3D11"},
		{Slug: "eldenring", Name: "ELDEN RING", AppID: "1245620", RelExe: "ELDEN RING/Game/eldenring.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d12`}, FailPatterns: commonCrashPatterns, TimeoutSec: 30, MinRunSec: 4, Notes: "FromSoftware D3D12"},
		{Slug: "nier_automata", Name: "NieR:Automata", AppID: "524220", RelExe: "NieRAutomata/NieRAutomata.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:`}, FailPatterns: commonCrashPatterns, TimeoutSec: 25, MinRunSec: 4, Notes: "Platinum D3D11"},
		{Slug: "nier_replicant", Name: "NieR Replicant ver.1.22474487139", AppID: "1113560", RelExe: "NieR Replicant ver.1.22474487139/NieR Replicant ver.1.22474487139.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:`}, FailPatterns: commonCrashPatterns, TimeoutSec: 25, MinRunSec: 4, Notes: "D3D11"},
		{Slug: "abiotic", Name: "Abiotic Factor", AppID: "427410", RelExe: "AbioticFactor/AbioticFactor/Binaries/Win64/AbioticFactor-Win64-Shipping.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d12`}, FailPatterns: commonCrashPatterns, TimeoutSec: 30, MinRunSec: 4, Notes: "UE5"},
		{Slug: "sh2", Name: "SILENT HILL 2", AppID: "2124490", RelExe: "SILENT HILL 2/SHProto/Binaries/Win64/SHProto-Win64-Shipping.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d12`}, FailPatterns: commonCrashPatterns, TimeoutSec: 30, MinRunSec: 4, Notes: "UE5"},
		{Slug: "outlast_trials", Name: "The Outlast Trials", AppID: "1304930", RelExe: "The Outlast Trials/OPP/Binaries/Win64/TOTClient-Win64-Shipping.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d12`}, FailPatterns: commonCrashPatterns, TimeoutSec: 30, MinRunSec: 4, Notes: "UE4"},
		{Slug: "sotf", Name: "Sons Of The Forest", AppID: "1326470", RelExe: "Sons Of The Forest/SonsOfTheForest.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:`}, FailPatterns: commonCrashPatterns, TimeoutSec: 25, MinRunSec: 4, Notes: "Unity"},
		{Slug: "eu5", Name: "Europa Universalis V", AppID: "3450310", RelExe: "Europa Universalis V/binaries/eu5.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d12|vkCreateSwapchain`}, FailPatterns: commonCrashPatterns, TimeoutSec: 30, MinRunSec: 4, Notes: "Clausewitz"},
		{Slug: "how_to_fish", Name: "How to Fish", AppID: "4001890", RelExe: "How to Fish/How to Fish/How to Fish.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|vodka-pe`}, FailPatterns: commonCrashPatterns, TimeoutSec: 20, MinRunSec: 4, Notes: "Indie"},
		{Slug: "deadlock", Name: "Deadlock", AppID: "1422450", RelExe: "Deadlock/game/bin/win64/deadlock.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|vkCreateSwapchain|vodka-pe`}, FailPatterns: commonCrashPatterns, TimeoutSec: 25, MinRunSec: 4, Notes: "Source 2"},
		{Slug: "warframe", Name: "Warframe", AppID: "230410", RelExe: "Warframe/Warframe.x64.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d12|vodka-pe`}, FailPatterns: commonCrashPatterns, TimeoutSec: 25, MinRunSec: 4, Notes: "Evolution Engine"},
		{Slug: "l4d2", Name: "Left 4 Dead 2", AppID: "550", RelExe: "Left 4 Dead 2/left4dead2.exe", Tier: "catalog", SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d9|vodka-pe`}, FailPatterns: commonCrashPatterns, TimeoutSec: 20, MinRunSec: 4, Notes: "Source 32-bit"},
	}
}

type multiFlag []string

func (m *multiFlag) String() string { return strings.Join(*m, ",") }
func (m *multiFlag) Set(v string) error {
	*m = append(*m, v)
	return nil
}

func slugify(name string) string {
	re := regexp.MustCompile(`[^a-z0-9]+`)
	s := strings.Trim(re.ReplaceAllString(strings.ToLower(name), "_"), "_")
	if len(s) > 28 {
		s = s[:28]
	}
	if s == "" {
		return "game"
	}
	return s
}

func parseSteamLibraries(steamClient string, extraLibs []string) []string {
	seen := make(map[string]bool)
	var libs []string
	add := func(p string) {
		p = filepath.Clean(p)
		if p == "" || seen[p] {
			return
		}
		if st, err := os.Stat(filepath.Join(p, "steamapps")); err == nil && st.IsDir() {
			seen[p] = true
			libs = append(libs, p)
		}
	}

	for _, e := range extraLibs {
		add(e)
	}
	if steamClient != "" {
		vdf := filepath.Join(steamClient, "steamapps", "libraryfolders.vdf")
		if raw, err := os.ReadFile(vdf); err == nil {
			rePath := regexp.MustCompile(`"path"\s+"([^"]+)"`)
			for _, m := range rePath.FindAllStringSubmatch(string(raw), -1) {
				add(strings.ReplaceAll(m[1], `\\`, `\`))
			}
		}
		add(steamClient)
	}
	return libs
}

func isPEFile(path string) bool {
	f, err := os.Open(path)
	if err != nil {
		return false
	}
	defer f.Close()
	var hdr [2]byte
	if _, err := io.ReadFull(f, hdr[:]); err != nil {
		return false
	}
	return hdr[0] == 'M' && hdr[1] == 'Z'
}

func findGamePEExe(installDir string) string {
	var cands []string
	_ = filepath.WalkDir(installDir, func(p string, d os.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if d.IsDir() {
			return nil
		}
		low := strings.ToLower(d.Name())
		if !strings.HasSuffix(low, ".exe") {
			return nil
		}
		lowFull := strings.ToLower(p)
		for _, bad := range ignoreExeSubstrs {
			if strings.Contains(lowFull, bad) {
				return nil
			}
		}
		if isPEFile(p) {
			cands = append(cands, p)
		}
		return nil
	})
	if len(cands) == 0 {
		return ""
	}
	sort.Slice(cands, func(i, j int) bool {
		// Prefer Shipping exe, then shallower path
		si := strings.Contains(strings.ToLower(cands[i]), "shipping")
		sj := strings.Contains(strings.ToLower(cands[j]), "shipping")
		if si != sj {
			return si
		}
		return len(cands[i]) < len(cands[j])
	})
	return cands[0]
}

func resolveInstalledGames(steamLibs []string) ([]gameSpec, [][2]string) {
	known := defaultKnownGames()
	existingAppIDs := make(map[string]bool)
	for i := range known {
		existingAppIDs[known[i].AppID] = true
		for _, lib := range steamLibs {
			cand := filepath.Join(lib, "steamapps", "common", filepath.FromSlash(known[i].RelExe))
			if st, err := os.Stat(cand); err == nil && st.Mode().IsRegular() {
				known[i].AbsExe = cand
				known[i].SteamLib = lib
				break
			}
		}
	}

	var nativeSkipped [][2]string
	reAppID := regexp.MustCompile(`"appid"\s+"(\d+)"`)
	reName := regexp.MustCompile(`"name"\s+"([^"]+)"`)
	reDir := regexp.MustCompile(`"installdir"\s+"([^"]+)"`)

	for _, lib := range steamLibs {
		matches, _ := filepath.Glob(filepath.Join(lib, "steamapps", "appmanifest_*.acf"))
		sort.Strings(matches)
		for _, acf := range matches {
			raw, err := os.ReadFile(acf)
			if err != nil {
				continue
			}
			txt := string(raw)
			mID := reAppID.FindStringSubmatch(txt)
			mName := reName.FindStringSubmatch(txt)
			mDir := reDir.FindStringSubmatch(txt)
			if mID == nil || mName == nil || mDir == nil {
				continue
			}
			appid, name, installDir := mID[1], mName[1], mDir[1]
			if existingAppIDs[appid] || ignoredAppIDs[appid] {
				continue
			}
			existingAppIDs[appid] = true
			fullDir := filepath.Join(lib, "steamapps", "common", installDir)
			if st, err := os.Stat(fullDir); err != nil || !st.IsDir() {
				continue
			}
			exe := findGamePEExe(fullDir)
			if exe == "" {
				nativeSkipped = append(nativeSkipped, [2]string{name, appid})
				continue
			}
			rel, _ := filepath.Rel(filepath.Join(lib, "steamapps", "common"), exe)
			known = append(known, gameSpec{
				Slug:            slugify(name),
				Name:            name,
				AppID:           appid,
				RelExe:          filepath.ToSlash(rel),
				Tier:            "catalog",
				SuccessPatterns: []string{`bitters-present-gpu #1:|bitters-d3d|vkCreateSwapchain|vodka-pe`},
				FailPatterns:    commonCrashPatterns,
				TimeoutSec:      25,
				MinRunSec:       4,
				Notes:           "auto-discovered",
				AbsExe:          exe,
				SteamLib:        lib,
			})
		}
	}
	return known, nativeSkipped
}

func sha256File(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

func runUnitTests(projectsDir string) []checkResult {
	var results []checkResult
	type suite struct {
		name string
		dir  string
		cmd  []string
	}
	suites := []suite{
		{name: "pisco (Go)", dir: filepath.Join(projectsDir, "pisco", "go"), cmd: []string{"go", "test", "./..."}},
		{name: "pisco (Zig)", dir: filepath.Join(projectsDir, "pisco"), cmd: []string{"zig", "build", "test"}},
		{name: "vodka (Zig)", dir: filepath.Join(projectsDir, "vodka"), cmd: []string{"zig", "build", "test"}},
		{name: "bitters (Zig)", dir: filepath.Join(projectsDir, "bitters"), cmd: []string{"zig", "build", "test"}},
		{name: "bitters GPU golden-pixel (Zig)", dir: filepath.Join(projectsDir, "bitters"), cmd: []string{"zig", "test", "--test-filter", "headless Vulkan", "-Odebug", "-lc", "-target", "x86_64-native", "-mcpu", "x86_64_v2", "src/contracts_test.zig"}},
		{name: "tonic (D / zig build)", dir: filepath.Join(projectsDir, "tonic"), cmd: []string{"zig", "build", "test"}},
		{name: "coupe (V / zig build)", dir: filepath.Join(projectsDir, "coupe"), cmd: []string{"zig", "build", "test"}},
	}
	for _, s := range suites {
		if st, err := os.Stat(s.dir); err != nil || !st.IsDir() {
			results = append(results, checkResult{Category: "UNIT", Name: s.name, Passed: true, Skipped: true, Detail: "repo directory not present"})
			continue
		}
		t0 := time.Now()
		c := exec.Command(s.cmd[0], s.cmd[1:]...)
		c.Dir = s.dir
		out, err := c.CombinedOutput()
		dur := time.Since(t0).Seconds()
		if err != nil {
			tail := strings.TrimSpace(string(out))
			if len(tail) > 400 {
				tail = tail[len(tail)-400:]
			}
			results = append(results, checkResult{Category: "UNIT", Name: s.name, Passed: false, Duration: dur, Detail: fmt.Sprintf("%v | %s", err, tail)})
		} else {
			results = append(results, checkResult{Category: "UNIT", Name: s.name, Passed: true, Duration: dur, Detail: "ok"})
		}
	}
	return results
}

// Paranoia gate for deployed binaries: verifies glibc <= 2.31, zero stray AVX-512
// zmm instructions, and identical libvodka_ntdll.so / Bitters DLL hashes across every
// path — because shipping one stale .so copy or a GLIBC_2.38 symbol turns Steam Linux
// Runtime into a smoking crater faster than a raccoon chewing on a 240V breaker panel.
func runABIChecks(piscoDir string) []checkResult {
	var results []checkResult
	t0 := time.Now()

	// 1. Check 3-way libvodka_ntdll.so sync
	ntdllPaths := []string{
		filepath.Join(piscoDir, "files/lib/libvodka_ntdll.so"),
		filepath.Join(piscoDir, "files/lib/vodka/libvodka_ntdll.so"),
		filepath.Join(piscoDir, "files/lib/vodka/x86_64-unix/ntdll.so"),
	}
	var hashes []string
	var missing []string
	for _, p := range ntdllPaths {
		h, err := sha256File(p)
		if err != nil {
			missing = append(missing, filepath.Base(p))
			continue
		}
		hashes = append(hashes, h)
	}
	if len(missing) > 0 {
		results = append(results, checkResult{Category: "ABI", Name: "libvodka_ntdll.so 3-way sync", Passed: false, Duration: time.Since(t0).Seconds(), Detail: "missing: " + strings.Join(missing, ", ")})
	} else if len(hashes) == 3 && hashes[0] == hashes[1] && hashes[1] == hashes[2] {
		results = append(results, checkResult{Category: "ABI", Name: "libvodka_ntdll.so 3-way sync", Passed: true, Duration: time.Since(t0).Seconds(), Detail: "sha256=" + hashes[0][:12]})
	} else {
		results = append(results, checkResult{Category: "ABI", Name: "libvodka_ntdll.so 3-way sync", Passed: false, Duration: time.Since(t0).Seconds(), Detail: "deployed libvodka_ntdll.so copies diverged"})
	}

	// 2. Check Bitters d3d11.dll & dxgi.dll sync
	bittersSyncOK := true
	syncDetail := "d3d11.dll + dxgi.dll synced"
	for _, dll := range []string{"d3d11.dll", "dxgi.dll"} {
		a := filepath.Join(piscoDir, "files/lib/vodka/bitters/x86_64-windows", dll)
		b := filepath.Join(piscoDir, "files/lib/vodka/x86_64-windows", dll)
		ha, errA := sha256File(a)
		hb, errB := sha256File(b)
		if errA != nil || errB != nil || ha != hb {
			bittersSyncOK = false
			syncDetail = dll + " missing or out of sync between bitters/ and x86_64-windows/"
			break
		}
	}
	results = append(results, checkResult{Category: "ABI", Name: "Bitters DLL sync", Passed: bittersSyncOK, Duration: time.Since(t0).Seconds(), Detail: syncDetail})

	// 3. Zero AVX-512 zmm (Zig x86_64_v2 runtime & PE DLLs; Go stdlib uses CPUID-guarded SIMD) & GLIBC <= 2.31
	elfTargets := []string{
		filepath.Join(piscoDir, "pisco"),
		filepath.Join(piscoDir, "files/bin/vodka-pe"),
		filepath.Join(piscoDir, "files/lib/libvodka_ntdll.so"),
		filepath.Join(piscoDir, "files/bin/tonic"),
		filepath.Join(piscoDir, "files/lib/libtonic.so"),
		filepath.Join(piscoDir, "files/lib/libgraphene-1.0.so.0"),
	}
	zigZmmTargets := []string{
		filepath.Join(piscoDir, "files/bin/vodka-pe"),
		filepath.Join(piscoDir, "files/lib/libvodka_ntdll.so"),
		filepath.Join(piscoDir, "files/lib/vodka/bitters/x86_64-windows/d3d11.dll"),
		filepath.Join(piscoDir, "files/lib/vodka/bitters/x86_64-windows/dxgi.dll"),
		filepath.Join(piscoDir, "files/lib/vodka/tonic/x86_64-windows/sapi.dll"),
		filepath.Join(piscoDir, "files/lib/libtonic.so"),
		filepath.Join(piscoDir, "files/lib/libgraphene-1.0.so.0"),
	}

	if _, err := exec.LookPath("objdump"); err == nil {
		zmmBad := []string{}
		for _, bin := range zigZmmTargets {
			if _, err := os.Stat(bin); err != nil {
				continue
			}
			out, err := exec.Command("objdump", "-d", bin).Output()
			if err == nil && strings.Contains(string(out), "zmm") {
				zmmBad = append(zmmBad, filepath.Base(bin))
			}
		}
		results = append(results, checkResult{
			Category: "ABI",
			Name:     "x86_64_v2 zero AVX-512 (zmm)",
			Passed:   len(zmmBad) == 0,
			Duration: time.Since(t0).Seconds(),
			Detail: func() string {
				if len(zmmBad) == 0 {
					return "clean"
				}
				return "zmm found in: " + strings.Join(zmmBad, ", ")
			}(),
		})
	}

	if _, err := exec.LookPath("readelf"); err == nil {
		reGlibc := regexp.MustCompile(`GLIBC_(\d+)\.(\d+)`)
		badGlibc := []string{}
		for _, bin := range elfTargets {
			if _, err := os.Stat(bin); err != nil {
				continue
			}
			out, _ := exec.Command("readelf", "-V", bin).CombinedOutput()
			for _, m := range reGlibc.FindAllStringSubmatch(string(out), -1) {
				maj, _ := strconv.Atoi(m[1])
				min, _ := strconv.Atoi(m[2])
				if maj > 2 || (maj == 2 && min > 31) {
					badGlibc = append(badGlibc, fmt.Sprintf("%s(GLIBC_%d.%d)", filepath.Base(bin), maj, min))
					break
				}
			}
		}
		results = append(results, checkResult{
			Category: "ABI",
			Name:     "GLIBC <= 2.31 portability",
			Passed:   len(badGlibc) == 0,
			Duration: time.Since(t0).Seconds(),
			Detail: func() string {
				if len(badGlibc) == 0 {
					return "clean"
				}
				return strings.Join(badGlibc, ", ")
			}(),
		})
	}

	return results
}

func normalizeEngineName(raw string) string {
	s := strings.ToLower(strings.TrimSpace(raw))
	s = strings.TrimPrefix(s, "engine")
	s = strings.TrimPrefix(s, ".")
	switch s {
	case "sdllove", "sdl_love":
		return "sdl_love"
	case "unity":
		return "unity"
	case "ue4":
		return "ue4"
	case "ue5":
		return "ue5"
	case "source":
		return "source"
	case "custom":
		return "custom"
	default:
		return "generic"
	}
}

func scanProfileDir(dir, ext string) (map[string]string, error) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil, err
	}
	reAppGo := regexp.MustCompile(`AppID:\s*"([0-9]+)"`)
	reEngGo := regexp.MustCompile(`Engine:\s*(Engine[A-Za-z0-9_]+)`)
	reAppZig := regexp.MustCompile(`\.appid\s*=\s*"([0-9]+)"`)
	reEngZig := regexp.MustCompile(`\.engine\s*=\s*\.([a-z0-9_]+)`)
	reAppD := regexp.MustCompile(`appid\s*:\s*"([0-9]+)"`)
	reEngD := regexp.MustCompile(`engine\s*:\s*EngineKind\.([a-z0-9_]+)`)

	out := make(map[string]string)
	for _, e := range entries {
		if e.IsDir() {
			continue
		}
		name := e.Name()
		if !strings.HasPrefix(name, "g") || !strings.HasSuffix(name, ext) {
			continue
		}
		raw, err := os.ReadFile(filepath.Join(dir, name))
		if err != nil {
			continue
		}
		text := string(raw)
		var appid, eng string
		switch ext {
		case ".go":
			if m := reAppGo.FindStringSubmatch(text); m != nil {
				appid = m[1]
			}
			if m := reEngGo.FindStringSubmatch(text); m != nil {
				eng = normalizeEngineName(m[1])
			}
		case ".d":
			if m := reAppD.FindStringSubmatch(text); m != nil {
				appid = m[1]
			}
			if m := reEngD.FindStringSubmatch(text); m != nil {
				eng = normalizeEngineName(m[1])
			}
		default:
			if m := reAppZig.FindStringSubmatch(text); m != nil {
				appid = m[1]
			}
			if m := reEngZig.FindStringSubmatch(text); m != nil {
				eng = normalizeEngineName(m[1])
			}
		}
		if appid != "" {
			out[appid] = eng
		}
	}
	return out, nil
}

// Automated architectural bouncer: checks that every tracked title is registered with
// the exact same AppID and engine across pisco, vodka, bitters, and tonic, and beats
// Tier-1 Core with a rolled-up newspaper if any game-specific AppID or title slug ever
// tries to sneak into pure Win32/D3D/Vulkan spec code.
func runArchChecks(projectsDir string) []checkResult {
	var results []checkResult

	// 1. Cross-repo Game -> Engine profile parity check across pisco, vodka, bitters, tonic.
	t0 := time.Now()
	type repoSpec struct {
		name string
		dir  string
		ext  string
	}
	tonicGamesDir := filepath.Join(projectsDir, "tonic", "src", "games")
	tonicExt := ".zig"
	if st, err := os.Stat(filepath.Join(projectsDir, "tonic", "src", "tonic", "games")); err == nil && st.IsDir() {
		tonicGamesDir = filepath.Join(projectsDir, "tonic", "src", "tonic", "games")
		tonicExt = ".d"
	}
	repos := []repoSpec{
		{name: "pisco", dir: filepath.Join(projectsDir, "pisco", "go", "internal", "gamefixes"), ext: ".go"},
		{name: "vodka", dir: filepath.Join(projectsDir, "vodka", "vodka", "src", "ntdll", "games"), ext: ".zig"},
		{name: "bitters", dir: filepath.Join(projectsDir, "bitters", "src", "games"), ext: ".zig"},
		{name: "tonic", dir: tonicGamesDir, ext: tonicExt},
	}
	maps := make(map[string]map[string]string)
	var parityErrs []string
	for _, r := range repos {
		m, err := scanProfileDir(r.dir, r.ext)
		if err != nil {
			parityErrs = append(parityErrs, fmt.Sprintf("%s: %v", r.name, err))
			continue
		}
		maps[r.name] = m
	}
	if base, ok := maps["pisco"]; ok {
		for _, r := range repos[1:] {
			other, ok2 := maps[r.name]
			if !ok2 {
				continue
			}
			for appid, eng := range base {
				oeng, exists := other[appid]
				if !exists {
					parityErrs = append(parityErrs, fmt.Sprintf("%s missing appid %s", r.name, appid))
				} else if oeng != eng {
					parityErrs = append(parityErrs, fmt.Sprintf("%s appid %s engine=%s != pisco(%s)", r.name, appid, oeng, eng))
				}
			}
			for appid := range other {
				if _, exists := base[appid]; !exists {
					parityErrs = append(parityErrs, fmt.Sprintf("%s has extra appid %s not in pisco", r.name, appid))
				}
			}
		}
	}
	results = append(results, checkResult{
		Category: "ARCH",
		Name:     "Cross-repo profile parity (pisco/vodka/bitters/tonic)",
		Passed:   len(parityErrs) == 0,
		Duration: time.Since(t0).Seconds(),
		Detail: func() string {
			if len(parityErrs) == 0 {
				return fmt.Sprintf("%d titles synced across 4 repos", len(maps["pisco"]))
			}
			return strings.Join(parityErrs, "; ")
		}(),
	})

	// 2. Tier-1 Core zero-leak static lint (no game names/AppIDs in production Core files).
	t0 = time.Now()
	leakTokens := []string{
		"548430", "2784470", "2379780", "739630", "374320",
		"FSD-Win64", "9Kings", "Balatro", "Phasmophobia", "DarkSoulsIII",
	}
	coreDirs := []string{
		filepath.Join(projectsDir, "bitters", "src", "d3d11"),
		filepath.Join(projectsDir, "bitters", "src", "dxgi"),
		filepath.Join(projectsDir, "bitters", "src", "shader"),
		filepath.Join(projectsDir, "bitters", "src", "vk"),
		filepath.Join(projectsDir, "vodka", "vodka", "src", "ntdll"),
	}
	var leaks []string
	for _, root := range coreDirs {
		entries, err := os.ReadDir(root)
		if err != nil {
			continue
		}
		for _, e := range entries {
			if e.IsDir() || !strings.HasSuffix(e.Name(), ".zig") {
				continue
			}
			if e.Name() == "contracts_test.zig" || e.Name() == "game_fixes.zig" {
				continue
			}
			full := filepath.Join(root, e.Name())
			raw, err := os.ReadFile(full)
			if err != nil {
				continue
			}
			// Scan only production code (before any trailing Zig `test "` blocks).
			prod := string(raw)
			if idx := strings.Index(prod, "\ntest \""); idx >= 0 {
				prod = prod[:idx]
			}
			for _, tok := range leakTokens {
				if strings.Contains(prod, tok) {
					leaks = append(leaks, fmt.Sprintf("%s:%s", e.Name(), tok))
				}
			}
		}
	}
	results = append(results, checkResult{
		Category: "ARCH",
		Name:     "Tier-1 Core zero-leak static lint (vodka/bitters)",
		Passed:   len(leaks) == 0,
		Duration: time.Since(t0).Seconds(),
		Detail: func() string {
			if len(leaks) == 0 {
				return "zero game leaks in Tier-1 Core"
			}
			return strings.Join(leaks, ", ")
		}(),
	})

	return results
}

type headlessSession struct {
	cmd            *exec.Cmd
	waylandDisplay string
	x11Display     string
	xdgRuntimeDir  string
	ownRuntimeDir  bool
	renderer       string
}

func (h *headlessSession) EnvOverrides() []string {
	if h == nil {
		return nil
	}
	out := []string{
		"XDG_RUNTIME_DIR=" + h.xdgRuntimeDir,
		"XDG_SESSION_TYPE=wayland",
		"WAYLAND_DISPLAY=" + h.waylandDisplay,
	}
	if h.x11Display != "" {
		out = append(out, "DISPLAY="+h.x11Display)
	}
	return out
}

func (h *headlessSession) Close() {
	if h == nil {
		return
	}
	if h.cmd != nil && h.cmd.Process != nil {
		pgid := -h.cmd.Process.Pid
		_ = syscall.Kill(pgid, syscall.SIGTERM)
		done := make(chan struct{})
		go func() {
			_ = h.cmd.Wait()
			close(done)
		}()
		select {
		case <-done:
		case <-time.After(1500 * time.Millisecond):
			_ = syscall.Kill(pgid, syscall.SIGKILL)
			<-done
		}
	}
	if h.xdgRuntimeDir != "" && h.waylandDisplay != "" {
		_ = os.Remove(filepath.Join(h.xdgRuntimeDir, h.waylandDisplay))
		_ = os.Remove(filepath.Join(h.xdgRuntimeDir, h.waylandDisplay+".lock"))
	}
	if h.ownRuntimeDir && h.xdgRuntimeDir != "" {
		_ = os.RemoveAll(h.xdgRuntimeDir)
	}
}

// Spawns an invisible headless Weston + XWayland session so live game regression tests
// exercise real Vulkan/GLX swapchains without hijacking your monitor, stealing keyboard
// focus, or blasting four fullscreen game windows straight into your eyeballs while you
// are just trying to drink coffee and read a terminal log like a civilized bastard.
func startHeadlessWeston() (*headlessSession, error) {
	westonBin, err := exec.LookPath("weston")
	if err != nil {
		return nil, fmt.Errorf("weston not found in PATH")
	}

	xdgDir := os.Getenv("XDG_RUNTIME_DIR")
	ownDir := false
	if xdgDir == "" {
		tmp, mkErr := os.MkdirTemp("", "pisco-regress-wl-*")
		if mkErr != nil {
			return nil, mkErr
		}
		_ = os.Chmod(tmp, 0o700)
		xdgDir = tmp
		ownDir = true
	}

	xdispRe := regexp.MustCompile(`xserver listening on display (:[0-9]+)`)
	sockName := fmt.Sprintf("pisco-regress-%d", os.Getpid())

	var lastErr error
	for _, renderer := range []string{"gl", "pixman"} {
		_ = os.Remove(filepath.Join(xdgDir, sockName))
		_ = os.Remove(filepath.Join(xdgDir, sockName+".lock"))

		cmd := exec.Command(
			westonBin,
			"--backend=headless",
			"--renderer="+renderer,
			"--no-config",
			"--idle-time=0",
			"--width=1920",
			"--height=1080",
			"--socket="+sockName,
			"--xwayland",
		)
		cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
		// Strip host DISPLAY / WAYLAND_DISPLAY so weston binds strictly to its own headless backend.
		var env []string
		for _, kv := range os.Environ() {
			if strings.HasPrefix(kv, "DISPLAY=") || strings.HasPrefix(kv, "WAYLAND_DISPLAY=") || strings.HasPrefix(kv, "XDG_RUNTIME_DIR=") {
				continue
			}
			env = append(env, kv)
		}
		env = append(env, "XDG_RUNTIME_DIR="+xdgDir)
		cmd.Env = env

		pr, pw := io.Pipe()
		cmd.Stdout = pw
		cmd.Stderr = pw

		if err := cmd.Start(); err != nil {
			_ = pw.Close()
			_ = pr.Close()
			lastErr = err
			continue
		}

		exitCh := make(chan error, 1)
		go func() {
			err := cmd.Wait()
			_ = pw.Close()
			exitCh <- err
		}()

		xdispCh := make(chan string, 1)
		go func() {
			sc := bufio.NewScanner(pr)
			found := false
			for sc.Scan() {
				if !found {
					if m := xdispRe.FindStringSubmatch(sc.Text()); len(m) == 2 {
						found = true
						xdispCh <- m[1]
					}
				}
			}
		}()

		sockPath := filepath.Join(xdgDir, sockName)
		deadline := time.Now().Add(4 * time.Second)
		xdisp := ""
		started := false
		for time.Now().Before(deadline) {
			select {
			case err := <-exitCh:
				lastErr = fmt.Errorf("weston (%s) exited early: %v", renderer, err)
				goto nextRenderer
			case d := <-xdispCh:
				xdisp = d
			default:
			}
			if _, statErr := os.Stat(sockPath); statErr == nil && xdisp != "" {
				started = true
				break
			}
			time.Sleep(40 * time.Millisecond)
		}
		// Even if Xwayland failed (e.g. read-only /tmp/.X11-unix), Wayland socket alone still works for Vulkan WSI.
		if !started {
			if _, statErr := os.Stat(sockPath); statErr == nil {
				started = true
			}
		}
		if started {
			return &headlessSession{
				cmd:            cmd,
				waylandDisplay: sockName,
				x11Display:     xdisp,
				xdgRuntimeDir:  xdgDir,
				ownRuntimeDir:  ownDir,
				renderer:       renderer,
			}, nil
		}

		_ = syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL)
		<-exitCh
		lastErr = fmt.Errorf("weston (%s) timed out waiting for headless socket", renderer)
	nextRenderer:
	}

	if ownDir {
		_ = os.RemoveAll(xdgDir)
	}
	return nil, lastErr
}

func liveLabel(g gameSpec) string {
	return fmt.Sprintf("[%s] %s (%s)", g.Tier, g.Name, g.AppID)
}

func missingInstallResult(g gameSpec) (checkResult, bool) {
	if g.AbsExe != "" {
		return checkResult{}, false
	}
	label := liveLabel(g)
	if g.Tier == "core" {
		return checkResult{Category: "LIVE", Name: label, Passed: false, Detail: "core canary is not installed"}, true
	}
	return checkResult{Category: "LIVE", Name: label, Passed: true, Skipped: true, Detail: "not installed"}, true
}

func compilePatterns(patterns []string) []*regexp.Regexp {
	out := make([]*regexp.Regexp, len(patterns))
	for i, p := range patterns {
		out[i] = regexp.MustCompile(p)
	}
	return out
}

type lineOracle struct {
	g               gameSpec
	failRes         []*regexp.Regexp
	orRes           []*regexp.Regexp
	reqRes          []*regexp.Regexp
	matchedFail     string
	matchedOr       string
	reqHit          []bool
	presentIndex    int
	pixelGatePassed bool
	haveProbe       bool
	bestProbe       frameProbeSample
	swapW           int
	swapH           int
	swapOK          bool
}

func newLineOracle(g gameSpec) *lineOracle {
	return &lineOracle{
		g:       g,
		failRes: compilePatterns(g.FailPatterns),
		orRes:   compilePatterns(g.SuccessPatterns),
		reqRes:  compilePatterns(g.RequiredPatterns),
		reqHit:  make([]bool, len(g.RequiredPatterns)),
	}
}

func (o *lineOracle) observe(line string) {
	if o.matchedFail == "" {
		for _, re := range o.failRes {
			if re.MatchString(line) {
				o.matchedFail = line
				break
			}
		}
	}
	if o.matchedOr == "" {
		for _, re := range o.orRes {
			if re.MatchString(line) {
				o.matchedOr = line
				break
			}
		}
	}
	for i, re := range o.reqRes {
		if !o.reqHit[i] && re.MatchString(line) {
			o.reqHit[i] = true
		}
	}
	if n, ok := parsePresentIndex(line); ok && n > o.presentIndex {
		o.presentIndex = n
	}
	if o.g.ProbePixels {
		if sample, ok := parseFrameProbe(line); ok {
			if o.g.MinProbeFrame == 0 || sample.Frame >= o.g.MinProbeFrame {
				if !o.haveProbe || sample.MeanLuma > o.bestProbe.MeanLuma ||
					(sample.MeanLuma == o.bestProbe.MeanLuma && sample.Buckets > o.bestProbe.Buckets) {
					o.bestProbe = sample
					o.haveProbe = true
				}
			}
			if probeMeetsGate(sample, o.g) {
				o.pixelGatePassed = true
			}
		}
	}
	if w, h, ok := parseSwapSize(line); ok {
		meets := w >= o.g.MinSwapWidth && h >= o.g.MinSwapHeight
		if meets && (o.g.MinSwapWidth > 0 || o.g.MinSwapHeight > 0) {
			o.swapOK = true
			o.swapW, o.swapH = w, h
		} else if !o.swapOK {
			o.swapW, o.swapH = w, h
		}
	}
}

func (o *lineOracle) requirementsMet() bool {
	if o.g.MinPresentIndex > 0 && !presentClearsMinimum(o.presentIndex, o.g.MinPresentIndex) {
		return false
	}
	if o.g.ProbePixels && !o.pixelGatePassed {
		return false
	}
	if (o.g.MinSwapWidth > 0 || o.g.MinSwapHeight > 0) && !o.swapOK {
		return false
	}
	if len(o.g.RequiredPatterns) > 0 {
		for _, hit := range o.reqHit {
			if !hit {
				return false
			}
		}
		return true
	}
	if len(o.g.SuccessPatterns) > 0 {
		return o.matchedOr != ""
	}
	return o.g.MinPresentIndex > 0 || o.g.ProbePixels
}

func (o *lineOracle) successDetail() string {
	detail := o.matchedOr
	if detail == "" && o.presentIndex > 0 {
		detail = fmt.Sprintf("bitters-present-gpu #%d", o.presentIndex)
	}
	if detail == "" {
		for i, hit := range o.reqHit {
			if !hit {
				continue
			}
			if detail != "" {
				detail += " | "
			}
			detail += o.g.RequiredPatterns[i]
		}
	}
	if o.g.ProbePixels && o.haveProbe {
		if detail != "" {
			detail += " | "
		}
		detail += fmt.Sprintf("pixels #%d luma=%d nonblack=%d%% buckets=%d", o.bestProbe.Frame, o.bestProbe.MeanLuma, o.bestProbe.NonBlackPct, o.bestProbe.Buckets)
	}
	if o.swapOK {
		if detail != "" {
			detail += " | "
		}
		detail += fmt.Sprintf("swap %dx%d", o.swapW, o.swapH)
	}
	return detail
}

func evaluateLines(g gameSpec, lines []string) (bool, string) {
	o := newLineOracle(g)
	for _, line := range lines {
		o.observe(line)
	}
	if o.matchedFail != "" {
		return false, "crash/error: " + o.matchedFail
	}
	if g.ProbePixels && !o.pixelGatePassed {
		return false, "pixel regression gate failed"
	}
	if o.requirementsMet() {
		return true, o.successDetail()
	}
	if (g.MinSwapWidth > 0 || g.MinSwapHeight > 0) && !o.swapOK {
		if o.swapW > 0 {
			return false, fmt.Sprintf("swap %dx%d below %dx%d", o.swapW, o.swapH, g.MinSwapWidth, g.MinSwapHeight)
		}
		return false, "no sized SwapBuffers line"
	}
	return false, "milestone not reached"
}

func defaultBittersTrace(g gameSpec) bool {
	return g.Tier == "catalog"
}

func buildLiveEnv(baseEnv []string, g gameSpec, compatData, steamClient string, extraEnv []string) map[string]string {
	envMap := make(map[string]string, len(baseEnv)+8+len(extraEnv)+len(g.LaunchEnv))
	for _, kv := range baseEnv {
		if eq := strings.IndexByte(kv, '='); eq >= 0 {
			envMap[kv[:eq]] = kv[eq+1:]
		}
	}
	envMap["STEAM_COMPAT_DATA_PATH"] = compatData
	envMap["STEAM_COMPAT_CLIENT_INSTALL_PATH"] = steamClient
	envMap["SteamAppId"] = g.AppID
	envMap["SteamGameId"] = g.AppID
	envMap["STEAM_COMPAT_APP_ID"] = g.AppID
	if defaultBittersTrace(g) {
		if _, has := envMap["BITTERS_TRACE"]; !has {
			envMap["BITTERS_TRACE"] = "1"
		}
	}
	if g.ProbePixels {
		if _, has := envMap["BITTERS_REGRESS_PROBE"]; !has {
			envMap["BITTERS_REGRESS_PROBE"] = "1"
		}
	}
	for _, kv := range extraEnv {
		if eq := strings.IndexByte(kv, '='); eq >= 0 {
			envMap[kv[:eq]] = kv[eq+1:]
		}
	}
	for _, kv := range g.LaunchEnv {
		if eq := strings.IndexByte(kv, '='); eq >= 0 {
			envMap[kv[:eq]] = kv[eq+1:]
		}
	}
	return envMap
}

func runLiveGame(g gameSpec, piscoDir, steamClient string, timeoutOverride int, extraEnv []string, tailLines int) checkResult {
	label := liveLabel(g)
	if r, miss := missingInstallResult(g); miss {
		return r
	}

	timeout := g.TimeoutSec
	if timeoutOverride > 0 {
		timeout = timeoutOverride
	}

	piscoBin := filepath.Join(piscoDir, "pisco")
	compatData := filepath.Join(g.SteamLib, "steamapps", "compatdata", g.AppID)
	_ = os.MkdirAll(compatData, 0o755)

	cmd := exec.Command(piscoBin, "run", g.AbsExe)
	cmd.Dir = filepath.Dir(g.AbsExe)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}

	envMap := buildLiveEnv(os.Environ(), g, compatData, steamClient, extraEnv)
	envSlice := make([]string, 0, len(envMap))
	for k, v := range envMap {
		envSlice = append(envSlice, k+"="+v)
	}
	cmd.Env = envSlice

	pr, pw := io.Pipe()
	cmd.Stdout = pw
	cmd.Stderr = pw

	t0 := time.Now()
	if err := cmd.Start(); err != nil {
		return checkResult{Category: "LIVE", Name: label, Passed: false, Detail: fmt.Sprintf("start error: %v", err)}
	}

	doneCh := make(chan error, 1)
	linesCh := make(chan string, 1024)
	go func() {
		sc := bufio.NewScanner(pr)
		sc.Buffer(make([]byte, 64*1024), 1024*1024)
		for sc.Scan() {
			linesCh <- sc.Text()
		}
		close(linesCh)
	}()

	oracle := newLineOracle(g)

	var allLines []string
	terminated := false

	stopGroup := func() {
		if terminated || cmd.Process == nil {
			return
		}
		terminated = true
		pgid := cmd.Process.Pid
		_ = syscall.Kill(-pgid, syscall.SIGTERM)
		go func() {
			time.Sleep(2500 * time.Millisecond)
			_ = syscall.Kill(-pgid, syscall.SIGKILL)
		}()
	}

	go func() {
		err := cmd.Wait()
		stopGroup()
		_ = pw.Close()
		doneCh <- err
	}()

	deadline := time.NewTimer(time.Duration(timeout) * time.Second)
	defer deadline.Stop()

	minRunTick := time.NewTicker(250 * time.Millisecond)
	defer minRunTick.Stop()

loop:
	for {
		select {
		case line, ok := <-linesCh:
			if !ok {
				break loop
			}
			allLines = append(allLines, line)
			oracle.observe(line)
			if oracle.matchedFail != "" {
				stopGroup()
			}
			if oracle.matchedFail == "" && oracle.requirementsMet() && time.Since(t0).Seconds() >= g.MinRunSec {
				stopGroup()
			}
		case <-minRunTick.C:
			if oracle.matchedFail == "" && oracle.requirementsMet() && time.Since(t0).Seconds() >= g.MinRunSec {
				stopGroup()
			}
		case <-deadline.C:
			stopGroup()
		}
	}

	waitErr := <-doneCh
	dur := time.Since(t0).Seconds()

	if tailLines > 0 && len(allLines) > 0 {
		start := len(allLines) - tailLines
		if start < 0 {
			start = 0
		}
		fmt.Printf("  --- tail (%s) ---\n", g.Slug)
		for _, l := range allLines[start:] {
			fmt.Printf("  %s\n", l)
		}
	}

	if oracle.matchedFail != "" {
		return checkResult{Category: "LIVE", Name: label, Passed: false, Duration: dur, Detail: "crash/error: " + oracle.matchedFail}
	}
	if g.ProbePixels && !oracle.pixelGatePassed {
		if oracle.haveProbe {
			return checkResult{
				Category: "LIVE",
				Name:     label,
				Passed:   false,
				Duration: dur,
				Detail:   fmt.Sprintf("pixel regression gate failed (best #%d: luma=%d<%d nonblack=%d%%<%d%% buckets=%d<%d)", oracle.bestProbe.Frame, oracle.bestProbe.MeanLuma, g.MinMeanLuma, oracle.bestProbe.NonBlackPct, g.MinNonBlackPct, oracle.bestProbe.Buckets, g.MinColorBuckets),
			}
		}
		return checkResult{Category: "LIVE", Name: label, Passed: false, Duration: dur, Detail: fmt.Sprintf("pixel regression gate failed (no bitters-frame-probe emitted within %.1fs)", dur)}
	}
	if oracle.requirementsMet() {
		return checkResult{Category: "LIVE", Name: label, Passed: true, Duration: dur, Detail: oracle.successDetail()}
	}
	if (g.MinSwapWidth > 0 || g.MinSwapHeight > 0) && !oracle.swapOK {
		if oracle.swapW > 0 {
			return checkResult{Category: "LIVE", Name: label, Passed: false, Duration: dur, Detail: fmt.Sprintf("swap %dx%d below %dx%d", oracle.swapW, oracle.swapH, g.MinSwapWidth, g.MinSwapHeight)}
		}
		return checkResult{Category: "LIVE", Name: label, Passed: false, Duration: dur, Detail: "no sized SwapBuffers line"}
	}
	if waitErr != nil {
		return checkResult{Category: "LIVE", Name: label, Passed: false, Duration: dur, Detail: fmt.Sprintf("exited early without milestone (%v)", waitErr)}
	}
	return checkResult{Category: "LIVE", Name: label, Passed: false, Duration: dur, Detail: fmt.Sprintf("timed out after %.1fs without milestone", dur)}
}

func main() {
	home, _ := os.UserHomeDir()
	defaultPiscoDir := filepath.Join(home, ".local/share/Steam/compatibilitytools.d/Pisco")
	defaultSteamClient := filepath.Join(home, ".local/share/Steam")
	defaultProjectsDir := filepath.Join(home, "Projects")

	var (
		listOnly    = flag.Bool("list", false, "List all known and auto-discovered Steam games")
		runAll      = flag.Bool("all", false, "Run live tests for every installed Windows game (core, bring-up, and catalog)")
		runBringup  = flag.Bool("bringup", false, "Also run bring-up titles. Their failures fail the process.")
		onlySlugs   = flag.String("only", "", "Comma-separated list of game slugs to run live")
		skipUnit    = flag.Bool("skip-unit", false, "Skip unit and contract test suites")
		skipABI     = flag.Bool("skip-abi", false, "Skip deployed binary ABI and sync checks")
		skipLive    = flag.Bool("skip-live", false, "Skip live game launch smoke checks")
		visible     = flag.Bool("visible", false, "Show live game windows on the host desktop instead of running inside headless weston")
		timeoutSec  = flag.Int("timeout", 0, "Override per-game live timeout in seconds")
		minRunSec   = flag.Float64("min-run", 0, "Override minimum live run duration in seconds after milestone")
		tailLines   = flag.Int("tail", 0, "Print last N output lines per live game")
		jsonOut     = flag.String("json", "", "Write JSON summary report to path")
		piscoDir    = flag.String("pisco-dir", defaultPiscoDir, "Deployed Pisco compatibility tool directory")
		steamClient = flag.String("steam-client", defaultSteamClient, "Local Steam client directory")
		projectsDir = flag.String("projects-dir", defaultProjectsDir, "Parent directory containing pisco/vodka/bitters repos")
	)
	var extraEnv multiFlag
	var extraLibs multiFlag
	flag.Var(&extraEnv, "env", "Extra KEY=VAL environment variable for live runs (repeatable)")
	flag.Var(&extraLibs, "steam-lib", "Additional Steam library path (repeatable)")
	flag.Parse()

	steamLibs := parseSteamLibraries(*steamClient, extraLibs)
	games, nativeSkipped := resolveInstalledGames(steamLibs)

	if *listOnly {
		fmt.Printf("Discovered Steam libraries (%d): %s\n", len(steamLibs), strings.Join(steamLibs, ", "))
		for _, g := range games {
			status := "MISSING"
			if g.AbsExe != "" {
				status = "FOUND"
			}
			fmt.Printf("  %-8s [%-7s] %-16s (%-7s) %-34s %s\n", status, g.Tier, g.Slug, g.AppID, g.Name, g.Notes)
		}
		for _, ns := range nativeSkipped {
			fmt.Printf("  SKIP-NAT [native ] %-16s (%-7s) %s\n", slugify(ns[0]), ns[1], ns[0])
		}
		return
	}

	var results []checkResult

	if !*skipUnit {
		for _, r := range runUnitTests(*projectsDir) {
			results = append(results, r)
			printResult(r)
		}
		for _, r := range runArchChecks(*projectsDir) {
			results = append(results, r)
			printResult(r)
		}
	}
	if !*skipABI {
		for _, r := range runABIChecks(*piscoDir) {
			results = append(results, r)
			printResult(r)
		}
	}
	if !*skipLive {
		var liveEnv []string
		var activeHS *headlessSession
		if !*visible {
			hs, err := startHeadlessWeston()
			if err != nil {
				fmt.Printf("[INFO] Headless weston unavailable (%v); falling back to host display\n", err)
			} else {
				activeHS = hs
				fmt.Printf("[INFO] Headless display active: weston (%s, WAYLAND_DISPLAY=%s, DISPLAY=%s, 1920x1080)\n", hs.renderer, hs.waylandDisplay, hs.x11Display)
				liveEnv = append(liveEnv, hs.EnvOverrides()...)
			}
		}
		liveEnv = append(liveEnv, extraEnv...)

		onlySet := map[string]bool{}
		if *onlySlugs != "" {
			for _, s := range strings.Split(*onlySlugs, ",") {
				if t := strings.TrimSpace(s); t != "" {
					onlySet[t] = true
				}
			}
		}
		for _, g := range games {
			if len(onlySet) > 0 {
				if !onlySet[g.Slug] && !onlySet[g.AppID] {
					continue
				}
			} else if !*runAll && g.Tier != "core" && !(*runBringup && g.Tier == "bringup") {
				continue
			}
			if *minRunSec > g.MinRunSec {
				g.MinRunSec = *minRunSec
			}
			r := runLiveGame(g, *piscoDir, *steamClient, *timeoutSec, liveEnv, *tailLines)
			results = append(results, r)
			printResult(r)
		}
		if activeHS != nil {
			activeHS.Close()
		}
	}

	if *jsonOut != "" {
		if raw, err := json.MarshalIndent(results, "", "  "); err == nil {
			_ = os.WriteFile(*jsonOut, append(raw, '\n'), 0o644)
		}
	}

	passed, failed, skipped := 0, 0, 0
	for _, r := range results {
		if r.Skipped {
			skipped++
		} else if r.Passed {
			passed++
		} else {
			failed++
		}
	}
	fmt.Printf("\nSummary: %d passed, %d failed, %d skipped\n", passed, failed, skipped)
	if failed > 0 {
		os.Exit(1)
	}
}

func printResult(r checkResult) {
	tag := "PASS"
	if r.Skipped {
		tag = "SKIP"
	} else if !r.Passed {
		tag = "FAIL"
	}
	fmt.Printf("[%s] %-4s %s in %.1fs | %s\n", tag, r.Category, r.Name, r.Duration, r.Detail)
}
