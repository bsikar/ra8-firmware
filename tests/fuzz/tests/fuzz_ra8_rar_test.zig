// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_rar.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 1 << 20;
const max_blocks: u32 = 4096;
const name_cap: usize = 512;

const FzSrc = struct {
    data: []const u8,
};

fn fzRead(ctx: ?*anyopaque, off: u64, dst: ?*anyopaque, len: usize) callconv(.c) usize {
    const s: *const FzSrc = @ptrCast(@alignCast(ctx.?));
    if (off >= s.data.len) return 0;
    const avail = @as(u64, s.data.len) - off;
    const n: usize = @min(len, @as(usize, @intCast(avail)));
    const dst_bytes: [*]u8 = @ptrCast(dst.?);
    const off_usize: usize = @intCast(off);
    @memcpy(dst_bytes[0..n], s.data[off_usize..][0..n]);
    return n;
}

var s_in_buf: [max_input]u8 = undefined;
var s_state: c.fw_rar5_state_t = .{};
var s_out: [1 << 16]u8 = undefined;
var s_name: [name_cap]u8 = undefined;

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    var src: FzSrc = .{ .data = data };
    var rar: c.fw_rar_t = .{};
    if (c.fw_rar_open(&rar, fzRead, &src, @intCast(data.len)) != c.k_ra8_ok) return;

    var off: u64 = rar.first_off;
    var n: u32 = 0;
    while (n < max_blocks) : (n += 1) {
        if (off >= rar.size) break;
        var ent: c.fw_rar_entry_t = .{};
        if (c.fw_rar_next(&rar, off, &s_name, @intCast(s_name.len), &ent) != c.k_ra8_ok) break;
        if (ent.is_file != 0 and ent.is_dir == 0 and ent.unp_size <= s_out.len) {
            var got: usize = 0;
            _ = c.fw_rar_extract(&rar, &ent, &s_out, s_out.len, &s_state, &got);
        }
        if (ent.next_off <= off) break;
        off = ent.next_off;
    }
}

const seed_rar4 = [_]u8{ 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00, 0x00 };
const seed_rar5 = [_]u8{ 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00, 0x00, 0x00 };
const corpus = [_][]const u8{ &seed_rar4, &seed_rar5 };

test "rar parser handles RAR4/RAR5 headers safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: rar4/rar5 archive parser" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
