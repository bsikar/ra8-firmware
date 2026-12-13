//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fuzz harness for the JOF atlas reader (`jof_parse` + `jof_read_tile`).

const std = @import("std");
const c = @import("c");

const k_fuzz_rta_max_input: usize = 1024 * 1024;
const k_fuzz_rta_cell: usize = 1024 * 1024;
const k_fuzz_rta_scratch: usize = 2 * 1024 * 1024;
const k_fuzz_rta_max_tiles: u32 = 64;

var s_cell: [k_fuzz_rta_cell]u8 = undefined;
var s_scratch: [k_fuzz_rta_scratch]u8 = undefined;
var s_backing: [k_fuzz_rta_max_input]u8 = undefined;
var s_store: c.jof_memstore_t = std.mem.zeroes(c.jof_memstore_t);

fn fuzzOne(_: void, smith: *std.testing.Smith) !void {
    const size = smith.slice(&s_backing);
    if (size == 0) return;

    s_store = .{
        .buf = &s_backing,
        .cap = size,
        .len = size,
    };
    var info = std.mem.zeroes(c.jof_info_t);
    if (c.jof_parse(c.jof_memstore_pread, &s_store, @intCast(size), &info) != c.k_ra8_ok) {
        return;
    }

    var decoded: u32 = 0;
    var ty: u16 = 0;
    while (ty < info.tile_rows and decoded < k_fuzz_rta_max_tiles) : (ty += 1) {
        var tx: u16 = 0;
        while (tx < info.tile_cols and decoded < k_fuzz_rta_max_tiles) : (tx += 1) {
            var w: u16 = 0;
            var h: u16 = 0;
            _ = c.jof_read_tile(
                c.jof_memstore_pread,
                &s_store,
                &info,
                tx,
                ty,
                &s_scratch,
                s_scratch.len,
                &s_cell,
                s_cell.len,
                &w,
                &h,
            );
            decoded += 1;
        }
    }
}

test "fuzz: jof reader parse and read_tile fail closed on arbitrary input" {
    try std.testing.fuzz({}, fuzzOne, .{});
}
