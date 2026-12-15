// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_appimg.c`.

const std = @import("std");
const c = @import("c");
const ra8_app = @import("ra8_app");

const k_appimg_test_code: u32 = 256;
const k_appimg_test_data: u32 = 128;
const k_appimg_test_stack: u32 = 2048;
const k_appimg_test_file: usize = @sizeOf(ra8_app.AppImgHeader) + k_appimg_test_code + k_appimg_test_data;

fn copyCString(dst: []u8, src: []const u8) void {
    @memset(dst, 0);
    @memcpy(dst[0..src.len], src);
}

fn goodHeader() ra8_app.AppImgHeader {
    var hdr = std.mem.zeroes(ra8_app.AppImgHeader);
    hdr.magic = ra8_app.appimg.Format.magic;
    hdr.format_version = ra8_app.appimg.Format.version;
    hdr.entry_offset = 0;
    hdr.code_size = k_appimg_test_code;
    hdr.data_size = k_appimg_test_data;
    hdr.stack_size = k_appimg_test_stack;
    hdr.min_api_version = ra8_app.appimg.Format.api_version_current;
    hdr.capabilities = ra8_app.appimg.Capability.display;
    hdr.icon_offset = 0;
    hdr.icon_length = 0;
    copyCString(&hdr.app_id, "com.example.reader");
    copyCString(&hdr.display_name, "Reader");
    return hdr;
}

fn serialise(hdr: *const ra8_app.AppImgHeader, bytes: []u8) void {
    @memset(bytes, 0);
    @memcpy(bytes[0..@sizeOf(ra8_app.AppImgHeader)], std.mem.asBytes(hdr));
}

test "appimg: well-formed header parses" {
    const src = goodHeader();
    var bytes: [k_appimg_test_file]u8 = @splat(0);
    serialise(&src, &bytes);

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out));
    try std.testing.expectEqual(@as(u32, ra8_app.appimg.Format.magic), out.magic);
    try std.testing.expectEqual(k_appimg_test_code, out.code_size);
    try std.testing.expectEqual(k_appimg_test_data, out.data_size);
    try std.testing.expectEqualStrings("com.example.reader", std.mem.sliceTo(&out.app_id, 0));
    try std.testing.expectEqualStrings("Reader", std.mem.sliceTo(&out.display_name, 0));
}

test "appimg: bad identity refused" {
    var bytes: [k_appimg_test_file]u8 = @splat(0);
    var out = std.mem.zeroes(ra8_app.AppImgHeader);

    var hdr = goodHeader();
    hdr.magic = 0xDEADBEEF;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.format_version = @as(u32, ra8_app.appimg.Format.version) + 1;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.min_api_version = @as(u32, ra8_app.appimg.Format.api_version_current) + 1;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), out.magic);
}

test "appimg: undefined capability bit refused" {
    var hdr = goodHeader();
    hdr.capabilities = @as(u32, ra8_app.appimg.Capability.known) | 0x80000000;
    var bytes: [k_appimg_test_file]u8 = @splat(0);
    serialise(&hdr, &bytes);

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );
}

test "appimg: unterminated text field refused" {
    var hdr = goodHeader();
    @memset(&hdr.app_id, 'a');
    var bytes: [k_appimg_test_file]u8 = @splat(0);
    serialise(&hdr, &bytes);

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.app_id[0] = 0;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );
}

test "appimg: bad declared sizes refused" {
    var bytes: [k_appimg_test_file]u8 = @splat(0);
    var out = std.mem.zeroes(ra8_app.AppImgHeader);

    var hdr = goodHeader();
    hdr.code_size = 0;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.data_size = @as(u32, ra8_app.appimg.Format.segment_max) + 1;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.stack_size = @as(u32, ra8_app.appimg.Format.stack_min) - 1;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.entry_offset = hdr.code_size;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );
}

test "appimg: short file refused" {
    const hdr = goodHeader();
    var bytes: [k_appimg_test_file]u8 = @splat(0);
    serialise(&hdr, &bytes);

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        ra8_app.ra8_appimg_parse(&bytes, @sizeOf(ra8_app.AppImgHeader) - 1, &out),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        ra8_app.ra8_appimg_parse(&bytes, @sizeOf(ra8_app.AppImgHeader), &out),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_parse(null, bytes.len, &out),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_parse(&bytes, bytes.len, null),
    );
}

test "appimg: spans cover all but the signature" {
    const hdr = goodHeader();
    var signed_run = std.mem.zeroes(ra8_app.AppImgSpan);
    var payload = std.mem.zeroes(ra8_app.AppImgSpan);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_signed_span(&hdr, k_appimg_test_file, &signed_run),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_payload_span(&hdr, k_appimg_test_file, &payload),
    );

    try std.testing.expectEqual(@as(u32, 0), signed_run.offset);
    try std.testing.expectEqual(
        @as(u32, @offsetOf(ra8_app.AppImgHeader, "signature")),
        signed_run.length,
    );
    try std.testing.expectEqual(
        @as(u32, @sizeOf(ra8_app.AppImgHeader)),
        payload.offset,
    );
    try std.testing.expectEqual(k_appimg_test_code + k_appimg_test_data, payload.length);

    const covered = signed_run.length + payload.length;
    try std.testing.expectEqual(
        @as(u32, k_appimg_test_file) - @as(u32, ra8_app.appimg.Width.signature),
        covered,
    );
}

test "appimg: spans refuse bad input" {
    const hdr = goodHeader();
    var span: ra8_app.AppImgSpan = .{ .offset = 7, .length = 9 };

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        ra8_app.ra8_appimg_signed_span(&hdr, @sizeOf(ra8_app.AppImgHeader) - 1, &span),
    );
    try std.testing.expectEqual(@as(u32, 0), span.offset);
    try std.testing.expectEqual(@as(u32, 0), span.length);

    span.length = 9;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        ra8_app.ra8_appimg_payload_span(&hdr, @sizeOf(ra8_app.AppImgHeader), &span),
    );
    try std.testing.expectEqual(@as(u32, 0), span.length);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_signed_span(null, k_appimg_test_file, &span),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_payload_span(&hdr, k_appimg_test_file, null),
    );
}

test "appimg: capability grant compared" {
    var hdr = goodHeader();
    hdr.capabilities = @as(u32, ra8_app.appimg.Capability.display) | @as(u32, ra8_app.appimg.Capability.storage);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_capabilities_permitted(&hdr, ra8_app.appimg.Capability.known),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_capabilities_permitted(&hdr, hdr.capabilities),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_access_denied,
        ra8_app.ra8_appimg_capabilities_permitted(&hdr, ra8_app.appimg.Capability.display),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_capabilities_permitted(&hdr, 0x80000000),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_capabilities_permitted(null, ra8_app.appimg.Capability.none),
    );

    hdr.capabilities = ra8_app.appimg.Capability.none;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_capabilities_permitted(&hdr, ra8_app.appimg.Capability.none),
    );
}

test "appimg: format v1 backwards compatibility" {
    const v1_hdr_size: usize = 160;
    const v1_file_size: usize = v1_hdr_size + k_appimg_test_code + k_appimg_test_data;
    var v1_bytes: [160 + k_appimg_test_code + k_appimg_test_data]u8 align(@alignOf(u32)) = @splat(0);

    const words = [_]u32{
        ra8_app.appimg.Format.magic,
        ra8_app.appimg.Format.version_v1,
        0,
        k_appimg_test_code,
        k_appimg_test_data,
        k_appimg_test_stack,
        ra8_app.appimg.Format.api_version_current,
        ra8_app.appimg.Capability.display,
    };
    for (words, 0..) |w, idx| {
        std.mem.writeInt(u32, v1_bytes[idx * 4 ..][0..4], w, .little);
    }
    copyCString(v1_bytes[32..64], "com.example.v1app");
    copyCString(v1_bytes[64..96], "V1App");
    @memset(v1_bytes[96..160], 0xEE);

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_app.ra8_appimg_parse(&v1_bytes, v1_file_size, &out));
    try std.testing.expectEqual(@as(u32, ra8_app.appimg.Format.version_v1), out.format_version);
    try std.testing.expectEqual(@as(u32, 0), out.icon_offset);
    try std.testing.expectEqual(@as(u32, 0), out.icon_length);
    try std.testing.expectEqualStrings("com.example.v1app", std.mem.sliceTo(&out.app_id, 0));
    try std.testing.expectEqualStrings("V1App", std.mem.sliceTo(&out.display_name, 0));
    try std.testing.expectEqual(@as(u8, 0xEE), out.signature[0]);

    var signed_run = std.mem.zeroes(ra8_app.AppImgSpan);
    var payload = std.mem.zeroes(ra8_app.AppImgSpan);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_signed_span(&out, v1_file_size, &signed_run),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_payload_span(&out, v1_file_size, &payload),
    );
    try std.testing.expectEqual(@as(u32, 0), signed_run.offset);
    try std.testing.expectEqual(@as(u32, 96), signed_run.length);
    try std.testing.expectEqual(@as(u32, 160), payload.offset);
    try std.testing.expectEqual(k_appimg_test_code + k_appimg_test_data, payload.length);

    var icon_span = std.mem.zeroes(ra8_app.AppImgSpan);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_app.ra8_appimg_icon_span(&out, v1_file_size, &icon_span));
    try std.testing.expectEqual(@as(u32, 0), icon_span.offset);
    try std.testing.expectEqual(@as(u32, 0), icon_span.length);

    var icon_ptr: [*c]const u8 = null;
    var icon_len: usize = 99;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_get_icon(&out, &v1_bytes, v1_file_size, &icon_ptr, &icon_len),
    );
    try std.testing.expect(icon_ptr == null);
    try std.testing.expectEqual(@as(usize, 0), icon_len);
}

test "appimg: format v2 with icon" {
    var hdr = goodHeader();
    hdr.icon_offset = k_appimg_test_code + k_appimg_test_data;
    hdr.icon_length = ra8_app.appimg.Format.icon_bytes;

    const file_len = k_appimg_test_file + ra8_app.appimg.Format.icon_bytes;
    var bytes: [k_appimg_test_file + ra8_app.appimg.Format.icon_bytes]u8 = @splat(0);
    @memcpy(bytes[0..@sizeOf(ra8_app.AppImgHeader)], std.mem.asBytes(&hdr));

    const icon_dst = bytes[@sizeOf(ra8_app.AppImgHeader) + hdr.icon_offset ..][0..ra8_app.appimg.Format.icon_bytes];
    for (icon_dst, 0..) |*dst, i| {
        dst.* = @as(u8, @truncate(0x5A ^ i));
    }

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_app.ra8_appimg_parse(&bytes, file_len, &out));
    try std.testing.expectEqual(@as(u32, ra8_app.appimg.Format.version_v2), out.format_version);
    try std.testing.expectEqual(hdr.icon_offset, out.icon_offset);
    try std.testing.expectEqual(@as(u32, ra8_app.appimg.Format.icon_bytes), out.icon_length);

    var icon_span = std.mem.zeroes(ra8_app.AppImgSpan);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_app.ra8_appimg_icon_span(&out, file_len, &icon_span));
    try std.testing.expectEqual(
        @as(u32, @sizeOf(ra8_app.AppImgHeader)) + hdr.icon_offset,
        icon_span.offset,
    );
    try std.testing.expectEqual(@as(u32, ra8_app.appimg.Format.icon_bytes), icon_span.length);

    var got_icon: [*c]const u8 = null;
    var got_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_get_icon(&out, &bytes, file_len, &got_icon, &got_len),
    );
    try std.testing.expect(got_icon != null);
    try std.testing.expectEqual(@as(usize, 64), got_len);
    try std.testing.expectEqualSlices(u8, icon_dst, got_icon[0..ra8_app.appimg.Format.icon_bytes]);
}

test "appimg: invalid icon rejected" {
    const file_len = k_appimg_test_file + ra8_app.appimg.Format.icon_bytes;
    var bytes: [k_appimg_test_file + ra8_app.appimg.Format.icon_bytes]u8 = @splat(0);
    var out = std.mem.zeroes(ra8_app.AppImgHeader);

    var hdr = goodHeader();
    hdr.format_version = ra8_app.appimg.Format.version_v1;
    hdr.icon_length = ra8_app.appimg.Format.icon_bytes;
    var icon_span = std.mem.zeroes(ra8_app.AppImgSpan);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_icon_span(&hdr, file_len, &icon_span),
    );

    hdr = goodHeader();
    hdr.icon_offset = k_appimg_test_code + k_appimg_test_data;
    hdr.icon_length = 32;
    serialise(&hdr, bytes[0..k_appimg_test_file]);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, ra8_app.ra8_appimg_parse(&bytes, file_len, &out));

    hdr = goodHeader();
    hdr.icon_offset = k_appimg_test_code - 8;
    hdr.icon_length = ra8_app.appimg.Format.icon_bytes;
    serialise(&hdr, bytes[0..k_appimg_test_file]);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, ra8_app.ra8_appimg_parse(&bytes, file_len, &out));

    hdr = goodHeader();
    hdr.icon_offset = 64;
    hdr.icon_length = 0;
    serialise(&hdr, bytes[0..k_appimg_test_file]);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_parse(&bytes, file_len, &out),
    );

    hdr = goodHeader();
    hdr.icon_offset = k_appimg_test_code + k_appimg_test_data;
    hdr.icon_length = ra8_app.appimg.Format.icon_bytes;
    serialise(&hdr, bytes[0..k_appimg_test_file]);
    const short_len = @sizeOf(ra8_app.AppImgHeader) + hdr.icon_offset + 16;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, ra8_app.ra8_appimg_parse(&bytes, short_len, &out));

    var span = std.mem.zeroes(ra8_app.AppImgSpan);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_app.ra8_appimg_icon_span(null, file_len, &span));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_app.ra8_appimg_icon_span(&hdr, file_len, null));

    var icon_ptr: [*c]const u8 = null;
    var icon_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_get_icon(null, &bytes, file_len, &icon_ptr, &icon_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_get_icon(&hdr, null, file_len, &icon_ptr, &icon_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_get_icon(&hdr, &bytes, file_len, null, &icon_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_get_icon(&hdr, &bytes, file_len, &icon_ptr, null),
    );
}
