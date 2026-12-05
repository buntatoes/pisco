// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Safe disk usage auditor and cleanup utility for the Pisco / Vodka / Bitters stack.
//
// Defaults to --dry-run (read-only audit). Pass --apply to delete selected
// regenerable caches, temp artifacts, and stale logs. Never touches git source
// files, Steam game installs, user saves, or deployed compatibility tools.

module main

import os

struct CleanItem {
	category string
	path     string
	bytes    i64
	truncate bool // true = truncate in place (e.g. active Steam log) instead of remove
}

struct CleanOptions {
mut:
	apply                 bool
	projects_dir          string
	include_build_outputs bool
	include_zig_global    bool
	include_go_cache      bool
	include_v_cache       bool
	include_steam_logs    bool
	include_legacy_py     bool
	all_safe              bool
	show_help             bool
}

fn dir_size(path string) i64 {
	st := os.lstat(path) or { return 0 }
	if st.get_filetype() != .directory {
		return i64(st.size)
	}
	mut total := i64(0)
	entries := os.ls(path) or { return 0 }
	for name in entries {
		child := os.join_path(path, name)
		cst := os.lstat(child) or { continue }
		ft := cst.get_filetype()
		if ft == .directory {
			total += dir_size(child)
		} else if ft == .regular {
			total += i64(cst.size)
		}
	}
	return total
}

fn human_bytes(b i64) string {
	kb := i64(1024)
	mb := 1024 * kb
	gb := 1024 * mb
	if b >= gb {
		val := f64(b) / f64(gb)
		return '${val:.2f} GiB'
	}
	if b >= mb {
		val := f64(b) / f64(mb)
		return '${val:.1f} MiB'
	}
	if b >= kb {
		val := f64(b) / f64(kb)
		return '${val:.1f} KiB'
	}
	return '${b} B'
}

struct Collector {
mut:
	items []CleanItem
	seen  map[string]bool
}

fn (mut c Collector) add(cat string, raw_path string, trunc bool) {
	p := os.norm_path(raw_path)
	if p in c.seen {
		return
	}
	st := os.lstat(p) or { return }
	sz := dir_size(p)
	if sz == 0 && st.get_filetype() != .directory {
		return
	}
	c.seen[p] = true
	c.items << CleanItem{
		category: cat
		path:     p
		bytes:    sz
		truncate: trunc
	}
}

fn collect_targets(projects_dir string, home_dir string, include_build_outputs bool, include_zig_global bool, include_go_cache bool, include_v_cache bool, include_steam_logs bool, include_legacy_py bool) []CleanItem {
	mut c := Collector{}

	// 1. Pisco / Vodka / Bitters temp artifacts in /tmp
	tmp_globs := [
		'/tmp/pisco-*',
		'/tmp/pisco_*',
		'/tmp/vodka-*',
		'/tmp/vodka_*',
		'/tmp/bitters-*',
		'/tmp/bitters_*',
		'/tmp/pisco_test_*',
	]
	for g in tmp_globs {
		matches := os.glob(g) or { continue }
		for m in matches {
			c.add('tmp', m, false)
		}
	}

	// 2. Per-repo regenerable Zig caches (.zig-cache) and optional build outputs
	repo_names := ['pisco', 'vodka', 'bitters', 'tonic', 'coupe', 'potato', 'tumbler']
	for repo in repo_names {
		rdir := os.join_path(projects_dir, repo)
		if !os.is_dir(rdir) {
			continue
		}

		mut cache_cands := [os.join_path(rdir, '.zig-cache')]
		if entries := os.ls(rdir) {
			for ent in entries {
				if ent.starts_with('.') {
					continue
				}
				sub := os.join_path(rdir, ent)
				if os.is_dir(sub) {
					cache_cands << os.join_path(sub, '.zig-cache')
				}
			}
		}
		for cand in cache_cands {
			c.add('zig-cache', cand, false)
		}

		if include_build_outputs {
			mut out_cands := [
				os.join_path(rdir, 'zig-out'),
				os.join_path(rdir, 'obj'),
				os.join_path(rdir, 'dist'),
			]
			if entries := os.ls(rdir) {
				for ent in entries {
					if ent.starts_with('.') {
						continue
					}
					sub := os.join_path(rdir, ent)
					if os.is_dir(sub) {
						out_cands << os.join_path(sub, 'zig-out')
					}
				}
			}
			for o in out_cands {
				c.add('build-out', o, false)
			}
			rel_matches := os.glob(os.join_path(rdir, 'build', 'release-*')) or { []string{} }
			for rm in rel_matches {
				c.add('build-out', rm, false)
			}
		}
	}

	// 3. Stale diagnostic logs in $HOME (steam-*.log, *.gc.log)
	for pat in ['steam-*.log', '*.gc.log'] {
		matches := os.glob(os.join_path(home_dir, pat)) or { continue }
		for m in matches {
			c.add('diag-logs', m, false)
		}
	}

	// 4. Optional legacy Python regression script replaced by pisco-regress
	if include_legacy_py {
		c.add('legacy-script', os.join_path(projects_dir, 'check_pisco_regressions.py'), false)
	}

	// 5. Optional global Zig compiler cache (~/.cache/zig)
	if include_zig_global {
		c.add('zig-global', os.join_path(home_dir, '.cache', 'zig'), false)
	}

	// 6. Optional global Go build cache (~/.cache/go-build)
	if include_go_cache {
		c.add('go-cache', os.join_path(home_dir, '.cache', 'go-build'), false)
	}

	// 7. Optional global V build cache (~/.cache/v)
	if include_v_cache {
		c.add('v-cache', os.join_path(home_dir, '.cache', 'v'), false)
	}

	// 8. Optional oversized Steam console logs (> 10 MiB)
	if include_steam_logs {
		log_dir := os.join_path(home_dir, '.local', 'share', 'Steam', 'logs')
		if entries := os.ls(log_dir) {
			for ent in entries {
				p := os.join_path(log_dir, ent)
				st := os.stat(p) or { continue }
				if st.get_filetype() == .directory {
					continue
				}
				if i64(st.size) > 10 * 1024 * 1024 {
					c.add('steam-logs', p, true)
				}
			}
		}
	}

	c.items.sort_with_compare(fn (a &CleanItem, b &CleanItem) int {
		if a.bytes != b.bytes {
			return if a.bytes > b.bytes { -1 } else { 1 }
		}
		if a.path < b.path {
			return -1
		}
		if a.path > b.path {
			return 1
		}
		return 0
	})
	return c.items
}

fn pad_right(s string, width int) string {
	if s.len >= width {
		return s
	}
	return s + ' '.repeat(width - s.len)
}

fn pad_left(s string, width int) string {
	if s.len >= width {
		return s
	}
	return ' '.repeat(width - s.len) + s
}

fn print_usage() {
	eprintln('Usage of pisco-clean:')
	eprintln('  --all-safe                  Enable all safe regenerable caches (build outputs, global zig/go/v caches, oversized steam logs)')
	eprintln('  --apply                     Actually delete/truncate selected items (default is dry-run)')
	eprintln('  --include-build-outputs     Also clean repo zig-out/, obj/, and dist/ directories')
	eprintln('  --include-go-cache          Also clean ~/.cache/go-build')
	eprintln('  --include-legacy-py         Remove superseded check_pisco_regressions.py script')
	eprintln('  --include-steam-logs        Truncate Steam logs larger than 10 MiB')
	eprintln('  --include-v-cache           Also clean ~/.cache/v')
	eprintln('  --include-zig-global-cache  Also clean ~/.cache/zig')
	eprintln('  --projects-dir string       Parent directory containing Pisco stack repos')
}

fn parse_args(args []string, default_projects string) !CleanOptions {
	mut opts := CleanOptions{
		projects_dir: default_projects
	}
	mut i := 0
	for i < args.len {
		raw := args[i]
		if raw == '-h' || raw == '--help' {
			opts.show_help = true
			return opts
		}
		if !raw.starts_with('-') || raw == '-' {
			i++
			continue
		}
		trimmed := if raw.starts_with('--') { raw[2..] } else { raw[1..] }
		mut name := trimmed
		mut has_val := false
		mut val := ''
		if eq_idx := trimmed.index('=') {
			name = trimmed[..eq_idx]
			val = trimmed[eq_idx + 1..]
			has_val = true
		}

		match name {
			'apply' {
				opts.apply = if has_val { val == 'true' || val == '1' } else { true }
			}
			'include-build-outputs' {
				opts.include_build_outputs = if has_val { val == 'true' || val == '1' } else { true }
			}
			'include-zig-global-cache' {
				opts.include_zig_global = if has_val { val == 'true' || val == '1' } else { true }
			}
			'include-go-cache' {
				opts.include_go_cache = if has_val { val == 'true' || val == '1' } else { true }
			}
			'include-v-cache' {
				opts.include_v_cache = if has_val { val == 'true' || val == '1' } else { true }
			}
			'include-steam-logs' {
				opts.include_steam_logs = if has_val { val == 'true' || val == '1' } else { true }
			}
			'include-legacy-py' {
				opts.include_legacy_py = if has_val { val == 'true' || val == '1' } else { true }
			}
			'all-safe' {
				opts.all_safe = if has_val { val == 'true' || val == '1' } else { true }
			}
			'projects-dir' {
				if has_val {
					opts.projects_dir = val
				} else {
					if i + 1 >= args.len {
						return error('flag needs an argument: -${name}')
					}
					i++
					opts.projects_dir = args[i]
				}
			}
			else {
				return error('flag provided but not defined: -${name}')
			}
		}
		i++
	}
	return opts
}

fn remove_target(path string) ! {
	st := os.lstat(path) or { return }
	if st.get_filetype() == .directory {
		os.rmdir_all(path)!
	} else {
		os.rm(path)!
	}
}

fn main() {
	home := os.home_dir()
	default_projects := os.join_path(home, 'Projects')
	mut opts := parse_args(os.args[1..], default_projects) or {
		eprintln(err.msg())
		print_usage()
		exit(2)
	}
	if opts.show_help {
		print_usage()
		return
	}

	if opts.all_safe {
		opts.include_build_outputs = true
		opts.include_zig_global = true
		opts.include_go_cache = true
		opts.include_v_cache = true
		opts.include_steam_logs = true
	}

	items := collect_targets(
		opts.projects_dir,
		home,
		opts.include_build_outputs,
		opts.include_zig_global,
		opts.include_go_cache,
		opts.include_v_cache,
		opts.include_steam_logs,
		opts.include_legacy_py,
	)

	mode := if opts.apply { 'APPLY' } else { 'DRY-RUN' }
	println('pisco-clean [${mode}]')
	if items.len == 0 {
		println('Nothing to clean.')
		return
	}

	mut total_bytes := i64(0)
	mut by_cat := map[string]i64{}
	for it in items {
		total_bytes += it.bytes
		by_cat[it.category] = by_cat[it.category] + it.bytes
		action := if it.truncate { 'TRUNC ' } else { 'REMOVE' }
		if opts.apply {
			if it.truncate {
				os.truncate(it.path, 0) or {
					println('  [ERR ] ${pad_right(it.category, 12)} ${pad_left(human_bytes(it.bytes), 10)}  ${it.path} (${err})')
					continue
				}
			} else {
				remove_target(it.path) or {
					println('  [ERR ] ${pad_right(it.category, 12)} ${pad_left(human_bytes(it.bytes), 10)}  ${it.path} (${err})')
					continue
				}
			}
		}
		println('  [${action}] ${pad_right(it.category, 12)} ${pad_left(human_bytes(it.bytes), 10)}  ${it.path}')
	}

	println('\nBreakdown by category:')
	mut cats := by_cat.keys()
	cats.sort()
	for c in cats {
		println('  ${pad_right(c, 14)} ${pad_left(human_bytes(by_cat[c]), 10)}')
	}
	if opts.apply {
		println('\nReclaimed: ${human_bytes(total_bytes)} across ${items.len} items.')
	} else {
		println('\nReclaimable: ${human_bytes(total_bytes)} across ${items.len} items. Re-run with --apply to clean.')
	}
}
