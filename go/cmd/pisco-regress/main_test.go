// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package main

import (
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
