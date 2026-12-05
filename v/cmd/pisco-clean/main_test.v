// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

module main

import os

fn test_collect_targets_finds_zig_cache_and_logs() {
	tmp := os.join_path(os.temp_dir(), 'pisco_clean_v_test_${os.getpid()}')
	os.mkdir_all(tmp) or { panic(err) }
	defer {
		os.rmdir_all(tmp) or {}
	}

	proj := os.join_path(tmp, 'Projects')
	home := os.join_path(tmp, 'home')
	cache_dir := os.join_path(proj, 'pisco', '.zig-cache')
	os.mkdir_all(cache_dir) or { panic(err) }
	os.mkdir_all(home) or { panic(err) }

	os.write_file(os.join_path(cache_dir, 'blob.o'), 'a'.repeat(4096)) or { panic(err) }
	os.write_file(os.join_path(home, 'steam-123.log'), 'b'.repeat(1024)) or { panic(err) }

	items := collect_targets(proj, home, false, false, false, false, false, false)
	mut found_cache := false
	mut found_log := false
	for it in items {
		if it.path == cache_dir && it.category == 'zig-cache' && it.bytes == 4096 {
			found_cache = true
		}
		if it.path == os.join_path(home, 'steam-123.log') && it.category == 'diag-logs'
			&& it.bytes == 1024 {
			found_log = true
		}
	}
	assert found_cache, 'expected zig-cache entry in ${items}'
	assert found_log, 'expected diag-logs entry in ${items}'
}

fn test_parse_args_and_human_bytes() {
	assert human_bytes(512) == '512 B'
	assert human_bytes(2048) == '2.0 KiB'
	assert human_bytes(3 * 1024 * 1024) == '3.0 MiB'
	assert human_bytes(2 * 1024 * 1024 * 1024) == '2.00 GiB'

	opts := parse_args(['--apply', '--projects-dir', '/tmp/proj', '--all-safe'], '/default') or {
		panic(err)
	}
	assert opts.apply
	assert opts.projects_dir == '/tmp/proj'
	assert opts.all_safe

	opts_eq := parse_args(['-projects-dir=/tmp/eq'], '/default') or { panic(err) }
	assert opts_eq.projects_dir == '/tmp/eq'
}

fn test_collect_targets_optional_flags_and_sort() {
	tmp := os.join_path(os.temp_dir(), 'pisco_clean_v_opts_${os.getpid()}')
	os.mkdir_all(tmp) or { panic(err) }
	defer {
		os.rmdir_all(tmp) or {}
	}

	proj := os.join_path(tmp, 'Projects')
	home := os.join_path(tmp, 'home')
	zig_out := os.join_path(proj, 'vodka', 'zig-out')
	v_cache := os.join_path(home, '.cache', 'v')
	steam_logs := os.join_path(home, '.local', 'share', 'Steam', 'logs')
	os.mkdir_all(zig_out) or { panic(err) }
	os.mkdir_all(v_cache) or { panic(err) }
	os.mkdir_all(steam_logs) or { panic(err) }

	os.write_file(os.join_path(zig_out, 'lib.so'), 'x'.repeat(2048)) or { panic(err) }
	os.write_file(os.join_path(v_cache, 'v.o'), 'y'.repeat(512)) or { panic(err) }
	big_log := os.join_path(steam_logs, 'console_log.txt')
	os.write_file(big_log, 'z'.repeat(10 * 1024 * 1024 + 10)) or { panic(err) }

	all_items := collect_targets(proj, home, true, false, false, true, true, false)
	mut items := []CleanItem{}
	for it in all_items {
		if it.category != 'tmp' {
			items << it
		}
	}
	assert items.len == 3
	// Sorted descending by bytes
	assert items[0].category == 'steam-logs' && items[0].truncate
	assert items[1].category == 'build-out' && !items[1].truncate
	assert items[2].category == 'v-cache' && !items[2].truncate

	os.truncate(big_log, 0) or { panic(err) }
	st := os.stat(big_log) or { panic(err) }
	assert st.size == 0
}
