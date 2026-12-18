//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Microbenchmark: software JPEG baseline decode (`fw_jpeg_sw_decode`).

const std = @import("std");
const c = @import("fuzz_bench_test_compat");

const k_bench_jpeg_w: u16 = 64;
const k_bench_jpeg_h: u16 = 64;
const k_bench_jpeg_quality: u8 = 75;
const k_bench_jpeg_rgb_bytes: u32 = @as(u32, k_bench_jpeg_w) * @as(u32, k_bench_jpeg_h) * 3;
const k_bench_jpeg_buf_cap: u32 = k_bench_jpeg_rgb_bytes;

var s_rgb_in: [k_bench_jpeg_rgb_bytes]u8 = @splat(0);
var s_rgb_out: [k_bench_jpeg_rgb_bytes]u8 = @splat(0);
var s_jpeg: [k_bench_jpeg_buf_cap]u8 = @splat(0);

fn fillGradient() void {
    for (0..k_bench_jpeg_h) |y| {
        for (0..k_bench_jpeg_w) |x| {
            const i = (y * k_bench_jpeg_w + x) * 3;
            s_rgb_in[i + 0] = @truncate(x * 4);
            s_rgb_in[i + 1] = @truncate(y * 4);
            s_rgb_in[i + 2] = @truncate((x + y) * 2);
        }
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
    _ = c.internal_bench_print_header(&output, "bench_ra8_jpeg_sw");
    fillGradient();

    var produced: u32 = 0;
    const e = c.fw_jpeg_sw_encode(
        &s_rgb_in,
        k_bench_jpeg_w,
        k_bench_jpeg_h,
        k_bench_jpeg_quality,
        &s_jpeg,
        k_bench_jpeg_buf_cap,
        &produced,
    );
    if (e != c.k_ra8_ok or produced == 0) {
        _ = c.internal_test_output_text(&errors, "jpeg encode failed (");
        _ = c.internal_test_output_i64(&errors, @intCast(e));
        _ = c.internal_test_output_text(&errors, ")\n");
        return 1;
    }
    _ = c.internal_test_output_text(&output, "# encoded ");
    _ = c.internal_test_output_u64(&output, k_bench_jpeg_w);
    _ = c.internal_test_output_text(&output, "x");
    _ = c.internal_test_output_u64(&output, k_bench_jpeg_h);
    _ = c.internal_test_output_text(&output, " JPEG @ q=");
    _ = c.internal_test_output_u64(&output, k_bench_jpeg_quality);
    _ = c.internal_test_output_text(&output, " -> ");
    _ = c.internal_test_output_u64(&output, produced);
    _ = c.internal_test_output_text(&output, " bytes\n");

    var dw: u16 = 0;
    var dh: u16 = 0;
    var iters: u64 = c.k_ra8_bench_min_iters;
    var ns: u64 = 0;
    while (iters <= c.k_ra8_bench_max_iters) : (iters *= 2) {
        const t0 = c.internal_bench_now_ns();
        var i: u64 = 0;
        while (i < iters) : (i += 1) {
            _ = c.fw_jpeg_sw_decode(&s_jpeg, produced, &s_rgb_out, k_bench_jpeg_rgb_bytes, &dw, &dh);
        }
        const t1 = c.internal_bench_now_ns();
        ns = t1 -% t0;
        if ((ns / c.k_ra8_bench_ns_per_us) >= c.k_ra8_bench_min_us) break;
    }
    _ = c.internal_bench_report(&output, "jpeg_decode_64x64_q75", iters, ns, produced);
    return 0;
}
