// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// SteamPipe manifest (steampipe_fixups.json) processing and restoration.

package fsutil

import (
	"crypto/rand"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// DefaultSteampipeManifest is the standard manifest filename in a Pisco dist root.
const DefaultSteampipeManifest = "steampipe_fixups.json"

type steampipeManifest struct {
	EmptyDirs    []string `json:"empty_dirs"`
	ID           string   `json:"id"`
	NoWritePaths []string `json:"no_write_paths"`
}

func canonicalizeRel(fullPath, root string) string {
	rel, err := filepath.Rel(root, fullPath)
	if err != nil {
		return strings.TrimLeft(filepath.ToSlash(fullPath), "/")
	}
	rel = filepath.ToSlash(rel)
	if rel == "." {
		return ""
	}
	return strings.TrimLeft(rel, "/")
}

// SteampipeProcess scans root for empty directories and read-only files and
// writes a steampipe_fixups.json manifest at manifestPath.
func SteampipeProcess(root, manifestPath string) error {
	_ = os.Remove(manifestPath)

	var emptyDirs []string
	var noWritePaths []string

	var walk func(cur string) error
	walk = func(cur string) error {
		entries, err := os.ReadDir(cur)
		if err != nil {
			return nil
		}
		subdirs, files := 0, 0
		for _, ent := range entries {
			child := filepath.Join(cur, ent.Name())
			st, err := os.Lstat(child)
			if err != nil {
				continue
			}
			if st.IsDir() {
				subdirs++
				if err := walk(child); err != nil {
					return err
				}
			} else {
				files++
				if (st.Mode().Perm() & 0o200) == 0 {
					noWritePaths = append(noWritePaths, canonicalizeRel(child, root))
				}
			}
		}
		if subdirs == 0 && files == 0 {
			emptyDirs = append(emptyDirs, canonicalizeRel(cur, root))
		}
		return nil
	}

	if err := walk(root); err != nil {
		return err
	}
	sort.Strings(emptyDirs)
	sort.Strings(noWritePaths)
	if emptyDirs == nil {
		emptyDirs = []string{}
	}
	if noWritePaths == nil {
		noWritePaths = []string{}
	}

	var rnd [4]byte
	_, _ = rand.Read(rnd[:])
	m := steampipeManifest{
		EmptyDirs:    emptyDirs,
		ID:           fmt.Sprintf("%d", binary.LittleEndian.Uint32(rnd[:])),
		NoWritePaths: noWritePaths,
	}
	raw, err := json.MarshalIndent(m, "", "    ")
	if err != nil {
		return err
	}
	raw = append(raw, '\n')
	return os.WriteFile(manifestPath, raw, 0o644)
}

// SteampipeRestore recreates empty directories and restores read-only permissions
// recorded in manifestPath relative to root.
func SteampipeRestore(root, manifestPath string) error {
	raw, err := os.ReadFile(manifestPath)
	if err != nil {
		return err
	}
	var m steampipeManifest
	if err := json.Unmarshal(raw, &m); err != nil {
		return err
	}
	for _, d := range m.EmptyDirs {
		if d == "" {
			continue
		}
		_ = os.MkdirAll(filepath.Join(root, filepath.FromSlash(d)), 0o755)
	}
	for _, rel := range m.NoWritePaths {
		if rel == "" {
			continue
		}
		full := filepath.Join(root, filepath.FromSlash(rel))
		if st, err := os.Lstat(full); err == nil {
			_ = os.Chmod(full, st.Mode().Perm()&^0o222)
		}
	}
	return nil
}
