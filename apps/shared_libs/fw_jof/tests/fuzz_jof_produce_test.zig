//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fuzz harness for the import-time transcode producer (`jof_produce`).

const std = @import("std");
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;

const k_fuzz_ta_max_input: usize = 1024 * 1024;
const k_fuzz_ta_max_dim: u16 = 1024;
const k_fuzz_ta_tile: u16 = 128;
const k_fuzz_ta_work: usize = 4 * 1024 * 1024;
const k_fuzz_ta_store: usize = 8 * 1024 * 1024;

const FuzzPull = struct {
    d: [*]const u8,
    n: usize,
    pos: usize,
};

var s_work: [k_fuzz_ta_work]u8 align(16) = undefined;
var s_store_buf: [k_fuzz_ta_store]u8 = undefined;
var s_input: [k_fuzz_ta_max_input]u8 = undefined;
var s_pull: FuzzPull = .{ .d = &s_input, .n = 0, .pos = 0 };
var s_store: jt.jof_memstore_t = std.mem.zeroes(jt.jof_memstore_t);

fn fuzzPull(ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) jt.ra8_err_t {
    const p: *FuzzPull = @ptrCast(@alignCast(ctx.?));
    const left: usize = p.n - p.pos;
    const take: usize = @min(cap, left);
    if (take > 0) {
        @memcpy(buf.?[0..take], p.d[p.pos..][0..take]);
    }
    p.pos += take;
    got.?.* = take;
    return jt.k_ra8_ok;
}

fn fuzzOne(_: void, smith: *std.testing.Smith) !void {
    const size = smith.slice(&s_input);
    if (size == 0) return;

    s_pull = .{ .d = &s_input, .n = size, .pos = 0 };
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const codec: u8 = s_input[0] & 0x01;
    const cfg = jt.jof_produce_cfg_t{
        .pull = fuzzPull,
        .pull_ctx = &s_pull,
        .sink = ja.jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = k_fuzz_ta_tile,
        .tile_h = k_fuzz_ta_tile,
        .codec = codec,
        .max_width = k_fuzz_ta_max_dim,
        .max_height = k_fuzz_ta_max_dim,
        .work = &s_work,
        .work_cap = s_work.len,
    };
    var info = std.mem.zeroes(jt.jof_info_t);
    _ = ja.jof_produce(&cfg, &info);
}

test "fuzz: jof_produce fails closed on arbitrary image input" {
    try std.testing.fuzz({}, fuzzOne, .{});
}
