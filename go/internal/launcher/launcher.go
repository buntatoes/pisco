// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Go Pisco launcher replacing the Python proton launcher and Zig
// launcher control plane. Preserves full Steam Play verb compatibility, prefix
// management, per-game quirks, user_settings compatibility, and opt-in native
// Wayland support.
// Rewrote the whole launcher in zero-CGO Go so we never have to watch a 40MB Python interpreter choke on its own asshole just to spawn one Windows executable.

package launcher

import (
	"bytes"
	"crypto/rand"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"unsafe"

	"github.com/buntatoes/pisco/internal/distro"
	"github.com/buntatoes/pisco/internal/fsutil"
	"github.com/buntatoes/pisco/internal/gamefixes"
	"github.com/buntatoes/pisco/internal/gpu"
	"github.com/buntatoes/pisco/internal/quirks"
	"github.com/buntatoes/pisco/internal/reg"
	"github.com/buntatoes/pisco/internal/settings"
	"github.com/buntatoes/pisco/internal/steamrt"
)

const (
	CurrentPrefixVersion = "11.0-100"
	LogPrefix            = "Pisco: "
	LDPathVar            = "LD_LIBRARY_PATH"
)

var (
	BittersDLLNames = []string{
		"dxgi",
		"d3d12",
		"d3d12core",
		"d3d11",
		"d3d10core",
		"d3d9",
		"d3d8",
	}

	TonicDLLNames = []string{
		"sapi",
	}

	HostGstPluginDirs64 = []string{
		"/usr/lib/gstreamer-1.0",
		"/usr/lib64/gstreamer-1.0",
		"/usr/lib/x86_64-linux-gnu/gstreamer-1.0",
		"/usr/lib/aarch64-linux-gnu/gstreamer-1.0",
	}

	HostGstPluginDirs32 = []string{
		"/usr/lib32/gstreamer-1.0",
		"/usr/lib/i386-linux-gnu/gstreamer-1.0",
	}
)

func logMsg(msg string) {
	_, _ = fmt.Fprintf(os.Stderr, "%s%s\n", LogPrefix, msg)
}

func logFmt(format string, args ...any) {
	logMsg(fmt.Sprintf(format, args...))
}

// Nonzero reports whether s is non-empty and not "0".
func Nonzero(s string) bool {
	return s != "" && s != "0"
}

func prependEnv(env map[string]string, key, val, sep string) {
	if existing, ok := env[key]; ok {
		env[key] = val + sep + existing
	} else {
		env[key] = val
	}
}

func appendEnv(env map[string]string, key, val, sep string) {
	if val == "" {
		return
	}
	if existing, ok := env[key]; ok {
		env[key] = existing + sep + val
	} else {
		env[key] = val
	}
}

func cloneEnv(src map[string]string) map[string]string {
	dst := make(map[string]string, len(src))
	for k, v := range src {
		dst[k] = v
	}
	return dst
}

// BuildVodkaDLLPath constructs a colon-separated VODKADLLPATH with Bitters and
// Tonic ordered ahead of Vodka fallbacks.
func BuildVodkaDLLPath(libDir string, enableBitters bool, existing string) string {
	var base string
	if enableBitters {
		base = libDir + "vodka/bitters:" + libDir + "vodka/tonic:" + libDir + "vodka"
	} else {
		base = libDir + "vodka/tonic:" + libDir + "vodka"
	}
	if existing != "" {
		return base + ":" + existing
	}
	return base
}

// ApplySpeechDLLOverrides enables Tonic's native sapi.dll override unless user-overridden.
func ApplySpeechDLLOverrides(dllOverrides map[string]string, existingVDO string) {
	if !strings.Contains(existingVDO, "sapi=") {
		dllOverrides["sapi"] = "n"
	}
}

// ApplyGraphicsDLLOverrides configures Bitters and PROTON_NO_D3D11/PROTON_NO_D3D10 overrides.
func ApplyGraphicsDLLOverrides(dllOverrides map[string]string, compatConfig map[string]struct{}, existingVDO string) {
	_, useVodkaGfx := compatConfig["vodkagfx"]
	if !useVodkaGfx {
		useBittersDXGI := !strings.Contains(existingVDO, "dxgi=b")
		useBittersD3D8 := !strings.Contains(existingVDO, "d3d8=b")
		dllOverrides["d3d12"] = "n"
		dllOverrides["d3d12core"] = "n"
		dllOverrides["d3d11"] = "n"
		dllOverrides["d3d10core"] = "n"
		dllOverrides["d3d9"] = "n"
		if useBittersDXGI {
			dllOverrides["dxgi"] = "n"
		}
		if useBittersD3D8 {
			dllOverrides["d3d8"] = "n"
		}
	}
	if _, ok := compatConfig["nod3d11"]; ok {
		dllOverrides["d3d11"] = ""
		delete(dllOverrides, "dxgi")
	}
	if _, ok := compatConfig["nod3d10"]; ok {
		dllOverrides["d3d10_1"] = ""
		dllOverrides["d3d10"] = ""
		dllOverrides["dxgi"] = ""
	}
}

// ApplyOptionalNvapiWithFallback installs optional NVAPI DLLs and registers native overrides.
func ApplyOptionalNvapiWithFallback(
	dllOverrides map[string]string,
	prefixDir string,
	nvapi64Dir, nvapi32Dir string,
	fallback64Dir, fallback32Dir string,
	trackBuf *strings.Builder,
) bool {
	installedAny := false

	installOne := func(primaryDir, fallbackDir, dllName, dstRel, ovKey string) {
		p := primaryDir + dllName
		if fsutil.FileExists(p, true) {
			tryCopy(p, dstRel, tryCopyOpts{prefix: prefixDir, addWritePerm: true, followSymlinks: true, trackBuf: trackBuf, linkDebug: true})
			dllOverrides[ovKey] = "n"
			installedAny = true
			return
		}
		if fallbackDir != "" {
			fb := fallbackDir + dllName
			if fsutil.FileExists(fb, true) {
				tryCopy(fb, dstRel, tryCopyOpts{prefix: prefixDir, addWritePerm: true, followSymlinks: true, trackBuf: trackBuf, linkDebug: true})
				dllOverrides[ovKey] = "n"
				installedAny = true
			}
		}
	}

	installOne(nvapi64Dir, fallback64Dir, "nvapi64.dll", "drive_c/windows/system32", "nvapi64")
	installOne(nvapi64Dir, fallback64Dir, "nvofapi64.dll", "drive_c/windows/system32", "nvofapi64")
	installOne(nvapi32Dir, fallback32Dir, "nvapi.dll", "drive_c/windows/syswow64", "nvapi")

	if installedAny {
		dllOverrides["nvcuda"] = "b"
	}
	return installedAny
}

// ForwardBittersFPSLimit maps PISCO_FPS_LIMIT / PROTON_FPS_LIMIT to BITTERS_MAX_FPS
// unless BITTERS_MAX_FPS is already explicitly set.
func ForwardBittersFPSLimit(env map[string]string) {
	if _, exists := env["BITTERS_MAX_FPS"]; exists {
		return
	}
	raw := env["PISCO_FPS_LIMIT"]
	if raw == "" {
		raw = env["PROTON_FPS_LIMIT"]
	}
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return
	}
	env["BITTERS_MAX_FPS"] = trimmed
}

func trimTrailingSlashes(path string) string {
	if len(path) <= 1 {
		return path
	}
	t := strings.TrimRight(path, "/")
	if t == "" {
		return "/"
	}
	return t
}

func containsPathEntry(entries []string, cand string, checkSameFile bool) bool {
	norm := trimTrailingSlashes(cand)
	for _, ex := range entries {
		if trimTrailingSlashes(ex) == norm {
			return true
		}
		if checkSameFile && fsutil.SameFile(ex, norm) {
			return true
		}
	}
	return false
}

// BuildGstreamerPluginSystemPath preserves bundled GStreamer plugin directories
// first and appends existing host directories unless PISCO_NO_HOST_GST_PLUGINS is set.
func BuildGstreamerPluginSystemPath(env map[string]string, basePaths string, hostDirs64, hostDirs32 []string, include32 bool) string {
	var entries []string
	for _, raw := range strings.Split(basePaths, ":") {
		if raw == "" {
			continue
		}
		norm := trimTrailingSlashes(raw)
		if !containsPathEntry(entries, norm, false) {
			entries = append(entries, norm)
		}
	}
	if !Nonzero(env["PISCO_NO_HOST_GST_PLUGINS"]) {
		for _, d := range hostDirs64 {
			if d == "" {
				continue
			}
			norm := trimTrailingSlashes(d)
			if fsutil.IsDir(norm) && !containsPathEntry(entries, norm, true) {
				entries = append(entries, norm)
			}
		}
		if include32 {
			for _, d := range hostDirs32 {
				if d == "" {
					continue
				}
				norm := trimTrailingSlashes(d)
				if fsutil.IsDir(norm) && !containsPathEntry(entries, norm, true) {
					entries = append(entries, norm)
				}
			}
		}
	}
	return strings.Join(entries, ":")
}

// AppendHostGstreamerPluginPaths appends standard host GStreamer 1.0 plugin dirs.
func AppendHostGstreamerPluginPaths(env map[string]string, basePaths string) string {
	include32 := strings.Contains(basePaths, "i386") || strings.Contains(basePaths, "lib32")
	return BuildGstreamerPluginSystemPath(env, basePaths, HostGstPluginDirs64, HostGstPluginDirs32, include32)
}

func generateUUIDv4() string {
	var b [16]byte
	_, _ = rand.Read(b[:])
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return fmt.Sprintf("%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
		b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15])
}

func randomHexU32() uint32 {
	var b [4]byte
	if _, err := rand.Read(b[:]); err != nil {
		return 0xdeadbeef
	}
	return binary.LittleEndian.Uint32(b[:])
}

func whichInPath(env map[string]string, prog string) string {
	if strings.ContainsRune(prog, '/') {
		if syscall.Access(prog, 1) == nil && !fsutil.IsDir(prog) {
			return prog
		}
		return ""
	}
	pathEnv := env["PATH"]
	for _, dir := range strings.Split(pathEnv, ":") {
		if dir == "" {
			continue
		}
		cand := filepath.Join(dir, prog)
		if syscall.Access(cand, 1) == nil && !fsutil.IsDir(cand) {
			return cand
		}
	}
	return ""
}

// ShlexSplit tokenizes a POSIX shell string matching shlex.split for PROTON_REMOTE_DEBUG_CMD.
func ShlexSplit(input string) []string {
	var tokens []string
	var cur strings.Builder
	inToken := false
	inSingle := false
	inDouble := false

	for i := 0; i < len(input); i++ {
		c := input[i]
		if inSingle {
			if c == '\'' {
				inSingle = false
			} else {
				cur.WriteByte(c)
			}
		} else if inDouble {
			if c == '"' {
				inDouble = false
			} else if c == '\\' && i+1 < len(input) {
				i++
				cur.WriteByte(input[i])
			} else {
				cur.WriteByte(c)
			}
		} else {
			switch c {
			case ' ', '\t', '\r', '\n':
				if inToken {
					tokens = append(tokens, cur.String())
					cur.Reset()
					inToken = false
				}
			case '\'':
				inSingle = true
				inToken = true
			case '"':
				inDouble = true
				inToken = true
			case '\\':
				if i+1 < len(input) {
					i++
					cur.WriteByte(input[i])
					inToken = true
				}
			default:
				cur.WriteByte(c)
				inToken = true
			}
		}
	}
	if inToken {
		tokens = append(tokens, cur.String())
	}
	return tokens
}

// CommaEscaped reports whether s ends with an odd number of backslashes.
func CommaEscaped(s string) bool {
	escaped := false
	for i := len(s); i > 0 && s[i-1] == '\\'; i-- {
		escaped = !escaped
	}
	return escaped
}

type tryCopyOpts struct {
	prefix         string
	addWritePerm   bool
	optional       bool
	followSymlinks bool
	trackBuf       *strings.Builder
	linkDebug      bool
}

func tryCopy(src, dstIn string, opts tryCopyOpts) {
	dst := dstIn
	if opts.prefix != "" {
		dst = filepath.Join(opts.prefix, dstIn)
	}
	if fsutil.IsDir(dst) {
		dst = filepath.Join(dst, filepath.Base(src))
	}
	if fsutil.FileExists(dst, false) {
		_ = os.Remove(dst)
	} else if opts.trackBuf != nil && opts.prefix != "" {
		if rel, err := fsutil.RelativePath(dst, opts.prefix); err == nil {
			opts.trackBuf.WriteString(rel)
			opts.trackBuf.WriteByte('\n')
		}
	}

	if fsutil.IsSymlink(src) && !opts.followSymlinks {
		target, err := os.Readlink(src)
		if err != nil {
			if opts.optional {
				logFmt("Error while copying to %q: symlink read failed", dst)
			}
			return
		}
		_ = os.MkdirAll(filepath.Dir(dst), 0o755)
		_ = os.Symlink(target, dst)
	} else {
		if err := fsutil.CopyFile(src, dst); err != nil {
			if opts.optional {
				logFmt("Error while copying to %q: file not found", dst)
			}
			return
		}
		var st os.FileInfo
		var err error
		if opts.followSymlinks {
			st, err = os.Stat(src)
		} else {
			st, err = os.Lstat(src)
		}
		if err == nil {
			mode := st.Mode().Perm()
			if opts.addWritePerm {
				mode |= 0o220
			}
			_ = os.Chmod(dst, mode)
		}
	}

	srcDbg := src + ".debug"
	dstDbg := dst + ".debug"
	doLinkDebug := opts.linkDebug && fsutil.FileExists(srcDbg, true)
	if fsutil.FileExists(dstDbg, false) {
		_ = os.Remove(dstDbg)
	} else if doLinkDebug && opts.trackBuf != nil && opts.prefix != "" {
		if rel, err := fsutil.RelativePath(dstDbg, opts.prefix); err == nil {
			opts.trackBuf.WriteString(rel)
			opts.trackBuf.WriteByte('\n')
		}
	}
	if doLinkDebug {
		_ = os.Symlink(srcDbg, dstDbg)
	}
}

func tryCopyFile(src, dst string) {
	if fsutil.IsDir(dst) {
		dst = filepath.Join(dst, filepath.Base(src))
	}
	if fsutil.FileExists(dst, false) {
		_ = os.Remove(dst)
	}
	_ = fsutil.CopyFile(src, dst)
}

func mergeUserDir(srcRoot, dstRoot string) {
	var rec func(curSrc string)
	rec = func(curSrc string) {
		rel := ""
		if strings.HasPrefix(curSrc, srcRoot) {
			rel = strings.TrimLeft(curSrc[len(srcRoot):], "/")
		}
		dstDir := dstRoot
		if rel != "" {
			dstDir = filepath.Join(dstRoot, rel)
		}
		if !fsutil.FileExists(dstDir, true) || fsutil.SameFile(dstDir, dstRoot) {
			_ = os.MkdirAll(dstDir, 0o755)
			entries, err := os.ReadDir(curSrc)
			if err != nil {
				return
			}
			for _, ent := range entries {
				s := filepath.Join(curSrc, ent.Name())
				d := filepath.Join(dstDir, ent.Name())
				if fsutil.IsSymlink(s) {
					if !fsutil.FileExists(d, true) {
						tryCopy(s, d, tryCopyOpts{addWritePerm: true, followSymlinks: false})
					}
				} else if fsutil.IsDir(s) {
					rec(s)
				} else {
					if !fsutil.FileExists(d, true) {
						tryCopy(s, d, tryCopyOpts{addWritePerm: true, followSymlinks: false})
					}
				}
			}
		}
	}
	rec(srcRoot)
}

func getCurrentCPUAffinity() string {
	var mask [128]byte
	_, _, errno := syscall.Syscall(syscall.SYS_SCHED_GETAFFINITY, 0, uintptr(len(mask)), uintptr(unsafe.Pointer(&mask[0])))
	if errno != 0 {
		return ""
	}
	var cpus []int
	for bi, b := range mask {
		if b == 0 {
			continue
		}
		for bit := 0; bit < 8; bit++ {
			if (b & (1 << uint(bit))) != 0 {
				cpus = append(cpus, bi*8+bit)
			}
		}
	}
	if len(cpus) == 0 || len(cpus) >= runtime.NumCPU() {
		return ""
	}
	var parts []string
	for _, c := range cpus {
		parts = append(parts, strconv.Itoa(c))
	}
	return fmt.Sprintf("%d:%s", len(cpus), strings.Join(parts, ","))
}

// Pisco holds the resolved installation directory paths for the active tool.
type Pisco struct {
	BaseDir          string
	ContribDir       string
	DistDir          string
	BinDir           string
	LibDir           string
	FontsDir         string
	MediaDir         string
	VodkaFontsDir    string
	VodkaInf         string
	VersionFile      string
	DefaultPfxDir    string
	UserSettingsPy   string
	UserSettingsJSON string
	VodkaBin         string
	VodkaBootBin     string
	VodkaPathBin     string
	VodkaServerBin   string
	DistLock         *fsutil.FileLock
	HostPEArch       string
	Wow64PEArch      string
}

// NewPisco resolves all Pisco runtime paths rooted at rawBase.
func NewPisco(rawBase string, env map[string]string) *Pisco {
	trimmed := strings.TrimRight(rawBase, "/")
	base := "./"
	if trimmed != "" {
		base = trimmed + "/"
	}
	p := &Pisco{
		BaseDir:          base,
		ContribDir:       base + "contrib/",
		DistDir:          base + "files/",
		BinDir:           base + "files/bin/",
		LibDir:           base + "files/lib/",
		FontsDir:         base + "files/share/fonts/",
		MediaDir:         base + "files/share/media/",
		VodkaFontsDir:    base + "files/share/vodka/fonts/",
		VodkaInf:         base + "files/share/vodka/vodka.inf",
		VersionFile:      base + "version",
		DefaultPfxDir:    base + "files/share/default_pfx/",
		UserSettingsPy:   base + "user_settings.py",
		UserSettingsJSON: base + "user_settings.json",
		VodkaBin:         base + "files/bin/vodka",
		VodkaBootBin:     base + "files/bin/vodkaboot",
		VodkaPathBin:     base + "files/bin/vodkapath",
		VodkaServerBin:   base + "files/bin/vodkaserver",
		DistLock:         fsutil.NewFileLock(base + "dist.lock"),
		HostPEArch:       "x86_64-windows",
		Wow64PEArch:      "i386-windows",
	}

	useArm64, ok := env["PROTON_USE_ARM64"]
	if !ok {
		useArm64 = "1"
	}
	arm64Bin := base + "files/bin-arm64/"
	if runtime.GOARCH == "arm64" && useArm64 == "1" && fsutil.FileExists(arm64Bin, true) {
		p.HostPEArch = "aarch64-windows"
		p.DefaultPfxDir = base + "files/share/default_pfx_arm64/"
		p.BinDir = arm64Bin
		p.VodkaBin = arm64Bin + "vodka"
		p.VodkaBootBin = arm64Bin + "vodkaboot"
		p.VodkaPathBin = arm64Bin + "vodkapath"
		p.VodkaServerBin = arm64Bin + "vodkaserver"
	}
	return p
}

func (p *Pisco) archPEDir(sub string, wow64 bool) string {
	arch := p.HostPEArch
	if wow64 {
		arch = p.Wow64PEArch
	}
	return p.LibDir + sub + "/" + arch + "/"
}

func (p *Pisco) bundledGstreamerPluginPath() string {
	return p.LibDir + "x86_64-linux-gnu/gstreamer-1.0:" + p.LibDir + "aarch64-linux-gnu/gstreamer-1.0:" + p.LibDir + "i386-linux-gnu/gstreamer-1.0"
}

func (p *Pisco) cleanupLegacyDist() {
	oldDist := p.BaseDir + "dist/"
	if fsutil.FileExists(oldDist, true) {
		if err := p.DistLock.Acquire(); err != nil {
			return
		}
		defer p.DistLock.Release()
		if fsutil.FileExists(oldDist, true) {
			_ = os.RemoveAll(oldDist)
		}
	}
}

func (p *Pisco) doSteampipeFixups() {
	fixupsJSON := p.BaseDir + "steampipe_fixups.json"
	fixupsMtime := p.BaseDir + "files/steampipe_fixups_mtime"
	if !fsutil.FileExists(fixupsJSON, true) {
		return
	}
	if err := p.DistLock.Acquire(); err != nil {
		return
	}
	defer p.DistLock.Release()

	curMtime := ""
	if raw, err := os.ReadFile(fixupsMtime); err == nil {
		curMtime = strings.TrimSpace(string(raw))
	}
	newMtime := fsutil.GetMtimeStr(fixupsJSON)
	if curMtime != newMtime {
		if err := fsutil.SteampipeRestore(p.BaseDir, fixupsJSON); err == nil {
			_ = os.WriteFile(fixupsMtime, []byte(newMtime+"\n"), 0o644)
		}
	}
}

func (p *Pisco) missingDefaultPrefix() bool {
	return !fsutil.IsDir(p.DefaultPfxDir)
}

func (p *Pisco) makeDefaultPrefix(session *Session) {
	if err := p.DistLock.Acquire(); err != nil {
		return
	}
	defer p.DistLock.Release()
	if !p.missingDefaultPrefix() {
		return
	}
	localEnv := cloneEnv(session.Env)
	localEnv["VODKAPREFIX"] = p.DefaultPfxDir
	localEnv["VODKADEBUG"] = "-all"
	if fsutil.FileExists(p.VodkaBootBin, true) {
		_ = session.runProc([]string{p.VodkaBootBin}, localEnv)
	} else {
		_ = session.runProc([]string{p.VodkaBin, "vodkaboot"}, localEnv)
	}
	_ = session.runProc([]string{p.VodkaServerBin, "-w"}, localEnv)
}

// CompatData manages the per-AppID prefix under STEAM_COMPAT_DATA_PATH.
type CompatData struct {
	BaseDir           string
	PrefixDir         string
	CreationSyncGuard string
	VersionFile       string
	ConfigInfoFile    string
	FexConfigFile     string
	TrackedFilesFile  string
	PrefixLock        *fsutil.FileLock
	OldMachineGUID    string
	HasOldMachineGUID bool
	SteamInPfxDir     string
}

// NewCompatData constructs a CompatData manager rooted at compatDataPath.
func NewCompatData(compatDataPath string) *CompatData {
	base := strings.TrimRight(compatDataPath, "/") + "/"
	return &CompatData{
		BaseDir:           base,
		PrefixDir:         base + "pfx/",
		CreationSyncGuard: base + "pfx/creation_sync_guard",
		VersionFile:       base + "version",
		ConfigInfoFile:    base + "config_info",
		FexConfigFile:     base + "proton-fex-config.json",
		TrackedFilesFile:  base + "tracked_files",
		PrefixLock:        fsutil.NewFileLock(base + "pfx.lock"),
		SteamInPfxDir:     "drive_c/Program Files (x86)/Steam/",
	}
}

func (c *CompatData) removeTrackedFiles() {
	if !fsutil.FileExists(c.TrackedFilesFile, true) {
		logMsg("Prefix has no tracked_files??")
		return
	}
	raw, err := os.ReadFile(c.TrackedFilesFile)
	if err != nil {
		return
	}
	var dirs []string
	for _, line := range strings.Split(string(raw), "\n") {
		rel := strings.TrimSpace(line)
		if rel == "" {
			continue
		}
		p := c.PrefixDir + rel
		if fsutil.FileExists(p, false) {
			if fsutil.IsSymlink(p) || !fsutil.IsDir(p) {
				_ = os.Remove(p)
			} else {
				dirs = append(dirs, p)
			}
		}
	}
	for _, d := range dirs {
		_ = os.Remove(d)
	}
	_ = os.Remove(c.TrackedFilesFile)
	_ = os.Remove(c.VersionFile)
}

func (c *CompatData) upgradePfx(oldVer string, hasOldVer bool) {
	if hasOldVer && oldVer == CurrentPrefixVersion {
		return
	}
	oldDisp := "None"
	if hasOldVer {
		oldDisp = oldVer
	}
	logFmt("Upgrading prefix from %s to %s (%s)", oldDisp, CurrentPrefixVersion, c.BaseDir)
	if !hasOldVer {
		return
	}
	dash := strings.IndexByte(oldVer, '-')
	if dash < 0 {
		logMsg("Prefix has an invalid version?! You may want to back up user files and delete this prefix.")
		return
	}
	oldProtonVer := oldVer[:dash]
	oldPrefixVerStr := oldVer[dash+1:]
	dot := strings.IndexByte(oldProtonVer, '.')
	if dot < 0 {
		logMsg("Prefix has an invalid version?! You may want to back up user files and delete this prefix.")
		_ = os.WriteFile(c.CreationSyncGuard, nil, 0o644)
		fsutil.SyncFS()
		return
	}
	oldMaj, err1 := strconv.Atoi(oldProtonVer[:dot])
	oldMin, err2 := strconv.Atoi(oldProtonVer[dot+1:])
	oldPfxVer, err3 := strconv.Atoi(oldPrefixVerStr)
	if err1 != nil || err2 != nil || err3 != nil {
		_ = os.WriteFile(c.CreationSyncGuard, nil, 0o644)
		fsutil.SyncFS()
		return
	}

	const newMaj, newMin = 11, 0
	if newMaj < oldMaj || (newMaj == oldMaj && newMin < oldMin) {
		logMsg("Removing newer prefix")
		sysreg := c.PrefixDir + "system.reg"
		if oldGUID, ok, _ := reg.GetReplaceRegValue(sysreg, "Software\\\\Microsoft\\\\Cryptography", "MachineGuid", nil); ok {
			c.OldMachineGUID = oldGUID
			c.HasOldMachineGUID = true
		}
		c.removeTrackedFiles()
		ubi := filepath.Join(c.PrefixDir, "drive_c/Program Files (x86)/Ubisoft/Ubisoft Game Launcher/version.txt")
		if fsutil.IsRegularFile(ubi) {
			_ = os.Remove(ubi)
		}
		_ = os.Remove(c.CreationSyncGuard)
		return
	}

	if oldProtonVer == "3.7" && oldPrefixVerStr == "1" {
		k32 := filepath.Join(c.PrefixDir, "drive_c/windows/syswow64/kernel32.dll")
		if !fsutil.FileExists(k32, true) {
			logMsg("Detected broken 64-bit-only installation, re-creating prefix.")
			_ = os.RemoveAll(c.PrefixDir)
			return
		}
	}

	netfx := filepath.Join(c.PrefixDir, "drive_c/windows/Microsoft.NET/NETFXRepair.exe")
	mscoree := filepath.Join(c.PrefixDir, "drive_c/windows/system32/mscoree.dll")
	if fsutil.FileExists(netfx, true) && fsutil.IsVodkaBuiltinDLL(mscoree) {
		logMsg("Broken .NET installation detected, switching to vodka-mono.")
		_ = os.RemoveAll(filepath.Join(c.PrefixDir, "drive_c/windows/Microsoft.NET"))
	}

	sysregFP := c.PrefixDir + "system.reg"
	if (oldMaj < 4 || (oldMaj == 4 && oldMin == 11)) && oldPfxVer < 2 {
		logMsg("Removing old xinput registry entries.")
		if raw, err := os.ReadFile(sysregFP); err == nil {
			var out strings.Builder
			for _, line := range strings.SplitAfter(string(raw), "\n") {
				if strings.HasPrefix(line, "[") && strings.Contains(line, "CurrentControlSet") && strings.Contains(line, "IG_") {
					if strings.Contains(line, "DeviceClasses") {
						line = strings.Replace(line, "DeviceClasses", "DeviceClasses_old", 1)
					} else if strings.Contains(line, "Enum") {
						line = strings.Replace(line, "Enum", "Enum_old", 1)
					}
				}
				out.WriteString(line)
			}
			_ = os.WriteFile(sysregFP+".new", []byte(out.String()), 0o644)
			if err := os.Rename(sysregFP, sysregFP+".old"); err != nil {
				_ = os.Remove(sysregFP)
			}
			_ = os.Rename(sysregFP+".new", sysregFP)
		}
	}

	needDDE := oldMaj < 6 || (oldMaj == 6 && oldMin < 3) || (oldMaj == 6 && oldMin == 3 && oldPfxVer < 3)
	needGPUSvc := oldMaj < 11
	if needDDE || needGPUSvc {
		if needDDE {
			logMsg("Removing ShellExecute DDE registry entries.")
		}
		if needGPUSvc {
			logMsg("Removing sharedgpures.sys service.")
		}
		ddePrefixes := []string{
			"[Software\\\\Classes\\\\htmlfile\\\\shell\\\\open\\\\ddeexec",
			"[Software\\\\Classes\\\\pdffile\\\\shell\\\\open\\\\ddeexec",
			"[Software\\\\Classes\\\\xmlfile\\\\shell\\\\open\\\\ddeexec",
			"[Software\\\\Classes\\\\ftp\\\\shell\\\\open\\\\ddeexec",
			"[Software\\\\Classes\\\\http\\\\shell\\\\open\\\\ddeexec",
			"[Software\\\\Classes\\\\https\\\\shell\\\\open\\\\ddeexec",
		}
		ddeWB := `@="\"C:\\windows\\system32\\vodkabrowser.exe\" -nohome"`
		gpuKeys := []string{
			"[System\\\\ControlSet001\\\\Services\\\\SharedGpuResources]",
			"[System\\\\CurrentControlSet\\\\Services\\\\SharedGpuResources]",
		}
		if raw, err := os.ReadFile(sysregFP); err == nil {
			var out strings.Builder
			deletingKey := false
			for _, line := range strings.SplitAfter(string(raw), "\n") {
				if deletingKey {
					if !strings.HasPrefix(line, "[") {
						continue
					}
					deletingKey = false
				}
				if needGPUSvc {
					firstTok := strings.SplitN(line, " ", 2)[0]
					if quirks.Contains(gpuKeys, firstTok) {
						deletingKey = true
						continue
					}
				}
				if !needDDE {
					out.WriteString(line)
					continue
				}
				matchedDDE := false
				for _, dp := range ddePrefixes {
					if strings.HasPrefix(line, dp) {
						out.WriteString(strings.Replace(line, "ddeexec", "ddeexec_old", 1))
						matchedDDE = true
						break
					}
				}
				if matchedDDE {
					continue
				}
				if strings.TrimRight(line, " \t\r\n") == ddeWB {
					out.WriteString(strings.Replace(line, "-nohome", "%1", 1))
					continue
				}
				out.WriteString(line)
			}
			_ = os.WriteFile(sysregFP+".new", []byte(out.String()), 0o644)
			bakFP := fmt.Sprintf("%ssystem.reg.%x.old", c.PrefixDir, randomHexU32())
			if err := os.Rename(sysregFP, bakFP); err != nil {
				logMsg("Failed to back up old system.reg. Simply deleting it.")
				_ = os.Remove(sysregFP)
			}
			_ = os.Rename(sysregFP+".new", sysregFP)
		}
	}

	if oldMaj < 10 || (oldMaj == 10 && oldMin == 0 && oldPfxVer < 105) {
		_ = os.WriteFile(c.CreationSyncGuard, nil, 0o644)
		fsutil.SyncFS()
	}

	staleBuiltins := []string{
		"drive_c/windows/system32/amd_ags_x64.dll",
		"drive_c/windows/syswow64/amd_ags_x64.dll",
		"drive_c/windows/system32/ir50_32.dll",
		"drive_c/windows/syswow64/ir50_32.dll",
	}
	for _, rel := range staleBuiltins {
		p := c.PrefixDir + rel
		if fsutil.FileExists(p, false) && fsutil.IsVodkaBuiltinDLL(p) {
			logFmt("Removing stale builtin %s", p)
			_ = os.Remove(p)
		}
	}
	staleVkd3d := []string{
		"drive_c/windows/system32/libvkd3d-1.dll",
		"drive_c/windows/syswow64/libvkd3d-1.dll",
		"drive_c/windows/system32/libvkd3d-shader-1.dll",
		"drive_c/windows/syswow64/libvkd3d-shader-1.dll",
	}
	for _, rel := range staleVkd3d {
		p := c.PrefixDir + rel
		if fsutil.FileExists(p, false) {
			logFmt("Removing stale vkd3d dll %s", p)
			_ = os.Remove(p)
		}
	}
}

func (c *CompatData) pfxCopy(src, dst string, dllCopy bool) {
	if fsutil.IsSymlink(src) {
		target, err := os.Readlink(src)
		if err != nil {
			return
		}
		if fsutil.DirnameEndsWithVodkaLibDir(target) {
			target = filepath.Clean(filepath.Join(filepath.Dir(src), target))
		}
		if dllCopy {
			tryCopyFile(src, dst)
		} else {
			_ = os.MkdirAll(filepath.Dir(dst), 0o755)
			_ = os.Symlink(target, dst)
		}
	} else {
		tryCopyFile(src, dst)
	}
}

func (c *CompatData) copyPfx(proton *Pisco) {
	var tracked strings.Builder
	var walk func(curSrc string)
	walk = func(curSrc string) {
		relRaw := ""
		if strings.HasPrefix(curSrc, proton.DefaultPfxDir) {
			relRaw = strings.TrimLeft(curSrc[len(proton.DefaultPfxDir):], "/")
		}
		relDir := ""
		dstDir := c.PrefixDir
		if relRaw != "" {
			relDir = relRaw + "/"
			dstDir = c.PrefixDir + relRaw
		}
		if !fsutil.FileExists(dstDir, true) {
			_ = os.MkdirAll(dstDir, 0o755)
			tracked.WriteString(relDir)
			tracked.WriteByte('\n')
		}
		entries, err := os.ReadDir(curSrc)
		if err != nil {
			return
		}
		for _, ent := range entries {
			name := ent.Name()
			s := filepath.Join(curSrc, name)
			d := filepath.Join(dstDir, name)
			if fsutil.IsSymlink(s) {
				if !fsutil.FileExists(d, true) {
					c.pfxCopy(s, d, false)
					if !fsutil.IsDir(s) {
						tracked.WriteString(relDir)
						tracked.WriteString(name)
						tracked.WriteByte('\n')
					}
				}
			} else if fsutil.IsDir(s) {
				walk(s)
			} else {
				if !fsutil.FileExists(d, true) {
					c.pfxCopy(s, d, false)
					tracked.WriteString(relDir)
					tracked.WriteString(name)
					tracked.WriteByte('\n')
				}
			}
		}
	}
	walk(proton.DefaultPfxDir)
	_ = os.WriteFile(c.TrackedFilesFile, []byte(tracked.String()), 0o644)

	tsPath := filepath.Join(c.PrefixDir, ".update-timestamp")
	_ = os.WriteFile(tsPath, []byte(fsutil.GetMtimeStr(proton.VodkaInf)), 0o644)
}

func (c *CompatData) updateBuiltinLibs(proton *Pisco, dllCopyPatterns string) {
	pats := strings.Split(dllCopyPatterns, ",")
	prevTracked := make(map[string]struct{})
	if raw, err := os.ReadFile(c.TrackedFilesFile); err == nil {
		for _, l := range strings.Split(string(raw), "\n") {
			if t := strings.TrimSpace(l); t != "" {
				prevTracked[t] = struct{}{}
			}
		}
	}

	var appendBuf strings.Builder
	var walk func(curSrc string)
	walk = func(curSrc string) {
		relRaw := ""
		if strings.HasPrefix(curSrc, proton.DefaultPfxDir) {
			relRaw = strings.TrimLeft(curSrc[len(proton.DefaultPfxDir):], "/")
		}
		relDir := ""
		dstDir := c.PrefixDir
		if relRaw != "" {
			relDir = relRaw + "/"
			dstDir = c.PrefixDir + relRaw
		}
		if !fsutil.FileExists(dstDir, true) {
			_ = os.MkdirAll(dstDir, 0o755)
			appendBuf.WriteString(relDir)
			appendBuf.WriteByte('\n')
		}
		entries, err := os.ReadDir(curSrc)
		if err != nil {
			return
		}
		for _, ent := range entries {
			name := ent.Name()
			s := filepath.Join(curSrc, name)
			d := filepath.Join(dstDir, name)
			if !fsutil.IsSymlink(s) && fsutil.IsDir(s) {
				walk(s)
				continue
			}
			if !fsutil.IsVodkaBuiltinDLL(s) {
				continue
			}
			if fsutil.IsReplaceableBuiltinDLL(d) {
				_ = os.Remove(d)
			} else if fsutil.FileExists(d, false) {
				continue
			} else {
				_ = os.MkdirAll(dstDir, 0o755)
			}

			doCopy := false
			for _, pat := range pats {
				if pat != "" && fsutil.Fnmatch(name, pat) {
					doCopy = true
					break
				}
			}
			c.pfxCopy(s, d, doCopy)
			trackedName := relDir + name
			if _, ok := prevTracked[trackedName]; !ok {
				appendBuf.WriteString(trackedName)
				appendBuf.WriteByte('\n')
			}
		}
	}
	walk(proton.DefaultPfxDir)
	if appendBuf.Len() > 0 {
		_ = fsutil.AppendFile(c.TrackedFilesFile, []byte(appendBuf.String()))
	}
}

func createSymlink(lname, fname string) {
	if fsutil.FileExists(lname, false) {
		if fsutil.IsSymlink(lname) {
			_ = os.Remove(lname)
			_ = os.Symlink(fname, lname)
		}
	} else {
		_ = os.MkdirAll(filepath.Dir(lname), 0o755)
		_ = os.Symlink(fname, lname)
	}
}

func (c *CompatData) createFontsSymlinks(proton *Pisco, sgi string) {
	winfonts := filepath.Join(c.PrefixDir, "drive_c/windows/Fonts")
	_ = os.MkdirAll(winfonts, 0o755)
	useAltArial := sgi == "1313860" || sgi == "1506830"
	for _, fdir := range []string{proton.FontsDir, proton.VodkaFontsDir} {
		entries, err := os.ReadDir(fdir)
		if err != nil {
			continue
		}
		for _, ent := range entries {
			font := ent.Name()
			if !strings.HasSuffix(font, ".ttf") && !strings.HasSuffix(font, ".ttc") {
				continue
			}
			lname := filepath.Join(winfonts, font)
			var fname string
			if useAltArial && font == "arial.ttf" {
				fname = filepath.Join(fdir, "alt", font)
			} else {
				fname = filepath.Join(fdir, font)
			}
			createSymlink(lname, fname)
		}
	}
}

const DefaultSystemReg = `VODKA REGISTRY Version 2

[Software\\Microsoft\\Cryptography] 1700000000
"MachineGuid"="00000000-0000-4000-8000-000000000001"

[Software\\Microsoft\\Windows NT\\CurrentVersion] 1700000000
"CurrentBuild"="19045"
"CurrentVersion"="10.0"
"ProductName"="Vodka Compatibility Runtime"
"SystemRoot"="C:\\windows"

[Software\\Vodka] 1700000000
"Runtime"="Vodka-0.1"
`

const DefaultUserReg = `VODKA REGISTRY Version 2

[Environment] 1700000000
"PATH"="C:\\windows\\system32;C:\\windows"
"TEMP"="C:\\users\\steamuser\\Temp"
"TMP"="C:\\users\\steamuser\\Temp"

[Volatile Environment] 1700000000
"APPDATA"="C:\\users\\steamuser\\AppData\\Roaming"
"HOMEDRIVE"="C:"
"HOMEPATH"="\\users\\steamuser"
"LOCALAPPDATA"="C:\\users\\steamuser\\AppData\\Local"
"USERNAME"="steamuser"
"USERPROFILE"="C:\\users\\steamuser"

[Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Shell Folders] 1700000000
"{374DE290-123F-4565-9164-39C4925E467B}"="C:\\users\\steamuser\\Downloads"
"{4C5C32FF-BB9D-43B0-B5B4-2D72E54EAAA4}"="C:\\users\\steamuser\\Saved Games"
"{A520A1A4-1780-4FF6-BD18-167343C5AF16}"="C:\\users\\steamuser\\AppData\\LocalLow"
"AppData"="C:\\users\\steamuser\\AppData\\Roaming"
"Desktop"="C:\\users\\steamuser\\Desktop"
"Local AppData"="C:\\users\\steamuser\\AppData\\Local"
"My Music"="C:\\users\\steamuser\\Music"
"My Pictures"="C:\\users\\steamuser\\Pictures"
"My Video"="C:\\users\\steamuser\\Videos"
"Personal"="C:\\users\\steamuser\\Documents"

[Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\User Shell Folders] 1700000000
"{374DE290-123F-4565-9164-39C4925E467B}"="%USERPROFILE%\\Downloads"
"{4C5C32FF-BB9D-43B0-B5B4-2D72E54EAAA4}"="%USERPROFILE%\\Saved Games"
"{A520A1A4-1780-4FF6-BD18-167343C5AF16}"="%USERPROFILE%\\AppData\\LocalLow"
"AppData"="%USERPROFILE%\\AppData\\Roaming"
"Desktop"="%USERPROFILE%\\Desktop"
"Local AppData"="%USERPROFILE%\\AppData\\Local"
"My Music"="%USERPROFILE%\\Music"
"My Pictures"="%USERPROFILE%\\Pictures"
"My Video"="%USERPROFILE%\\Videos"
"Personal"="%USERPROFILE%\\Documents"
`

// EnsurePrefixRegistryHives creates missing or empty Vodka registry hive files.
func (c *CompatData) EnsurePrefixRegistryHives() {
	specs := []struct{ name, body string }{
		{"system.reg", DefaultSystemReg},
		{"user.reg", DefaultUserReg},
		{"userdef.reg", "VODKA REGISTRY Version 2\n"},
	}
	for _, sp := range specs {
		p := c.PrefixDir + sp.name
		if existing, err := os.ReadFile(p); err != nil || len(existing) == 0 {
			_ = os.MkdirAll(filepath.Dir(p), 0o755)
			_ = os.WriteFile(p, []byte(sp.body), 0o644)
		}
	}
}

// EnsureSteamCloudUserDirs creates standard steamuser directories, dosdevices links, and hives.
func (c *CompatData) EnsureSteamCloudUserDirs() {
	requiredDirs := []string{
		"drive_c/ProgramData",
		"drive_c/users/Public/Desktop",
		"drive_c/users/Public/Documents",
		"drive_c/users/steamuser/AppData/Local",
		"drive_c/users/steamuser/AppData/LocalLow",
		"drive_c/users/steamuser/AppData/Roaming",
		"drive_c/users/steamuser/Documents",
		"drive_c/users/steamuser/Saved Games",
		"drive_c/users/steamuser/Desktop",
		"drive_c/users/steamuser/Downloads",
		"drive_c/users/steamuser/Music",
		"drive_c/users/steamuser/Pictures",
		"drive_c/users/steamuser/Videos",
		"drive_c/users/steamuser/Temp",
		"drive_c/users/steamuser/Local Settings",
		"dosdevices",
	}
	for _, rel := range requiredDirs {
		_ = os.MkdirAll(c.PrefixDir+rel, 0o755)
	}
	cDrv := c.PrefixDir + "dosdevices/c:"
	if !fsutil.FileExists(cDrv, false) {
		_ = os.Symlink("../drive_c", cDrv)
	}
	zDrv := c.PrefixDir + "dosdevices/z:"
	if !fsutil.FileExists(zDrv, false) {
		_ = os.Symlink("/", zDrv)
	}
	c.EnsurePrefixRegistryHives()
}

func (c *CompatData) migrateUserPaths() {
	c.EnsureSteamCloudUserDirs()
	specs := []struct{ oldRel, newRel, link string }{
		{"drive_c/users/steamuser/Local Settings/Application Data", "drive_c/users/steamuser/AppData/Local", "../AppData/Local"},
		{"drive_c/users/steamuser/Application Data", "drive_c/users/steamuser/AppData/Roaming", "./AppData/Roaming"},
		{"drive_c/users/steamuser/My Documents", "drive_c/users/steamuser/Documents", "./Documents"},
	}
	for _, sp := range specs {
		newP := c.PrefixDir + sp.newRel
		if fsutil.IsSymlink(newP) {
			if target, err := os.Readlink(newP); err == nil && strings.HasSuffix(target, sp.oldRel) {
				_ = os.Remove(newP)
			}
		}
		_ = os.MkdirAll(newP, 0o755)

		oldP := c.PrefixDir + sp.oldRel
		if fsutil.FileExists(oldP, false) && !fsutil.IsSymlink(oldP) {
			mergeUserDir(oldP, newP)
			_ = os.Rename(oldP, oldP+" BACKUP")
		}
		if !fsutil.FileExists(oldP, false) {
			_ = os.MkdirAll(filepath.Dir(oldP), 0o755)
			_ = os.Symlink(sp.link, oldP)
		} else if fsutil.IsSymlink(oldP) {
			if cur, err := os.Readlink(oldP); err == nil && cur != sp.link {
				_ = os.Remove(oldP)
				_ = os.Symlink(sp.link, oldP)
			}
		}
	}
}

func (c *CompatData) setupDirDrive(session *Session, compatOption, driveName, destDir string) {
	drivePath := c.PrefixDir + "dosdevices/" + driveName
	if _, enabled := session.CompatConfig[compatOption]; enabled {
		if destDir != "" {
			if fsutil.FileExists(drivePath, false) {
				cur, err := os.Readlink(drivePath)
				if err != nil || cur != destDir {
					_ = os.Remove(drivePath)
					_ = os.Symlink(destDir, drivePath)
				}
			} else {
				_ = os.Symlink(destDir, drivePath)
			}
		} else if fsutil.FileExists(drivePath, false) {
			_ = os.Remove(drivePath)
		}
	} else if fsutil.FileExists(drivePath, false) {
		_ = os.Remove(drivePath)
	}
}

func (c *CompatData) setupGameAndSteamDrives(session *Session) {
	c.setupDirDrive(session, "gamedrive", "s:", tryGetGameLibraryDir(session.Env))
	c.setupDirDrive(session, "steamdrive", "t:", session.Env["STEAM_COMPAT_CLIENT_INSTALL_PATH"])
}

func (c *CompatData) setupOpenVRPaths(session *Session) {
	vrpath := ""
	if v, ok := session.Env["VR_PATHREG_OVERRIDE"]; ok {
		vrpath = v
		delete(session.Env, "VR_PATHREG_OVERRIDE")
	} else if xdg := session.Env["XDG_CONFIG_HOME"]; xdg != "" {
		vrpath = filepath.Join(xdg, "openvr/openvrpaths.vrpath")
	} else if home := session.Env["HOME"]; home != "" {
		vrpath = filepath.Join(home, ".config/openvr/openvrpaths.vrpath")
	}
	if vrpath == "" || !fsutil.FileExists(vrpath, true) {
		return
	}
	raw, err := os.ReadFile(vrpath)
	if err != nil {
		return
	}
	var obj map[string]any
	if err := json.Unmarshal(raw, &obj); err != nil {
		return
	}
	if vo, ok := session.Env["VR_OVERRIDE"]; ok {
		session.Env["PROTON_VR_RUNTIME"] = vo
		delete(session.Env, "VR_OVERRIDE")
	} else if rt, ok := obj["runtime"].([]any); ok && len(rt) > 0 {
		if s, ok := rt[0].(string); ok {
			session.Env["PROTON_VR_RUNTIME"] = s
		}
	}

	outObj := make(map[string]any, len(obj)+1)
	for k, v := range obj {
		if k == "runtime" {
			continue
		}
		if k == "config" || k == "log" {
			arr, ok := v.([]any)
			if !ok {
				continue
			}
			converted := make([]string, 0, len(arr))
			for _, item := range arr {
				if s, ok := item.(string); ok {
					converted = append(converted, `\??\unix`+s)
				}
			}
			outObj[k] = converted
		} else {
			outObj[k] = v
		}
	}
	outObj["runtime"] = []string{`C:\vrclient\`, `C:\vrclient`}

	encoded, err := json.MarshalIndent(outObj, "", "   ")
	if err != nil {
		return
	}
	encoded = append(encoded, '\n')
	outDir := filepath.Join(c.PrefixDir, "drive_c/users/steamuser/AppData/Local/openvr")
	_ = os.MkdirAll(outDir, 0o755)
	_ = os.WriteFile(filepath.Join(outDir, "openvrpaths.vrpath"), encoded, 0o644)
}

func (c *CompatData) setupPrefix(proton *Pisco, session *Session) error {
	if err := c.PrefixLock.Acquire(); err != nil {
		return err
	}
	defer c.PrefixLock.Release()

	oldVer := ""
	hasOldVer := false
	if raw, err := os.ReadFile(c.VersionFile); err == nil {
		oldVer = strings.TrimSpace(string(raw))
		hasOldVer = true
	}

	c.upgradePfx(oldVer, hasOldVer)

	if !fsutil.FileExists(c.CreationSyncGuard, false) {
		driveC := filepath.Join(c.PrefixDir, "drive_c")
		_ = os.MkdirAll(driveC, 0o755)
		fsutil.SetDirCasefoldBit(driveC)

		c.copyPfx(proton)

		mguid := `"` + generateUUIDv4() + "\"\n"
		if c.HasOldMachineGUID {
			mguid = c.OldMachineGUID
		}
		sysreg := c.PrefixDir + "system.reg"
		_, _, _ = reg.GetReplaceRegValue(sysreg, "Software\\\\Microsoft\\\\Cryptography", "MachineGuid", &mguid)
		fsutil.SyncFS()
		_ = os.WriteFile(c.CreationSyncGuard, nil, 0o644)
		fsutil.SyncFS()
	}

	c.migrateUserPaths()

	dosC := filepath.Join(c.PrefixDir, "dosdevices/c:")
	if !fsutil.FileExists(dosC, false) {
		_ = os.Symlink("../drive_c", dosC)
	}
	dosZ := filepath.Join(c.PrefixDir, "dosdevices/z:")
	if !fsutil.FileExists(dosZ, false) {
		_ = os.Symlink("/", dosZ)
	}

	steamLinuxPath := session.Env["STEAM_COMPAT_CLIENT_INSTALL_PATH"]
	if steamLinuxPath == "" {
		steamLinuxPath = session.OrigEnv["STEAM_COMPAT_CLIENT_INSTALL_PATH"]
	}
	_, useVodkaGfx := session.CompatConfig["vodkagfx"]
	vdo := session.Env["VODKADLLOVERRIDES"]
	useBittersDXGI := !useVodkaGfx && !strings.Contains(vdo, "dxgi=b")
	_, disableNvapi := session.CompatConfig["disablenvapi"]
	_, forceNvapi := session.CompatConfig["forcenvapi"]
	useNvapi := !disableNvapi || forceNvapi
	useBittersD3D8 := !useVodkaGfx && !strings.Contains(vdo, "d3d8=b")
	builtinDLLCopy := session.OrigEnv["PROTON_DLL_COPY"]
	if builtinDLLCopy == "" {
		builtinDLLCopy = quirks.DefaultBuiltinDLLCopy
	}

	boolPy := func(b bool) string {
		if b {
			return "True"
		}
		return "False"
	}
	prefixInfo := strings.Join([]string{
		CurrentPrefixVersion,
		proton.FontsDir,
		proton.LibDir,
		steamLinuxPath,
		fsutil.GetMtimeStr(filepath.Join(steamLinuxPath, "legacycompat", "steamclient.dll")),
		fsutil.GetMtimeStr(filepath.Join(steamLinuxPath, "legacycompat", "steamclient64.dll")),
		fsutil.GetMtimeStr(filepath.Join(steamLinuxPath, "legacycompat", "Steam.dll")),
		proton.DefaultPfxDir,
		fsutil.GetMtimeStr(filepath.Join(proton.DefaultPfxDir, "system.reg")),
		boolPy(useVodkaGfx),
		boolPy(useBittersDXGI),
		builtinDLLCopy,
		boolPy(useNvapi),
		boolPy(useBittersD3D8),
	}, "\n")

	oldPrefixInfoBytes, _ := os.ReadFile(c.ConfigInfoFile)
	ntdllInPfx := filepath.Join(c.PrefixDir, "drive_c", "windows", "system32", "ntdll.dll")
	if !hasOldVer || oldVer != CurrentPrefixVersion || string(oldPrefixInfoBytes) != prefixInfo || fsutil.IsForeignRuntimeBuiltinDLL(ntdllInPfx) {
		c.updateBuiltinLibs(proton, builtinDLLCopy)
		_ = os.WriteFile(c.ConfigInfoFile, []byte(prefixInfo), 0o644)
	}
	_ = os.WriteFile(c.VersionFile, []byte(CurrentPrefixVersion+"\n"), 0o644)

	sgi := session.OrigEnv["SteamGameId"]
	c.createFontsSymlinks(proton, sgi)

	var trackBuf strings.Builder
	defer func() {
		if trackBuf.Len() > 0 {
			_ = fsutil.AppendFile(c.TrackedFilesFile, []byte(trackBuf.String()))
		}
	}()

	_ = os.MkdirAll(c.PrefixDir+c.SteamInPfxDir, 0o755)
	steamPairs := [][2]string{
		{"steamclient.dll", "steamclient.dll"},
		{"steamclient64.dll", "steamclient64.dll"},
		{"GameOverlayRenderer64.dll", "GameOverlayRenderer64.dll"},
		{"SteamService.exe", "steam.exe"},
		{"Steam.dll", "Steam.dll"},
	}
	for _, pair := range steamPairs {
		srcf := filepath.Join(steamLinuxPath, "legacycompat", pair[0])
		if fsutil.IsRegularFile(srcf) {
			tryCopy(srcf, c.SteamInPfxDir+pair[1], tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true})
		}
	}
	for _, sf := range []string{"steamclient64.dll", "GameOverlayRenderer.dll", "GameOverlayRenderer64.dll"} {
		srcf := proton.BaseDir + sf
		if fsutil.IsRegularFile(srcf) {
			tryCopy(srcf, c.SteamInPfxDir+sf, tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true})
		}
	}

	if sgi == "754530" {
		udirSrc := filepath.Join(steamLinuxPath, "userdata")
		udirDst := filepath.Join(c.PrefixDir, c.SteamInPfxDir, "userdata")
		if users, err := os.ReadDir(udirSrc); err == nil {
			for _, u := range users {
				srcvdf := filepath.Join(udirSrc, u.Name(), "config", "localconfig.vdf")
				dstvdf := filepath.Join(udirDst, u.Name(), "config", "localconfig.vdf")
				if fsutil.FileExists(srcvdf, true) {
					_ = fsutil.CopyFile(srcvdf, dstvdf)
				}
			}
		}
	}

	_ = os.MkdirAll(filepath.Join(c.PrefixDir, "drive_c/vrclient/bin"), 0o755)
	if vr32 := proton.archPEDir("vodka", true) + "vrclient.dll"; fsutil.FileExists(vr32, true) {
		tryCopy(vr32, "drive_c/vrclient/bin", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true, optional: true})
	}
	if vr64 := proton.archPEDir("vodka", false) + "vrclient_x64.dll"; fsutil.FileExists(vr64, true) {
		tryCopy(vr64, "drive_c/vrclient/bin", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true, optional: true})
	}
	_ = os.MkdirAll(filepath.Join(c.PrefixDir, "drive_c/openxr"), 0o755)
	if oxr := proton.DistDir + "share/openxr/vodkaopenxr64.json"; fsutil.FileExists(oxr, true) {
		tryCopy(oxr, "drive_c/openxr", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true})
	}
	if amdFFX := proton.ContribDir + "amdxcffx64.dll"; fsutil.FileExists(amdFFX, true) {
		tryCopy(amdFFX, "drive_c/windows/system32", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true, optional: true})
	}

	// Remove foreign runtime symlinks from system32/syswow64 while preserving Pisco links.
	for _, sysRel := range []string{"drive_c/windows/system32", "drive_c/windows/syswow64"} {
		sysAbs := filepath.Join(c.PrefixDir, sysRel)
		if entries, err := os.ReadDir(sysAbs); err == nil {
			for _, ent := range entries {
				fp := filepath.Join(sysAbs, ent.Name())
				if target, err := os.Readlink(fp); err == nil && !strings.HasPrefix(target, proton.BaseDir) {
					_ = os.Remove(fp)
				}
			}
		}
	}

	var bittersList, vodkaGfxList []string
	if useVodkaGfx {
		vodkaGfxList = append(vodkaGfxList, "d3d12", "d3d11", "d3d10", "d3d10core", "d3d10_1", "d3d9")
	} else {
		bittersList = append(bittersList, "d3d12", "d3d12core", "d3d11", "d3d10core", "d3d9")
	}
	if useBittersDXGI {
		bittersList = append(bittersList, "dxgi")
	} else {
		vodkaGfxList = append(vodkaGfxList, "dxgi")
	}
	if useBittersD3D8 {
		bittersList = append(bittersList, "d3d8")
	} else {
		vodkaGfxList = append(vodkaGfxList, "d3d8")
	}

	for _, f := range vodkaGfxList {
		src64 := proton.archPEDir("vodka", false) + f + ".dll"
		if !fsutil.FileExists(src64, true) {
			src64 = proton.DefaultPfxDir + "drive_c/windows/system32/" + f + ".dll"
		}
		tryCopy(src64, "drive_c/windows/system32", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true})

		src32 := proton.archPEDir("vodka", true) + f + ".dll"
		if !fsutil.FileExists(src32, true) {
			src32 = proton.DefaultPfxDir + "drive_c/windows/syswow64/" + f + ".dll"
		}
		tryCopy(src32, "drive_c/windows/syswow64", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true})
	}
	for _, f := range bittersList {
		opt := f == "d3d12core"
		tryCopy(proton.archPEDir("vodka/bitters", false)+f+".dll", "drive_c/windows/system32", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true, optional: opt})
		tryCopy(proton.archPEDir("vodka/bitters", true)+f+".dll", "drive_c/windows/syswow64", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true, optional: opt})
	}
	for _, f := range TonicDLLNames {
		tryCopy(proton.archPEDir("vodka/tonic", false)+f+".dll", "drive_c/windows/system32", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true, optional: true})
		tryCopy(proton.archPEDir("vodka/tonic", true)+f+".dll", "drive_c/windows/syswow64", tryCopyOpts{prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true, optional: true})
	}

	for _, f := range []string{"icuin68", "icuuc68", "icudt68"} {
		dst64 := "drive_c/windows/system32/" + f + ".dll"
		full64 := c.PrefixDir + dst64
		if !fsutil.FileExists(full64, false) {
			trackBuf.WriteString(dst64 + "\n")
		}
		createSymlink(full64, proton.archPEDir("vodka/icu", false)+f+".dll")

		dst32 := "drive_c/windows/syswow64/" + f + ".dll"
		full32 := c.PrefixDir + dst32
		if !fsutil.FileExists(full32, false) {
			trackBuf.WriteString(dst32 + "\n")
		}
		createSymlink(full32, proton.archPEDir("vodka/icu", true)+f+".dll")
	}

	if useNvapi {
		useFallback := forceNvapi ||
			(session.DetectedGPU != nil && session.DetectedGPU.Vendor == gpu.VendorNvidia) ||
			hasNvidiaKernelModule()
		fb64, fb32 := "", ""
		if useFallback {
			fb64 = proton.archPEDir("vodka", false)
			fb32 = proton.archPEDir("vodka", true)
		}
		ApplyOptionalNvapiWithFallback(
			session.DLLOverrides,
			c.PrefixDir,
			proton.archPEDir("vodka/nvapi", false),
			proton.archPEDir("vodka/nvapi", true),
			fb64,
			fb32,
			&trackBuf,
		)
	} else {
		nvClean := []string{
			"drive_c/windows/system32/nvapi64.dll",
			"drive_c/windows/system32/nvapi64.dll.debug",
			"drive_c/windows/system32/nvofapi64.dll",
			"drive_c/windows/system32/nvofapi64.dll.debug",
			"drive_c/windows/syswow64/nvapi.dll",
			"drive_c/windows/syswow64/nvapi.dll.debug",
		}
		for _, rel := range nvClean {
			_ = os.Remove(c.PrefixDir + rel)
		}
	}

	if session.NvidiaVodkaDLLDir != "" {
		for _, dll := range []string{"_nvngx.dll", "nvngx.dll"} {
			tryCopy(filepath.Join(session.NvidiaVodkaDLLDir, dll), "drive_c/windows/system32", tryCopyOpts{
				prefix: c.PrefixDir, addWritePerm: true, followSymlinks: true, trackBuf: &trackBuf, linkDebug: true, optional: true,
			})
		}
	}

	c.setupGameAndSteamDrives(session)
	c.setupOpenVRPaths(session)

	vidPaths := fmt.Sprintf("%s/ubuntu12_64/video/:%s/ubuntu12_32/video/:%s/steamrtarm64/video/", steamLinuxPath, steamLinuxPath, steamLinuxPath)
	prependEnv(session.Env, LDPathVar, vidPaths, ":")
	return nil
}

func (c *CompatData) syncAppcache(session *Session) {
	sgi := session.OrigEnv["SteamGameId"]
	if sgi == "" {
		return
	}
	steamLinuxPath := session.Env["STEAM_COMPAT_CLIENT_INSTALL_PATH"]
	if steamLinuxPath == "" {
		steamLinuxPath = session.OrigEnv["STEAM_COMPAT_CLIENT_INSTALL_PATH"]
	}
	if steamLinuxPath == "" {
		return
	}
	dst := c.PrefixDir + c.SteamInPfxDir + "appcache"
	_ = os.Remove(dst)
	dstLib := filepath.Join(dst, "librarycache", sgi)
	srcLib := filepath.Join(steamLinuxPath, "appcache", "librarycache", sgi)
	_ = fsutil.DirSync(dstLib, srcLib)
}

func tryGetGameLibraryDir(env map[string]string) string {
	installPath := env["STEAM_COMPAT_INSTALL_PATH"]
	libPaths := env["STEAM_COMPAT_LIBRARY_PATHS"]
	if installPath == "" || libPaths == "" {
		return ""
	}
	for _, p := range strings.Split(libPaths, ":") {
		if p == "" || !strings.Contains(installPath, p) {
			continue
		}
		realPath, err := filepath.EvalSymlinks(p)
		if err != nil {
			logFmt("Error: unable to use parent for game drive, path %s", p)
			return p
		}
		if fsutil.IsDir(realPath) && filepath.Base(realPath) == "steamapps" {
			parent := filepath.Dir(realPath)
			if fsutil.IsWritable(parent) {
				s1, err1 := os.Stat(realPath)
				s2, err2 := os.Stat(parent)
				if err1 == nil && err2 == nil {
					st1, ok1 := s1.Sys().(*syscall.Stat_t)
					st2, ok2 := s2.Sys().(*syscall.Stat_t)
					if ok1 && ok2 && st1.Dev == st2.Dev {
						return parent
					}
				}
			}
		}
		logFmt("Error: unable to use parent for game drive, path %s", p)
		return p
	}
	return ""
}

func hasNvidiaKernelModule() bool {
	raw, err := os.ReadFile("/proc/modules")
	if err != nil {
		return false
	}
	for _, line := range strings.Split(string(raw), "\n") {
		mod := strings.SplitN(line, " ", 2)[0]
		if mod == "nvidia" || mod == "nouveau" || mod == "nova" {
			return true
		}
	}
	return false
}

func formatCPUSummary() string {
	vendor := "unknown"
	model := ""
	if raw, err := os.ReadFile("/proc/cpuinfo"); err == nil {
		for _, line := range strings.Split(string(raw), "\n") {
			if vendor == "unknown" && strings.HasPrefix(line, "vendor_id") {
				if idx := strings.IndexByte(line, ':'); idx >= 0 {
					if v := strings.TrimSpace(line[idx+1:]); v != "" {
						vendor = v
					}
				}
			} else if model == "" && strings.HasPrefix(line, "model name") {
				if idx := strings.IndexByte(line, ':'); idx >= 0 {
					if m := strings.TrimSpace(line[idx+1:]); m != "" {
						model = m
					}
				}
			}
			if vendor != "unknown" && model != "" {
				break
			}
		}
	}
	threads := runtime.NumCPU()
	pRaw, _ := os.ReadFile("/sys/devices/cpu_core/cpus")
	eRaw, _ := os.ReadFile("/sys/devices/cpu_atom/cpus")
	pCPUs := strings.TrimSpace(string(pRaw))
	eCPUs := strings.TrimSpace(string(eRaw))

	if pCPUs != "" && eCPUs != "" {
		if model != "" {
			return fmt.Sprintf("CPU: %s (%s, %d threads, hybrid P=%s E=%s)\n", vendor, model, threads, pCPUs, eCPUs)
		}
		return fmt.Sprintf("CPU: %s (%d threads, hybrid P=%s E=%s)\n", vendor, threads, pCPUs, eCPUs)
	}
	if model != "" {
		return fmt.Sprintf("CPU: %s (%s, %d threads)\n", vendor, model, threads)
	}
	if threads > 0 {
		return fmt.Sprintf("CPU: %s (%d threads)\n", vendor, threads)
	}
	return ""
}

// Session holds the resolved runtime environment, DLL overrides, and hardware plan for one launch.
type Session struct {
	OrigEnv           map[string]string
	Env               map[string]string
	DLLOverrides      map[string]string
	CompatConfig      map[string]struct{}
	CmdlineAppend     []string
	LogFile           *os.File
	NvidiaVodkaDLLDir string
	DetectedGPU       *gpu.Descriptor
	GPUTopology       *gpu.SystemTopology
	GPUEnvPlan        *gpu.VendorEnvPlan
	HostDistro        distro.Info
	SolusLSIActive    bool
	RemoteDebugCmd    []string
}

// NewSession initializes a Session with default DLL overrides, AppID quirks, and STEAM_COMPAT_CONFIG.
func NewSession(origEnv map[string]string) *Session {
	s := &Session{
		OrigEnv:      origEnv,
		Env:          cloneEnv(origEnv),
		DLLOverrides: make(map[string]string),
		CompatConfig: make(map[string]struct{}),
	}

	s.DLLOverrides["steam.exe"] = "b"
	s.DLLOverrides["dotnetfx35.exe"] = "b"
	s.DLLOverrides["dotnetfx35setup.exe"] = "b"
	s.DLLOverrides["beclient.dll"] = "b,n"
	s.DLLOverrides["beclient_x64.dll"] = "b,n"
	s.DLLOverrides["vodkabth.sys"] = "d"

	sgi := origEnv["SteamGameId"]
	if sgi == "352130" {
		delete(s.DLLOverrides, "steam.exe")
	}
	if sgi != "2767030" && sgi != "2274200" {
		s.DLLOverrides["opencl"] = "n,d"
	}

	if appid := origEnv["SteamAppId"]; appid != "" {
		if quirks.Contains(quirks.NomfdxgimanAppIDs, appid) {
			s.CompatConfig["nomfdxgiman"] = struct{}{}
		}
		if quirks.Contains(quirks.NoopwrAppIDs, appid) {
			s.CompatConfig["noopwr"] = struct{}{}
		}
		if quirks.Contains(quirks.NoforcelgaddAppIDs, appid) {
			s.CompatConfig["noforcelgadd"] = struct{}{}
		}
		if quirks.Contains(quirks.HidevggpuAppIDs, appid) {
			s.CompatConfig["hidevggpu"] = struct{}{}
		}
		if quirks.Contains(quirks.HideintelgpuAppIDs, appid) {
			s.CompatConfig["hideintelgpu"] = struct{}{}
		}
		if quirks.Contains(quirks.HeapdelayfreeAppIDs, appid) {
			s.CompatConfig["heapdelayfree"] = struct{}{}
		}
		if quirks.Contains(quirks.HeapzeromemoryAppIDs, appid) {
			s.CompatConfig["heapzeromemory"] = struct{}{}
		}
		if quirks.Contains(quirks.HeaptopdownAppIDs, appid) {
			s.CompatConfig["heaptopdown"] = struct{}{}
		}
		if quirks.Contains(quirks.NofsyncAppIDs, appid) {
			s.CompatConfig["nofsync"] = struct{}{}
			s.CompatConfig["noesync"] = struct{}{}
		}
		if quirks.Contains(quirks.DisablenvapiAppIDs, appid) {
			s.CompatConfig["disablenvapi"] = struct{}{}
		}
		if quirks.Contains(quirks.DisablenvapiNonNvidiaAppIDs, appid) && !hasNvidiaKernelModule() {
			s.CompatConfig["disablenvapi"] = struct{}{}
		}
		if quirks.Contains(quirks.HidenvgpuAppIDs, appid) {
			s.CompatConfig["hidenvgpu"] = struct{}{}
		}
		if quirks.Contains(quirks.ForcenvapiAppIDs, appid) {
			s.CompatConfig["forcenvapi"] = struct{}{}
		}
		if quirks.Contains(quirks.HideapuAppIDs, appid) {
			s.CompatConfig["hideapu"] = struct{}{}
		}
		if quirks.Contains(quirks.Fnad3d11AppIDs, appid) {
			s.CompatConfig["fnad3d11"] = struct{}{}
		}
	}

	s.CompatConfig["gamedrive"] = struct{}{}
	if cid := origEnv["STEAM_COMPAT_APP_ID"]; cid != "" {
		if quirks.Contains(quirks.NoxaliaCompatAppIDs, cid) {
			s.CompatConfig["noxalia"] = struct{}{}
		}
		if quirks.Contains(quirks.NohardwareschedulingCompatAppIDs, cid) {
			s.CompatConfig["nohardwarescheduling"] = struct{}{}
		}
		gamefixes.ApplyCompatFlags(cid, s.CompatConfig)
	} else if appid := origEnv["SteamAppId"]; appid != "" {
		gamefixes.ApplyCompatFlags(appid, s.CompatConfig)
	}

	if cfgIn := origEnv["STEAM_COMPAT_CONFIG"]; cfgIn != "" {
		rest := cfgIn
		for len(rest) > 0 {
			var cur string
			if idx := strings.IndexByte(rest, ','); idx >= 0 {
				cur = rest[:idx]
				rest = rest[idx+1:]
			} else {
				cur = rest
				rest = ""
			}
			if strings.HasPrefix(cur, "cmdlineappend:") {
				for CommaEscaped(cur) && len(rest) > 0 {
					var chunk string
					if idx := strings.IndexByte(rest, ','); idx >= 0 {
						chunk = rest[:idx]
						rest = rest[idx+1:]
					} else {
						chunk = rest
						rest = ""
					}
					cur = cur[:len(cur)-1] + "," + chunk
				}
				unescaped := strings.ReplaceAll(cur[len("cmdlineappend:"):], `\\`, `\`)
				s.CmdlineAppend = append(s.CmdlineAppend, unescaped)
			} else if cur != "" {
				s.CompatConfig[cur] = struct{}{}
			}
		}
	}

	if _, noForce := s.CompatConfig["noforcelgadd"]; !noForce {
		s.CompatConfig["forcelgadd"] = struct{}{}
	}

	if topo, ok := s.Env["PROTON_CPU_TOPOLOGY"]; ok {
		s.Env["VODKA_CPU_TOPOLOGY"] = topo
	} else if lim, ok := quirks.LookupCPULimit(sgi); ok {
		s.Env["VODKA_CPU_TOPOLOGY"] = lim
	} else if _, has := s.Env["VODKA_CPU_TOPOLOGY"]; !has && runtime.GOARCH == "arm64" {
		if aff := getCurrentCPUAffinity(); aff != "" {
			s.Env["VODKA_CPU_TOPOLOGY"] = aff
		}
	}

	if _, has := s.Env["VODKA_HIDE_AMD_GPU"]; !has && sgi == "1282690" {
		s.Env["VODKA_HIDE_AMD_GPU"] = "1"
	}
	if _, has := s.Env["VODKA_HIDE_AMD_CPU"]; !has && (sgi == "17300" || sgi == "17340") {
		s.Env["VODKA_HIDE_AMD_CPU"] = "1"
	}
	if _, has := s.Env["VODKA_DISABLE_GAMESCOPE_MAX_SIZE_HACK"]; !has && (sgi == "3754990" || sgi == "3495730") {
		s.Env["VODKA_DISABLE_GAMESCOPE_MAX_SIZE_HACK"] = "1"
	}

	return s
}

func (s *Session) initVodka(proton *Pisco, compat *CompatData) {
	if lc := s.Env["HOST_LC_ALL"]; lc != "" {
		s.Env["LC_ALL"] = lc
	} else {
		delete(s.Env, "LC_ALL")
	}
	if v, ok := s.Env["SteamVirtualGamepadInfo_Proton"]; ok {
		if _, has := s.Env["SteamVirtualGamepadInfo"]; !has {
			s.Env["SteamVirtualGamepadInfo"] = v
		}
	}
	if _, has := s.Env["PROTON_USE_WOW64"]; !has {
		if quirks.Contains(quirks.Wow64GameIDs, s.Env["SteamGameId"]) {
			s.Env["PROTON_USE_WOW64"] = "1"
		}
	}
	delete(s.Env, "VODKA_ARCH")
	if runtime.GOARCH == "amd64" && s.Env["PROTON_USE_WOW64"] == "1" {
		s.Env["VODKA_ARCH"] = "wow64"
	}
	if _, has := s.OrigEnv["ORIG_"+LDPathVar]; !has {
		s.Env["ORIG_"+LDPathVar] = s.OrigEnv[LDPathVar]
	}
	ldLibPath := proton.LibDir + "x86_64-linux-gnu:" + proton.LibDir + "aarch64-linux-gnu:" + proton.LibDir + "i386-linux-gnu"
	prependEnv(s.Env, LDPathVar, ldLibPath, ":")

	s.HostDistro = distro.Detect()
	s.SolusLSIActive = distro.IsSolusLSIActive(s.Env, s.HostDistro, distro.SolusLSIMarkers)

	detectedSteam := steamrt.DetectSteamClientPath(s.Env)
	if detectedSteam != "" {
		if _, has := s.Env["STEAM_COMPAT_CLIENT_INSTALL_PATH"]; !has {
			s.Env["STEAM_COMPAT_CLIENT_INSTALL_PATH"] = detectedSteam
		}
		if !steamrt.HostSteamRuntimeDisabled(s.Env) {
			if steamLibs := steamrt.DiscoverLocalSteamLibDirsForDistro(detectedSteam, s.SolusLSIActive); steamLibs != "" {
				appendEnv(s.Env, LDPathVar, steamLibs, ":")
			}
		}
	}

	_, useVodkaGfx := s.CompatConfig["vodkagfx"]
	baseDLLPath := BuildVodkaDLLPath(proton.LibDir, !useVodkaGfx, s.OrigEnv["VODKADLLPATH"])
	hostRuntimeDir := steamrt.DiscoverHostRuntimeDLLDir(s.Env, detectedSteam)
	s.Env["VODKADLLPATH"] = steamrt.AppendFallbackDLLDir(baseDLLPath, hostRuntimeDir)
	s.Env["VODKALOADER"] = proton.VodkaBin
	s.Env["VODKASERVER"] = proton.VodkaServerBin

	s.Env["GST_PLUGIN_SYSTEM_PATH_1_0"] = AppendHostGstreamerPluginPaths(s.Env, proton.bundledGstreamerPluginPath())
	s.Env["VODKA_GST_REGISTRY_DIR"] = compat.BaseDir + "gstreamer-1.0/"

	if mpath := s.OrigEnv["STEAM_COMPAT_MEDIA_PATH"]; mpath != "" {
		_ = os.Remove(filepath.Join(mpath, "audio.foz"))
		s.Env["MEDIACONV_AUDIO_DUMP_FILE"] = filepath.Join(mpath, "audiov2.foz")
		s.Env["MEDIACONV_VIDEO_DUMP_FILE"] = filepath.Join(mpath, "video.foz")
	}
	if tmpath := s.OrigEnv["STEAM_COMPAT_TRANSCODED_MEDIA_PATH"]; tmpath != "" {
		s.Env["MEDIACONV_AUDIO_TRANSCODED_FILE"] = filepath.Join(tmpath, "transcoded_audio.foz")
		noVid, ok := s.OrigEnv["PROTON_MEDIACONV_NO_VIDEO"]
		if !ok || noVid == "0" {
			s.Env["MEDIACONV_VIDEO_TRANSCODED_FILE"] = filepath.Join(tmpath, "transcoded_video.foz")
		}
	}
	s.Env["MEDIACONV_BLANK_VIDEO_FILE"] = proton.MediaDir + "blank.mkv"
	s.Env["MEDIACONV_BLANK_AUDIO_FILE"] = proton.MediaDir + "blank.ptna"
}

func (s *Session) checkEnv(envName, configName string) bool {
	val, exists := s.Env[envName]
	if !exists {
		return false
	}
	if Nonzero(val) {
		s.CompatConfig[configName] = struct{}{}
	} else {
		delete(s.CompatConfig, configName)
	}
	return true
}

func (s *Session) setupLogging() bool {
	baseDir := s.Env["PROTON_LOG_DIR"]
	if baseDir == "" {
		baseDir = s.OrigEnv["HOME"]
	}
	if baseDir == "" {
		baseDir = "/tmp"
	}
	sgi := s.Env["SteamGameId"]
	if sgi == "" {
		sgi = "0"
	}
	_ = os.MkdirAll(baseDir, 0o755)
	logPath := filepath.Join(baseDir, "steam-"+sgi+".log")
	f, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
	if err != nil {
		return false
	}
	s.LogFile = f
	return true
}

func (s *Session) writeLog(text string) {
	if s.LogFile != nil {
		_, _ = s.LogFile.WriteString(text)
	}
}

func unameString() string {
	var u syscall.Utsname
	if err := syscall.Uname(&u); err != nil {
		return ""
	}
	toStr := func(arr [65]int8) string {
		b := make([]byte, 0, len(arr))
		for _, c := range arr {
			if c == 0 {
				break
			}
			b = append(b, byte(c))
		}
		return string(b)
	}
	return fmt.Sprintf("%s %s %s %s", toStr(u.Sysname), toStr(u.Release), toStr(u.Version), toStr(u.Machine))
}

func (s *Session) initSession(proton *Pisco, compat *CompatData, updatePrefixFiles bool) error {
	s.Env["VODKAPREFIX"] = strings.TrimRight(compat.PrefixDir, "/")

	usedUserSettings := make(map[string]string)
	entries, err := settings.LoadUserSettings(proton.UserSettingsPy, proton.UserSettingsJSON)
	if err != nil {
		logMsg("THERE IS AN ERROR IN YOUR user_settings FILE")
	} else {
		for _, e := range entries {
			if _, exists := s.Env[e.Key]; !exists {
				s.Env[e.Key] = e.Value
				usedUserSettings[e.Key] = e.Value
			}
		}
	}

	if _, ok := usedUserSettings["PISCO_NO_HOST_GST_PLUGINS"]; ok {
		s.Env["GST_PLUGIN_SYSTEM_PATH_1_0"] = AppendHostGstreamerPluginPaths(s.Env, proton.bundledGstreamerPluginPath())
	}

	// Normalize PISCO_* aliases to PROTON_*
	var piscoAliases [][2]string
	for k, v := range s.Env {
		if strings.HasPrefix(k, "PISCO_") {
			piscoAliases = append(piscoAliases, [2]string{"PROTON_" + k[len("PISCO_"):], v})
		}
	}
	for _, kv := range piscoAliases {
		s.Env[kv[0]] = kv[1]
	}

	if plog := s.Env["PROTON_LOG"]; Nonzero(plog) {
		if _, has := s.Env["VODKADEBUG"]; !has {
			s.Env["VODKADEBUG"] = "+timestamp,+pid,+tid,+seh,+unwind,+threadname,+debugstr,+loaddll,+mscoree"
		}
		if _, has := s.Env["BITTERS_LOG_LEVEL"]; !has {
			s.Env["BITTERS_LOG_LEVEL"] = "info"
		}
		if _, has := s.Env["VODKA_MONO_TRACE"]; !has {
			s.Env["VODKA_MONO_TRACE"] = "E:System.NotImplementedException"
		}
		if plog != "1" {
			appendEnv(s.Env, "VODKADEBUG", plog, ",")
		}
	}
	if _, has := s.Env["VODKADEBUG"]; !has {
		s.Env["VODKADEBUG"] = "-all"
	}
	if _, has := s.Env["BITTERS_LOG_LEVEL"]; !has {
		s.Env["BITTERS_LOG_LEVEL"] = "none"
	}

	if _, ok := s.CompatConfig["vodkagfx11"]; ok {
		s.CompatConfig["vodkagfx"] = struct{}{}
	}
	if !s.checkEnv("PROTON_USE_VODKAGFX", "vodkagfx") {
		s.checkEnv("PROTON_USE_VODKAGFX11", "vodkagfx")
	}
	s.checkEnv("PROTON_NO_D3D11", "nod3d11")
	s.checkEnv("PROTON_NO_D3D10", "nod3d10")

	_, useVodkaGfx := s.CompatConfig["vodkagfx"]
	resolvedBase := BuildVodkaDLLPath(proton.LibDir, !useVodkaGfx, s.OrigEnv["VODKADLLPATH"])
	resolvedHostRT := steamrt.DiscoverHostRuntimeDLLDir(s.Env, s.Env["STEAM_COMPAT_CLIENT_INSTALL_PATH"])
	s.Env["VODKADLLPATH"] = steamrt.AppendFallbackDLLDir(resolvedBase, resolvedHostRT)

	s.checkEnv("PROTON_NO_FSYNC", "nofsync")
	s.checkEnv("PROTON_NO_ESYNC", "noesync")
	s.checkEnv("PROTON_FORCE_LARGE_ADDRESS_AWARE", "forcelgadd")
	s.checkEnv("PROTON_OLD_GL_STRING", "oldglstr")
	s.checkEnv("PROTON_HIDE_NVIDIA_GPU", "hidenvgpu")
	s.checkEnv("PROTON_HIDE_VANGOGH_GPU", "hidevggpu")
	s.checkEnv("PROTON_HIDE_INTEL_GPU", "hideintelgpu")
	s.checkEnv("PROTON_SET_GAME_DRIVE", "gamedrive")
	s.checkEnv("PROTON_SET_STEAM_DRIVE", "steamdrive")
	s.checkEnv("PROTON_NO_XIM", "noxim")
	s.checkEnv("PROTON_HEAP_DELAY_FREE", "heapdelayfree")
	s.checkEnv("PROTON_HEAP_ZERO_MEMORY", "heapzeromemory")
	s.checkEnv("PROTON_DISABLE_NVAPI", "disablenvapi")
	s.checkEnv("PROTON_FORCE_NVAPI", "forcenvapi")
	s.checkEnv("PROTON_HIDE_APU", "hideapu")
	s.checkEnv("PROTON_ENABLE_WAYLAND", "wayland")

	if _, ok := s.CompatConfig["nofsync"]; ok {
		delete(s.Env, "VODKA_FSYNC")
	} else {
		s.Env["VODKA_FSYNC"] = "1"
	}
	if _, ok := s.CompatConfig["noesync"]; ok {
		delete(s.Env, "VODKA_ESYNC")
	} else {
		s.Env["VODKA_ESYNC"] = "1"
	}
	if _, ok := s.CompatConfig["oldglstr"]; ok {
		s.Env["MESA_EXTENSION_MAX_YEAR"] = "2003"
		s.Env["__GL_ExtensionStringVersion"] = "17700"
	}

	sgi := s.OrigEnv["SteamGameId"]
	if quirks.Contains(quirks.OpenSSLIA32CapGameIDs, sgi) {
		s.Env["OPENSSL_ia32cap"] = "~0x20000000"
	}
	if quirks.Contains(quirks.DDrawNativeGameIDs, sgi) {
		s.DLLOverrides["ddraw"] = "n,b"
	}
	if sgi == "3780660" {
		s.DLLOverrides["dinput"] = "n,b"
	}
	if sgi == "2471120" {
		s.DLLOverrides["winmm"] = "n,b"
	}
	if sgi == "1928420" {
		s.DLLOverrides["gameinput"] = "d"
	}
	if _, has := s.Env["PROTON_LIMIT_RESOLUTIONS"]; !has {
		if quirks.Contains(quirks.LimitRes16GameIDs, sgi) {
			s.Env["PROTON_LIMIT_RESOLUTIONS"] = "16"
		} else if quirks.Contains(quirks.LimitRes32GameIDs, sgi) {
			s.Env["PROTON_LIMIT_RESOLUTIONS"] = "32"
		}
	}
	if _, has := s.Env["PROTON_SPOOF_STEAMINPUT_VIDPID"]; !has && quirks.Contains(quirks.SpoofSteamInputGameIDs, sgi) {
		s.Env["PROTON_SPOOF_STEAMINPUT_VIDPID"] = "1"
	}

	if _, ok := s.CompatConfig["forcelgadd"]; ok {
		s.Env["VODKA_LARGE_ADDRESS_AWARE"] = "1"
	} else if _, ok := s.CompatConfig["noforcelgadd"]; ok {
		s.Env["VODKA_LARGE_ADDRESS_AWARE"] = "0"
	}
	if _, ok := s.CompatConfig["heapdelayfree"]; ok {
		s.Env["VODKA_HEAP_DELAY_FREE"] = "1"
	}
	if _, ok := s.CompatConfig["heapzeromemory"]; ok {
		s.Env["VODKA_HEAP_ZERO_MEMORY"] = "1"
	}
	if _, ok := s.CompatConfig["heaptopdown"]; ok {
		s.Env["VODKA_HEAP_TOP_DOWN"] = "1"
	}
	if _, ok := s.CompatConfig["hidevggpu"]; ok {
		s.Env["VODKA_HIDE_VANGOGH_GPU"] = "1"
	}
	_, hideNV := s.CompatConfig["hidenvgpu"]
	_, forceNV := s.CompatConfig["forcenvapi"]
	if hideNV && !forceNV {
		s.Env["VODKA_HIDE_NVIDIA_GPU"] = "1"
	}
	if _, ok := s.CompatConfig["hideintelgpu"]; ok {
		s.Env["VODKA_HIDE_INTEL_GPU"] = "1"
	}
	if _, ok := s.CompatConfig["hideapu"]; ok {
		s.Env["VODKA_HIDE_APU"] = "1"
	}
	if _, ok := s.CompatConfig["usenativexinput13"]; ok {
		s.DLLOverrides["xinput1_3"] = "n"
	}
	if _, ok := s.CompatConfig["disablelibglesv2"]; ok {
		s.DLLOverrides["libglesv2"] = "d"
	}
	if _, ok := s.CompatConfig["nomfdxgiman"]; ok {
		s.Env["VODKA_DO_NOT_CREATE_DXGI_DEVICE_MANAGER"] = "1"
	}
	if _, ok := s.CompatConfig["noopwr"]; ok {
		s.Env["VODKA_DISABLE_VULKAN_OPWR"] = "1"
	}

	if _, ok := s.CompatConfig["wayland"]; ok {
		if wd, exists := s.Env["WAYLAND_DISPLAY"]; exists {
			if wd != "" {
				delete(s.Env, "DISPLAY")
			} else {
				logMsg("PROTON_ENABLE_WAYLAND is set, but WAYLAND_DISPLAY is empty; falling back to X11.")
			}
		} else {
			logMsg("PROTON_ENABLE_WAYLAND is set, but WAYLAND_DISPLAY is not set; falling back to X11.")
		}
	}

	if _, has := s.Env["PROTON_USE_XALIA"]; !has {
		if _, ok := s.CompatConfig["noxalia"]; ok {
			s.Env["PROTON_USE_XALIA"] = "0"
		} else if _, ok := s.CompatConfig["xalia"]; ok {
			s.Env["PROTON_USE_XALIA"] = "1"
		}
	}
	if _, ok := s.CompatConfig["fnad3d11"]; ok {
		s.Env["FNA3D_FORCE_DRIVER"] = "D3D11"
	}
	if _, ok := s.CompatConfig["nohardwarescheduling"]; ok {
		s.Env["VODKA_DISABLE_HARDWARE_SCHEDULING"] = "1"
	}
	if d, ok := s.Env["PROTON_CRASH_REPORT_DIR"]; ok {
		s.Env["VODKA_CRASH_REPORT_DIR"] = d
	}
	if _, ok := s.CompatConfig["noxim"]; ok {
		s.Env["VODKA_DISABLE_XIM"] = "1"
	}
	if sp, ok := s.Env["STEAM_COMPAT_SHADER_PATH"]; ok {
		s.Env["BITTERS_SHADER_CACHE_PATH"] = sp
	}
	ForwardBittersFPSLimit(s.Env)

	if topo, ok := gpu.DetectSystemTopology(); ok {
		topoCopy := topo
		primCopy := topo.Primary
		s.GPUTopology = &topoCopy
		s.DetectedGPU = &primCopy
		plan := gpu.ApplyEnvDefaultsForTopology(s.Env, topo)
		s.GPUEnvPlan = &plan
		if plan.WarnLegacyGPU {
			logFmt("Legacy GPU detected (%s 0x%04x:0x%04x); vendor Wayland/Vulkan fast-path defaults skipped.",
				topo.Primary.Vendor.Name(), topo.Primary.VendorID, topo.Primary.DeviceID)
		}
	}

	if nvDir := gpu.FindNvidiaVodkaDLLDirForDistro(s.HostDistro); nvDir != "" {
		s.NvidiaVodkaDLLDir = nvDir
		s.Env["NVIDIA_VODKA_DLL_DIR"] = nvDir
	}

	if plog := s.Env["PROTON_LOG"]; Nonzero(plog) {
		if s.setupLogging() {
			s.writeLog("======================\n")
			if raw, err := os.ReadFile(proton.VersionFile); err == nil {
				firstLine := strings.TrimSpace(strings.SplitN(string(raw), "\n", 2)[0])
				s.writeLog(fmt.Sprintf("Pisco: %s\n", firstLine))
			}
			if id, ok := s.Env["SteamGameId"]; ok {
				s.writeLog(fmt.Sprintf("SteamGameId: %s\n", id))
			}
			if ks := unameString(); ks != "" {
				s.writeLog(fmt.Sprintf("Kernel: %s\n", ks))
			}
			if cpuLine := formatCPUSummary(); cpuLine != "" {
				s.writeLog(cpuLine)
			}
			lsiTag := ""
			if s.SolusLSIActive {
				lsiTag = ", lsi=active"
			}
			s.writeLog(fmt.Sprintf("Distro: %s (id=%s, family=%s, %s%s)\n",
				s.HostDistro.PrettyName(), s.HostDistro.ID(), s.HostDistro.Family.Name(), s.HostDistro.LayoutSummary(), lsiTag))
			if icdDirs := steamrt.DiscoverDistroVulkanICDDirs(s.HostDistro, nil); icdDirs != "" {
				s.writeLog(fmt.Sprintf("Vulkan ICD dirs: %s\n", icdDirs))
			}
			if s.DetectedGPU != nil {
				g := s.DetectedGPU
				barMiB := g.VRAMBarBytes / (1024 * 1024)
				rebarStatus := "disabled"
				if g.VRAMBarBytes == 0 {
					rebarStatus = "unknown"
				} else if g.ReBAREnabled {
					rebarStatus = "enabled"
				}
				s.writeLog(fmt.Sprintf("GPU: %s (%s, pci 0x%04x:0x%04x, driver=%s, bar=%d MiB, rebar=%s)\n",
					g.Vendor.Name(), g.Tier.Name(), g.VendorID, g.DeviceID, g.KernelDriver.Name(), barMiB, rebarStatus))
				if s.GPUTopology != nil && s.GPUTopology.IsHybrid {
					s.writeLog(fmt.Sprintf("GPU Hybrid: mode=%s\n", s.GPUTopology.HybridMode.Name()))
				}
				if s.GPUEnvPlan != nil {
					if s.GPUEnvPlan.WarnReBARDisabled {
						s.writeLog("NOTE: Resizable BAR (ReBAR / Above 4G Decoding) appears disabled in BIOS (BAR < 512 MiB); enabling ReBAR is strongly recommended for Intel Arc, AMD RDNA2+, and NVIDIA RTX 3000+ GPUs.\n")
					}
					if s.GPUEnvPlan.WarnAMDLegacyRadeonDriver {
						s.writeLog("NOTE: AMD GPU is bound to legacy 'radeon' kernel driver instead of 'amdgpu'; Vulkan (RADV) requires the 'amdgpu' driver.\n")
					}
					if s.GPUEnvPlan.WarnIntelMissingXeDriver {
						s.writeLog("NOTE: Intel Xe2/Xe3/Battlemage GPU is not bound to the 'xe' kernel driver; using 'xe' is recommended for full Vulkan/ANV support.\n")
					}
					if s.GPUEnvPlan.WarnLegacyGPU {
						s.writeLog("NOTE: Legacy GPU detected; vendor Wayland/Vulkan fast-path defaults were skipped.\n")
					}
				}
			}
			var rl syscall.Rlimit
			if err := syscall.Getrlimit(syscall.RLIMIT_NOFILE, &rl); err == nil && rl.Max < 524288 {
				s.writeLog(fmt.Sprintf("WARNING: Low file descriptor limit: %d\n", rl.Max))
			}
			if mc, err := os.ReadFile("/proc/sys/vm/max_map_count"); err == nil {
				if parsed, err := strconv.ParseUint(strings.TrimSpace(string(mc)), 10, 64); err == nil && parsed < 1048576 {
					s.writeLog(fmt.Sprintf("WARNING: Low /proc/sys/vm/max_map_count: %d\n", parsed))
				}
			}
			if ShouldLogHouseSpecial(s.Env) {
				s.writeLog("House Special: Pisco Sour — shaken cold, zero Python, Go + Zig.\n")
			}
			s.writeLog("======================\n")
		} else {
			s.Env["VODKADEBUG"] = "-all"
		}
	}

	if cmdStr := s.Env["PROTON_REMOTE_DEBUG_CMD"]; cmdStr != "" {
		s.RemoteDebugCmd = ShlexSplit(cmdStr)
	}

	if updatePrefixFiles {
		if err := compat.setupPrefix(proton, s); err != nil {
			return err
		}
	}
	compat.syncAppcache(s)

	ApplyGraphicsDLLOverrides(s.DLLOverrides, s.CompatConfig, s.Env["VODKADLLOVERRIDES"])
	ApplySpeechDLLOverrides(s.DLLOverrides, s.Env["VODKADLLOVERRIDES"])
	if _, ok := s.CompatConfig["nativevulkanloader"]; ok {
		s.DLLOverrides["vulkan-1"] = "n"
	}
	if _, ok := s.CompatConfig["forcenvapi"]; ok {
		s.Env["VODKA_HIDE_AMD_GPU"] = "1"
	}

	appid := s.OrigEnv["STEAM_COMPAT_APP_ID"]
	if appid == "" {
		appid = s.OrigEnv["SteamAppId"]
	}
	if appid != "" {
		s.Env["PISCO_APPID"] = appid
		gamefixes.ApplyEnvDefaults(appid, s.Env)
		gamefixes.RunBeforeLaunchHooks(appid)
	}

	if steamAppID := s.OrigEnv["SteamAppId"]; steamAppID != "" {
		if !strings.Contains(s.Env["VODKADLLOVERRIDES"], "atiadlxx") && steamAppID == "2767030" {
			s.DLLOverrides["atiadlxx"] = "b"
		}
		if _, has := s.Env["PROTON_LIMIT_ADDRESS_SPACE"]; !has && quirks.Contains(quirks.LimitAddrSpaceAppIDs, steamAppID) {
			s.Env["PROTON_LIMIT_ADDRESS_SPACE"] = "1"
		}
	}

	keys := make([]string, 0, len(s.DLLOverrides))
	for k := range s.DLLOverrides {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var ovParts []string
	for _, k := range keys {
		ovParts = append(ovParts, k+"="+s.DLLOverrides[k])
	}
	appendEnv(s.Env, "VODKADLLOVERRIDES", strings.Join(ovParts, ";"), ";")
	return nil
}

func envMapToSlice(env map[string]string) []string {
	out := make([]string, 0, len(env))
	for k, v := range env {
		out = append(out, k+"="+v)
	}
	return out
}

func (s *Session) runProc(argv []string, localEnv map[string]string) int {
	if len(argv) == 0 {
		return 127
	}
	useEnv := localEnv
	if useEnv == nil {
		useEnv = s.Env
	}
	prog := whichInPath(useEnv, argv[0])
	if prog == "" {
		prog = argv[0]
	}
	cmd := exec.Command(prog, argv[1:]...)
	cmd.Env = envMapToSlice(useEnv)
	if s.LogFile != nil {
		cmd.Stdout = s.LogFile
		cmd.Stderr = s.LogFile
	} else {
		cmd.Stdout = os.Stdout
		cmd.Stderr = os.Stderr
	}
	cmd.Stdin = os.Stdin
	err := cmd.Run()
	if err == nil {
		return 0
	}
	var exitErr *exec.ExitError
	if errors.As(err, &exitErr) {
		return exitErr.ExitCode()
	}
	return 127
}

func (s *Session) runProcCaptureStdout(argv []string) ([]byte, error) {
	if len(argv) == 0 {
		return nil, errors.New("empty argv")
	}
	prog := whichInPath(s.Env, argv[0])
	if prog == "" {
		prog = argv[0]
	}
	cmd := exec.Command(prog, argv[1:]...)
	cmd.Env = envMapToSlice(s.Env)
	var out bytes.Buffer
	cmd.Stdout = &out
	if s.LogFile != nil {
		cmd.Stderr = s.LogFile
	} else {
		cmd.Stderr = os.Stderr
	}
	err := cmd.Run()
	return out.Bytes(), err
}

func (s *Session) run(proton *Pisco, gameArgs []string) int {
	var cmdArgs []string
	if launcherBin := whichInPath(s.Env, "steam-runtime-launcher-interface-0"); launcherBin != "" {
		cmdArgs = append(cmdArgs, launcherBin, "proton")
	}

	var remoteCmd *exec.Cmd
	if len(s.RemoteDebugCmd) > 0 {
		rArgs := make([]string, 0, len(s.RemoteDebugCmd))
		first := s.RemoteDebugCmd[0]
		if !filepath.IsAbs(first) {
			first = proton.BaseDir + first
		}
		rArgs = append(rArgs, first)
		rArgs = append(rArgs, s.RemoteDebugCmd[1:]...)
		remoteCmd = exec.Command(proton.VodkaBin, rArgs...)
		remoteCmd.Env = envMapToSlice(s.Env)
		if s.LogFile != nil {
			remoteCmd.Stdout = s.LogFile
			remoteCmd.Stderr = s.LogFile
		} else {
			remoteCmd.Stdout = os.Stdout
			remoteCmd.Stderr = os.Stderr
		}
		if err := remoteCmd.Start(); err != nil {
			remoteCmd = nil
		}
	}

	sgi := s.OrigEnv["SteamGameId"]
	preloaderCand := proton.LibDir + "vodka/x86_64-unix/vodka-preloader"
	vodkaUnixCand := proton.LibDir + "vodka/x86_64-unix/vodka-loader"
	useVodkaDirect := fsutil.FileExists(proton.VodkaBin, true)
	distSteamCand := proton.LibDir + "vodka/" + proton.HostPEArch + "/steam.exe"
	hasSteamHelper := fsutil.FileExists(distSteamCand, true)

	if quirks.Contains(quirks.CodSteamExeGameIDs, sgi) {
		cmdArgs = append(cmdArgs, proton.VodkaBin, `c:\Program Files (x86)\Steam\steam.exe`)
	} else if !useVodkaDirect && proton.HostPEArch == "x86_64-windows" &&
		fsutil.FileExists(preloaderCand, true) && fsutil.FileExists(vodkaUnixCand, true) {
		s.Env["VODKALOADERNOEXEC"] = "1"
		cmdArgs = append(cmdArgs, preloaderCand, vodkaUnixCand)
		if hasSteamHelper {
			cmdArgs = append(cmdArgs, `c:\windows\system32\steam.exe`)
		}
	} else {
		cmdArgs = append(cmdArgs, proton.VodkaBin)
		if hasSteamHelper {
			cmdArgs = append(cmdArgs, `c:\windows\system32\steam.exe`)
		}
	}

	cmdArgs = append(cmdArgs, gameArgs...)
	cmdArgs = append(cmdArgs, s.CmdlineAppend...)

	rc := s.runProc(cmdArgs, nil)

	if remoteCmd != nil && remoteCmd.Process != nil {
		_ = remoteCmd.Process.Kill()
		_ = remoteCmd.Wait()
	}
	return rc
}

func resolveBaseDir(argv0 string) string {
	if strings.ContainsRune(argv0, '/') {
		return filepath.Dir(argv0)
	}
	if exe, err := os.Readlink("/proc/self/exe"); err == nil {
		return filepath.Dir(exe)
	}
	return "."
}

// IsHouseSpecialVerb reports whether arg invokes the Pisco Sour card.
func IsHouseSpecialVerb(arg string) bool {
	return arg == "sour" || arg == "--sour" || arg == "pisco-sour"
}

// ShouldLogHouseSpecial reports whether PISCO_BARTENDER or PISCO_SOUR is enabled.
func ShouldLogHouseSpecial(env map[string]string) bool {
	return Nonzero(env["PISCO_BARTENDER"]) || Nonzero(env["PISCO_SOUR"])
}

const PiscoSourCard = `
         .~~~~~~~~~~~~~~~.
        (   *    .    *   )
         \  ~ ~ ~ ~ ~ ~  /
          \             /
           '-.       .-'
              '._._.'
                 |
                 |
             .---+---.
            '---------'

  Pisco Sour — House Special
  --------------------------
  3 oz    Pisco
  1 oz    Fresh lime juice
  3/4 oz  Simple syrup
  1       Egg white
  3 dash  Bitters on the foam

  Dry shake, wet shake over ice, double strain into a chilled coupe.
  Served chilled on Linux. Zero Python, Go + Zig.

`

func parseOSEnv() map[string]string {
	env := make(map[string]string)
	for _, kv := range os.Environ() {
		if eq := strings.IndexByte(kv, '='); eq >= 0 {
			env[kv[:eq]] = kv[eq+1:]
		}
	}
	return env
}

// Main runs the Pisco Steam Play launcher and returns the process exit code.
func Main(args []string) int {
	if len(args) >= 2 && IsHouseSpecialVerb(args[1]) {
		_, _ = os.Stdout.WriteString(PiscoSourCard)
		return 0
	}

	origEnv := parseOSEnv()
	compatDataPath := origEnv["STEAM_COMPAT_DATA_PATH"]
	if compatDataPath == "" {
		logMsg("No compat data path?")
		return 1
	}
	if len(args) < 2 {
		logMsg("Need a verb.")
		return 1
	}

	baseDir := resolveBaseDir(args[0])
	proton := NewPisco(baseDir, origEnv)
	proton.cleanupLegacyDist()
	proton.doSteampipeFixups()

	compat := NewCompatData(compatDataPath)
	session := NewSession(origEnv)
	defer func() {
		if session.LogFile != nil {
			_ = session.LogFile.Close()
		}
	}()
	session.initVodka(proton, compat)

	if proton.missingDefaultPrefix() {
		proton.makeDefaultPrefix(session)
	}

	verb := args[1]
	isPathQuery := verb == "getcompatpath" || verb == "getnativepath"
	if isPathQuery {
		compat.migrateUserPaths()
	}
	if err := session.initSession(proton, compat, verb != "runinprefix" && !isPathQuery); err != nil {
		logFmt("Session initialization error: %v", err)
		return 1
	}

	switch verb {
	case "run":
		compat.setupGameAndSteamDrives(session)
		return session.run(proton, args[2:])
	case "waitforexitandrun":
		_ = session.runProc([]string{proton.VodkaServerBin, "-w"}, nil)
		return session.run(proton, args[2:])
	case "runinprefix":
		cmd := append([]string{proton.VodkaBin}, args[2:]...)
		return session.runProc(cmd, nil)
	case "destroyprefix":
		compat.removeTrackedFiles()
		return 0
	case "getcompatpath":
		if len(args) < 3 {
			return 1
		}
		var out []byte
		if fsutil.FileExists(proton.VodkaPathBin, true) {
			out, _ = session.runProcCaptureStdout([]string{proton.VodkaPathBin, "-w", args[2]})
		} else {
			out, _ = session.runProcCaptureStdout([]string{proton.VodkaBin, "vodkapath", "-w", args[2]})
		}
		_, _ = os.Stdout.Write(out)
		return 0
	case "getnativepath":
		if len(args) < 3 {
			return 1
		}
		var out []byte
		if fsutil.FileExists(proton.VodkaPathBin, true) {
			out, _ = session.runProcCaptureStdout([]string{proton.VodkaPathBin, args[2]})
		} else {
			out, _ = session.runProcCaptureStdout([]string{proton.VodkaBin, "vodkapath", args[2]})
		}
		_, _ = os.Stdout.Write(out)
		return 0
	default:
		logMsg("Need a verb.")
		return 1
	}
}
