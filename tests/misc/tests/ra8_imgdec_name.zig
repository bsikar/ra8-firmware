// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_name.c`.

const std = @import("std");
const c = @import("misc_flash_img_api");

const k_fixture_bytes: usize = 16;

fn pad16(prefix: []const u8) [k_fixture_bytes]u8 {
    var out: [k_fixture_bytes]u8 = @splat(0);
    @memcpy(out[0..prefix.len], prefix);
    return out;
}

test "every format bit names itself, nothing else does" {
    var id: c.FwImgdecName = .{};

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_name(c.k_ra8_imgdec_format_jpeg, &id));
    try std.testing.expectEqualStrings("jpg", std.mem.sliceTo(id.ext.?, 0));
    try std.testing.expectEqualStrings("image/jpeg", std.mem.sliceTo(id.mime.?, 0));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_jpeg, id.format);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_name(c.k_ra8_imgdec_format_png, &id));
    try std.testing.expectEqualStrings("png", std.mem.sliceTo(id.ext.?, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_name(c.k_ra8_imgdec_format_webp, &id));
    try std.testing.expectEqualStrings("webp", std.mem.sliceTo(id.ext.?, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_name(c.k_ra8_imgdec_format_gif, &id));
    try std.testing.expectEqualStrings("gif", std.mem.sliceTo(id.ext.?, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_name(c.k_ra8_imgdec_format_bmp, &id));
    try std.testing.expectEqualStrings("bmp", std.mem.sliceTo(id.ext.?, 0));

    // TGA has no signature, so it is nameable but never sniffable.
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_name(c.k_ra8_imgdec_format_tga, &id));
    try std.testing.expectEqualStrings("tga", std.mem.sliceTo(id.ext.?, 0));
    try std.testing.expectEqualStrings("image/x-tga", std.mem.sliceTo(id.mime.?, 0));

    // The empty set, a combination and an undefined bit are all refusals.
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_imgdec_name(c.k_ra8_imgdec_format_none, &id));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, id.format);
    try std.testing.expect(id.ext == null);
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.fw_imgdec_name(c.k_ra8_imgdec_format_png | c.k_ra8_imgdec_format_gif, &id),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.fw_imgdec_name(c.k_ra8_imgdec_format_mask + 1, &id),
    );

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_imgdec_name(c.k_ra8_imgdec_format_png, null));
}

test "a recognised buffer comes back named" {
    var id: c.FwImgdecName = .{};

    const jpeg = pad16(&.{ 0xFF, 0xD8, 0xFF, 0xE0 });
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_identify(&jpeg, k_fixture_bytes, &id));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_jpeg, id.format);
    try std.testing.expectEqualStrings("image/jpeg", std.mem.sliceTo(id.mime.?, 0));

    const png = pad16(&.{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A });
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_identify(&png, k_fixture_bytes, &id));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_png, id.format);
    try std.testing.expectEqualStrings("png", std.mem.sliceTo(id.ext.?, 0));

    const webp = [k_fixture_bytes]u8{ 'R', 'I', 'F', 'F', 0x10, 0, 0, 0, 'W', 'E', 'B', 'P', 'V', 'P', '8', ' ' };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_identify(&webp, k_fixture_bytes, &id));
    try std.testing.expectEqualStrings("webp", std.mem.sliceTo(id.ext.?, 0));

    const gif = pad16("GIF89a");
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_identify(&gif, k_fixture_bytes, &id));
    try std.testing.expectEqualStrings("gif", std.mem.sliceTo(id.ext.?, 0));

    const bmp = pad16(&.{ 'B', 'M', 0x36 });
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_identify(&bmp, k_fixture_bytes, &id));
    try std.testing.expectEqualStrings("image/bmp", std.mem.sliceTo(id.mime.?, 0));
}

test "an unrecognised buffer reports nothing at all" {
    var id: c.FwImgdecName = .{};
    const junk = pad16("not an img");

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_imgdec_identify(&junk, k_fixture_bytes, &id));
    try std.testing.expectEqual(c.k_ra8_imgdec_format_none, id.format);
    try std.testing.expect(id.ext == null);
    try std.testing.expect(id.mime == null);

    // A RIFF that is not a WebP stays unnamed: the form type decides.
    const wave = [k_fixture_bytes]u8{ 'R', 'I', 'F', 'F', 0x10, 0, 0, 0, 'W', 'A', 'V', 'E', 'f', 'm', 't', ' ' };
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_imgdec_identify(&wave, k_fixture_bytes, &id));

    // A PNG one byte short of its signature is refused, not guessed.
    const short_png = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A };
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.fw_imgdec_identify(&short_png, short_png.len, &id),
    );

    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_imgdec_identify(&junk, 0, &id));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_imgdec_identify(null, k_fixture_bytes, &id));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_imgdec_identify(&junk, k_fixture_bytes, null));
}
