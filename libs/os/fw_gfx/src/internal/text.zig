//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Face-aware text metrics and rasterisation shared by the fw_gfx entry
//! points. Sans remains the bundled fixed cell face; Literata uses the
//! checked-in 2-bit atlas generated from the licensed Latin-1 subset.

const std = @import("std");
const atlas = @import("font_literata.zig");
const bitmap = @import("font_8x16.zig");
const display_atlas = @import("font_display.zig");

/// The Literata and display atlases, for tests that check them directly.
const literata = atlas;
pub const display = display_atlas;

/// Font family selected by a text rendering call.
pub const Face = enum(u8) {
    sans = 0,
    serif = 1,
};

/// Stroke weight selected independently from the text family.
pub const Weight = enum(u8) {
    regular = 0,
    bold = 1,
};

/// Legacy IBM font dimensions retained for sans measurement.
pub const sans = struct {
    pub const width: u8 = 8;
    pub const height: u8 = 16;
};

/// Pixel output callback used by the pure atlas renderer.
pub const PixelFn = *const fn (user: ?*anyopaque, x: i32, y: i32, color: u32) callconv(.c) void;

/// Measured dimensions of a single-line text run.
pub const Extent = struct {
    width: u32,
    height: u32,
};

const max_bytes: usize = 4096;
const replacement_codepoint: u32 = 0x3F;
const mask_byte: u32 = 0xFF;
const coverage_levels = [_]u32{ 0, 85, 170, 255 };
const rgba_shifts = [_]u5{ 16, 8, 0 };

/// Measure a NUL-terminated run. Invalid or unsupported Unicode scalars each
/// occupy the replacement glyph, matching the draw path exactly.
pub fn measure(text: [*:0]const u8, face: Face) Extent {
    return measureWeightSlice(boundedSlice(text), face, .regular);
}

/// Measure the visible bounds of a run at the selected weight. Bold expands
/// the final visible edge by one pixel, matching the rasterizer.
pub fn measureWeight(text: [*:0]const u8, face: Face, weight: Weight) Extent {
    return measureWeightSlice(boundedSlice(text), face, weight);
}

fn measureWeightSlice(bytes: []const u8, face: Face, weight: Weight) Extent {
    if (face == .sans) {
        const width = @as(u32, @intCast(bytes.len)) * sans.width;
        return .{ .width = width + @intFromBool(weight == .bold and bytes.len > 0), .height = sans.height };
    }

    var extent = Extent{ .width = 0, .height = @as(u32, atlas.ascent + atlas.descent) };
    var offset: usize = 0;
    while (offset < bytes.len) {
        const decoded = decode(bytes, offset);
        const glyph = lookup(decoded.codepoint);
        extent.width +|= @intCast(glyph.advance);
        offset += decoded.byte_count;
    }
    if (weight == .bold and extent.width > 0) extent.width += 1;
    return extent;
}

/// Draw the bundled 8x16 sans face into an injected pixel sink.
pub fn drawSans(
    text: [*:0]const u8,
    x: i32,
    y: i32,
    fg: u32,
    bg: u32,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    drawSansWeightSlice(boundedSlice(text), x, y, fg, bg, .regular, user, put_pixel);
}

/// Draw the IBM bitmap face and expand bold strokes by one pixel rightward.
pub fn drawSansWeight(
    text: [*:0]const u8,
    x: i32,
    y: i32,
    fg: u32,
    bg: u32,
    weight: Weight,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    drawSansWeightSlice(boundedSlice(text), x, y, fg, bg, weight, user, put_pixel);
}

fn drawSansWeightSlice(
    bytes: []const u8,
    x: i32,
    y: i32,
    fg: u32,
    bg: u32,
    weight: Weight,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    for (bytes, 0..) |ch, offset| {
        const glyph = bitmap.glyph(ch) orelse bitmap.glyph(0x3F).?;
        for (glyph, 0..) |row_bits, row| {
            for (0..bitmap.geometry.width) |col| {
                const on = row_bits & (@as(u8, 1) << @intCast(7 - col)) != 0;
                put_pixel(user, x +% @as(i32, @intCast(offset * bitmap.geometry.width + col)), y +% @as(i32, @intCast(row)), if (on) fg else bg);
            }
        }
    }

    if (weight == .bold) {
        for (bytes, 0..) |ch, offset| {
            const glyph = bitmap.glyph(ch) orelse bitmap.glyph(0x3F).?;
            for (glyph, 0..) |row_bits, row| {
                for (0..bitmap.geometry.width) |col| {
                    const on = row_bits & (@as(u8, 1) << @intCast(7 - col)) != 0;
                    if (on) {
                        put_pixel(
                            user,
                            x +% @as(i32, @intCast(offset * bitmap.geometry.width + col + 1)),
                            y +% @as(i32, @intCast(row)),
                            fg,
                        );
                    }
                }
            }
        }
    }
}

/// Draw a Literata run into an injected pixel sink. Background fills the full
/// advance cell; glyph coverage blends foreground and background in 2-bit steps.
pub fn drawSerif(
    text: [*:0]const u8,
    x: i32,
    y: i32,
    fg: u32,
    bg: u32,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    drawSerifWeightSlice(boundedSlice(text), x, y, fg, bg, .regular, user, put_pixel);
}

/// Draw a Literata run with a one-pixel rightward stroke expansion for bold.
pub fn drawSerifWeight(
    text: [*:0]const u8,
    x: i32,
    y: i32,
    fg: u32,
    bg: u32,
    weight: Weight,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    drawSerifWeightSlice(boundedSlice(text), x, y, fg, bg, weight, user, put_pixel);
}

fn drawSerifWeightSlice(
    bytes: []const u8,
    x: i32,
    y: i32,
    fg: u32,
    bg: u32,
    weight: Weight,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    const line_height: i32 = atlas.ascent + atlas.descent;
    var pen_x = x;
    var offset: usize = 0;
    while (offset < bytes.len) {
        const decoded = decode(bytes, offset);
        const glyph = lookup(decoded.codepoint);
        paintBackground(pen_x, y, glyph.advance, line_height, bg, user, put_pixel);
        if (weight == .bold) paintBackground(pen_x +% glyph.advance, y, 1, line_height, bg, user, put_pixel);
        pen_x +%= glyph.advance;
        offset += decoded.byte_count;
    }

    pen_x = x;
    offset = 0;
    while (offset < bytes.len) {
        const decoded = decode(bytes, offset);
        const glyph = lookup(decoded.codepoint);
        paintGlyph(pen_x, y, glyph, fg, bg, user, put_pixel, false);
        if (weight == .bold) paintGlyph(pen_x, y, glyph, fg, bg, user, put_pixel, true);
        pen_x +%= glyph.advance;
        offset += decoded.byte_count;
    }
}

/// Measure one of the five reading sizes using the matching face metrics.
fn measureScaled(bytes: []const u8, face: Face, size: u8) Extent {
    return measureScaledWeight(bytes, face, .regular, size);
}

/// Measure a face and stroke weight at the selected reading size.
fn measureScaledWeight(bytes: []const u8, face: Face, weight: Weight, size: u8) Extent {
    const numerator: u32 = @intCast(scaleNumerator(size));
    const base = measureWeightSlice(bytes, face, weight);
    return .{
        .width = @intCast((@as(u64, base.width) * numerator + 5) / 6),
        .height = @intCast((@as(u64, base.height) * numerator + 5) / 6),
    };
}

/// Measure a complete face, weight and size selection for widget style callbacks.
pub fn measureStyle(text: [*:0]const u8, face: Face, weight: Weight, size: u8) Extent {
    const bytes = boundedSlice(text);
    if (display_atlas.get(@backingInt(face), @backingInt(weight), size)) |selected| {
        return measureDisplay(bytes, selected);
    }
    return measureScaledWeight(bytes, face, weight, size);
}

fn measureDisplay(bytes: []const u8, selected: display_atlas.Atlas) Extent {
    var extent = Extent{ .width = 0, .height = @intCast(selected.ascent + selected.descent) };
    var offset: usize = 0;
    while (offset < bytes.len) {
        const decoded = decode(bytes, offset);
        extent.width +|= @intCast(lookupDisplay(selected, decoded.codepoint).advance);
        offset += decoded.byte_count;
    }
    return extent;
}

/// Draw face, weight and size selections without stretching the reading atlas.
pub fn drawStyle(
    text: [*:0]const u8,
    x: i32,
    y: i32,
    face: Face,
    weight: Weight,
    size: u8,
    fg: u32,
    bg: u32,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    const bytes = boundedSlice(text);
    if (display_atlas.get(@backingInt(face), @backingInt(weight), size)) |selected| {
        drawDisplay(bytes, x, y, selected, fg, bg, user, put_pixel);
        return;
    }
    drawScaledWeight(bytes, x, y, face, weight, size, fg, bg, user, put_pixel);
}

fn drawDisplay(
    bytes: []const u8,
    x: i32,
    y: i32,
    selected: display_atlas.Atlas,
    fg: u32,
    bg: u32,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    const line_height = selected.ascent + selected.descent;
    var pen_x = x;
    var offset: usize = 0;
    while (offset < bytes.len) {
        const decoded = decode(bytes, offset);
        const glyph = lookupDisplay(selected, decoded.codepoint);
        paintBackground(pen_x, y, glyph.advance, line_height, bg, user, put_pixel);
        pen_x +%= glyph.advance;
        offset += decoded.byte_count;
    }

    pen_x = x;
    offset = 0;
    while (offset < bytes.len) {
        const decoded = decode(bytes, offset);
        const glyph = lookupDisplay(selected, decoded.codepoint);
        paintDisplayGlyph(pen_x, y, selected, glyph, fg, bg, user, put_pixel);
        pen_x +%= glyph.advance;
        offset += decoded.byte_count;
    }
}

fn lookupDisplay(selected: display_atlas.Atlas, codepoint: u32) display_atlas.Glyph {
    return lookupDisplayExact(selected, codepoint) orelse lookupDisplayExact(selected, replacement_codepoint).?;
}

fn lookupDisplayExact(selected: display_atlas.Atlas, codepoint: u32) ?display_atlas.Glyph {
    var low: usize = 0;
    var high: usize = selected.glyph_count;
    while (low < high) {
        const middle = low + (high - low) / 2;
        const current = selected.glyphAt(middle);
        if (current.codepoint < codepoint) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }
    if (low < selected.glyph_count and selected.glyphAt(low).codepoint == codepoint) return selected.glyphAt(low);
    return null;
}

fn paintDisplayGlyph(
    pen_x: i32,
    line_y: i32,
    selected: display_atlas.Atlas,
    glyph: display_atlas.Glyph,
    fg: u32,
    bg: u32,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    const top = line_y +% glyph.top;
    var decoder = selected.decoder(glyph.offset);
    var row: usize = 0;
    while (row < glyph.height) : (row += 1) {
        var col: usize = 0;
        while (col < glyph.width) : (col += 1) {
            const alpha = coverage_levels[decoder.next()];
            if (alpha == 0) continue;
            put_pixel(
                user,
                pen_x +% glyph.left +% @as(i32, @intCast(col)),
                top +% @as(i32, @intCast(row)),
                blend(fg, bg, alpha),
            );
        }
    }
}

const ScaledSink = struct {
    user: ?*anyopaque,
    put_pixel: PixelFn,
    origin_x: i32,
    origin_y: i32,
    numerator: i32,
};

fn scaleCoordinate(value: i32, origin: i32, numerator: i32) i32 {
    return origin +% @divFloor((value -% origin) *% numerator, 6);
}

/// Map a source pixel to all output pixels covered by its scaled cell.
fn putScaled(user: ?*anyopaque, x: i32, y: i32, color: u32) callconv(.c) void {
    const sink: *const ScaledSink = @ptrCast(@alignCast(user orelse return));
    const x0 = scaleCoordinate(x, sink.origin_x, sink.numerator);
    const x1 = scaleCoordinate(x +% 1, sink.origin_x, sink.numerator);
    const y0 = scaleCoordinate(y, sink.origin_y, sink.numerator);
    const y1 = scaleCoordinate(y +% 1, sink.origin_y, sink.numerator);
    var py = y0;
    while (py < y1) : (py += 1) {
        var px = x0;
        while (px < x1) : (px += 1) sink.put_pixel(sink.user, px, py, color);
    }
}

/// Draw sans or Literata text at one of five sizes while preserving each face's
/// glyph shapes. Size three is the original face metric.
fn drawScaled(
    bytes: []const u8,
    x: i32,
    y: i32,
    face: Face,
    size: u8,
    fg: u32,
    bg: u32,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    drawScaledWeight(bytes, x, y, face, .regular, size, fg, bg, user, put_pixel);
}

/// Draw a weighted face at one of five reading sizes.
fn drawScaledWeight(
    bytes: []const u8,
    x: i32,
    y: i32,
    face: Face,
    weight: Weight,
    size: u8,
    fg: u32,
    bg: u32,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    const sink = ScaledSink{
        .user = user,
        .put_pixel = put_pixel,
        .origin_x = x,
        .origin_y = y,
        .numerator = scaleNumerator(size),
    };
    const sink_ptr: ?*anyopaque = @ptrCast(@constCast(&sink));
    if (face == .sans) {
        drawSansWeightSlice(bytes, x, y, fg, bg, weight, sink_ptr, putScaled);
    } else {
        drawSerifWeightSlice(bytes, x, y, fg, bg, weight, sink_ptr, putScaled);
    }
}

/// Sizes 1-5 span two-thirds through four-thirds of the base face metrics.
fn scaleNumerator(size: u8) i32 {
    return switch (size) {
        0, 3 => 6,
        1 => 4,
        2 => 5,
        4 => 7,
        5 => 8,
        else => 6,
    };
}

/// Slice a NUL-terminated string capped at the existing fw_gfx text walk limit.
fn boundedSlice(text: [*:0]const u8) []const u8 {
    var length: usize = 0;
    while (length < max_bytes and text[length] != 0) : (length += 1) {}
    return text[0..length];
}

/// One decoded scalar and the number of input bytes consumed.
const Decoded = struct {
    codepoint: u32,
    byte_count: usize,
};

/// Decode one UTF-8 scalar. Ill-formed sequences consume one byte so a
/// truncated sequence cannot read past the slice end.
fn decode(bytes: []const u8, offset: usize) Decoded {
    const first = bytes[offset];
    if (first < 0x80) return .{ .codepoint = first, .byte_count = 1 };

    const length: usize = if (first >= 0xC2 and first <= 0xDF) 2 else if (first >= 0xE0 and first <= 0xEF) 3 else if (first >= 0xF0 and first <= 0xF4) 4 else return replacement();
    if (offset + length > bytes.len) return replacement();
    var sequence: [4]u8 = .{ 0, 0, 0, 0 };
    sequence[0] = first;
    var i: usize = 1;
    while (i < length) : (i += 1) {
        const byte = bytes[offset + i];
        if (byte == 0 or byte & 0xC0 != 0x80) return replacement();
        sequence[i] = byte;
    }
    const cp = std.unicode.utf8Decode(sequence[0..length]) catch return replacement();
    return .{ .codepoint = cp, .byte_count = length };
}

/// U+FFFD is not in this atlas, so malformed input maps directly to '?'.
fn replacement() Decoded {
    return .{ .codepoint = replacement_codepoint, .byte_count = 1 };
}

/// Find a glyph in the small sorted atlas, falling back to '?' if absent.
fn lookup(codepoint: u32) atlas.Glyph {
    return lookupExact(codepoint) orelse lookupExact(replacement_codepoint).?;
}

/// Find an exact codepoint without applying replacement fallback.
fn lookupExact(codepoint: u32) ?atlas.Glyph {
    var low: usize = 0;
    var high: usize = atlas.glyph_count;
    while (low < high) {
        const middle = low + (high - low) / 2;
        const current = atlas.glyphAt(middle);
        if (current.codepoint < codepoint) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }
    if (low < atlas.glyph_count and atlas.glyphAt(low).codepoint == codepoint) return atlas.glyphAt(low);
    return null;
}

/// Fill the advance cell with the requested background color.
fn paintBackground(
    x: i32,
    y: i32,
    width: i16,
    height: i32,
    color: u32,
    user: ?*anyopaque,
    put_pixel: PixelFn,
) void {
    var row: i32 = 0;
    while (row < height) : (row += 1) {
        var col: i32 = 0;
        while (col < width) : (col += 1) put_pixel(user, x +% col, y +% row, color);
    }
}

/// Blend one packed atlas glyph over its background using shared metrics.
fn paintGlyph(
    pen_x: i32,
    line_y: i32,
    glyph: atlas.Glyph,
    fg: u32,
    bg: u32,
    user: ?*anyopaque,
    put_pixel: PixelFn,
    bold_expand: bool,
) void {
    const top = line_y +% glyph.top;
    const output_width = @as(usize, glyph.width) + @intFromBool(bold_expand);
    var decoder = atlas.decoder(glyph.offset);
    var row: usize = 0;
    while (row < glyph.height) : (row += 1) {
        var previous: u8 = 0;
        var col: usize = 0;
        while (col < output_width) : (col += 1) {
            const current = if (col < glyph.width) decoder.next() else 0;
            const level = coverage_levels[@max(current, if (bold_expand) previous else 0)];
            previous = current;
            if (level == 0) continue;
            const px = pen_x +% glyph.left +% @as(i32, @intCast(col));
            const py = top +% @as(i32, @intCast(row));
            put_pixel(user, px, py, blend(fg, bg, level));
        }
    }
}

/// Interpolate 24-bit RGB channels for one 2-bit atlas coverage level.
fn blend(fg: u32, bg: u32, alpha: u32) u32 {
    var color: u32 = 0;
    for (rgba_shifts) |shift| {
        const foreground = (fg >> shift) & mask_byte;
        const background = (bg >> shift) & mask_byte;
        const channel = (foreground * alpha + background * (mask_byte - alpha) + 127) / mask_byte;
        color |= channel << shift;
    }
    return color;
}

const test_sut = @This();

test "face metrics retain IBM dimensions and use Literata proportional runs" {
    const sans_ext = test_sut.measure("Library", .sans);
    const serif = test_sut.measure("Library", .serif);
    try std.testing.expectEqual(@as(u32, 56), sans_ext.width);
    try std.testing.expectEqual(@as(u32, 16), sans_ext.height);
    try std.testing.expect(serif.width != sans_ext.width);
    try std.testing.expect(serif.height > sans_ext.height);
}

test "Latin-1 and typographic glyphs decode and draw their own atlas pixels" {
    const plain = test_sut.measure("Cafe", .serif);
    const accented = test_sut.measure("Caf\xC3\xA9", .serif);
    const quotes = test_sut.measure("\xE2\x80\x9Cbook\xE2\x80\x9D", .serif);
    try std.testing.expectEqual(plain.width, accented.width);
    try std.testing.expect(quotes.width > 0);

    var accent_pixels = PixelRecorder{};
    var replacement_pixels = PixelRecorder{};
    test_sut.drawSerif("\xC3\xA9", 5, 7, 0, 0xFFFFFF, &accent_pixels, PixelRecorder.putPixel);
    test_sut.drawSerif("?", 5, 7, 0, 0xFFFFFF, &replacement_pixels, PixelRecorder.putPixel);
    try std.testing.expect(accent_pixels.ink_pixels != replacement_pixels.ink_pixels);
}

test "draw and measure use the same advance for a mixed UTF-8 run" {
    const sample = "A\xC3\xA9\xE2\x80\x94Z";
    const extent = test_sut.measure(sample, .serif);
    var pixels = PixelRecorder{};
    test_sut.drawSerif(sample, 11, 4, 0, 0xFFFFFF, &pixels, PixelRecorder.putPixel);
    try std.testing.expectEqual(@as(i32, 11) + @as(i32, @intCast(extent.width)) - 1, pixels.rightmost);
    try std.testing.expect(pixels.ink_pixels > 0);
}

test "invalid UTF-8 and valid unsupported scalars use replacement metrics" {
    const repl_ext = test_sut.measure("?", .serif);
    try std.testing.expectEqual(repl_ext.width, test_sut.measure("\x80", .serif).width);
    try std.testing.expectEqual(repl_ext.width, test_sut.measure("\xF0\x9F", .serif).width / 2);
    try std.testing.expectEqual(repl_ext.width, test_sut.measure("\xE2\x98\x83", .serif).width);
}

const PixelRecorder = struct {
    ink_pixels: usize = 0,
    rightmost: i32 = -1,
    topmost: i32 = std.math.maxInt(i32),
    bottommost: i32 = std.math.minInt(i32),

    fn putPixel(user: ?*anyopaque, x: i32, y: i32, color: u32) callconv(.c) void {
        const recorder: *PixelRecorder = @ptrCast(@alignCast(user.?));
        if (color != 0xFFFFFF) {
            recorder.ink_pixels += 1;
            recorder.topmost = @min(recorder.topmost, y);
            recorder.bottommost = @max(recorder.bottommost, y);
        }
        recorder.rightmost = @max(recorder.rightmost, x);
    }
};

test "bold face expands visible bounds and adds ink for sans and serif" {
    const regular_serif = test_sut.measure("Head", .serif);
    const bold_serif = test_sut.measureWeight("Head", .serif, .bold);
    try std.testing.expectEqual(regular_serif.width + 1, bold_serif.width);
    try std.testing.expectEqual(regular_serif.height, bold_serif.height);

    var regular_pixels = PixelRecorder{};
    var bold_pixels = PixelRecorder{};
    test_sut.drawSerif("Head", 3, 4, 0, 0xFFFFFF, &regular_pixels, PixelRecorder.putPixel);
    test_sut.drawSerifWeight("Head", 3, 4, 0, 0xFFFFFF, .bold, &bold_pixels, PixelRecorder.putPixel);
    try std.testing.expect(bold_pixels.ink_pixels > regular_pixels.ink_pixels);
    try std.testing.expectEqual(3 + @as(i32, @intCast(bold_serif.width)) - 1, bold_pixels.rightmost);

    const regular_sans = test_sut.measure("Head", .sans);
    const bold_sans = test_sut.measureWeight("Head", .sans, .bold);
    try std.testing.expectEqual(regular_sans.width + 1, bold_sans.width);
}

test "Literata v2 decodes every glyph to its declared pixel count" {
    try std.testing.expectEqual(@as(u8, 2), atlas.bytes[4]);
    try std.testing.expectEqual(@as(u8, 1), atlas.bytes[5]);
    for (0..atlas.glyph_count) |index| {
        const glyph = atlas.glyphAt(index);
        var decoder = atlas.decoder(glyph.offset);
        for (0..@as(usize, glyph.width) * glyph.height) |_| {
            try std.testing.expect(decoder.next() <= 3);
        }
    }
}

test "native display atlases measure and draw sans and serif at all display sizes" {
    const cases = [_]struct { face: test_sut.Face, weight: test_sut.Weight, size: u8, minimum_height: u32 }{
        .{ .face = .serif, .weight = .regular, .size = 6, .minimum_height = 38 },
        .{ .face = .sans, .weight = .bold, .size = 6, .minimum_height = 38 },
        .{ .face = .serif, .weight = .bold, .size = 7, .minimum_height = 68 },
        .{ .face = .sans, .weight = .regular, .size = 7, .minimum_height = 68 },
        .{ .face = .serif, .weight = .regular, .size = 8, .minimum_height = 120 },
        .{ .face = .sans, .weight = .bold, .size = 8, .minimum_height = 120 },
    };
    for (cases) |case| {
        const measured = test_sut.measureStyle("09:41", case.face, case.weight, case.size);
        try std.testing.expect(measured.width > 0);
        var pixels = PixelRecorder{};
        test_sut.drawStyle("09:41", 10, 12, case.face, case.weight, case.size, 0, 0xFFFFFF, &pixels, PixelRecorder.putPixel);
        try std.testing.expect(pixels.ink_pixels > 0);
    }
}

test "serif and every native display atlas keep ink inside the line box" {
    const line_y: i32 = 200;
    var reading_pixels = PixelRecorder{};
    test_sut.drawSerif("Hj", 10, line_y, 0, 0xFFFFFF, &reading_pixels, PixelRecorder.putPixel);
    const reading_height: i32 = @intCast(test_sut.measure("Hj", .serif).height);
    try std.testing.expect(reading_pixels.ink_pixels > 0);
    try std.testing.expect(reading_pixels.topmost >= line_y);
    try std.testing.expect(reading_pixels.bottommost < line_y + reading_height);

    for (0..2) |face_index| {
        for (0..2) |weight_index| {
            for (6..9) |size| {
                var pixels = PixelRecorder{};
                const face: test_sut.Face = if (face_index == 0) .sans else .serif;
                const weight: test_sut.Weight = if (weight_index == 0) .regular else .bold;
                const sample: [:0]const u8 = if (size == 8) "09:41" else "Hj";
                test_sut.drawStyle(sample, 10, line_y, face, weight, @intCast(size), 0, 0xFFFFFF, &pixels, PixelRecorder.putPixel);
                const height: i32 = @intCast(test_sut.measureStyle(sample, face, weight, @intCast(size)).height);
                try std.testing.expect(pixels.ink_pixels > 0);
                try std.testing.expect(pixels.topmost >= line_y);
                try std.testing.expect(pixels.bottommost < line_y + height);
            }
        }
    }
    try std.testing.expectEqual(@as(usize, 12), 2 * 2 * 3);
}

test "reader atlases provide five native regular sizes for both faces" {
    const expected_heights = [_][2]u32{
        .{ 46, 36 },
        .{ 52, 41 },
        .{ 57, 45 },
        .{ 66, 52 },
        .{ 79, 62 },
    };
    for (1..6) |size| {
        for (0..2) |face_index| {
            const face: test_sut.Face = if (face_index == 0) .serif else .sans;
            const measured = test_sut.measureStyle("Hj", face, .regular, @intCast(size));
            try std.testing.expectEqual(expected_heights[size - 1][face_index], measured.height);
            var pixels = PixelRecorder{};
            test_sut.drawStyle("Hj", 10, 20, face, .regular, @intCast(size), 0, 0xFFFFFF, &pixels, PixelRecorder.putPixel);
            try std.testing.expect(pixels.ink_pixels > 0);
            try std.testing.expect(pixels.topmost >= 20);
            try std.testing.expect(pixels.bottommost < 20 + @as(i32, @intCast(measured.height)));
        }
    }
}

test "default reader size, step three and body 38 use the same native atlas" {
    for (0..2) |face_index| {
        const face: test_sut.Face = if (face_index == 0) .serif else .sans;
        const default = test_sut.measureStyle("reader", face, .regular, 0);
        const step_three = test_sut.measureStyle("reader", face, .regular, 3);
        const body_38 = test_sut.measureStyle("reader", face, .regular, 6);
        try std.testing.expectEqual(step_three.width, default.width);
        try std.testing.expectEqual(body_38.width, step_three.width);
        try std.testing.expectEqual(step_three.height, default.height);
        try std.testing.expectEqual(body_38.height, step_three.height);
    }
}

test "all native reader atlases decode every glyph" {
    for (0..2) |face_index| {
        for ([_]u8{ 1, 2, 4, 5 }) |size| {
            const selected = display_atlas.get(@intCast(face_index), 0, size).?;
            try std.testing.expectEqual(@as(u8, 2), selected.bytes[4]);
            try std.testing.expectEqual(@as(u8, 1), selected.bytes[5]);
            for (0..selected.glyph_count) |glyph_index| {
                const glyph = selected.glyphAt(glyph_index);
                var decoder = selected.decoder(glyph.offset);
                for (0..@as(usize, glyph.width) * glyph.height) |_| {
                    try std.testing.expect(decoder.next() <= 3);
                }
            }
        }
    }
}

test "synthetic serif bold display glyphs retain fill and solid H stems" {
    const samples = "Hoen0123456789";
    for (6..9) |size| {
        const regular = display_atlas.get(1, 0, @intCast(size)).?;
        const bold = display_atlas.get(1, 1, @intCast(size)).?;
        for (samples) |character| {
            const codepoint: u32 = character;
            const regular_glyph = findDisplayGlyph(regular, codepoint) orelse continue;
            try std.testing.expect(findDisplayGlyph(bold, codepoint) != null);
            const bold_glyph = findDisplayGlyph(bold, codepoint).?;
            try std.testing.expect(
                displayInk(bold, bold_glyph) >= displayInk(regular, regular_glyph),
            );
        }

        if (findDisplayGlyph(bold, 'H')) |glyph| {
            const first_stem_y = glyph.height / 4;
            var first_x: ?usize = null;
            var last_x: ?usize = null;
            for (0..glyph.width) |x| {
                if (displayCoverage(bold, glyph, x, first_stem_y) != 0) {
                    first_x = first_x orelse x;
                    last_x = x;
                }
            }
            try std.testing.expect(first_x != null and last_x != null);
            const middle_y = glyph.height / 2;
            for (first_x.?..last_x.? + 1) |x| {
                try std.testing.expect(displayCoverage(bold, glyph, x, middle_y) != 0);
            }
        }
    }
}

fn findDisplayGlyph(atlas_value: display_atlas.Atlas, codepoint: u32) ?display_atlas.Glyph {
    for (0..atlas_value.glyph_count) |index| {
        const glyph = atlas_value.glyphAt(index);
        if (glyph.codepoint == codepoint) return glyph;
    }
    return null;
}

fn displayInk(atlas_value: display_atlas.Atlas, glyph: display_atlas.Glyph) u32 {
    var total: u32 = 0;
    var decoder = atlas_value.decoder(glyph.offset);
    for (0..@as(usize, glyph.width) * glyph.height) |_| {
        if (decoder.next() != 0) total += 1;
    }
    return total;
}

fn displayCoverage(
    atlas_value: display_atlas.Atlas,
    glyph: display_atlas.Glyph,
    x: usize,
    y: usize,
) u8 {
    var decoder = atlas_value.decoder(glyph.offset);
    const pixel_index = y * @as(usize, glyph.width) + x;
    for (0..pixel_index) |_| _ = decoder.next();
    return decoder.next();
}

test "every native display atlas decodes each glyph without allocation" {
    for (0..2) |face_index| {
        for (0..2) |weight_index| {
            for (6..9) |size| {
                const selected = display_atlas.get(@intCast(face_index), @intCast(weight_index), @intCast(size)).?;
                try std.testing.expectEqual(@as(u8, 2), selected.bytes[4]);
                try std.testing.expectEqual(@as(u8, 1), selected.bytes[5]);
                for (0..selected.glyph_count) |glyph_index| {
                    const glyph = selected.glyphAt(glyph_index);
                    var decoder = selected.decoder(glyph.offset);
                    for (0..@as(usize, glyph.width) * glyph.height) |_| {
                        try std.testing.expect(decoder.next() <= 3);
                    }
                }
            }
        }
    }
}

test "native UI sans atlases measure and draw at 26 and 30 pixels" {
    for ([_]u8{ 9, 10 }) |size| {
        for ([_]u8{ 0, 1 }) |weight| {
            const measured = test_sut.measureStyle("Settings", .sans, if (weight == 1) .bold else .regular, size);
            try std.testing.expect(measured.width > 0);
            try std.testing.expect(measured.height >= @as(u32, if (size == 9) 26 else 30));
            var canvas: [4096]u8 = @splat(255);
            const sink = struct {
                fn pixel(user: ?*anyopaque, x: i32, y: i32, color: u32) callconv(.c) void {
                    const pixels: *[4096]u8 = @ptrCast(@alignCast(user.?));
                    if (x >= 0 and x < 64 and y >= 0 and y < 64) pixels[@as(usize, @intCast(y * 64 + x))] = @truncate(color);
                }
            };
            test_sut.drawStyle("Settings", 0, 0, .sans, if (weight == 1) .bold else .regular, size, 0, 255, &canvas, sink.pixel);
            try std.testing.expect(std.mem.indexOfNone(u8, &canvas, &.{255}) != null);
        }
    }
}

test "drawSansWeight does not overflow near INT32_MAX" {
    var pixels = PixelRecorder{};
    test_sut.drawSansWeight("AB", std.math.maxInt(i32) - 2, std.math.maxInt(i32) - 2, 0, 0xFFFFFF, .bold, &pixels, PixelRecorder.putPixel);
    try std.testing.expect(pixels.ink_pixels > 0);
}
