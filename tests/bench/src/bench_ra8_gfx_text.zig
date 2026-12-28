//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Microbenchmark: text rendering through `fw_gfx_text_out`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_gfx = @import("fw_gfx");
const bench = @import("bench_output.zig");

const bench_text_fb_w: u16 = 256;
const bench_text_fb_h: u16 = 64;
const bench_text_bpp: u32 = 2;
const bench_text_fg: u32 = 0x00FFFFFF;
const bench_text_bg: u32 = 0x00000000;

var fb: [@as(usize, bench_text_fb_w) * @as(usize, bench_text_fb_h) * bench_text_bpp]u8 = @splat(0);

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
    _ = bench.printHeader(&output, "bench_ra8_gfx_text");
    const e = fw_gfx.abi.fw_gfx_init(&fb, bench_text_fb_w, bench_text_fb_h, fw_gfx.root_impl.format.rgb565);
    if (e != fw_core.err.ok) {
        _ = bench.writeText(&errors, "fw_gfx_init failed (");
        _ = bench.writeI64(&errors, @intCast(e));
        _ = bench.writeText(&errors, ")\n");
        return 1;
    }

    const str = "The quick brown fox jumps over the lazy dog.";
    const bytes_per_iter: u64 = @as(u64, bench_text_fb_w) * @as(u64, bench_text_fb_h) * bench_text_bpp;

    var iters: u64 = bench.min_iters;
    var ns: u64 = 0;
    while (iters <= bench.max_iters) : (iters *= 2) {
        const t0 = bench.nowNs();
        var i: u64 = 0;
        while (i < iters) : (i += 1) {
            _ = fw_gfx.abi.fw_gfx_clear(bench_text_bg);
            _ = fw_gfx.abi.fw_gfx_text_out(0, 0, str, fw_gfx.font_8x16, bench_text_fg, bench_text_bg);
        }
        const t1 = bench.nowNs();
        ns = t1 -% t0;
        if ((ns / bench.ns_per_us) >= bench.min_us) break;
    }
    _ = bench.report(&output, "gfx_text_pangram_8x16_rgb565", iters, ns, bytes_per_iter);
    return 0;
}
