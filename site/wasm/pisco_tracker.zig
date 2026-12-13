// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Freestanding WebAssembly module for pisco.lol:
//   - Case-insensitive fuzzy compatibility search & scoring
//   - Zero-upload PISCO_LOG=1 / BITTERS_TRACE=1 log analyzer
//   - Interactive RGBA telemetry field renderer

const INPUT_CAP: usize = 131072;
const QUERY_CAP: usize = 512;
const RESULT_CAP: usize = 16;
const MAX_W: usize = 160;
const MAX_H: usize = 96;
const FRAME_CAP: usize = MAX_W * MAX_H * 4;

var input_buf: [INPUT_CAP]u8 = @splat(0);
var query_buf: [QUERY_CAP]u8 = @splat(0);
var result_buf: [RESULT_CAP]u32 = @splat(0);
var frame_buf: [FRAME_CAP]u8 = @splat(0);

export fn get_input_ptr() [*]u8 {
    return &input_buf;
}

export fn get_input_cap() u32 {
    return @intCast(INPUT_CAP);
}

export fn get_query_ptr() [*]u8 {
    return &query_buf;
}

export fn get_query_cap() u32 {
    return @intCast(QUERY_CAP);
}

export fn get_result_ptr() [*]u32 {
    return &result_buf;
}

export fn get_frame_ptr() [*]u8 {
    return &frame_buf;
}

inline fn toLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn containsFold(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > haystack.len) return false;
    var i: usize = 0;
    const limit = haystack.len - needle.len;
    while (i <= limit) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (toLower(haystack[i + j]) != toLower(needle[j])) break;
        }
        if (j == needle.len) return true;
    }
    return false;
}

fn findIndexFold(haystack: []const u8, needle: []const u8) ?usize {
    if (needle.len == 0) return 0;
    if (needle.len > haystack.len) return null;
    var i: usize = 0;
    const limit = haystack.len - needle.len;
    while (i <= limit) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (toLower(haystack[i + j]) != toLower(needle[j])) break;
        }
        if (j == needle.len) return i;
    }
    return null;
}

fn parseFrameAfter(line: []const u8, marker: []const u8) u32 {
    const pos = findIndexFold(line, marker) orelse return 0;
    var idx = pos + marker.len;
    var val: u32 = 0;
    var seen = false;
    while (idx < line.len) : (idx += 1) {
        const c = line[idx];
        if (c >= '0' and c <= '9') {
            seen = true;
            const digit: u32 = @intCast(c - '0');
            if (val <= 400_000_000) {
                val = val * 10 + digit;
            }
        } else if (seen) {
            break;
        }
    }
    return val;
}

/// Scores how well `input_buf[0..text_len]` matches `query_buf[0..query_len]`.
/// Returns -1 on non-match or a positive score up to ~1200.
export fn score_match(query_len_raw: u32, text_len_raw: u32) i32 {
    const qlen: usize = @min(@as(usize, query_len_raw), QUERY_CAP);
    const tlen: usize = @min(@as(usize, text_len_raw), INPUT_CAP);
    if (qlen == 0) return 1;
    if (tlen == 0) return -1;

    const q = query_buf[0..qlen];
    const t = input_buf[0..tlen];

    if (qlen == tlen and containsFold(t, q)) {
        return 1200;
    }

    if (findIndexFold(t, q)) |idx| {
        const pos_bonus: i32 = if (idx == 0) 350 else @max(0, 180 - @as(i32, @intCast(@min(idx, 180))));
        return 500 + pos_bonus;
    }

    // Ordered subsequence fuzzy match
    var qi: usize = 0;
    var ti: usize = 0;
    var first_hit: usize = 0;
    var last_hit: usize = 0;
    var streak: i32 = 0;
    var bonus: i32 = 0;

    while (ti < tlen and qi < qlen) : (ti += 1) {
        if (toLower(t[ti]) == toLower(q[qi])) {
            if (qi == 0) first_hit = ti;
            if (qi > 0 and ti == last_hit + 1) {
                streak += 1;
                bonus += 18 * streak;
            } else {
                streak = 0;
            }
            if (ti == 0 or t[ti - 1] == ' ' or t[ti - 1] == '-' or t[ti - 1] == '_') {
                bonus += 28;
            }
            last_hit = ti;
            qi += 1;
        }
    }

    if (qi < qlen) return -1;

    const span: i32 = @intCast(last_hit - first_hit + 1);
    const compactness: i32 = @max(0, 160 - span);
    return 100 + compactness + bonus;
}

/// Scans `input_buf[0..log_len]` line-by-line and populates `result_buf`.
export fn analyze_log(log_len_raw: u32) u32 {
    for (&result_buf) |*slot| {
        slot.* = 0;
    }

    const len: usize = @min(@as(usize, log_len_raw), INPUT_CAP);
    if (len == 0) return 0;

    const data = input_buf[0..len];
    var lines: u32 = 0;
    var errors: u32 = 0;
    var stubs: u32 = 0;
    var bitters_hits: u32 = 0;
    var shochu_hits: u32 = 0;
    var audio_hits: u32 = 0;
    var engine_mask: u32 = 0;
    var max_frame: u32 = 0;

    var start: usize = 0;
    while (start < len) {
        var end = start;
        while (end < len and data[end] != '\n') : (end += 1) {}
        const line = data[start..end];
        lines += 1;

        if (containsFold(line, "shochu-seh: unhandled") or
            containsFold(line, "segmentation fault") or
            containsFold(line, "panic:") or
            containsFold(line, "fatal") or
            containsFold(line, "err:") or
            containsFold(line, "error:") or
            containsFold(line, "rendertexture.create failed") or
            containsFold(line, "getaddrinfo() thread failed"))
        {
            errors += 1;
        }

        if (containsFold(line, "fixme:") or
            containsFold(line, "notimplementedexception") or
            containsFold(line, "unimplemented") or
            containsFold(line, "stub"))
        {
            stubs += 1;
        }

        if (containsFold(line, "bitters") or
            containsFold(line, "vkcreateswapchain") or
            containsFold(line, "spir-v") or
            containsFold(line, "dxgi") or
            containsFold(line, "radv"))
        {
            bitters_hits += 1;
        }

        if (containsFold(line, "shochu") or
            containsFold(line, "swapbuffers") or
            containsFold(line, "createwglcontext") or
            containsFold(line, "ntdll"))
        {
            shochu_hits += 1;
        }

        if (containsFold(line, "wasapi") or
            containsFold(line, "tonic") or
            containsFold(line, "sapi") or
            containsFold(line, "pipewire") or
            containsFold(line, "alsa") or
            containsFold(line, "xaudio"))
        {
            audio_hits += 1;
        }

        if (containsFold(line, "unity") or containsFold(line, "il2cpp")) engine_mask |= (1 << 0);
        if (containsFold(line, "unreal") or containsFold(line, "fsd-win64") or containsFold(line, "ue4") or containsFold(line, "ue5")) engine_mask |= (1 << 1);
        if (containsFold(line, "love2d") or containsFold(line, "luajit") or containsFold(line, "createwglcontext")) engine_mask |= (1 << 2);
        if (containsFold(line, "d3d11")) engine_mask |= (1 << 3);
        if (containsFold(line, "d3d12")) engine_mask |= (1 << 4);
        if (containsFold(line, "opengl") or containsFold(line, "shochu-gl")) engine_mask |= (1 << 5);
        if (containsFold(line, "d3d9")) engine_mask |= (1 << 6);

        const f1 = parseFrameAfter(line, "bitters-present-gpu #");
        if (f1 > max_frame) max_frame = f1;
        const f2 = parseFrameAfter(line, "swapbuffers #");
        if (f2 > max_frame) max_frame = f2;

        start = if (end < len) end + 1 else len;
    }

    var health: u32 = 1;
    if (errors > 0) {
        health = 3;
    } else if (stubs > 0) {
        health = 2;
    }

    result_buf[0] = lines;
    result_buf[1] = errors;
    result_buf[2] = stubs;
    result_buf[3] = bitters_hits;
    result_buf[4] = shochu_hits;
    result_buf[5] = audio_hits;
    result_buf[6] = engine_mask;
    result_buf[7] = max_frame;
    result_buf[8] = health;
    return lines;
}

inline fn fastSin(x: f32) f32 {
    const two_pi: f32 = 6.283185307;
    const pi: f32 = 3.141592653;
    var v = x - @floor(x / two_pi) * two_pi;
    if (v > pi) v -= two_pi;
    const b: f32 = 4.0 / pi;
    const c: f32 = -4.0 / (pi * pi);
    const y = b * v + c * v * @abs(v);
    return 0.225 * (y * @abs(y) - y) + y;
}

/// Renders an interactive telemetry field into `frame_buf` (`w <= 160`, `h <= 96`).
/// `mx`, `my`, `px`, `py` are normalized [0, 1] coordinates.
export fn render_field(
    w_raw: u32,
    h_raw: u32,
    time_s: f32,
    mx: f32,
    my: f32,
    px: f32,
    py: f32,
    pulse_age: f32,
    dark_mode: u32,
) void {
    const w: usize = @min(@as(usize, w_raw), MAX_W);
    const h: usize = @min(@as(usize, h_raw), MAX_H);
    if (w == 0 or h == 0) return;

    const fw: f32 = @floatFromInt(w);
    const fh: f32 = @floatFromInt(h);
    const aspect: f32 = fw / fh;

    var y: usize = 0;
    while (y < h) : (y += 1) {
        const ny: f32 = (@as(f32, @floatFromInt(y)) + 0.5) / fh;
        var x: usize = 0;
        while (x < w) : (x += 1) {
            const nx: f32 = (@as(f32, @floatFromInt(x)) + 0.5) / fw;

            const dx = (nx - mx) * aspect;
            const dy = ny - my;
            const dist2 = dx * dx + dy * dy;
            const cursor_glow = 0.085 / (dist2 + 0.06);

            const wave1 = fastSin(nx * 9.0 + time_s * 0.85 + fastSin(ny * 5.0 - time_s * 0.45));
            const wave2 = fastSin((nx * aspect - ny) * 11.0 - time_s * 0.65);
            const lattice = (wave1 + wave2) * 0.25 + 0.5;

            var pulse_ring: f32 = 0.0;
            if (pulse_age >= 0.0 and pulse_age < 1.8) {
                const pdx = (nx - px) * aspect;
                const pdy = ny - py;
                const pdist = @sqrt(pdx * pdx + pdy * pdy);
                const radius = pulse_age * 0.95;
                const band = @abs(pdist - radius);
                if (band < 0.14) {
                    const fade = 1.0 - (pulse_age / 1.8);
                    pulse_ring = (1.0 - band / 0.14) * fade * 0.95;
                }
            }

            const energy = @min(1.0, lattice * 0.28 + cursor_glow * 0.34 + pulse_ring * 0.72);
            const idx = (y * w + x) * 4;

            if (dark_mode != 0) {
                const r_f = 9.0 + energy * 86.0 + pulse_ring * 44.0;
                const g_f = 10.0 + energy * 84.0 + cursor_glow * 26.0;
                const b_f = 18.0 + energy * 195.0 + pulse_ring * 40.0;
                frame_buf[idx + 0] = @intFromFloat(@min(255.0, r_f));
                frame_buf[idx + 1] = @intFromFloat(@min(255.0, g_f));
                frame_buf[idx + 2] = @intFromFloat(@min(255.0, b_f));
                frame_buf[idx + 3] = 255;
            } else {
                const r_f = 246.0 - energy * 34.0;
                const g_f = 247.0 - energy * 32.0;
                const b_f = 252.0 - energy * 8.0;
                frame_buf[idx + 0] = @intFromFloat(@max(0.0, r_f));
                frame_buf[idx + 1] = @intFromFloat(@max(0.0, g_f));
                frame_buf[idx + 2] = @intFromFloat(@max(0.0, b_f));
                frame_buf[idx + 3] = 255;
            }
        }
    }
}
