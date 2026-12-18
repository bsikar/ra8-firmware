//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Microbenchmark: CRC-32 (IEEE 802.3) over 1 KiB / 16 KiB / 1 MiB.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");

const k_crc_impossible_result: u32 = 0xDEADBEEF;
const k_bench_crc_1k: u32 = 1024;
const k_bench_crc_16k: u32 = 16 * 1024;
const k_bench_crc_1m: u32 = 1024 * 1024;

var s_buf: [k_bench_crc_1m]u8 = @splat(0);

fn fillBuf() void {
    for (&s_buf, 0..) |*slot, i| {
        slot.* = @truncate(i);
    }
}

fn runOne(output: *c.ra8_test_output_t, errors: *c.ra8_test_output_t, name: [*:0]const u8, len: u32) void {
    var crc: u32 = 0;
    var iters: u64 = c.k_ra8_bench_min_iters;
    var ns: u64 = 0;
    while (iters <= c.k_ra8_bench_max_iters) : (iters *= 2) {
        const t0 = c.internal_bench_now_ns();
        var i: u64 = 0;
        while (i < iters) : (i += 1) {
            c.ra8_crc_reset();
            _ = c.ra8_crc_compute(&s_buf, len, &crc);
        }
        const t1 = c.internal_bench_now_ns();
        ns = t1 -% t0;
        if ((ns / c.k_ra8_bench_ns_per_us) >= c.k_ra8_bench_min_us) break;
    }
    _ = c.internal_bench_report(output, name, iters, ns, len);
    if (crc == k_crc_impossible_result) {
        _ = c.internal_test_output_text(errors, "unreachable\n");
    }
}

pub export fn main() c_int {
    var output: c.ra8_test_output_t = std.mem.zeroes(c.ra8_test_output_t);
    var output_state: c.ra8_test_output_fd_t = std.mem.zeroes(c.ra8_test_output_fd_t);
    var errors: c.ra8_test_output_t = std.mem.zeroes(c.ra8_test_output_t);
    var error_state: c.ra8_test_output_fd_t = std.mem.zeroes(c.ra8_test_output_fd_t);
    if (!c.internal_test_output_fd_init(&output, &output_state, c.STDOUT_FILENO) or
        !c.internal_test_output_fd_init(&errors, &error_state, c.STDERR_FILENO))
    {
        return 1;
    }
    _ = c.internal_bench_print_header(&output, "bench_ra8_crc");
    fillBuf();
    if (c.ra8_crc_init(c.k_ra8_crc_poly_32_ieee802_3) != c.k_ra8_ok) {
        _ = c.internal_test_output_text(&errors, "ra8_crc_init failed\n");
        return 1;
    }
    runOne(&output, &errors, "crc32_1KiB", k_bench_crc_1k);
    runOne(&output, &errors, "crc32_16KiB", k_bench_crc_16k);
    runOne(&output, &errors, "crc32_1MiB", k_bench_crc_1m);
    return 0;
}
