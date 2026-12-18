//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Microbenchmark: text rendering through `fw_gfx_text_out`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");

const k_bench_text_fb_w: u16 = 256;
const k_bench_text_fb_h: u16 = 64;
const k_bench_text_bpp: u32 = 2;
const k_bench_text_fg: u32 = 0x00FFFFFF;
const k_bench_text_bg: u32 = 0x00000000;

var s_fb: [@as(usize, k_bench_text_fb_w) * @as(usize, k_bench_text_fb_h) * k_bench_text_bpp]u8 = @splat(0);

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
    _ = c.internal_bench_print_header(&output, "bench_ra8_gfx_text");
    const e = c.fw_gfx_init(&s_fb, k_bench_text_fb_w, k_bench_text_fb_h, c.k_ra8_gfx_format_rgb565);
    if (e != c.k_ra8_ok) {
        _ = c.internal_test_output_text(&errors, "fw_gfx_init failed (");
        _ = c.internal_test_output_i64(&errors, @intCast(e));
        _ = c.internal_test_output_text(&errors, ")\n");
        return 1;
    }

    const k_str = "The quick brown fox jumps over the lazy dog.";
    const bytes_per_iter: u64 = @as(u64, k_bench_text_fb_w) * @as(u64, k_bench_text_fb_h) * k_bench_text_bpp;

    var iters: u64 = c.k_ra8_bench_min_iters;
    var ns: u64 = 0;
    while (iters <= c.k_ra8_bench_max_iters) : (iters *= 2) {
        const t0 = c.internal_bench_now_ns();
        var i: u64 = 0;
        while (i < iters) : (i += 1) {
            _ = c.fw_gfx_clear(k_bench_text_bg);
            _ = c.fw_gfx_text_out(0, 0, k_str, &c.fw_gfx_font_8x16, k_bench_text_fg, k_bench_text_bg);
        }
        const t1 = c.internal_bench_now_ns();
        ns = t1 -% t0;
        if ((ns / c.k_ra8_bench_ns_per_us) >= c.k_ra8_bench_min_us) break;
    }
    _ = c.internal_bench_report(&output, "gfx_text_pangram_8x16_rgb565", iters, ns, bytes_per_iter);
    return 0;
}
