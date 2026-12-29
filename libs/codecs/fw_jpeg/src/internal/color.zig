//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! BT.601 RGB to YCbCr conversion for the baseline encoder, in the
//! same Q16 fixed point as the decoder's inverse transform.

const spec = @import("spec");

/// Q16 forward BT.601 coefficients.
pub const Coefficient = struct {
    pub const y_r: i32 = 19595; // 0.29900 * 65536
    pub const y_g: i32 = 38470; // 0.58700 * 65536
    pub const y_b: i32 = 7471; //  0.11400 * 65536
    pub const cb_r: i32 = -11059;
    pub const cb_g: i32 = -21709;
    pub const cb_b: i32 = 32768;
    pub const cr_r: i32 = 32768;
    pub const cr_g: i32 = -27439;
    pub const cr_b: i32 = -5329;

    pub const shift: u5 = 16;
};

/// Single YCbCr sample triplet in [0..255], with chroma carrying the +128 offset.
pub const Ycc = struct {
    y: i32,
    cb: i32,
    cr: i32,
};

/// Convert one RGB888 pixel into Y, Cb and Cr samples in [0..255].
pub inline fn pixelToYcc(r_u8: u8, g_u8: u8, b_u8: u8) Ycc {
    const r: i32 = r_u8;
    const g: i32 = g_u8;
    const b: i32 = b_u8;
    return .{
        .y = ((Coefficient.y_r * r) + (Coefficient.y_g * g) + (Coefficient.y_b * b)) >>
            Coefficient.shift,
        .cb = (((Coefficient.cb_r * r) + (Coefficient.cb_g * g) + (Coefficient.cb_b * b)) >>
            Coefficient.shift) + spec.Block.level_offset,
        .cr = (((Coefficient.cr_r * r) + (Coefficient.cr_g * g) + (Coefficient.cr_b * b)) >>
            Coefficient.shift) + spec.Block.level_offset,
    };
}

/// Convert one packed RGB888 row into Y, Cb and Cr rows. The three output
/// slices set the pixel count, so they must be the same length and `rgb` must
/// hold three bytes per pixel. Chroma carries the +128 level offset.
pub fn rowToYcc(rgb: []const u8, y: []i32, cb: []i32, cr: []i32) void {
    for (y, cb, cr, 0..) |*luma, *blue, *red, i| {
        const px = i * spec.Limits.rgb_channels;
        const ycc = pixelToYcc(rgb[px], rgb[px + 1], rgb[px + 2]);
        luma.* = ycc.y;
        blue.* = ycc.cb;
        red.* = ycc.cr;
    }
}
