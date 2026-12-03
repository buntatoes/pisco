// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package distro

import (
	"os"
	"path/filepath"
	"testing"
)

func TestParseOsReleaseFamilies(t *testing.T) {
	manjaro := ParseOsRelease("NAME=\"Manjaro Linux\"\nPRETTY_NAME=\"Manjaro Linux\"\nID=manjaro\nID_LIKE=arch\n", false)
	if manjaro.Family != FamilyArch || manjaro.ID() != "manjaro" || manjaro.PrettyName() != "Manjaro Linux" || manjaro.IsStateless {
		t.Fatalf("unexpected manjaro info: %+v", manjaro)
	}
	if manjaro.Lib64Dirs()[0] != "/usr/lib" || manjaro.Lib32Dirs()[0] != "/usr/lib32" {
		t.Fatalf("unexpected arch lib dirs")
	}

	pop := ParseOsRelease("NAME=\"Pop!_OS\"\nPRETTY_NAME=\"Pop!_OS 24.04 LTS\"\nID=pop\nID_LIKE=\"ubuntu debian\"\n", false)
	if pop.Family != FamilyDebian || pop.Lib64Dirs()[0] != "/usr/lib/x86_64-linux-gnu" {
		t.Fatalf("unexpected pop info: %+v", pop)
	}

	fedora := ParseOsRelease("ID=fedora\nPRETTY_NAME=\"Fedora Linux 42\"\n", false)
	if fedora.Family != FamilyFedora || fedora.Lib64Dirs()[0] != "/usr/lib64" {
		t.Fatalf("unexpected fedora info: %+v", fedora)
	}

	suse := ParseOsRelease("ID=\"opensuse-tumbleweed\"\nID_LIKE=\"opensuse suse\"\nPRETTY_NAME=\"openSUSE Tumbleweed\"\n", false)
	if suse.Family != FamilyOpenSUSE {
		t.Fatalf("unexpected opensuse info: %+v", suse)
	}

	solus := ParseOsRelease("ID=solus\nPRETTY_NAME=\"Solus\"\n", true)
	if solus.Family != FamilySolus || !solus.IsStateless || solus.VulkanICDDirs()[0] != "/usr/share/defaults/etc/vulkan/icd.d" {
		t.Fatalf("unexpected solus info: %+v", solus)
	}
}

func TestSolusLSIDetection(t *testing.T) {
	tmp := t.TempDir()
	marker := filepath.Join(tmp, "lsi-steam")
	if err := os.WriteFile(marker, []byte("stub"), 0o755); err != nil {
		t.Fatal(err)
	}
	solus := ParseOsRelease("ID=solus\n", true)
	if !IsSolusLSIActive(map[string]string{}, solus, []string{marker}) {
		t.Fatalf("expected Solus LSI marker to be detected")
	}
	arch := ParseOsRelease("ID=arch\n", false)
	if IsSolusLSIActive(map[string]string{}, arch, []string{marker}) {
		t.Fatalf("unexpected LSI detection on non-Solus distro")
	}
	if !IsSolusLSIActive(map[string]string{"LSI_FORCE_NATIVE": "1"}, arch, nil) {
		t.Fatalf("expected LSI_FORCE_NATIVE=1 to activate LSI")
	}
}
