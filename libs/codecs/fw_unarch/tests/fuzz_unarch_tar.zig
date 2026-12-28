//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fuzz test for the clean-room streaming tar walker (`fuzz_unarch_tar.c`).

const std = @import("std");
const fw_core = @import("fw_core");
const unarch = @import("fw_unarch");
const ua = unarch.c_abi;

const unarch_tar_u_20: u5 = 20;
const cap_val: usize = @as(usize, 1) << unarch_tar_u_20;
const unarch_tar_n_4096: u32 = 4096;
const unarch_tar_name_cap: u16 = 512;
const unarch_tar_out_cap: usize = 65536;

var s_input: [cap_val]u8 = undefined;
var s_out: [unarch_tar_out_cap]u8 = undefined;
var s_name: [unarch_tar_name_cap]u8 = undefined;

fn fuzzOne(_: void, smith: *std.testing.Smith) !void {
    const size: usize = smith.slice(&s_input);
    if (size == 0 or size > cap_val) return;
    var mem: unarch.Mem = .{
        .base = &s_input,
        .len = size,
    };
    var t: unarch.Tar = .{};
    if (ua.unarch_tar_open(&t, ua.unarch_mem_read, &mem, @intCast(size), null) != fw_core.err.k_ra8_ok) {
        return;
    }
    var off: u64 = 0;
    var walk = true;
    var n: u32 = 0;
    while (n < unarch_tar_n_4096 and walk) : (n += 1) {
        var ent: unarch.TarEntry = .{};
        if (ua.unarch_tar_next(&t, off, &s_name, @intCast(s_name.len), &ent) != fw_core.err.k_ra8_ok) {
            walk = false;
        } else {
            if (ent.is_file != 0 and ent.size <= s_out.len) {
                var got: usize = 0;
                _ = ua.unarch_tar_read(&t, &ent, &s_out, s_out.len, &got);
            }
            if (ent.next_off <= off) {
                walk = false;
            } else {
                off = ent.next_off;
            }
        }
    }
}

test "fuzz unarch_tar" {
    try std.testing.fuzz({}, fuzzOne, .{});
}
