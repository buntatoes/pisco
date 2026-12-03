// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestCollectTargetsFindsZigCacheAndLogs(t *testing.T) {
	tmp := t.TempDir()
	proj := filepath.Join(tmp, "Projects")
	home := filepath.Join(tmp, "home")
	cacheDir := filepath.Join(proj, "pisco", ".zig-cache")
	_ = os.MkdirAll(cacheDir, 0o755)
	_ = os.MkdirAll(home, 0o755)
	_ = os.WriteFile(filepath.Join(cacheDir, "blob.o"), make([]byte, 4096), 0o644)
	_ = os.WriteFile(filepath.Join(home, "steam-123.log"), make([]byte, 1024), 0o644)

	items := collectTargets(proj, home, false, false, false, false, false)
	foundCache, foundLog := false, false
	for _, it := range items {
		if it.Path == cacheDir && it.Category == "zig-cache" && it.Bytes == 4096 {
			foundCache = true
		}
		if it.Path == filepath.Join(home, "steam-123.log") && it.Category == "diag-logs" {
			foundLog = true
		}
	}
	if !foundCache || !foundLog {
		t.Fatalf("expected cache=%v log=%v, items=%+v", foundCache, foundLog, items)
	}
}
