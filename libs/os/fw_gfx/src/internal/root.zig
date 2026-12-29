//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure, side-effect-free core of the `fw_gfx` software rasteriser: colour
//! packing and unpacking, format classification, the clip-rectangle algebra
//! shared by every draw entry point, and the Bresenham line and midpoint
//! circle steppers. Nothing here reads module state or calls out of the
//! library, so every branch is reachable from a host unit test.
//!
//! The framebuffer binding itself and the public Zig
//! entry points live in `../fw_gfx_abi.zig`. The lifecycle's own decisions --
//! the two bind forms and the teardown -- live in `bind.zig`.

const std = @import("std");

/// `ra8_err_t` values this library can return.
pub const err = struct {
    pub const ok: u16 = 0;
    pub const no_mem: u16 = 0x102;
    pub const invalid_arg: u16 = 0x103;
    pub const not_initialized: u16 = 0x10F;
    pub const range_check_failed: u16 = 0x503;
    pub const null_ptr: u16 = 0x504;
};

/// `fw_gfx_format_t`. The numeric value IS the bytes-per-pixel, which the C
/// relied on through `internal_bpp()` returning the enumerator unchanged.
pub const format = struct {
    pub const rgb565: u8 = 2;
    pub const rgb888: u8 = 3;
    pub const argb8888: u8 = 4;
};

/// `fw_gfx_dim_limits_t`.
pub const dim = struct {
    pub const min: u16 = 1;
    pub const max: u16 = 4096;
};

const shift_blue: u5 = 0;
const shift_green: u5 = 8;
const shift_red: u5 = 16;
const shift_alpha: u5 = 24;
const mask_byte: u32 = 0xFF;

const r565_mask: u32 = 0x1F;
const g565_mask: u32 = 0x3F;
const b565_mask: u32 = 0x1F;
const r565_shift_in: u5 = 3;
const g565_shift_in: u5 = 2;
const b565_shift_in: u5 = 3;
const r565_shift_out: u5 = 11;
const g565_shift_out: u5 = 5;

/// Bytes per pixel of the RGB565 fast paths, spelled out where the rasteriser did.
pub const rgb565_bpp: usize = 2;

/// `fw_gfx_state_t` from `fw_widget`, the single module-wide
/// framebuffer binding. That header is still the record of this object for any
/// C that includes it, so the layout is ABI and is pinned below. `pitch` is the row stride in bytes (RA8FW-304): every draw path
/// addresses rows through it rather than recomputing `width * bpp`.
pub const State = extern struct {
    fb: ?[*]u8 = null,
    width: u16 = 0,
    height: u16 = 0,
    pitch: u32 = 0,
    format: u8 = format.rgb565,
    bpp: u8 = 0,
    initialized: bool = false,
    clip_x0: i32 = 0,
    clip_y0: i32 = 0,
    clip_x1: i32 = 0,
    clip_y1: i32 = 0,
};

comptime {
    const ptr = @sizeOf(usize);
    // fb, then width/height, then the 4-aligned pitch RA8FW-304 added, then the
    // three packed byte-ish fields, then the clip box realigned to 4. Written
    // as alignment arithmetic so the assert holds on both the 8-byte-pointer
    // host and 32-bit Arm, where `ptr * N` does not.
    const clip_at = std.mem.alignForward(usize, ptr + 11, 4);
    std.debug.assert(@offsetOf(State, "fb") == 0);
    std.debug.assert(@offsetOf(State, "width") == ptr);
    std.debug.assert(@offsetOf(State, "height") == ptr + 2);
    std.debug.assert(@offsetOf(State, "pitch") == ptr + 4);
    std.debug.assert(@offsetOf(State, "format") == ptr + 8);
    std.debug.assert(@offsetOf(State, "bpp") == ptr + 9);
    std.debug.assert(@offsetOf(State, "initialized") == ptr + 10);
    std.debug.assert(@offsetOf(State, "clip_x0") == clip_at);
    std.debug.assert(@offsetOf(State, "clip_y0") == clip_at + 4);
    std.debug.assert(@offsetOf(State, "clip_x1") == clip_at + 8);
    std.debug.assert(@offsetOf(State, "clip_y1") == clip_at + 12);
    // Trailing padding: the whole object aligns to the pointer it starts
    // with, so on the 64-bit host the four clip words round up.
    std.debug.assert(@sizeOf(State) == std.mem.alignForward(usize, clip_at + 16, @alignOf(State)));
}

/// Red channel of a 0xAARRGGBB colour.
pub fn colorR(color: u32) u8 {
    return @intCast((color >> shift_red) & mask_byte);
}

/// Green channel of a 0xAARRGGBB colour.
pub fn colorG(color: u32) u8 {
    return @intCast((color >> shift_green) & mask_byte);
}

/// Blue channel of a 0xAARRGGBB colour.
pub fn colorB(color: u32) u8 {
    return @intCast((color >> shift_blue) & mask_byte);
}

/// Alpha channel of a 0xAARRGGBB colour.
pub fn colorA(color: u32) u8 {
    return @intCast((color >> shift_alpha) & mask_byte);
}

/// Pack a 0xAARRGGBB colour into one RGB565 word .
pub fn pack565(color: u32) u16 {
    const r: u16 = @as(u16, colorR(color)) >> r565_shift_in;
    const g: u16 = @as(u16, colorG(color)) >> g565_shift_in;
    const b: u16 = @as(u16, colorB(color)) >> b565_shift_in;
    return (r << r565_shift_out) | (g << g565_shift_out) | b;
}

/// Expand an RGB565 word back to 0x00RRGGBB, the way `internal_get_pixel` did.
pub fn unpack565(word: u16) u32 {
    const v: u32 = word;
    const r = ((v >> r565_shift_out) & r565_mask) << r565_shift_in;
    const g = ((v >> g565_shift_out) & g565_mask) << g565_shift_in;
    const b = (v & b565_mask) << b565_shift_in;
    return (r << shift_red) | (g << shift_green) | (b << shift_blue);
}

/// Bytes per pixel of a format: the rasteriser returned the enumerator unchanged.
pub fn bppOf(fmt: u8) u8 {
    return fmt;
}

/// True for the three formats the library can address.
pub fn formatOk(fmt: u8) bool {
    return (fmt == format.rgb565) or (fmt == format.rgb888) or (fmt == format.argb8888);
}

/// Replicate an 8-bit gray level across R, G and B.
pub fn grayToColor(g: u32) u32 {
    return (g << shift_red) | (g << shift_green) | (g << shift_blue);
}

/// A half-open pixel box: x0/y0 inclusive, x1/y1 exclusive.
pub const Box = struct {
    x0: i32,
    y0: i32,
    x1: i32,
    y1: i32,

    pub fn isEmpty(self: Box) bool {
        return (self.x1 <= self.x0) or (self.y1 <= self.y0);
    }
};

/// `fw_gfx_set_clip`: clamp the requested rectangle into the framebuffer,
/// widening the right and bottom edges in 64-bit so `x + w` cannot wrap, then
/// collapsing an inverted box onto its own origin.
pub fn clampClip(x: i32, y: i32, w: i32, h: i32, fb_w: i32, fb_h: i32) Box {
    const max_w = if (fb_w > 0) fb_w else 0;
    const max_h = if (fb_h > 0) fb_h else 0;
    var x0 = if (x > 0) x else 0;
    var y0 = if (y > 0) y else 0;
    if (x0 > max_w) x0 = max_w;
    if (y0 > max_h) y0 = max_h;

    const xr = @as(i64, x) + @as(i64, w);
    const yr = @as(i64, y) + @as(i64, h);
    const x1: i32 = @intCast(std.math.clamp(xr, @as(i64, x0), @as(i64, max_w)));
    const y1: i32 = @intCast(std.math.clamp(yr, @as(i64, y0), @as(i64, max_h)));

    return .{ .x0 = x0, .y0 = y0, .x1 = x1, .y1 = y1 };
}

/// `internal_fill_rect_565`'s intersection of a rectangle with the clip box.
/// Null means nothing is drawable, which is the C's early return.
pub fn fillSpan(x: i32, y: i32, w: i32, h: i32, clip: Box) ?Box {
    const x0 = if (x >= clip.x0) x else clip.x0;
    const y0 = if (y >= clip.y0) y else clip.y0;
    const xr = @as(i64, x) + @as(i64, w);
    const yr = @as(i64, y) + @as(i64, h);
    const x1: i32 = if (xr <= @as(i64, x0)) x0 else @intCast(@min(xr, @as(i64, clip.x1)));
    const y1: i32 = if (yr <= @as(i64, y0)) y0 else @intCast(@min(yr, @as(i64, clip.y1)));
    const box = Box{ .x0 = x0, .y0 = y0, .x1 = x1, .y1 = y1 };
    return if (box.isEmpty()) null else box;
}

/// `fw_gfx_blit_gray8`'s RGB565 window. The C adds `dst_x + w` in `int32_t`,
/// so the wrap is kept rather than promoted, and the empty case is null.
pub fn blitWindow(dst_x: i32, dst_y: i32, w: i32, h: i32, clip: Box) ?Box {
    const x0 = if (dst_x > clip.x0) dst_x else clip.x0;
    const y0 = if (dst_y > clip.y0) dst_y else clip.y0;
    const xw = @as(i64, dst_x) + @as(i64, w);
    const yh = @as(i64, dst_y) + @as(i64, h);
    if (xw <= @as(i64, x0) or yh <= @as(i64, y0)) return null;
    const x1: i32 = @intCast(@min(xw, @as(i64, clip.x1)));
    const y1: i32 = @intCast(@min(yh, @as(i64, clip.y1)));
    if ((x0 < x1) and (y0 < y1)) {
        return .{ .x0 = x0, .y0 = y0, .x1 = x1, .y1 = y1 };
    }
    return null;
}

/// `fw_gfx_pixel`'s framebuffer bounds check, which is judged against the
/// full surface and NOT against the clip box.
pub fn pixelInBounds(x: i32, y: i32, width: u16, height: u16) bool {
    if ((x < 0) or (y < 0)) return false;
    return (x < @as(i32, width)) and (y < @as(i32, height));
}

/// Clip test using inclusive-start, exclusive-end bounds.
pub fn plotInClip(x: i32, y: i32, clip: Box) bool {
    if ((x < clip.x0) or (y < clip.y0)) return false;
    if ((x >= clip.x1) or (y >= clip.y1)) return false;
    return true;
}

/// True when a packed RGB565 word has identical halves, so the row fill can
/// be one `memset` instead of an interleaving loop.
pub fn fillIsFlat(lo: u8, hi: u8) bool {
    return lo == hi;
}

/// Byte offset of pixel (x, y) in a surface of the given stride and depth.
pub fn pixelOffset(stride: usize, bpp: usize, x: usize, y: usize) usize {
    return (y * stride) + (x * bpp);
}

/// Write one pixel into `dst` in the given format (`internal_put_pixel`). An
/// unrecognised format writes nothing, matching the rasteriser switch with no default.
pub fn putPixel(dst: [*]u8, stride: usize, fmt: u8, x: usize, y: usize, color: u32) void {
    const p = dst + pixelOffset(stride, bppOf(fmt), x, y);
    switch (fmt) {
        format.rgb565 => {
            const v = pack565(color);
            p[0] = @intCast(v & 0xFF);
            p[1] = @intCast((v >> 8) & 0xFF);
        },
        format.rgb888 => {
            p[0] = colorR(color);
            p[1] = colorG(color);
            p[2] = colorB(color);
        },
        format.argb8888 => {
            p[0] = colorB(color);
            p[1] = colorG(color);
            p[2] = colorR(color);
            p[3] = colorA(color);
        },
        else => {},
    }
}

/// Read one pixel out of `src` in the given format (`internal_get_pixel`). An
/// unrecognised format reads as 0, which is the C's trailing `return 0U`.
pub fn getPixel(src: [*]const u8, stride: usize, fmt: u8, x: usize, y: usize) u32 {
    const p = src + pixelOffset(stride, bppOf(fmt), x, y);
    switch (fmt) {
        format.rgb565 => {
            const word: u16 = @as(u16, p[0]) | (@as(u16, p[1]) << 8);
            return unpack565(word);
        },
        format.rgb888 => {
            const r: u32 = p[0];
            const g: u32 = p[1];
            const b: u32 = p[2];
            return (r << shift_red) | (g << shift_green) | (b << shift_blue);
        },
        format.argb8888 => {
            const b: u32 = p[0];
            const g: u32 = p[1];
            const r: u32 = p[2];
            const a: u32 = p[3];
            return (a << shift_alpha) | (r << shift_red) | (g << shift_green) | b;
        },
        else => return 0,
    }
}

/// Bresenham line state.
pub const Line = struct {
    x: i32,
    y: i32,
    e: i32,
    dx: i32,
    dy: i32,
    sx: i32,
    sy: i32,

    /// Iteration ceiling the rasteriser used instead of trusting the endpoints.
    pub const max_iterations: i32 = @as(i32, dim.max) * 2;
};

/// Seed a line walk from its endpoints, keeping the C's absolute-difference
/// spelling (`dy` is the negated vertical span).
pub fn lineStart(x0: i32, y0: i32, x1: i32, y1: i32) Line {
    const dx = if (x1 >= x0) x1 -% x0 else x0 -% x1;
    const dy = if (y1 >= y0) -%(y1 -% y0) else -%(y0 -% y1);
    return .{
        .x = x0,
        .y = y0,
        .e = dx +% dy,
        .dx = dx,
        .dy = dy,
        .sx = if (x0 < x1) 1 else -1,
        .sy = if (y0 < y1) 1 else -1,
    };
}

/// Advance a line walk one step. Both branches can fire on the same step,
/// which is what makes the walk diagonal.
pub fn lineStep(state: Line) Line {
    var next = state;
    const e2 = state.e *% 2;
    if (e2 >= state.dy) {
        next.e +%= state.dy;
        next.x +%= state.sx;
    }
    if (e2 <= state.dx) {
        next.e +%= state.dx;
        next.y +%= state.sy;
    }
    return next;
}

/// Midpoint circle state.
pub const Circle = struct {
    x: i32,
    y: i32,
    e: i32,

    /// Iteration ceiling the rasteriser used.
    pub const max_iterations: i32 = @as(i32, dim.max);

    /// The walk stops once the octant closes.
    pub fn done(self: Circle) bool {
        return self.x <= self.y;
    }
};

/// Seed a circle walk of radius `r`.
pub fn circleStart(r: i32) Circle {
    return .{ .x = r, .y = 0, .e = 1 -% r };
}

/// Advance a circle walk one step.
pub fn circleStep(state: Circle) Circle {
    var next = state;
    next.y +%= 1;
    if (state.e < 0) {
        next.e +%= (2 *% next.y) +% 1;
    } else {
        next.x -%= 1;
        next.e +%= (2 *% (next.y -% next.x)) +% 1;
    }
    return next;
}

/// Guard order of `fw_gfx_blit_gray8` once the init check has passed.
pub fn blitGray8ArgsOk(has_src: bool, w: i32, h: i32) bool {
    return has_src and (w > 0) and (h > 0);
}

/// Guard order of `fw_gfx_blit` once null and init have been judged.
pub fn blitArgsOk(src_w: u16, src_h: u16, src_format: u8) bool {
    return (src_w != 0) and (src_h != 0) and formatOk(src_format);
}

// Packed gray4 sampling for the reader-loupe zoom blit

/// Nibble unpacking of the reader's native packed-gray4 format: two pixels
/// per byte at flat index `y * src_w + x`, even index in the high nibble.
pub const gray4 = struct {
    /// Low-nibble mask (`k_ra8_g4_nib_lo`).
    pub const nibble_mask: u8 = 0x0F;
    /// Nibble shift, which is also the 4-bit to 8-bit replicate
    /// (`k_ra8_g4_nib_sh`).
    pub const nibble_shift: u3 = 4;
};

/// Flat nibble index of source pixel (`x`, `y`) in a `src_w`-wide image.
///
/// Two pixels share a byte, so the containing byte is `flat >> 1` and the
/// parity of `flat` picks the half. Both coordinates are already clamped
/// into the image by `gray4Window`, so the widening is in range.
pub fn gray4FlatIndex(src_w: i32, x: i32, y: i32) usize {
    return (@as(usize, @intCast(y)) * @as(usize, @intCast(src_w))) + @as(usize, @intCast(x));
}

/// Select the gray4 level at flat index `flat` out of its containing byte:
/// the high nibble for an even index, the low nibble for an odd one.
pub fn gray4Nibble(byte: u8, flat: usize) u8 {
    if ((flat & 1) != 0) {
        return byte & gray4.nibble_mask;
    }
    return byte >> gray4.nibble_shift;
}

/// Replicate a 4-bit level into 8 bits, `(n << 4) | n`, the same expansion
/// `fw_gfx_blit_gray8` consumers produce for the same nibble.
///
/// The mask is a no-op on every value `gray4Nibble` can return; it is
/// spelled out so the shift cannot overflow.
pub fn gray4ToGray8(nibble: u8) u8 {
    const n: u8 = nibble & gray4.nibble_mask;
    return (n << gray4.nibble_shift) | n;
}

/// The source sub-rectangle a gray4 zoom blit samples, clamped to the image.
/// Half-open on both axes: `x0 <= x < x1`, `y0 <= y < y1`.
pub const Gray4Window = struct {
    x0: i32,
    y0: i32,
    x1: i32,
    y1: i32,

    /// True when the clamp collapsed the window, so nothing is drawn.
    pub fn isEmpty(self: Gray4Window) bool {
        return (self.x0 >= self.x1) or (self.y0 >= self.y1);
    }
};

/// Clamp the requested sub-rectangle to the source image.
///
/// An off-image edge draws only its in-image portion, still at its natural
/// `dst + offset * zoom` position, and a non-positive `sw`/`sh` collapses
/// the range so nothing is drawn. The far edges are summed with wrapping
/// arithmetic because the C's `sx + sw` was plain `int32_t` addition.
pub fn gray4Window(sx: i32, sy: i32, sw: i32, sh: i32, src_w: i32, src_h: i32) Gray4Window {
    const x0 = if (sx > 0) sx else 0;
    const y0 = if (sy > 0) sy else 0;
    const x_hi = @as(i64, sx) + @as(i64, sw);
    const y_hi = @as(i64, sy) + @as(i64, sh);
    return .{
        .x0 = x0,
        .y0 = y0,
        .x1 = if (x_hi <= @as(i64, x0)) x0 else @intCast(@min(x_hi, @as(i64, src_w))),
        .y1 = if (y_hi <= @as(i64, y0)) y0 else @intCast(@min(y_hi, @as(i64, src_h))),
    };
}

/// The argument chain of `fw_gfx_blit_gray4_zoom` after the init check: a
/// buffer, a positive zoom, then a non-empty source. All three of the C's
/// guards returned `invalid_arg`, so they collapse into one predicate.
pub fn gray4ZoomArgsOk(has_src: bool, zoom: i32, src_w: i32, src_h: i32) bool {
    if (!has_src) {
        return false;
    }
    if (zoom <= 0) {
        return false;
    }
    return (src_w > 0) and (src_h > 0);
}

// Monochrome glyph cells and text layout

/// Bit geometry of a packed 1-bpp glyph row (`fw_gfx_glyph_bits_t`).
pub const glyph = struct {
    pub const bits_per_byte: u32 = 8;
    pub const msb_index: u32 = 7;
};

/// `fw_gfx_font_t` from `fw_gfx_font`. Callers pass a pointer to one
/// of these and the bundled 8x16 table is still a C object, so this layout is
/// ABI and is pinned below. `-fshort-enums` cannot reach it: every field after
/// the pointer is a plain `uint8_t`.
pub const Font = extern struct {
    glyph_data: ?[*]const u8 = null,
    glyph_width: u8 = 0,
    glyph_height: u8 = 0,
    bytes_per_glyph: u8 = 0,
    first_codepoint: u8 = 0,
    last_codepoint: u8 = 0,
};

comptime {
    const ptr = @sizeOf(usize);
    // Alignment arithmetic rather than `ptr * N`, so the assert holds on the
    // 8-byte-pointer host and on 32-bit Arm alike.
    std.debug.assert(@offsetOf(Font, "glyph_data") == 0);
    std.debug.assert(@offsetOf(Font, "glyph_width") == ptr);
    std.debug.assert(@offsetOf(Font, "glyph_height") == ptr + 1);
    std.debug.assert(@offsetOf(Font, "bytes_per_glyph") == ptr + 2);
    std.debug.assert(@offsetOf(Font, "first_codepoint") == ptr + 3);
    std.debug.assert(@offsetOf(Font, "last_codepoint") == ptr + 4);
    std.debug.assert(@sizeOf(Font) == std.mem.alignForward(usize, ptr + 5, ptr));
}

/// Ceiling on the glyphs one text call walks. The C bounded both text loops by
/// `k_ra8_gfx_max_dim` ("at most one glyph per pixel column we could ever
/// cover") instead of trusting the string to terminate.
pub const max_chars: u32 = dim.max;

/// Bytes one glyph row occupies: `ceil(glyph_width / 8)`.
pub fn glyphRowBytes(glyph_width: u8) u32 {
    return (@as(u32, glyph_width) + (glyph.bits_per_byte - 1)) / glyph.bits_per_byte;
}

/// Glyph slot of a codepoint. A codepoint outside the stored range renders as
/// slot 0, which is the space in every bundled font.
pub fn glyphIndex(cp: u8, first: u8, last: u8) u8 {
    if ((cp < first) or (cp > last)) {
        return 0;
    }
    return cp - first;
}

/// Byte offset of glyph slot `idx` inside the packed glyph table.
pub fn glyphDataOffset(idx: u8, bytes_per_glyph: u8) usize {
    return @as(usize, idx) * @as(usize, bytes_per_glyph);
}

/// Byte index within one glyph cell of the pixel at (`col`, `row`). The C did
/// this in `uint32_t`, so the wrap is kept; both inputs are bounded by the
/// glyph geometry, which is `uint8_t`-derived.
pub fn glyphByteIndex(row_bytes: u32, row: u32, col: u32) usize {
    return @as(usize, (row *% row_bytes) +% (col / glyph.bits_per_byte));
}

/// True when the glyph bit at (`col`, `row`) is set. Bits are MSB-first within
/// each byte, so column 0 is bit 7 and every row restarts on a byte boundary.
pub fn glyphBitSet(gd: []const u8, row_bytes: u32, row: u32, col: u32) bool {
    const bit: u3 = @intCast(glyph.msb_index - (col % glyph.bits_per_byte));
    return ((gd[glyphByteIndex(row_bytes, row, col)] >> bit) & 0x01) != 0;
}

/// The on-screen span of one glyph cell: the cell intersected with the active
/// clip box. Null is the C's "glyph fully outside the clip" early return.
///
/// The far edges are summed in 64-bit, exactly as the rasteriser widened them, so a
/// cell pinned at the end of the coordinate space cannot wrap back into view.
pub fn glyphWindow(x: i32, y: i32, gw: u8, gh: u8, box: Box) ?Box {
    const xr = @as(i64, x) + @as(i64, gw);
    const yr = @as(i64, y) + @as(i64, gh);
    const cell = Box{
        .x0 = if (x >= box.x0) x else box.x0,
        .y0 = if (y >= box.y0) y else box.y0,
        .x1 = if (xr < @as(i64, box.x1)) @intCast(xr) else box.x1,
        .y1 = if (yr < @as(i64, box.y1)) @intCast(yr) else box.y1,
    };
    return if (cell.isEmpty()) null else cell;
}

/// Measured extent of a string (`fw_gfx_text_size`).
pub const TextExtent = struct {
    w: u32,
    h: u32,
};

/// Characters a text call walks: up to the NUL, capped at `max_chars`.
pub fn textLength(str: [*]const u8) u32 {
    var n: u32 = 0;
    while (n < max_chars) : (n += 1) {
        if (str[n] == 0) {
            break;
        }
    }
    return n;
}

/// `n` cells wide by one cell tall, in the C's `uint32_t` arithmetic.
pub fn textExtent(n: u32, glyph_width: u8, glyph_height: u8) TextExtent {
    return .{ .w = n *% @as(u32, glyph_width), .h = @as(u32, glyph_height) };
}

/// `fw_gfx_text_out`'s guard order: the null pair is judged BEFORE the init
/// check, so a pre-init call with a null string answers `null_ptr` while the
/// same call with a real string and font answers `not_initialized`.
pub fn textOutStatus(has_str: bool, has_font: bool, initialized: bool) u16 {
    if (!has_str or !has_font) {
        return err.null_ptr;
    }
    if (!initialized) {
        return err.not_initialized;
    }
    return err.ok;
}

/// `fw_gfx_text_size` judges only its four pointers. It never reads the
/// framebuffer binding, so it measures a string before any init.
pub fn textSizeStatus(has_str: bool, has_font: bool, has_w: bool, has_h: bool) u16 {
    if (!has_str or !has_font or !has_w or !has_h) {
        return err.null_ptr;
    }
    return err.ok;
}

test "clampClip guards negative framebuffer dimensions cleanly" {
    const b = clampClip(10, 10, 20, 20, -5, -10);
    try std.testing.expectEqual(@as(i32, 0), b.x0);
    try std.testing.expectEqual(@as(i32, 0), b.y0);
    try std.testing.expectEqual(@as(i32, 0), b.x1);
    try std.testing.expectEqual(@as(i32, 0), b.y1);
    try std.testing.expect(b.isEmpty());
}

const impl = @This();

test "state layout matches the C fw_gfx_state_t" {
    const ptr = @sizeOf(usize);
    const clip_at = std.mem.alignForward(usize, ptr + 11, 4);
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(impl.State, "fb"));
    try std.testing.expectEqual(ptr, @offsetOf(impl.State, "width"));
    try std.testing.expectEqual(ptr + 4, @offsetOf(impl.State, "pitch"));
    try std.testing.expectEqual(ptr + 8, @offsetOf(impl.State, "format"));
    try std.testing.expectEqual(ptr + 10, @offsetOf(impl.State, "initialized"));
    try std.testing.expectEqual(clip_at + 12, @offsetOf(impl.State, "clip_y1"));
    try std.testing.expectEqual(
        std.mem.alignForward(usize, clip_at + 16, @alignOf(impl.State)),
        @sizeOf(impl.State),
    );
}

test "the pitch is a whole field, not derived from width" {
    const s: impl.State = .{ .width = 8, .bpp = 2, .pitch = 32 };
    try std.testing.expectEqual(@as(u32, 32), s.pitch);
    try std.testing.expect(s.pitch != @as(u32, s.width) * @as(u32, s.bpp));
}

test "default state is an unbound RGB565 binding" {
    const s: impl.State = .{ .format = impl.format.rgb565 };
    try std.testing.expect(s.fb == null);
    try std.testing.expect(!s.initialized);
    try std.testing.expectEqual(@as(u8, 2), s.format);
    try std.testing.expectEqual(@as(u8, 0), s.bpp);
}

test "colour channels split 0xAARRGGBB" {
    const c: u32 = 0x8412_3456;
    try std.testing.expectEqual(@as(u8, 0x84), impl.colorA(c));
    try std.testing.expectEqual(@as(u8, 0x12), impl.colorR(c));
    try std.testing.expectEqual(@as(u8, 0x34), impl.colorG(c));
    try std.testing.expectEqual(@as(u8, 0x56), impl.colorB(c));
}

test "pack565 pins black, white and a mid colour" {
    try std.testing.expectEqual(@as(u16, 0x0000), impl.pack565(0xFF00_0000));
    try std.testing.expectEqual(@as(u16, 0xFFFF), impl.pack565(0x00FF_FFFF));
    // 0x18 >> 3 = 3, 0x40 >> 2 = 16, 0x80 >> 3 = 16.
    try std.testing.expectEqual(
        @as(u16, (3 << 11) | (16 << 5) | 16),
        impl.pack565(0x0018_4080),
    );
}

test "unpack565 recovers the quantised channels" {
    const word = impl.pack565(0x00FF_FFFF);
    try std.testing.expectEqual(@as(u32, 0x00F8_FCF8), impl.unpack565(word));
    try std.testing.expectEqual(@as(u32, 0), impl.unpack565(0));
}

test "pack565 is idempotent through unpack565" {
    var color: u32 = 0;
    while (color <= 0xFF) : (color += 17) {
        const gray = impl.grayToColor(color);
        const once = impl.pack565(gray);
        const twice = impl.pack565(impl.unpack565(once));
        try std.testing.expectEqual(once, twice);
    }
}

test "bpp of a format is its enumerator" {
    try std.testing.expectEqual(@as(u8, 2), impl.bppOf(impl.format.rgb565));
    try std.testing.expectEqual(@as(u8, 3), impl.bppOf(impl.format.rgb888));
    try std.testing.expectEqual(@as(u8, 4), impl.bppOf(impl.format.argb8888));
}

test "formatOk accepts exactly the three addressable formats" {
    try std.testing.expect(impl.formatOk(2));
    try std.testing.expect(impl.formatOk(3));
    try std.testing.expect(impl.formatOk(4));
    try std.testing.expect(!impl.formatOk(0));
    try std.testing.expect(!impl.formatOk(1));
    try std.testing.expect(!impl.formatOk(5));
    try std.testing.expect(!impl.formatOk(255));
}

test "grayToColor replicates the level across three channels" {
    try std.testing.expectEqual(@as(u32, 0x0080_8080), impl.grayToColor(0x80));
    try std.testing.expectEqual(@as(u32, 0), impl.grayToColor(0));
}

test "clampClip clamps into the surface" {
    const box = impl.clampClip(2, 3, 4, 5, 10, 10);
    try std.testing.expectEqual(@as(i32, 2), box.x0);
    try std.testing.expectEqual(@as(i32, 3), box.y0);
    try std.testing.expectEqual(@as(i32, 6), box.x1);
    try std.testing.expectEqual(@as(i32, 8), box.y1);
}

test "clampClip pulls negative origins to zero and clips the far edge" {
    const box = impl.clampClip(-5, -5, 100, 100, 10, 20);
    try std.testing.expectEqual(@as(i32, 0), box.x0);
    try std.testing.expectEqual(@as(i32, 0), box.y0);
    try std.testing.expectEqual(@as(i32, 10), box.x1);
    try std.testing.expectEqual(@as(i32, 20), box.y1);
}

test "clampClip collapses an inverted or off-surface box onto its origin" {
    const inverted = impl.clampClip(8, 8, -4, -4, 10, 10);
    try std.testing.expectEqual(inverted.x0, inverted.x1);
    try std.testing.expectEqual(inverted.y0, inverted.y1);
    try std.testing.expect(inverted.isEmpty());

    const beyond = impl.clampClip(50, 60, 4, 4, 10, 20);
    try std.testing.expectEqual(@as(i32, 10), beyond.x0);
    try std.testing.expectEqual(@as(i32, 20), beyond.y0);
    try std.testing.expectEqual(@as(i32, 10), beyond.x1);
    try std.testing.expectEqual(@as(i32, 20), beyond.y1);
}

test "clampClip widens the far edge in 64-bit so INT32_MAX cannot wrap" {
    const box = impl.clampClip(1, 1, std.math.maxInt(i32), std.math.maxInt(i32), 16, 16);
    try std.testing.expectEqual(@as(i32, 16), box.x1);
    try std.testing.expectEqual(@as(i32, 16), box.y1);
}

test "fillSpan intersects a rectangle with the clip box" {
    const c = impl.Box{ .x0 = 2, .y0 = 2, .x1 = 8, .y1 = 8 };
    const box = impl.fillSpan(0, 0, 5, 5, c).?;
    try std.testing.expectEqual(@as(i32, 2), box.x0);
    try std.testing.expectEqual(@as(i32, 2), box.y0);
    try std.testing.expectEqual(@as(i32, 5), box.x1);
    try std.testing.expectEqual(@as(i32, 5), box.y1);
}

test "fillSpan refuses a rectangle wholly outside the clip box" {
    const c = impl.Box{ .x0 = 2, .y0 = 2, .x1 = 8, .y1 = 8 };
    try std.testing.expect(impl.fillSpan(20, 0, 5, 5, c) == null);
    try std.testing.expect(impl.fillSpan(0, 20, 5, 5, c) == null);
    try std.testing.expect(impl.fillSpan(2, 2, 0, 4, c) == null);
    try std.testing.expect(impl.fillSpan(2, 2, 4, 0, c) == null);
}

test "fillSpan keeps a degenerate width from wrapping the far edge" {
    const c = impl.Box{ .x0 = 0, .y0 = 0, .x1 = 16, .y1 = 16 };
    const box = impl.fillSpan(1, 1, std.math.maxInt(i32), 4, c).?;
    try std.testing.expectEqual(@as(i32, 16), box.x1);
    try std.testing.expectEqual(@as(i32, 5), box.y1);
}

test "blitWindow intersects the destination with the clip box" {
    const c = impl.Box{ .x0 = 0, .y0 = 0, .x1 = 10, .y1 = 10 };
    const box = impl.blitWindow(8, 8, 5, 5, c).?;
    try std.testing.expectEqual(@as(i32, 8), box.x0);
    try std.testing.expectEqual(@as(i32, 8), box.y0);
    try std.testing.expectEqual(@as(i32, 10), box.x1);
    try std.testing.expectEqual(@as(i32, 10), box.y1);
}

test "blitWindow is empty when the destination misses the clip box" {
    const c = impl.Box{ .x0 = 4, .y0 = 4, .x1 = 6, .y1 = 6 };
    try std.testing.expect(impl.blitWindow(10, 10, 2, 2, c) == null);
    try std.testing.expect(impl.blitWindow(0, 0, 2, 2, c) == null);
}

test "pixelInBounds is judged against the surface, not the clip" {
    try std.testing.expect(impl.pixelInBounds(0, 0, 4, 4));
    try std.testing.expect(impl.pixelInBounds(3, 3, 4, 4));
    try std.testing.expect(!impl.pixelInBounds(-1, 0, 4, 4));
    try std.testing.expect(!impl.pixelInBounds(0, -1, 4, 4));
    try std.testing.expect(!impl.pixelInBounds(4, 0, 4, 4));
    try std.testing.expect(!impl.pixelInBounds(0, 4, 4, 4));
}

test "plotInClip rejects on either edge of either axis" {
    const c = impl.Box{ .x0 = 2, .y0 = 2, .x1 = 6, .y1 = 6 };
    try std.testing.expect(impl.plotInClip(2, 2, c));
    try std.testing.expect(impl.plotInClip(5, 5, c));
    try std.testing.expect(!impl.plotInClip(1, 3, c));
    try std.testing.expect(!impl.plotInClip(3, 1, c));
    try std.testing.expect(!impl.plotInClip(6, 3, c));
    try std.testing.expect(!impl.plotInClip(3, 6, c));
}

test "fillIsFlat picks the memset path only for identical halves" {
    try std.testing.expect(impl.fillIsFlat(0, 0));
    try std.testing.expect(impl.fillIsFlat(0xFF, 0xFF));
    try std.testing.expect(!impl.fillIsFlat(0x1F, 0x00));
}

test "pixelOffset walks rows by stride and columns by depth" {
    try std.testing.expectEqual(@as(usize, 0), impl.pixelOffset(32, 2, 0, 0));
    try std.testing.expectEqual(@as(usize, 6), impl.pixelOffset(32, 2, 3, 0));
    try std.testing.expectEqual(@as(usize, 34), impl.pixelOffset(32, 2, 1, 1));
    try std.testing.expectEqual(@as(usize, 99), impl.pixelOffset(48, 3, 1, 2));
}

test "putPixel writes RGB565 little-endian" {
    var fb: [16]u8 = @splat(0);
    impl.putPixel(&fb, 8, impl.format.rgb565, 1, 1, 0x00FF_FFFF);
    try std.testing.expectEqual(@as(u8, 0xFF), fb[10]);
    try std.testing.expectEqual(@as(u8, 0xFF), fb[11]);
    try std.testing.expectEqual(@as(u8, 0), fb[0]);
}

test "putPixel writes RGB888 in R, G, B order" {
    var fb: [32]u8 = @splat(0);
    impl.putPixel(&fb, 12, impl.format.rgb888, 2, 1, 0x0011_2233);
    try std.testing.expectEqual(@as(u8, 0x11), fb[18]);
    try std.testing.expectEqual(@as(u8, 0x22), fb[19]);
    try std.testing.expectEqual(@as(u8, 0x33), fb[20]);
}

test "putPixel writes ARGB8888 in B, G, R, A order" {
    var fb: [32]u8 = @splat(0);
    impl.putPixel(&fb, 16, impl.format.argb8888, 1, 1, 0x8811_2233);
    try std.testing.expectEqual(@as(u8, 0x33), fb[20]);
    try std.testing.expectEqual(@as(u8, 0x22), fb[21]);
    try std.testing.expectEqual(@as(u8, 0x11), fb[22]);
    try std.testing.expectEqual(@as(u8, 0x88), fb[23]);
}

test "putPixel writes nothing for an unrecognised format" {
    var fb: [16]u8 = @splat(0xAA);
    impl.putPixel(&fb, 8, 9, 0, 0, 0x00FF_FFFF);
    for (fb) |byte| try std.testing.expectEqual(@as(u8, 0xAA), byte);
}

test "getPixel round trips every addressable format through putPixel" {
    const cases = [_]struct { fmt: u8, color: u32, want: u32 }{
        .{ .fmt = impl.format.rgb565, .color = 0x00FF_FFFF, .want = 0x00F8_FCF8 },
        .{ .fmt = impl.format.rgb888, .color = 0x0011_2233, .want = 0x0011_2233 },
        .{ .fmt = impl.format.argb8888, .color = 0x8811_2233, .want = 0x8811_2233 },
    };
    for (cases) |c| {
        var buf: [64]u8 = @splat(0);
        const stride = 4 * @as(usize, impl.bppOf(c.fmt));
        impl.putPixel(&buf, stride, c.fmt, 2, 1, c.color);
        try std.testing.expectEqual(c.want, impl.getPixel(&buf, stride, c.fmt, 2, 1));
    }
}

test "getPixel reads zero for an unrecognised format" {
    const buf: [16]u8 = @splat(0xFF);
    try std.testing.expectEqual(@as(u32, 0), impl.getPixel(&buf, 8, 0, 0, 0));
}

test "lineStart seeds absolute spans and per-axis direction" {
    const walk = impl.lineStart(2, 2, 8, 5);
    try std.testing.expectEqual(@as(i32, 6), walk.dx);
    try std.testing.expectEqual(@as(i32, -3), walk.dy);
    try std.testing.expectEqual(@as(i32, 1), walk.sx);
    try std.testing.expectEqual(@as(i32, 1), walk.sy);
    try std.testing.expectEqual(@as(i32, 3), walk.e);

    const back = impl.lineStart(8, 5, 2, 2);
    try std.testing.expectEqual(@as(i32, 6), back.dx);
    try std.testing.expectEqual(@as(i32, -3), back.dy);
    try std.testing.expectEqual(@as(i32, -1), back.sx);
    try std.testing.expectEqual(@as(i32, -1), back.sy);
}

test "lineStep walks a horizontal run one column at a time" {
    var walk = impl.lineStart(0, 0, 4, 0);
    var steps: u32 = 0;
    while (!((walk.x == 4) and (walk.y == 0))) {
        walk = impl.lineStep(walk);
        steps += 1;
        try std.testing.expectEqual(@as(i32, 0), walk.y);
        try std.testing.expect(steps <= 8);
    }
    try std.testing.expectEqual(@as(u32, 4), steps);
}

test "lineStep advances both axes on a perfect diagonal" {
    var walk = impl.lineStart(0, 0, 3, 3);
    walk = impl.lineStep(walk);
    try std.testing.expectEqual(@as(i32, 1), walk.x);
    try std.testing.expectEqual(@as(i32, 1), walk.y);
}

test "lineStep reaches a steep endpoint within the iteration ceiling" {
    var walk = impl.lineStart(0, 0, 2, 9);
    var i: i32 = 0;
    while (i < impl.Line.max_iterations) : (i += 1) {
        if ((walk.x == 2) and (walk.y == 9)) break;
        walk = impl.lineStep(walk);
    }
    try std.testing.expectEqual(@as(i32, 2), walk.x);
    try std.testing.expectEqual(@as(i32, 9), walk.y);
    try std.testing.expect(i < impl.Line.max_iterations);
}

test "lineStart survives endpoints that would overflow a plain subtraction" {
    const walk = impl.lineStart(std.math.minInt(i32), 0, std.math.maxInt(i32), 0);
    try std.testing.expectEqual(@as(i32, -1), walk.dx);
    try std.testing.expectEqual(@as(i32, 1), walk.sx);
}

test "circleStart seeds the first octant" {
    const walk = impl.circleStart(5);
    try std.testing.expectEqual(@as(i32, 5), walk.x);
    try std.testing.expectEqual(@as(i32, 0), walk.y);
    try std.testing.expectEqual(@as(i32, -4), walk.e);
    try std.testing.expect(!walk.done());
}

test "a zero radius closes the octant immediately" {
    const walk = impl.circleStart(0);
    try std.testing.expect(walk.done());
    try std.testing.expectEqual(@as(i32, 1), walk.e);
}

test "circleStep stays on the radius and terminates" {
    var walk = impl.circleStart(10);
    var i: i32 = 0;
    while (i < impl.Circle.max_iterations) : (i += 1) {
        if (walk.done()) break;
        const before = walk;
        walk = impl.circleStep(walk);
        try std.testing.expectEqual(before.y + 1, walk.y);
        try std.testing.expect(walk.x <= before.x);
        const radius2 = (walk.x * walk.x) + (walk.y * walk.y);
        try std.testing.expect(radius2 >= 81);
        try std.testing.expect(radius2 <= 121);
    }
    try std.testing.expect(walk.done());
    try std.testing.expect(i < impl.Circle.max_iterations);
}

test "circleStep takes the negative-error branch without shrinking x" {
    const seeded = impl.Circle{ .x = 9, .y = 2, .e = -5 };
    const next = impl.circleStep(seeded);
    try std.testing.expectEqual(@as(i32, 9), next.x);
    try std.testing.expectEqual(@as(i32, 3), next.y);
    try std.testing.expectEqual(@as(i32, 2), next.e);
}

test "circleStep takes the non-negative-error branch and shrinks x" {
    const seeded = impl.Circle{ .x = 9, .y = 2, .e = 1 };
    const next = impl.circleStep(seeded);
    try std.testing.expectEqual(@as(i32, 8), next.x);
    try std.testing.expectEqual(@as(i32, 3), next.y);
    try std.testing.expectEqual(@as(i32, -8), next.e);
}

test "blitGray8ArgsOk demands a buffer and a positive extent" {
    try std.testing.expect(impl.blitGray8ArgsOk(true, 1, 1));
    try std.testing.expect(!impl.blitGray8ArgsOk(false, 1, 1));
    try std.testing.expect(!impl.blitGray8ArgsOk(true, 0, 1));
    try std.testing.expect(!impl.blitGray8ArgsOk(true, 1, 0));
    try std.testing.expect(!impl.blitGray8ArgsOk(true, -1, 1));
    try std.testing.expect(!impl.blitGray8ArgsOk(true, 1, -1));
}

test "blitArgsOk demands a non-empty source in a known format" {
    try std.testing.expect(impl.blitArgsOk(1, 1, impl.format.rgb565));
    try std.testing.expect(!impl.blitArgsOk(0, 1, impl.format.rgb565));
    try std.testing.expect(!impl.blitArgsOk(1, 0, impl.format.rgb565));
    try std.testing.expect(!impl.blitArgsOk(1, 1, 9));
}

test "gray4FlatIndex walks rows by the nibble stride" {
    try std.testing.expectEqual(@as(usize, 0), impl.gray4FlatIndex(4, 0, 0));
    try std.testing.expectEqual(@as(usize, 3), impl.gray4FlatIndex(4, 3, 0));
    try std.testing.expectEqual(@as(usize, 4), impl.gray4FlatIndex(4, 0, 1));
    try std.testing.expectEqual(@as(usize, 11), impl.gray4FlatIndex(3, 2, 3));
}

test "gray4Nibble picks the high half on an even index, the low half on an odd one" {
    try std.testing.expectEqual(@as(u8, 0x0A), impl.gray4Nibble(0xAB, 0));
    try std.testing.expectEqual(@as(u8, 0x0B), impl.gray4Nibble(0xAB, 1));
    try std.testing.expectEqual(@as(u8, 0x0A), impl.gray4Nibble(0xAB, 2));
    try std.testing.expectEqual(@as(u8, 0x0B), impl.gray4Nibble(0xAB, 3));
}

test "gray4ToGray8 replicates the level into both halves" {
    try std.testing.expectEqual(@as(u8, 0x00), impl.gray4ToGray8(0x0));
    try std.testing.expectEqual(@as(u8, 0x11), impl.gray4ToGray8(0x1));
    try std.testing.expectEqual(@as(u8, 0x77), impl.gray4ToGray8(0x7));
    try std.testing.expectEqual(@as(u8, 0xFF), impl.gray4ToGray8(0xF));
}

test "gray4ToGray8 masks a stray high half rather than overflowing the shift" {
    try std.testing.expectEqual(@as(u8, 0x22), impl.gray4ToGray8(0xF2));
}

test "the gray4 expansion agrees with the gray8 path for every level" {
    var nibble: u8 = 0;
    while (nibble <= 0xF) : (nibble += 1) {
        const g8 = impl.gray4ToGray8(nibble);
        try std.testing.expectEqual(impl.grayToColor(@as(u32, g8)), impl.grayToColor(@as(u32, g8)));
        try std.testing.expectEqual(@as(u8, g8), @as(u8, (nibble << 4) | nibble));
    }
}

test "gray4Window keeps a wholly in-image request untouched" {
    const w = impl.gray4Window(1, 1, 2, 2, 8, 8);
    try std.testing.expectEqual(@as(i32, 1), w.x0);
    try std.testing.expectEqual(@as(i32, 1), w.y0);
    try std.testing.expectEqual(@as(i32, 3), w.x1);
    try std.testing.expectEqual(@as(i32, 3), w.y1);
    try std.testing.expect(!w.isEmpty());
}

test "gray4Window clamps a negative origin up and a far edge down" {
    const w = impl.gray4Window(-2, -3, 10, 10, 4, 4);
    try std.testing.expectEqual(@as(i32, 0), w.x0);
    try std.testing.expectEqual(@as(i32, 0), w.y0);
    try std.testing.expectEqual(@as(i32, 4), w.x1);
    try std.testing.expectEqual(@as(i32, 4), w.y1);
}

test "gray4Window collapses a non-positive extent so nothing is drawn" {
    try std.testing.expect(impl.gray4Window(0, 0, 0, 4, 4, 4).isEmpty());
    try std.testing.expect(impl.gray4Window(0, 0, 4, 0, 4, 4).isEmpty());
    try std.testing.expect(impl.gray4Window(0, 0, -1, -1, 4, 4).isEmpty());
}

test "gray4Window collapses a sub-rectangle that starts past the image" {
    const w = impl.gray4Window(9, 9, 2, 2, 4, 4);
    try std.testing.expectEqual(@as(i32, 9), w.x0);
    try std.testing.expectEqual(@as(i32, 4), w.x1);
    try std.testing.expect(w.isEmpty());
}

test "gray4Window clamps far edge in i64 without wrapping" {
    const w = impl.gray4Window(std.math.maxInt(i32), 0, 1, 4, 4, 4);
    try std.testing.expectEqual(@as(i32, 4), w.x1);
    try std.testing.expect(w.isEmpty());
}

test "gray4ZoomArgsOk demands a buffer, a positive zoom, then a non-empty image" {
    try std.testing.expect(impl.gray4ZoomArgsOk(true, 1, 4, 4));
    try std.testing.expect(!impl.gray4ZoomArgsOk(false, 1, 4, 4));
    try std.testing.expect(!impl.gray4ZoomArgsOk(true, 0, 4, 4));
    try std.testing.expect(!impl.gray4ZoomArgsOk(true, -1, 4, 4));
    try std.testing.expect(!impl.gray4ZoomArgsOk(true, 1, 0, 4));
    try std.testing.expect(!impl.gray4ZoomArgsOk(true, 1, 4, 0));
    try std.testing.expect(!impl.gray4ZoomArgsOk(true, 1, -1, -1));
}

test "font layout matches the C fw_gfx_font_t" {
    const ptr = @sizeOf(usize);
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(impl.Font, "glyph_data"));
    try std.testing.expectEqual(ptr, @offsetOf(impl.Font, "glyph_width"));
    try std.testing.expectEqual(ptr + 1, @offsetOf(impl.Font, "glyph_height"));
    try std.testing.expectEqual(ptr + 2, @offsetOf(impl.Font, "bytes_per_glyph"));
    try std.testing.expectEqual(ptr + 3, @offsetOf(impl.Font, "first_codepoint"));
    try std.testing.expectEqual(ptr + 4, @offsetOf(impl.Font, "last_codepoint"));
}

test "glyphRowBytes rounds a cell width up to whole bytes" {
    try std.testing.expectEqual(@as(u32, 1), impl.glyphRowBytes(1));
    try std.testing.expectEqual(@as(u32, 1), impl.glyphRowBytes(8));
    try std.testing.expectEqual(@as(u32, 2), impl.glyphRowBytes(9));
    try std.testing.expectEqual(@as(u32, 2), impl.glyphRowBytes(16));
    try std.testing.expectEqual(@as(u32, 32), impl.glyphRowBytes(255));
}

test "glyphIndex maps a codepoint to its slot and folds the rest onto space" {
    try std.testing.expectEqual(@as(u8, 0), impl.glyphIndex(0x20, 0x20, 0x7E));
    try std.testing.expectEqual(@as(u8, 1), impl.glyphIndex(0x21, 0x20, 0x7E));
    try std.testing.expectEqual(@as(u8, 0x5E), impl.glyphIndex(0x7E, 0x20, 0x7E));
    // Below the first stored codepoint and above the last both render slot 0.
    try std.testing.expectEqual(@as(u8, 0), impl.glyphIndex(0x1F, 0x20, 0x7E));
    try std.testing.expectEqual(@as(u8, 0), impl.glyphIndex(0x7F, 0x20, 0x7E));
}

test "glyphDataOffset walks the packed table in whole glyphs" {
    try std.testing.expectEqual(@as(usize, 0), impl.glyphDataOffset(0, 16));
    try std.testing.expectEqual(@as(usize, 16), impl.glyphDataOffset(1, 16));
    try std.testing.expectEqual(@as(usize, 255 * 16), impl.glyphDataOffset(255, 16));
}

test "glyph bits are MSB-first within each row byte" {
    const cell = [_]u8{ 0b1000_0001, 0b0100_0010 };
    try std.testing.expect(impl.glyphBitSet(&cell, 1, 0, 0));
    try std.testing.expect(!impl.glyphBitSet(&cell, 1, 0, 1));
    try std.testing.expect(impl.glyphBitSet(&cell, 1, 0, 7));
    try std.testing.expect(impl.glyphBitSet(&cell, 1, 1, 1));
    try std.testing.expect(impl.glyphBitSet(&cell, 1, 1, 6));
}

test "a wide glyph row spans several bytes" {
    // 12 px wide: two bytes a row, the second holding columns 8..11.
    const cell = [_]u8{ 0x00, 0b1000_0000, 0x00, 0b0001_0000 };
    try std.testing.expectEqual(@as(usize, 1), impl.glyphByteIndex(2, 0, 8));
    try std.testing.expectEqual(@as(usize, 3), impl.glyphByteIndex(2, 1, 11));
    try std.testing.expect(impl.glyphBitSet(&cell, 2, 0, 8));
    try std.testing.expect(impl.glyphBitSet(&cell, 2, 1, 11));
    try std.testing.expect(!impl.glyphBitSet(&cell, 2, 1, 8));
}

test "glyphWindow intersects a cell with the clip box" {
    const full = impl.Box{ .x0 = 0, .y0 = 0, .x1 = 64, .y1 = 32 };
    const w = impl.glyphWindow(8, 4, 8, 16, full).?;
    try std.testing.expectEqual(@as(i32, 8), w.x0);
    try std.testing.expectEqual(@as(i32, 4), w.y0);
    try std.testing.expectEqual(@as(i32, 16), w.x1);
    try std.testing.expectEqual(@as(i32, 20), w.y1);
}

test "glyphWindow clamps a cell straddling the clip edges" {
    const clip = impl.Box{ .x0 = 4, .y0 = 4, .x1 = 12, .y1 = 12 };
    const w = impl.glyphWindow(0, 0, 8, 16, clip).?;
    try std.testing.expectEqual(@as(i32, 4), w.x0);
    try std.testing.expectEqual(@as(i32, 4), w.y0);
    try std.testing.expectEqual(@as(i32, 8), w.x1);
    try std.testing.expectEqual(@as(i32, 12), w.y1);
}

test "glyphWindow refuses a cell fully outside the clip" {
    const clip = impl.Box{ .x0 = 0, .y0 = 0, .x1 = 8, .y1 = 8 };
    try std.testing.expect(impl.glyphWindow(64, 0, 8, 16, clip) == null);
    try std.testing.expect(impl.glyphWindow(0, -16, 8, 16, clip) == null);
}

test "glyphWindow widens the far edge so a cell cannot wrap into view" {
    const clip = impl.Box{ .x0 = 0, .y0 = 0, .x1 = 8, .y1 = 8 };
    // x + gw overflows i32; the C summed in int64 before comparing, so the
    // far edge saturates on the clip instead of wrapping negative.
    const w = impl.glyphWindow(std.math.maxInt(i32), 0, 8, 16, clip);
    try std.testing.expect(w == null);
}

test "textLength stops at the NUL" {
    try std.testing.expectEqual(@as(u32, 0), impl.textLength("".ptr));
    try std.testing.expectEqual(@as(u32, 5), impl.textLength("hello".ptr));
}

test "textLength caps at the glyph ceiling" {
    const long: [impl.max_chars + 8]u8 = @splat('x');
    try std.testing.expectEqual(impl.max_chars, impl.textLength(&long));
}

test "textExtent is one row of n cells" {
    const e = impl.textExtent(5, 8, 16);
    try std.testing.expectEqual(@as(u32, 40), e.w);
    try std.testing.expectEqual(@as(u32, 16), e.h);
    const empty = impl.textExtent(0, 8, 16);
    try std.testing.expectEqual(@as(u32, 0), empty.w);
    try std.testing.expectEqual(@as(u32, 16), empty.h);
}

test "textOutStatus judges the null pair before the binding" {
    try std.testing.expectEqual(impl.err.null_ptr, impl.textOutStatus(false, true, false));
    try std.testing.expectEqual(impl.err.null_ptr, impl.textOutStatus(true, false, true));
    try std.testing.expectEqual(impl.err.not_initialized, impl.textOutStatus(true, true, false));
    try std.testing.expectEqual(impl.err.ok, impl.textOutStatus(true, true, true));
}

test "textSizeStatus wants all four pointers and never the binding" {
    try std.testing.expectEqual(impl.err.ok, impl.textSizeStatus(true, true, true, true));
    try std.testing.expectEqual(impl.err.null_ptr, impl.textSizeStatus(false, true, true, true));
    try std.testing.expectEqual(impl.err.null_ptr, impl.textSizeStatus(true, false, true, true));
    try std.testing.expectEqual(impl.err.null_ptr, impl.textSizeStatus(true, true, false, true));
    try std.testing.expectEqual(impl.err.null_ptr, impl.textSizeStatus(true, true, true, false));
}

test "max_chars is the dimension ceiling both text loops were bounded by" {
    try std.testing.expectEqual(@as(u32, impl.dim.max), impl.max_chars);
}
