//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Microbenchmark: CRC-32 (IEEE 802.3) over 1 KiB / 16 KiB / 1 MiB.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const bench = @import("bench_output.zig");

const crc_impossible_result: u32 = 0xDEADBEEF;
const bench_crc_1k: u32 = 1024;
const bench_crc_16k: u32 = 16 * 1024;
const bench_crc_1m: u32 = 1024 * 1024;

var buf: [bench_crc_1m]u8 = @splat(0);

fn fillBuf() void {
    for (&buf, 0..) |*slot, i| {
        slot.* = @truncate(i);
    }
}

fn runOne(output: *bench.Output, errors: *bench.Output, name: []const u8, len: u32) void {
    var crc: u32 = 0;
    var iters: u64 = bench.min_iters;
    var ns: u64 = 0;
    while (iters <= bench.max_iters) : (iters *= 2) {
        const t0 = bench.nowNs();
        var i: u64 = 0;
        while (i < iters) : (i += 1) {
            hal.direct.ra8_crc_reset();
            _ = hal.direct.ra8_crc_compute(&buf, len, &crc);
        }
        const t1 = bench.nowNs();
        ns = t1 -% t0;
        if ((ns / bench.ns_per_us) >= bench.min_us) break;
    }
    _ = bench.report(output, name, iters, ns, len);
    if (crc == crc_impossible_result) {
        _ = bench.writeText(errors, "unreachable\n");
    }
}

pub fn main() u8 {
    var output: bench.Output = .{};
    var output_state: bench.OutputFd = .{};
    var errors: bench.Output = .{};
    var error_state: bench.OutputFd = .{};
    if (!bench.fdInit(&output, &output_state, bench.stdout_fd) or
        !bench.fdInit(&errors, &error_state, bench.stderr_fd))
    {
        return 1;
    }
    _ = bench.printHeader(&output, "bench_ra8_crc");
    fillBuf();
    if (hal.direct.ra8_crc_init(hal.regs.crc.ra8_crc_poly_32_ieee802_3) != fw_core.err.ok) {
        _ = bench.writeText(&errors, "ra8_crc_init failed\n");
        return 1;
    }
    runOne(&output, &errors, "crc32_1KiB", bench_crc_1k);
    runOne(&output, &errors, "crc32_16KiB", bench_crc_16k);
    runOne(&output, &errors, "crc32_1MiB", bench_crc_1m);
    return 0;
}
