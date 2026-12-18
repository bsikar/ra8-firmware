//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pixel-format converters (RGB888 / Gray8 / RGBA8888 -> RGB565) with
//! Cortex-M85 Helium MVE SIMD acceleration and bit-identical scalar fallback.
//! Free of MMIO and cache dependencies.

const builtin = @import("builtin");
const std = @import("std");

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const null_ptr: u16 = 0x504;

pub const px_bpp_gray8: u8 = 1;
pub const px_bpp_rgb565: u8 = 2;
pub const px_bpp_rgb888: u8 = 3;
pub const px_bpp_rgba8888: u8 = 4;

const mve_lanes_16: usize = 8;

pub const RectConv = extern struct {
    src: ?[*]const u8,
    dst: ?[*]u16,
    src_stride_px: u16,
    dst_stride_px: u16,
    src_x: u16,
    src_y: u16,
    width_px: u16,
    height_px: u16,
    src_bpp: u8,
};

pub fn isHardwareEnabled() bool {
    return (builtin.cpu.arch.isArm() or builtin.cpu.arch.isThumb()) and
        std.Target.arm.featureSetHas(builtin.cpu.features, .mve);
}

pub inline fn packRgb565(r: u8, g: u8, b: u8) u16 {
    const r5: u16 = @as(u16, r >> 3) << 11;
    const g6: u16 = @as(u16, g >> 2) << 5;
    const b5: u16 = b >> 3;
    return r5 | g6 | b5;
}

inline fn packRgb565Vec8(rv: @Vector(8, u16), gv: @Vector(8, u16), bv: @Vector(8, u16)) @Vector(8, u16) {
    const r5 = (rv >> @as(@Vector(8, u16), @splat(3))) << @as(@Vector(8, u16), @splat(11));
    const g6 = (gv >> @as(@Vector(8, u16), @splat(2))) << @as(@Vector(8, u16), @splat(5));
    const b5 = bv >> @as(@Vector(8, u16), @splat(3));
    return r5 | g6 | b5;
}

fn convertStrided(
    src: [*]const u8,
    dst: [*]u16,
    pixel_count: u32,
    comptime bpp: usize,
) void {
    var i: usize = 0;
    const count: usize = pixel_count;
    if (comptime isHardwareEnabled()) {
        while (i + mve_lanes_16 <= count) : (i += mve_lanes_16) {
            const p = i * bpp;
            const rv: @Vector(8, u16) = .{
                src[p + 0 * bpp], src[p + 1 * bpp], src[p + 2 * bpp], src[p + 3 * bpp],
                src[p + 4 * bpp], src[p + 5 * bpp], src[p + 6 * bpp], src[p + 7 * bpp],
            };
            const gv: @Vector(8, u16) = .{
                src[p + 0 * bpp + 1], src[p + 1 * bpp + 1], src[p + 2 * bpp + 1], src[p + 3 * bpp + 1],
                src[p + 4 * bpp + 1], src[p + 5 * bpp + 1], src[p + 6 * bpp + 1], src[p + 7 * bpp + 1],
            };
            const bv: @Vector(8, u16) = .{
                src[p + 0 * bpp + 2], src[p + 1 * bpp + 2], src[p + 2 * bpp + 2], src[p + 3 * bpp + 2],
                src[p + 4 * bpp + 2], src[p + 5 * bpp + 2], src[p + 6 * bpp + 2], src[p + 7 * bpp + 2],
            };
            dst[i..][0..mve_lanes_16].* = packRgb565Vec8(rv, gv, bv);
        }
    }
    while (i < count) : (i += 1) {
        const base = i * bpp;
        dst[i] = packRgb565(src[base], src[base + 1], src[base + 2]);
    }
}

pub fn rgb888ToRgb565(ops: anytype, src_opt: ?[*]const u8, dst_opt: ?[*]u16, pixel_count: u32) u16 {
    const src = src_opt orelse {
        ops.logError("src must not be nullptr");
        return null_ptr;
    };
    const dst = dst_opt orelse {
        ops.logError("dst must not be nullptr");
        return null_ptr;
    };
    if (pixel_count == 0) return ok;
    convertStrided(src, dst, pixel_count, 3);
    return ok;
}

pub fn gray8ToRgb565(ops: anytype, src_opt: ?[*]const u8, dst_opt: ?[*]u16, pixel_count: u32) u16 {
    const src = src_opt orelse {
        ops.logError("src must not be nullptr");
        return null_ptr;
    };
    const dst = dst_opt orelse {
        ops.logError("dst must not be nullptr");
        return null_ptr;
    };
    if (pixel_count == 0) return ok;

    var i: usize = 0;
    const count: usize = pixel_count;
    if (comptime isHardwareEnabled()) {
        while (i + mve_lanes_16 <= count) : (i += mve_lanes_16) {
            const g_u8: @Vector(8, u8) = src[i..][0..mve_lanes_16].*;
            const gv: @Vector(8, u16) = g_u8;
            dst[i..][0..mve_lanes_16].* = packRgb565Vec8(gv, gv, gv);
        }
    }
    while (i < count) : (i += 1) {
        const y = src[i];
        dst[i] = packRgb565(y, y, y);
    }
    return ok;
}

pub fn rgba8888ToRgb565(ops: anytype, src_opt: ?[*]const u8, dst_opt: ?[*]u16, pixel_count: u32) u16 {
    const src = src_opt orelse {
        ops.logError("src must not be nullptr");
        return null_ptr;
    };
    const dst = dst_opt orelse {
        ops.logError("dst must not be nullptr");
        return null_ptr;
    };
    if (pixel_count == 0) return ok;
    convertStrided(src, dst, pixel_count, 4);
    return ok;
}

fn convertRow(ops: anytype, src: [*]const u8, dst: [*]u16, count: u32, bpp: u8) u16 {
    if (bpp == px_bpp_gray8) return gray8ToRgb565(ops, src, dst, count);
    if (bpp == px_bpp_rgb565) {
        for (0..count) |i| {
            const idx = i * 2;
            dst[i] = @as(u16, src[idx]) | (@as(u16, src[idx + 1]) << 8);
        }
        return ok;
    }
    if (bpp == px_bpp_rgb888) return rgb888ToRgb565(ops, src, dst, count);
    if (bpp == px_bpp_rgba8888) return rgba8888ToRgb565(ops, src, dst, count);
    return invalid_arg;
}

pub fn convertRectToRgb565(ops: anytype, conv_opt: ?*const RectConv) u16 {
    const conv = conv_opt orelse {
        ops.logError("conv must not be nullptr");
        return null_ptr;
    };
    const src = conv.src orelse {
        ops.logError("conv->src must not be nullptr");
        return null_ptr;
    };
    const dst = conv.dst orelse {
        ops.logError("conv->dst must not be nullptr");
        return null_ptr;
    };
    if (conv.width_px == 0 or
        conv.height_px == 0 or
        (@as(u32, conv.src_x) + @as(u32, conv.width_px)) > conv.src_stride_px or
        conv.width_px > conv.dst_stride_px)
    {
        return invalid_arg;
    }

    for (0..conv.height_px) |r| {
        const src_off = ((@as(usize, conv.src_y) + r) * @as(usize, conv.src_stride_px) +
            @as(usize, conv.src_x)) * @as(usize, conv.src_bpp);
        const dst_off = r * @as(usize, conv.dst_stride_px);
        const rc = convertRow(ops, src + src_off, dst + dst_off, conv.width_px, conv.src_bpp);
        if (rc != ok) return rc;
    }
    return ok;
}

// --- tests ---

const test_sut = @This();

const Ops = struct {
    errs: usize = 0,
    pub fn logError(self: *Ops, _: [*:0]const u8) void {
        self.errs += 1;
    }
};

test "pixel conversions match scalar packing" {
    var ops = Ops{};
    const rgb888 = [_]u8{ 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF };
    var out: [3]u16 = undefined;
    try std.testing.expectEqual(test_sut.ok, test_sut.rgb888ToRgb565(&ops, &rgb888, &out, 3));
    try std.testing.expectEqual(@as(u16, 0xF800), out[0]);
    try std.testing.expectEqual(@as(u16, 0x07E0), out[1]);
    try std.testing.expectEqual(@as(u16, 0x001F), out[2]);

    const gray = [_]u8{ 0x00, 0xFF };
    var gout: [2]u16 = undefined;
    try std.testing.expectEqual(test_sut.ok, test_sut.gray8ToRgb565(&ops, &gray, &gout, 2));
    try std.testing.expectEqual(@as(u16, 0x0000), gout[0]);
    try std.testing.expectEqual(@as(u16, 0xFFFF), gout[1]);
}
