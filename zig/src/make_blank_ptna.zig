// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Native Zig Proton Audio (.ptna) Opus stream generator matching RFC 7845 Section 5.1.

const std = @import("std");

const OpusEncoder = opaque {};
const OPUS_APPLICATION_AUDIO: c_int = 2049;

extern "opus" fn opus_encoder_create(fs: i32, channels: c_int, application: c_int, err: *c_int) ?*OpusEncoder;
extern "opus" fn opus_encode_float(st: *OpusEncoder, pcm: [*]const f32, frame_size: c_int, data: [*]u8, max_data_bytes: i32) i32;
extern "opus" fn opus_encoder_destroy(st: *OpusEncoder) void;

const O_WRONLY: c_int = 1;
const O_CREAT: c_int = 0o100;
const O_TRUNC: c_int = 0o1000;

extern "c" fn open(pathname: [*:0]const u8, flags: c_int, ...) c_int;
extern "c" fn write(fd: c_int, buf: [*]const u8, count: usize) isize;
extern "c" fn close(fd: c_int) c_int;
extern "c" fn unlink(pathname: [*:0]const u8) c_int;
extern "c" fn printf(fmt: [*:0]const u8, ...) c_int;
extern "c" fn fprintf(stream: *anyopaque, fmt: [*:0]const u8, ...) c_int;
extern "c" var stderr: *anyopaque;

const SAMPLERATE: usize = 48000;
const CHANNELS: usize = 1;
const AUDIBLE_HZ: f32 = 400.0;

const FRAME_2p5MS: usize = 0;
const FRAME_10MS: usize = 2;
const FRAME_60MS: usize = 5;
const SAMPLE_LENGTH: usize = FRAME_10MS;

const frame_sizes = [_]usize{
    SAMPLERATE * 25 / 10000, // 2.5ms = 120
    SAMPLERATE * 5 / 1000, // 5ms = 240
    SAMPLERATE * 10 / 1000, // 10ms = 480
    SAMPLERATE * 20 / 1000, // 20ms = 960
    SAMPLERATE * 40 / 1000, // 40ms = 1920
    SAMPLERATE * 60 / 1000, // 60ms = 2880
};

const FLAG_HEADER: u32 = 0x10000000;
const AUDIOCONV_PADDING_LENGTH_SHIFT: u5 = 12;

fn completeWrite(fd: c_int, buf: []const u8) bool {
    var written: usize = 0;
    while (written < buf.len) {
        const ret = write(fd, buf[written..].ptr, buf.len - written);
        if (ret < 0) return false;
        written += @intCast(ret);
    }
    return true;
}

fn dumpHeader(outfile: c_int) bool {
    // Packed RFC 7845 OpusHead (19 bytes)
    var header: [19]u8 = undefined;
    @memcpy(header[0..8], "OpusHead");
    header[8] = 1; // version
    header[9] = @intCast(CHANNELS);
    std.mem.writeInt(u16, header[10..12], 0, .little); // preskip
    std.mem.writeInt(u32, header[12..16], @intCast(SAMPLERATE), .little);
    std.mem.writeInt(u16, header[16..18], 0, .little); // output_gain
    header[18] = 0; // mapping_family

    var sz_bytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &sz_bytes, @as(u32, header.len) | FLAG_HEADER, .little);

    if (!completeWrite(outfile, &sz_bytes)) {
        _ = fprintf(stderr, "fatal: error writing opus header header!!!\n");
        return false;
    }
    if (!completeWrite(outfile, &header)) {
        _ = fprintf(stderr, "fatal: error writing opus header!!!\n");
        return false;
    }
    return true;
}

fn dumpHz(hz: f32, samples: usize, encoder: *OpusEncoder, outfile: c_int) bool {
    var vals: [CHANNELS * frame_sizes[FRAME_60MS]]f32 = undefined;
    var packet: [4000]u8 = undefined;
    var theta: f32 = 0.0;
    var i: usize = 0;
    var tot: usize = 0;

    _ = printf("dumping %zu samples at %f hz\n", samples, @as(f64, hz));

    while (i < samples) {
        var frame_size: ?usize = null;
        var j: usize = frame_sizes.len;
        while (j > 0) {
            j -= 1;
            if (samples - i >= frame_sizes[j]) {
                frame_size = frame_sizes[j];
                break;
            }
        }

        const fs: usize = frame_size orelse frame_sizes[FRAME_2p5MS];
        const padding: usize = if (frame_size == null) fs - (samples - i) else 0;

        const two_pi: f32 = 2.0 * std.math.pi;
        for (0..(fs - padding)) |sample_idx| {
            const val = @sin(theta);
            for (0..CHANNELS) |c| {
                vals[sample_idx * CHANNELS + c] = val;
            }
            theta += hz * two_pi / @as(f32, @floatFromInt(SAMPLERATE));
            while (theta >= two_pi) theta -= two_pi;
        }

        if (padding > 0) {
            @memset(vals[(fs - padding) * CHANNELS .. fs * CHANNELS], 0.0);
        }

        const written = opus_encode_float(encoder, &vals, @intCast(fs), &packet, @intCast(packet.len));
        if (written < 0) {
            _ = fprintf(stderr, "fatal: opus_encode failed!!!\n");
            return false;
        }

        const written_u32: u32 = @intCast(written);
        const pkt_header: u32 = written_u32 | (@as(u32, @intCast(padding)) << AUDIOCONV_PADDING_LENGTH_SHIFT);
        var hdr_bytes: [4]u8 = undefined;
        std.mem.writeInt(u32, &hdr_bytes, pkt_header, .little);

        _ = printf("encoded %zu samples (%zu are padding) to %u bytes\n", fs, padding, written_u32);
        if (!completeWrite(outfile, &hdr_bytes)) {
            _ = fprintf(stderr, "fatal: error writing packet header!!!\n");
            return false;
        }
        if (!completeWrite(outfile, packet[0..written_u32])) {
            _ = fprintf(stderr, "fatal: error writing packet contents!!!\n");
            return false;
        }

        tot += written_u32 + 4;
        i += fs;
    }

    _ = printf("done dumping, %zu bytes\n", tot);
    return true;
}

fn printUsage(name: []const u8) void {
    var buf: [512]u8 = undefined;
    const s = std.fmt.bufPrintSentinel(&buf,
        \\usage:
        \\    {s} [--help|-h] [--audible] <outfile>
        \\
        \\    --audible    Generate an audible sound clip instead of silence.
        \\    --help -h    Print this help message.
        \\
    , .{name}, 0) catch return;
    _ = fprintf(stderr, "%s\n", s.ptr);
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);
    const prog = if (args.len > 0) args[0] else "make_blank_ptna";

    var audible = false;
    var outfile_name: ?[]const u8 = null;

    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
            printUsage(prog);
            return 0;
        } else if (std.mem.eql(u8, arg, "--audible")) {
            audible = true;
        } else if (outfile_name != null) {
            _ = fprintf(stderr, "error: too many arguments.\n\n");
            printUsage(prog);
            return 1;
        } else {
            outfile_name = arg;
        }
    }

    const out_path = outfile_name orelse {
        _ = fprintf(stderr, "error: missing filename.\n\n");
        printUsage(prog);
        return 1;
    };

    var err: c_int = 0;
    const encoder = opus_encoder_create(@intCast(SAMPLERATE), @intCast(CHANNELS), OPUS_APPLICATION_AUDIO, &err) orelse {
        _ = fprintf(stderr, "couldn't create opus encoder, err: 0x%x\n", err);
        return 1;
    };
    defer opus_encoder_destroy(encoder);

    const out_z = try allocator.dupeSentinel(u8, out_path, 0);
    const outfile = open(out_z.ptr, O_CREAT | O_WRONLY | O_TRUNC, @as(c_uint, 0o644));
    if (outfile < 0) {
        _ = fprintf(stderr, "couldn't open file \"%s\"\n", out_z.ptr);
        return 1;
    }

    if (!dumpHeader(outfile) or !dumpHz(if (audible) AUDIBLE_HZ else 0.0, frame_sizes[SAMPLE_LENGTH], encoder, outfile)) {
        _ = close(outfile);
        _ = unlink(out_z.ptr);
        return 1;
    }

    _ = close(outfile);
    return 0;
}
