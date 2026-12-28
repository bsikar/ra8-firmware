//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Microbenchmark: software JPEG baseline decode (`fw_jpeg.decode`).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_jpeg = @import("fw_jpeg");
const bench = @import("bench_output.zig");

const bench_jpeg_w: u16 = 64;
const bench_jpeg_h: u16 = 64;
const bench_jpeg_quality: u8 = 75;
const bench_jpeg_rgb_bytes: u32 = @as(u32, bench_jpeg_w) * @as(u32, bench_jpeg_h) * 3;
const bench_jpeg_buf_cap: u32 = bench_jpeg_rgb_bytes;

var rgb_in: [bench_jpeg_rgb_bytes]u8 = @splat(0);
var rgb_out: [bench_jpeg_rgb_bytes]u8 = @splat(0);
var jpeg: [bench_jpeg_buf_cap]u8 = @splat(0);

fn fillGradient() void {
    for (0..bench_jpeg_h) |y| {
        for (0..bench_jpeg_w) |x| {
            const i = (y * bench_jpeg_w + x) * 3;
            rgb_in[i + 0] = @truncate(x * 4);
            rgb_in[i + 1] = @truncate(y * 4);
            rgb_in[i + 2] = @truncate((x + y) * 2);
        }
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
    _ = bench.printHeader(&output, "bench_ra8_jpeg_sw");
    fillGradient();

    var produced: u32 = 0;
    const e = fw_jpeg.encode(
        &rgb_in,
        bench_jpeg_w,
        bench_jpeg_h,
        bench_jpeg_quality,
        &jpeg,
        &produced,
    );
    if (e != fw_core.err.ok or produced == 0) {
        _ = bench.writeText(&errors, "jpeg encode failed (");
        _ = bench.writeI64(&errors, @intCast(e));
        _ = bench.writeText(&errors, ")\n");
        return 1;
    }
    _ = bench.writeText(&output, "# encoded ");
    _ = bench.writeU64(&output, bench_jpeg_w);
    _ = bench.writeText(&output, "x");
    _ = bench.writeU64(&output, bench_jpeg_h);
    _ = bench.writeText(&output, " JPEG @ q=");
    _ = bench.writeU64(&output, bench_jpeg_quality);
    _ = bench.writeText(&output, " -> ");
    _ = bench.writeU64(&output, produced);
    _ = bench.writeText(&output, " bytes\n");

    var dw: u16 = 0;
    var dh: u16 = 0;
    var iters: u64 = bench.min_iters;
    var ns: u64 = 0;
    while (iters <= bench.max_iters) : (iters *= 2) {
        const t0 = bench.nowNs();
        var i: u64 = 0;
        while (i < iters) : (i += 1) {
            _ = fw_jpeg.decode(jpeg[0..produced], &rgb_out, &dw, &dh);
        }
        const t1 = bench.nowNs();
        ns = t1 -% t0;
        if ((ns / bench.ns_per_us) >= bench.min_us) break;
    }
    _ = bench.report(&output, "jpeg_decode_64x64_q75", iters, ns, produced);
    return 0;
}
