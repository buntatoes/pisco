// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package main

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

func TestParseSteamLibrariesAndDiscoverPE(t *testing.T) {
	tmp := t.TempDir()
	steamClient := filepath.Join(tmp, "Steam")
	extLib := filepath.Join(tmp, "SSDLibrary")
	_ = os.MkdirAll(filepath.Join(steamClient, "steamapps"), 0o755)
	_ = os.MkdirAll(filepath.Join(extLib, "steamapps", "common", "TestGame"), 0o755)

	vdf := `"libraryfolders"
{
	"0" { "path" "` + steamClient + `" }
	"1" { "path" "` + extLib + `" }
}`
	_ = os.WriteFile(filepath.Join(steamClient, "steamapps", "libraryfolders.vdf"), []byte(vdf), 0o644)

	acf := `"AppState" { "appid" "999999" "name" "Test PE Game" "installdir" "TestGame" }`
	_ = os.WriteFile(filepath.Join(extLib, "steamapps", "appmanifest_999999.acf"), []byte(acf), 0o644)
	_ = os.WriteFile(filepath.Join(extLib, "steamapps", "common", "TestGame", "TestGame.exe"), []byte("MZ\x90\x00"), 0o644)

	libs := parseSteamLibraries(steamClient, nil)
	if len(libs) != 2 {
		t.Fatalf("expected 2 libs, got %v", libs)
	}
	games, _ := resolveInstalledGames(libs)
	found := false
	for _, g := range games {
		if g.AppID == "999999" && g.AbsExe != "" {
			found = true
			break
		}
	}
	if !found {
		t.Fatalf("expected auto-discovered PE game 999999")
	}
}

func TestParseFrameProbeAndGate(t *testing.T) {
	goodLine := "bitters-frame-probe #600: 1920x1080 fmt=28 mean_luma=94 nonblack_pct=99 bright_pct=86 buckets=65 frame_draws=79 pass_begins=3818 pass_reuses=7184"
	s, ok := parseFrameProbe(goodLine)
	if !ok {
		t.Fatalf("expected parseFrameProbe to match")
	}
	if s.Frame != 600 || s.MeanLuma != 94 || s.NonBlackPct != 99 || s.Buckets != 65 || s.FrameDraws != 79 {
		t.Fatalf("unexpected parsed probe: %+v", s)
	}
	gate := gameSpec{MinMeanLuma: 30, MinNonBlackPct: 50, MinColorBuckets: 20}
	if !probeMeetsGate(s, gate) {
		t.Fatalf("expected healthy frame to satisfy pixel gate")
	}

	darkLine := "bitters-frame-probe #600: 1920x1080 fmt=24 mean_luma=2 nonblack_pct=5 bright_pct=0 buckets=3 frame_draws=44 pass_begins=100 pass_reuses=10"
	dark, ok := parseFrameProbe(darkLine)
	if !ok {
		t.Fatalf("expected dark frame probe to parse")
	}
	if probeMeetsGate(dark, gate) {
		t.Fatalf("expected black/crushed frame to fail pixel gate")
	}
}

func knownGame(t *testing.T, slug string) gameSpec {
	t.Helper()
	for _, g := range defaultKnownGames() {
		if g.Slug == slug {
			return g
		}
	}
	t.Fatalf("missing game %s", slug)
	return gameSpec{}
}

func probeLine(frame, luma, nonblack, buckets int) string {
	return fmt.Sprintf("bitters-frame-probe #%d: 1920x1080 fmt=28 mean_luma=%d nonblack_pct=%d bright_pct=80 buckets=%d frame_draws=10 pass_begins=1 pass_reuses=1", frame, luma, nonblack, buckets)
}

func presentLine(n int) string {
	return fmt.Sprintf("bitters-present-gpu #%d: 1920x1080->1920x1080 draws=10 gpu=10 flushes=1", n)
}

func TestCanaryTiers(t *testing.T) {
	for _, g := range defaultKnownGames() {
		switch g.Slug {
		case "9kings", "balatro":
			if g.Tier != "core" {
				t.Fatalf("%s tier = %s, want core", g.Slug, g.Tier)
			}
		case "drg", "phasmophobia":
			if g.Tier != "bringup" {
				t.Fatalf("%s tier = %s, want bringup", g.Slug, g.Tier)
			}
		default:
			if g.Tier != "catalog" {
				t.Fatalf("%s tier = %s, want catalog", g.Slug, g.Tier)
			}
		}
	}
}

func TestBalatroRequiresGlLines(t *testing.T) {
	g := knownGame(t, "balatro")
	if len(g.RequiredPatterns) != 2 {
		t.Fatalf("balatro required patterns = %v", g.RequiredPatterns)
	}
	if ok, detail := evaluateLines(g, []string{"vodka-pe: loaded Balatro.exe"}); ok {
		t.Fatalf("vodka-pe alone passed: %s", detail)
	}
	ctx := "vodka-gl: createWglContext OK hglrc=0x10 hdc=0x20 win=0x30 fb=0x0"
	if ok, _ := evaluateLines(g, []string{ctx}); ok {
		t.Fatal("context line alone passed")
	}
	small := "vodka-gl: SwapBuffers #1 hdc=0x20 win=0x30 (320x240)"
	if ok, _ := evaluateLines(g, []string{ctx, small}); ok {
		t.Fatal("undersized swap passed")
	}
	sized := "vodka-gl: SwapBuffers #1 hdc=0x20 win=0x30 (1280x720)"
	if ok, detail := evaluateLines(g, []string{"vodka-pe: loaded", ctx, sized}); !ok {
		t.Fatalf("sized GL lines failed: %s", detail)
	}
	fallback := "vodka-gl: SwapBuffers(fallback) #1 win=0x30"
	if ok, _ := evaluateLines(g, []string{ctx, fallback}); ok {
		t.Fatal("unsized fallback swap passed")
	}
}

func TestNineKingsProbeAndPresentGate(t *testing.T) {
	g := knownGame(t, "9kings")
	healthy := gameSpec{MinProbeFrame: g.MinProbeFrame, MinMeanLuma: g.MinMeanLuma, MinNonBlackPct: g.MinNonBlackPct, MinColorBuckets: g.MinColorBuckets}
	frame1, ok := parseFrameProbe(probeLine(1, 94, 99, 65))
	if !ok {
		t.Fatal("frame 1 probe did not parse")
	}
	if probeMeetsGate(frame1, healthy) {
		t.Fatal("frame 1 probe satisfied the pixel gate")
	}
	frame2, ok := parseFrameProbe(probeLine(2, 94, 99, 65))
	if !ok {
		t.Fatal("frame 2 probe did not parse")
	}
	if !probeMeetsGate(frame2, healthy) {
		t.Fatal("frame 2 probe missed the luma floor")
	}
	if ok, _ := evaluateLines(g, []string{probeLine(1, 94, 99, 65), presentLine(120)}); ok {
		t.Fatal("frame 1 probe passed the 9 Kings gate")
	}
	if ok, _ := evaluateLines(g, []string{probeLine(2, 94, 99, 65), presentLine(3)}); ok {
		t.Fatal("present #3 passed the 9 Kings gate")
	}
	if ok, detail := evaluateLines(g, []string{probeLine(2, 94, 99, 65), presentLine(30)}); !ok {
		t.Fatalf("present #30 with frame 2 probe failed: %s", detail)
	}
	if ok, detail := evaluateLines(g, []string{probeLine(2, 94, 99, 65), presentLine(120)}); !ok {
		t.Fatalf("present #120 with frame 2 probe failed: %s", detail)
	}
}

func TestPresentFrame30Gate(t *testing.T) {
	line3 := presentLine(3)
	line30 := presentLine(30)
	line300 := presentLine(300)
	if presentIndexIs(line3, 30) {
		t.Fatal("present #3 satisfied the frame-30 gate")
	}
	if !presentIndexIs(line30, 30) {
		t.Fatal("present #30 missed the frame-30 gate")
	}
	if presentIndexIs(line300, 30) {
		t.Fatal("present #300 satisfied the frame-30 gate")
	}
	n, ok := parsePresentIndex(line300)
	if !ok || n != 300 {
		t.Fatalf("present #300 parsed as %d", n)
	}
	if !presentClearsMinimum(n, 30) || !presentClearsMinimum(120, 30) || presentClearsMinimum(3, 30) {
		t.Fatal("present minimum rejected a later frame or accepted #3")
	}
}

func TestMissingInstall(t *testing.T) {
	core := knownGame(t, "9kings")
	core.AbsExe = ""
	r, miss := missingInstallResult(core)
	if !miss || r.Passed || r.Skipped {
		t.Fatalf("missing core canary: %+v miss=%v", r, miss)
	}
	bring := knownGame(t, "drg")
	bring.AbsExe = ""
	r, miss = missingInstallResult(bring)
	if !miss || !r.Passed || !r.Skipped {
		t.Fatalf("missing bring-up title: %+v miss=%v", r, miss)
	}
	cat := knownGame(t, "cuphead")
	cat.AbsExe = ""
	r, miss = missingInstallResult(cat)
	if !miss || !r.Passed || !r.Skipped {
		t.Fatalf("missing catalog title: %+v miss=%v", r, miss)
	}
}

func TestBuildLiveEnvBittersTracePolicy(t *testing.T) {
	// Core and bring-up titles should not default BITTERS_TRACE=1;
	// pixel-probed titles still get BITTERS_REGRESS_PROBE=1.
	for _, slug := range []string{"9kings", "drg", "phasmophobia"} {
		g := knownGame(t, slug)
		env := buildLiveEnv(nil, g, "/compat", "/steam", nil)
		if _, has := env["BITTERS_TRACE"]; has {
			t.Fatalf("%s unexpectedly defaulted BITTERS_TRACE=%q", slug, env["BITTERS_TRACE"])
		}
		if env["BITTERS_REGRESS_PROBE"] != "1" {
			t.Fatalf("%s missing BITTERS_REGRESS_PROBE=1", slug)
		}
	}

	balatro := knownGame(t, "balatro")
	balEnv := buildLiveEnv(nil, balatro, "/compat", "/steam", nil)
	if _, has := balEnv["BITTERS_TRACE"]; has {
		t.Fatalf("balatro unexpectedly defaulted BITTERS_TRACE=%q", balEnv["BITTERS_TRACE"])
	}
	if _, has := balEnv["BITTERS_REGRESS_PROBE"]; has {
		t.Fatalf("balatro unexpectedly set BITTERS_REGRESS_PROBE=%q", balEnv["BITTERS_REGRESS_PROBE"])
	}

	// Catalog titles keep BITTERS_TRACE=1 by default (for both --all and --only <slug>).
	for _, slug := range []string{"ds3", "cuphead", "nier_automata"} {
		g := knownGame(t, slug)
		env := buildLiveEnv(nil, g, "/compat", "/steam", nil)
		if env["BITTERS_TRACE"] != "1" {
			t.Fatalf("%s BITTERS_TRACE = %q, want 1", slug, env["BITTERS_TRACE"])
		}
	}

	// Explicit overrides from caller env, extraEnv, and LaunchEnv still win.
	nk := knownGame(t, "9kings")
	nkOverride := buildLiveEnv(nil, nk, "/compat", "/steam", []string{"BITTERS_TRACE=1"})
	if nkOverride["BITTERS_TRACE"] != "1" {
		t.Fatalf("extraEnv BITTERS_TRACE=1 did not apply to 9kings")
	}

	ds3 := knownGame(t, "ds3")
	ds3Quiet := buildLiveEnv([]string{"BITTERS_TRACE=0"}, ds3, "/compat", "/steam", nil)
	if ds3Quiet["BITTERS_TRACE"] != "0" {
		t.Fatalf("baseEnv BITTERS_TRACE=0 was overwritten on ds3: %q", ds3Quiet["BITTERS_TRACE"])
	}
}

func TestScanProfileDirDLanguage(t *testing.T) {
	tmp := t.TempDir()
	sample := `module tonic.games.g739630_phasmophobia;
import tonic.games.types;
immutable GameProfile profile = {
    appid: "739630",
    name: "Phasmophobia",
    exe: "Phasmophobia.exe",
    engine: EngineKind.unity,
    status: GameStatus.playable,
};
`
	if err := os.WriteFile(filepath.Join(tmp, "g739630_phasmophobia.d"), []byte(sample), 0o644); err != nil {
		t.Fatal(err)
	}
	got, err := scanProfileDir(tmp, ".d")
	if err != nil {
		t.Fatalf("scanProfileDir(.d) failed: %v", err)
	}
	if got["739630"] != "unity" {
		t.Fatalf("got engine %q for 739630, want unity", got["739630"])
	}
}
