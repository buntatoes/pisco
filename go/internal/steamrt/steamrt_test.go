// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package steamrt

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/buntatoes/pisco/internal/distro"
)

func TestSteamRuntimeDiscoveryAndSolusLSI(t *testing.T) {
	tmp := t.TempDir()
	steamDir := filepath.Join(tmp, ".local", "share", "Steam")
	linux64 := filepath.Join(steamDir, "linux64")
	ubuntu32 := filepath.Join(steamDir, "ubuntu12_32")
	linux32 := filepath.Join(steamDir, "linux32")
	_ = os.MkdirAll(linux64, 0o755)
	_ = os.MkdirAll(ubuntu32, 0o755)
	_ = os.MkdirAll(linux32, 0o755)
	_ = os.WriteFile(filepath.Join(linux64, "steamclient.so"), []byte("stub"), 0o644)

	env := map[string]string{"HOME": tmp}
	if got := DetectSteamClientPath(env); got != steamDir {
		t.Fatalf("expected %q, got %q", steamDir, got)
	}
	if stdLibs := DiscoverLocalSteamLibDirsForDistro(steamDir, false); !strings.Contains(stdLibs, "ubuntu12_32") {
		t.Fatalf("expected ubuntu12_32 in non-LSI libs: %q", stdLibs)
	}
	if lsiLibs := DiscoverLocalSteamLibDirsForDistro(steamDir, true); strings.Contains(lsiLibs, "ubuntu12_32") || !strings.Contains(lsiLibs, "linux64") {
		t.Fatalf("unexpected Solus LSI libs: %q", lsiLibs)
	}

	p9 := filepath.Join(steamDir, "steamapps", "common", "Proton 9.0 (Beta)", "files", "lib", "wine")
	pexp := filepath.Join(steamDir, "steamapps", "common", "Proton - Experimental", "files", "lib", "wine")
	_ = os.MkdirAll(p9, 0o755)
	_ = os.MkdirAll(pexp, 0o755)
	if got := DiscoverHostRuntimeDLLDir(env, steamDir); got != pexp {
		t.Fatalf("expected Experimental %q, got %q", pexp, got)
	}
	env["PISCO_NO_HOST_STEAM_RUNTIME"] = "1"
	if got := DiscoverHostRuntimeDLLDir(env, steamDir); got != "" {
		t.Fatalf("expected opt-out empty, got %q", got)
	}

	icd1 := filepath.Join(tmp, "icd1")
	_ = os.MkdirAll(icd1, 0o755)
	solus := distro.ParseOsRelease("ID=solus\n", true)
	if got := DiscoverDistroVulkanICDDirs(solus, []string{icd1, filepath.Join(tmp, "missing")}); got != icd1 {
		t.Fatalf("expected %q, got %q", icd1, got)
	}
}
