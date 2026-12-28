// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared helpers for native Zig fuzz suites under `tests/fuzz/tests/`:
//! installs a quiet log sink and frames corpus seeds for
//! `std.testing.Smith.slice` so both `zig build test` and `--fuzz` run cleanly.

const std = @import("std");

// Note for W5C: `fw_core.log.ByteSinkFn` (`libs/core/fw_core/src/core_runtime.zig`)
// still requires C calling convention.
fn discardByte(_: ?*anyopaque, _: u8) callconv(.c) void {}

var sink_installed: bool = false;

/// Route `ra8_log` output away from ITM stimulus registers once per process.
pub fn installLogSink() void {
    if (!sink_installed) {
        const fw_core = @import("fw_core");
        fw_core.log.setByteSink(discardByte, null);
        sink_installed = true;
    }
}

/// Frame `bytes` behind its little-endian u32 length for `std.testing.Smith.slice`.
pub fn framed(comptime n: usize, bytes: [n]u8) [4 + n]u8 {
    var out: [4 + n]u8 = undefined;
    std.mem.writeInt(u32, out[0..4], n, .little);
    @memcpy(out[4..], &bytes);
    return out;
}

/// Frame every seed at comptime for `std.testing.fuzz(..., .{ .corpus = ... })`.
pub fn frameAll(comptime seeds: []const []const u8) [seeds.len][]const u8 {
    var out: [seeds.len][]const u8 = undefined;
    for (seeds, &out) |seed, *slot| {
        const one = framed(seed.len, seed[0..seed.len].*);
        slot.* = &one;
    }
    return out;
}

/// Read the next bounded input slice from `smith` into `buf`.
pub fn nextInput(smith: *std.testing.Smith, buf: []u8) []const u8 {
    const n = smith.slice(buf);
    return buf[0..n];
}
