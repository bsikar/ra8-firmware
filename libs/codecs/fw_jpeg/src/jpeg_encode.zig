//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for the baseline JPEG encoder: `fw_jpeg_sw_encode`
//! from `fw_jpeg_sw`. The decisions live in the
//! `internal/` modules; this file owns the exported symbol, the argument
//! guards, the `ra8_err` mapping and the module-static working set.
//!
//! The working set is static so the 2 KiB of Huffman look-ups do not sit on
//! the caller's stack while keeping heap usage at zero. Encoding streams one
//! 16x16 MCU at a time directly from the source RGB buffer with no full-width
//! YCbCr strip buffers in static SRAM. That keeps the entry point non-re-entrant
//! under its documented single-threaded contract; every call zeroes its state
//! on entry, so sequential reuse leaks nothing.

const std = @import("std");
const spec = @import("spec");
const quant = @import("quant");
const color = @import("color");
const huffman = @import("huffman");
const headers = @import("headers");
const entropy = @import("entropy");
const sink_mod = @import("sink");

/// Subset of `ra8_err` this entry point returns.
pub const Error = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    invalid_size = 0x105,
    null_ptr = 0x504,
};

/// Component tag on the log lines, matching the C unit's `s_tag`.
const tag: [*:0]const u8 = "JPEG_SW";

const ra8_log_emit_error = @import("fw_core").log.emitError;

/// Everything one encode call mutates.
const Encoder = struct {
    sink: sink_mod.Sink = .{ .dst = &.{} },
    quant_luma: [spec.Block.size]u8 = @splat(0),
    quant_chroma: [spec.Block.size]u8 = @splat(0),
    predictors: [spec.Limits.components]i32 = @splat(0),
    tables: huffman.Set = .{},
};

var state: Encoder = .{};

/// Encode one 16x16 MCU directly from packed RGB888 (edge-clamped at image
/// borders): four 8x8 luma blocks followed by one 4:2:0 sub-sampled Cb block
/// and one Cr block. Each source pixel is converted to YCbCr once.
fn encodeMcu(
    encoder: *Encoder,
    rgb: []const u8,
    width: usize,
    height: usize,
    mcu_x: usize,
    mcu_y: usize,
) void {
    const half = spec.Block.dim;
    var block: [spec.Block.size]i32 = undefined;
    var cb_sum: [spec.Block.size]u16 = @splat(0);
    var cr_sum: [spec.Block.size]u16 = @splat(0);

    for (0..2) |by| {
        for (0..2) |bx| {
            for (0..half) |r| {
                const source_y = @min(mcu_y + (by * half) + r, height - 1);
                const row_base = source_y * width;
                const chroma_r = (by * 4) + (r >> 1);
                for (0..half) |c| {
                    const source_x = @min(mcu_x + (bx * half) + c, width - 1);
                    const from = (row_base + source_x) * spec.Limits.rgb_channels;
                    const ycc = color.pixelToYcc(rgb[from], rgb[from + 1], rgb[from + 2]);
                    block[(r * half) + c] = ycc.y - spec.Block.level_offset;

                    const chroma_idx = (chroma_r * half) + (bx * 4) + (c >> 1);
                    cb_sum[chroma_idx] += @intCast(ycc.cb);
                    cr_sum[chroma_idx] += @intCast(ycc.cr);
                }
            }
            entropy.emitBlock(
                &encoder.sink,
                &block,
                &encoder.quant_luma,
                &encoder.predictors[0],
                &encoder.tables.dc_luma,
                &encoder.tables.ac_luma,
            );
        }
    }

    for ([_]struct { sums: *const [spec.Block.size]u16, component: usize }{
        .{ .sums = &cb_sum, .component = 1 },
        .{ .sums = &cr_sum, .component = 2 },
    }) |chroma| {
        for (&block, chroma.sums) |*slot, sum| {
            slot.* = @as(i32, sum >> 2) - spec.Block.level_offset;
        }
        entropy.emitBlock(
            &encoder.sink,
            &block,
            &encoder.quant_chroma,
            &encoder.predictors[chroma.component],
            &encoder.tables.dc_chroma,
            &encoder.tables.ac_chroma,
        );
    }
}

/// Drive a whole encode: tables, headers, the per-MCU loop, then the closing
/// flush and EOI.
fn run(encoder: *Encoder, rgb: []const u8, width: u16, height: u16, quality: u8) Error {
    // Checked before anything is written, and on the un-narrowed value, so an
    // image wide enough to wrap the padded width is rejected rather than
    // silently encoded as an empty scan.
    const padded_w_wide = spec.Mcu.alignUp(width);
    if (padded_w_wide > spec.Limits.max_width) return .invalid_arg;
    const padded_w: usize = padded_w_wide;
    const padded_h: usize = spec.Mcu.alignUp(height);

    const scale = quant.qualityScale(quality);
    quant.scaleTable(&quant.base_luma, &encoder.quant_luma, scale);
    quant.scaleTable(&quant.base_chroma, &encoder.quant_chroma, scale);
    encoder.tables.buildAll();

    headers.emitAll(
        &encoder.sink,
        width,
        height,
        &encoder.quant_luma,
        &encoder.quant_chroma,
        &encoder.tables,
    );

    var top: usize = 0;
    while (top < padded_h) : (top += spec.Mcu.dim) {
        var x: usize = 0;
        while (x < padded_w) : (x += spec.Mcu.dim) {
            encodeMcu(encoder, rgb, width, height, x, top);
        }
    }

    encoder.sink.flushBits();
    encoder.sink.word(spec.Marker.eoi);

    if (encoder.sink.overflow) return .invalid_size;
    return .ok;
}

/// Encode a packed RGB888 image as a baseline 4:2:0 JFIF stream.
///
/// Mirrors `fw_jpeg_sw_encode()` in `fw_jpeg_sw`. Not re-entrant: see
/// the concurrency contract in that header.
/// Encode a packed RGB888 image as a baseline 4:2:0 JFIF stream (pure Zig).
pub fn encodeCode(
    rgb_buf: ?[*]const u8,
    width: u16,
    height: u16,
    quality: u8,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_len: ?*u32,
) u16 {
    const source = rgb_buf orelse {
        ra8_log_emit_error(tag, "rgb_buf is NULL");
        return @backingInt(Error.null_ptr);
    };
    const destination = out_buf orelse {
        ra8_log_emit_error(tag, "out_buf is NULL");
        return @backingInt(Error.null_ptr);
    };
    const written = out_len orelse {
        ra8_log_emit_error(tag, "out_len is NULL");
        return @backingInt(Error.null_ptr);
    };

    written.* = 0;
    if (width == 0 or height == 0) return @backingInt(Error.invalid_arg);
    if (quality < spec.Limits.quality_min or quality > spec.Limits.quality_max) {
        return @backingInt(Error.invalid_arg);
    }

    state = .{};
    state.sink = .{ .dst = destination[0..out_buf_len] };

    const px_count = std.math.mul(usize, @as(usize, width), @as(usize, height)) catch return @backingInt(Error.invalid_size);
    const pixels = std.math.mul(usize, px_count, spec.Limits.rgb_channels) catch return @backingInt(Error.invalid_size);
    const result = run(&state, source[0..pixels], width, height, quality);
    if (result != .ok) return @backingInt(result);

    written.* = @intCast(state.sink.pos);
    return @backingInt(Error.ok);
}
