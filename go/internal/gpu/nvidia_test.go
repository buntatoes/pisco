// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package gpu

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

func TestParseNvidiaICDAndDiscovery(t *testing.T) {
	absJSON := `{"file_format_version":"1.0.1","ICD":{"library_path":"/usr/lib/x86_64-linux-gnu/libEGL_nvidia.so.0","api_version":"1.4.303"}}`
	if got := ParseNvidiaICDLibraryPath([]byte(absJSON)); got != "/usr/lib/x86_64-linux-gnu/libEGL_nvidia.so.0" {
		t.Fatalf("unexpected library_path: %q", got)
	}
	if got := ParseNvidiaICDLibraryPath([]byte("not json")); got != "" {
		t.Fatalf("expected empty on invalid json, got %q", got)
	}

	tmp := t.TempDir()
	libDir := filepath.Join(tmp, "lib")
	nvngxDir := filepath.Join(libDir, "nvidia", "wine")
	icdDir := filepath.Join(tmp, "icd.d")
	_ = os.MkdirAll(nvngxDir, 0o755)
	_ = os.MkdirAll(icdDir, 0o755)

	fakeEGL := filepath.Join(libDir, "libEGL_nvidia.so.0")
	_ = os.WriteFile(fakeEGL, []byte("stub"), 0o644)
	_ = os.WriteFile(filepath.Join(nvngxDir, "nvngx.dll"), []byte("MZ"), 0o644)

	icdFile := filepath.Join(icdDir, "nvidia_icd.json")
	_ = os.WriteFile(icdFile, []byte(fmt.Sprintf(`{"file_format_version":"1.0.1","ICD":{"library_path":%q}}`, fakeEGL)), 0o644)

	if found := FindNvidiaVodkaDLLDirFromICDFiles([]string{filepath.Join(tmp, "missing.json"), icdFile}, nil); found != nvngxDir {
		t.Fatalf("expected %q, got %q", nvngxDir, found)
	}

	_ = os.RemoveAll(nvngxDir)
	_ = os.WriteFile(filepath.Join(libDir, "nvidia", "nvngx.dll"), []byte("MZ"), 0o644)
	if found := FindNvidiaVodkaDLLDirFromICDFiles([]string{icdFile}, nil); found != filepath.Join(libDir, "nvidia") {
		t.Fatalf("expected fallback dir, got %q", found)
	}
}
