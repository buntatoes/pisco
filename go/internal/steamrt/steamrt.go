// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Runtime discovery of the user's locally installed host Steam client and
// optional local Steam Play runtime library directories.

package steamrt

import (
	"os"
	"path/filepath"
	"strings"

	"github.com/buntatoes/pisco/internal/distro"
	"github.com/buntatoes/pisco/internal/fsutil"
)

func isNonzeroFlag(v string) bool {
	return v != "" && v != "0" && !strings.EqualFold(v, "false")
}

// HostSteamRuntimeDisabled reports whether the user opted out of host Steam runtime discovery.
// Respect the kill-switch: if the user tells us not to sniff around the host runtime directories, keep our greasy paws firmly in our own pockets.
func HostSteamRuntimeDisabled(env map[string]string) bool {
	return isNonzeroFlag(env["PISCO_NO_HOST_STEAM_RUNTIME"]) ||
		isNonzeroFlag(env["PROTON_NO_HOST_STEAM_RUNTIME"])
}

func looksLikeSteamInstall(candidate string) bool {
	if !fsutil.IsDir(candidate) {
		return false
	}
	markers := []string{
		"linux64/steamclient.so",
		"ubuntu12_32/steamclient.so",
		"legacycompat/steamclient64.dll",
		"legacycompat/steamclient.dll",
	}
	for _, m := range markers {
		if fsutil.IsRegularFile(filepath.Join(candidate, filepath.FromSlash(m))) {
			return true
		}
	}
	return false
}

// DetectSteamClientPath locates the user's local Steam client directory.
func DetectSteamClientPath(env map[string]string) string {
	if explicit := env["STEAM_COMPAT_CLIENT_INSTALL_PATH"]; explicit != "" && fsutil.IsDir(explicit) {
		return explicit
	}
	home := env["HOME"]
	if home == "" {
		return ""
	}
	relCandidates := []string{
		".local/share/Steam",
		".steam/root",
		".steam/steam",
		".var/app/com.valvesoftware.Steam/.local/share/Steam",
	}
	for _, rel := range relCandidates {
		cand := filepath.Join(home, filepath.FromSlash(rel))
		if looksLikeSteamInstall(cand) {
			return cand
		}
	}
	return ""
}

// DiscoverLocalSteamLibDirsForDistro returns a colon-separated list of existing
// native host Steam client library directories under steamClientPath.
func DiscoverLocalSteamLibDirsForDistro(steamClientPath string, solusLSIActive bool) string {
	if steamClientPath == "" {
		return ""
	}
	subdirs := []string{"linux64", "ubuntu12_32", "linux32"}
	if solusLSIActive {
		subdirs = []string{"linux64", "linux32"}
	}
	var parts []string
	for _, sub := range subdirs {
		d := filepath.Join(steamClientPath, sub)
		if fsutil.IsDir(d) {
			parts = append(parts, d)
		}
	}
	return strings.Join(parts, ":")
}

// DiscoverDistroVulkanICDDirs returns existing Vulkan ICD directories for the host distro.
func DiscoverDistroVulkanICDDirs(dinfo distro.Info, overrideDirs []string) string {
	dirs := overrideDirs
	if len(dirs) == 0 {
		dirs = dinfo.VulkanICDDirs()
	}
	seen := make(map[string]struct{}, len(dirs))
	var found []string
	for _, d := range dirs {
		if d == "" || !fsutil.IsDir(d) {
			continue
		}
		if _, dup := seen[d]; !dup {
			seen[d] = struct{}{}
			found = append(found, d)
		}
	}
	return strings.Join(found, ":")
}

func runtimeNameRank(name string) (uint32, bool) {
	if !strings.HasPrefix(name, "Proton") {
		return 0, false
	}
	if name == "Proton - Experimental" {
		return 1_000_000, true
	}
	if name == "Proton - Hotfix" {
		return 900_000, true
	}
	var major, minor uint32
	foundDigit := false
	inMinor := false
	for i := len("Proton"); i < len(name); i++ {
		ch := name[i]
		if ch >= '0' && ch <= '9' {
			foundDigit = true
			d := uint32(ch - '0')
			if inMinor {
				minor = min(minor*10+d, 999)
			} else {
				major = min(major*10+d, 999)
			}
		} else if ch == '.' && foundDigit && !inMinor {
			inMinor = true
		} else if foundDigit {
			break
		}
	}
	if !foundDigit {
		return 1, true
	}
	return major*1000 + minor, true
}

func findRuntimeDLLSubdir(root string) string {
	candidates := []string{"files/lib/wine", "files/lib64/wine", "files/lib/vodka"}
	for _, rel := range candidates {
		full := filepath.Join(root, filepath.FromSlash(rel))
		if fsutil.IsDir(full) {
			return full
		}
	}
	return ""
}

func scanCommonDirForRuntime(commonDir string, bestRank *uint32, bestPath *string) {
	entries, err := os.ReadDir(commonDir)
	if err != nil {
		return
	}
	for _, ent := range entries {
		rank, ok := runtimeNameRank(ent.Name())
		if !ok || rank <= *bestRank {
			continue
		}
		if dllDir := findRuntimeDLLSubdir(filepath.Join(commonDir, ent.Name())); dllDir != "" {
			*bestPath = dllDir
			*bestRank = rank
		}
	}
}

// DiscoverHostRuntimeDLLDir finds the highest-ranked optional local host compatibility
// runtime DLL directory, returning "" when disabled or absent.
func DiscoverHostRuntimeDLLDir(env map[string]string, steamClientPath string) string {
	if HostSteamRuntimeDisabled(env) {
		return ""
	}
	if explicit := env["PISCO_STEAM_RUNTIME_LIB_DIR"]; explicit != "" && fsutil.IsDir(explicit) {
		return explicit
	}
	var bestRank uint32
	bestPath := ""
	if steamClientPath != "" {
		scanCommonDirForRuntime(filepath.Join(steamClientPath, "steamapps", "common"), &bestRank, &bestPath)
	}
	if libs := env["STEAM_COMPAT_LIBRARY_PATHS"]; libs != "" {
		for _, root := range strings.Split(libs, ":") {
			if root == "" {
				continue
			}
			scanCommonDirForRuntime(filepath.Join(root, "common"), &bestRank, &bestPath)
			scanCommonDirForRuntime(filepath.Join(root, "steamapps", "common"), &bestRank, &bestPath)
		}
	}
	return bestPath
}

// AppendFallbackDLLDir appends extra to baseDLLPath if non-empty and not already present.
func AppendFallbackDLLDir(baseDLLPath, extra string) string {
	if extra == "" {
		return baseDLLPath
	}
	for _, seg := range strings.Split(baseDLLPath, ":") {
		if seg == extra {
			return baseDLLPath
		}
	}
	if baseDLLPath == "" {
		return extra
	}
	return baseDLLPath + ":" + extra
}
