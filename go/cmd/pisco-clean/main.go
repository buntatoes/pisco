// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Safe disk usage auditor and cleanup utility for the Pisco / Vodka / Bitters stack.
//
// Defaults to --dry-run (read-only audit). Pass --apply to delete selected
// regenerable caches, temp artifacts, and stale logs. Never touches git source
// files, Steam game installs, user saves, or deployed compatibility tools.

package main

import (
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// Dry-run by default because accidentally rm -rf'ing someone's 200-hour save directory is the fastest way to get haunted by an angry poltergeist with a steel chair.
type cleanItem struct {
	Category string
	Path     string
	Bytes    int64
	Truncate bool // true = truncate in place (e.g. active Steam log) instead of remove
}

func dirSize(path string) int64 {
	st, err := os.Lstat(path)
	if err != nil {
		return 0
	}
	if !st.IsDir() {
		return st.Size()
	}
	var total int64
	_ = filepath.WalkDir(path, func(p string, d os.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if info, err := d.Info(); err == nil && info.Mode().IsRegular() {
			total += info.Size()
		}
		return nil
	})
	return total
}

func humanBytes(b int64) string {
	const (
		kb = 1024
		mb = 1024 * kb
		gb = 1024 * mb
	)
	switch {
	case b >= gb:
		return fmt.Sprintf("%.2f GiB", float64(b)/float64(gb))
	case b >= mb:
		return fmt.Sprintf("%.1f MiB", float64(b)/float64(mb))
	case b >= kb:
		return fmt.Sprintf("%.1f KiB", float64(b)/float64(kb))
	default:
		return fmt.Sprintf("%d B", b)
	}
}

func collectTargets(
	projectsDir string,
	homeDir string,
	includeBuildOutputs bool,
	includeZigGlobal bool,
	includeGoCache bool,
	includeSteamLogs bool,
	includeLegacyPy bool,
) []cleanItem {
	var items []cleanItem
	seen := make(map[string]bool)
	add := func(cat, p string, trunc bool) {
		p = filepath.Clean(p)
		if seen[p] {
			return
		}
		st, err := os.Lstat(p)
		if err != nil {
			return
		}
		sz := dirSize(p)
		if sz == 0 && !st.IsDir() {
			return
		}
		seen[p] = true
		items = append(items, cleanItem{Category: cat, Path: p, Bytes: sz, Truncate: trunc})
	}

	// 1. Pisco / Vodka / Bitters temp artifacts in /tmp
	tmpGlobs := []string{
		"/tmp/pisco-*", "/tmp/pisco_*",
		"/tmp/vodka-*", "/tmp/vodka_*",
		"/tmp/bitters-*", "/tmp/bitters_*",
		"/tmp/pisco_test_*",
	}
	for _, g := range tmpGlobs {
		matches, _ := filepath.Glob(g)
		for _, m := range matches {
			add("tmp", m, false)
		}
	}

	// 2. Per-repo regenerable Zig caches (.zig-cache) and optional build outputs
	repoNames := []string{"pisco", "vodka", "bitters", "tonic", "coupe", "potato", "tumbler"}
	for _, repo := range repoNames {
		rdir := filepath.Join(projectsDir, repo)
		if st, err := os.Stat(rdir); err != nil || !st.IsDir() {
			continue
		}
		// Walk repo root + immediate submodule dirs for .zig-cache
		cacheCands := []string{
			filepath.Join(rdir, ".zig-cache"),
		}
		if entries, err := os.ReadDir(rdir); err == nil {
			for _, ent := range entries {
				if ent.IsDir() && !strings.HasPrefix(ent.Name(), ".") {
					cacheCands = append(cacheCands, filepath.Join(rdir, ent.Name(), ".zig-cache"))
				}
			}
		}
		for _, c := range cacheCands {
			add("zig-cache", c, false)
		}

		if includeBuildOutputs {
			outCands := []string{
				filepath.Join(rdir, "zig-out"),
				filepath.Join(rdir, "obj"),
				filepath.Join(rdir, "dist"),
			}
			if entries, err := os.ReadDir(rdir); err == nil {
				for _, ent := range entries {
					if ent.IsDir() && !strings.HasPrefix(ent.Name(), ".") {
						outCands = append(outCands, filepath.Join(rdir, ent.Name(), "zig-out"))
					}
				}
			}
			for _, o := range outCands {
				add("build-out", o, false)
			}
			relMatches, _ := filepath.Glob(filepath.Join(rdir, "build", "release-*"))
			for _, rm := range relMatches {
				add("build-out", rm, false)
			}
		}
	}

	// 3. Stale diagnostic logs in $HOME (steam-*.log, *.gc.log)
	for _, pat := range []string{"steam-*.log", "*.gc.log"} {
		matches, _ := filepath.Glob(filepath.Join(homeDir, pat))
		for _, m := range matches {
			add("diag-logs", m, false)
		}
	}

	// 4. Optional legacy Python regression script replaced by pisco-regress
	if includeLegacyPy {
		add("legacy-script", filepath.Join(projectsDir, "check_pisco_regressions.py"), false)
	}

	// 5. Optional global Zig compiler cache (~/.cache/zig)
	if includeZigGlobal {
		add("zig-global", filepath.Join(homeDir, ".cache", "zig"), false)
	}

	// 6. Optional global Go build cache (~/.cache/go-build)
	if includeGoCache {
		add("go-cache", filepath.Join(homeDir, ".cache", "go-build"), false)
	}

	// 7. Optional oversized Steam console logs (> 10 MiB)
	if includeSteamLogs {
		logDir := filepath.Join(homeDir, ".local", "share", "Steam", "logs")
		if entries, err := os.ReadDir(logDir); err == nil {
			for _, ent := range entries {
				if ent.IsDir() {
					continue
				}
				p := filepath.Join(logDir, ent.Name())
				if st, err := os.Stat(p); err == nil && st.Size() > 10*1024*1024 {
					add("steam-logs", p, true)
				}
			}
		}
	}

	sort.Slice(items, func(i, j int) bool {
		if items[i].Bytes != items[j].Bytes {
			return items[i].Bytes > items[j].Bytes
		}
		return items[i].Path < items[j].Path
	})
	return items
}

func main() {
	home, _ := os.UserHomeDir()
	defaultProjects := filepath.Join(home, "Projects")

	var (
		apply               = flag.Bool("apply", false, "Actually delete/truncate selected items (default is dry-run)")
		projectsDir         = flag.String("projects-dir", defaultProjects, "Parent directory containing Pisco stack repos")
		includeBuildOutputs = flag.Bool("include-build-outputs", false, "Also clean repo zig-out/, obj/, and dist/ directories")
		includeZigGlobal    = flag.Bool("include-zig-global-cache", false, "Also clean ~/.cache/zig")
		includeGoCache      = flag.Bool("include-go-cache", false, "Also clean ~/.cache/go-build")
		includeSteamLogs    = flag.Bool("include-steam-logs", false, "Truncate Steam logs larger than 10 MiB")
		includeLegacyPy     = flag.Bool("include-legacy-py", false, "Remove superseded check_pisco_regressions.py script")
		allSafe             = flag.Bool("all-safe", false, "Enable all safe regenerable caches (build outputs, global zig/go caches, oversized steam logs)")
	)
	flag.Parse()

	if *allSafe {
		*includeBuildOutputs = true
		*includeZigGlobal = true
		*includeGoCache = true
		*includeSteamLogs = true
	}

	items := collectTargets(
		*projectsDir,
		home,
		*includeBuildOutputs,
		*includeZigGlobal,
		*includeGoCache,
		*includeSteamLogs,
		*includeLegacyPy,
	)

	mode := "DRY-RUN"
	if *apply {
		mode = "APPLY"
	}
	fmt.Printf("pisco-clean [%s]\n", mode)
	if len(items) == 0 {
		fmt.Println("Nothing to clean.")
		return
	}

	var totalBytes int64
	byCat := make(map[string]int64)
	for _, it := range items {
		totalBytes += it.Bytes
		byCat[it.Category] += it.Bytes
		action := "REMOVE"
		if it.Truncate {
			action = "TRUNC "
		}
		if *apply {
			var err error
			if it.Truncate {
				err = os.Truncate(it.Path, 0)
			} else {
				err = os.RemoveAll(it.Path)
			}
			if err != nil {
				fmt.Printf("  [ERR ] %-12s %10s  %s (%v)\n", it.Category, humanBytes(it.Bytes), it.Path, err)
				continue
			}
		}
		fmt.Printf("  [%s] %-12s %10s  %s\n", action, it.Category, humanBytes(it.Bytes), it.Path)
	}

	fmt.Println("\nBreakdown by category:")
	cats := make([]string, 0, len(byCat))
	for c := range byCat {
		cats = append(cats, c)
	}
	sort.Strings(cats)
	for _, c := range cats {
		fmt.Printf("  %-14s %10s\n", c, humanBytes(byCat[c]))
	}
	if *apply {
		fmt.Printf("\nReclaimed: %s across %d items.\n", humanBytes(totalBytes), len(items))
	} else {
		fmt.Printf("\nReclaimable: %s across %d items. Re-run with --apply to clean.\n", humanBytes(totalBytes), len(items))
	}
}
