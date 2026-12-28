// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_appimg`.

const std = @import("std");
const c = @import("misc_part1_api");
const fw_app = @import("fw_app");

const appimg_test_code: u32 = 256;
const appimg_test_data: u32 = 128;
const appimg_test_stack: u32 = 2048;
const appimg_test_file: usize = @sizeOf(fw_app.AppImgHeader) + appimg_test_code + appimg_test_data;

fn zeroAppImgHeader() fw_app.AppImgHeader {
    return .{
        .magic = 0,
        .format_version = 0,
        .abi_major = 0,
        .abi_minor = 0,
        .app_version_major = 0,
        .app_version_minor = 0,
        .app_version_patch = 0,
        .flags = 0,
        .entry_offset = 0,
        .code_size = 0,
        .data_size = 0,
        .bss_size = 0,
        .stack_size = 0,
        .ram_cap_bytes = 0,
        .flash_cap_bytes = 0,
        .capabilities = 0,
        .app_id = @splat(0),
        .display_name = @splat(0),
        .icon_offset = 0,
        .icon_length = 0,
        .payload_sha256 = @splat(0),
        .signature = @splat(0),
    };
}

fn copyCString(dst: []u8, src: []const u8) void {
    @memset(dst, 0);
    @memcpy(dst[0..src.len], src);
}

fn goodHeader() fw_app.AppImgHeader {
    var hdr = zeroAppImgHeader();
    hdr.magic = fw_app.appimg.Format.magic;
    hdr.format_version = fw_app.appimg.Format.version;
    hdr.entry_offset = 0;
    hdr.code_size = appimg_test_code;
    hdr.data_size = appimg_test_data;
    hdr.stack_size = appimg_test_stack;
    hdr.abi_major = fw_app.appimg.Format.api_version_current;
    hdr.abi_minor = fw_app.appimg.Format.api_minor_current;
    hdr.capabilities = fw_app.appimg.Capability.display;
    hdr.icon_offset = 0;
    hdr.icon_length = 0;
    copyCString(&hdr.app_id, "com.example.reader");
    copyCString(&hdr.display_name, "Reader");
    return hdr;
}

fn serialise(hdr: *const fw_app.AppImgHeader, bytes: []u8) void {
    @memset(bytes, 0);
    @memcpy(bytes[0..@sizeOf(fw_app.AppImgHeader)], std.mem.asBytes(hdr));
}

test "appimg: well-formed header parses" {
    const src = goodHeader();
    var bytes: [appimg_test_file]u8 = @splat(0);
    serialise(&src, &bytes);

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(c.k_ra8_ok, fw_app.ra8_appimg_parse(&bytes, bytes.len, &out));
    try std.testing.expectEqual(@as(u32, fw_app.appimg.Format.magic), out.magic);
    try std.testing.expectEqual(appimg_test_code, out.code_size);
    try std.testing.expectEqual(appimg_test_data, out.data_size);
    try std.testing.expectEqualStrings("com.example.reader", std.mem.sliceTo(&out.app_id, 0));
    try std.testing.expectEqualStrings("Reader", std.mem.sliceTo(&out.display_name, 0));
}

test "appimg: bad identity refused" {
    var bytes: [appimg_test_file]u8 = @splat(0);
    var out = zeroAppImgHeader();

    var hdr = goodHeader();
    hdr.magic = 0xDEADBEEF;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.format_version = @as(u32, fw_app.appimg.Format.version) + 1;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.abi_major = fw_app.appimg.Format.api_version_current + 1;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), out.magic);
}

test "appimg: undefined capability bit refused" {
    var hdr = goodHeader();
    hdr.capabilities = @as(u32, fw_app.appimg.Capability.known) | 0x80000000;
    var bytes: [appimg_test_file]u8 = @splat(0);
    serialise(&hdr, &bytes);

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );
}

test "appimg: unterminated text field refused" {
    var hdr = goodHeader();
    @memset(&hdr.app_id, 'a');
    var bytes: [appimg_test_file]u8 = @splat(0);
    serialise(&hdr, &bytes);

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.app_id[0] = 0;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );
}

test "appimg: bad declared sizes refused" {
    var bytes: [appimg_test_file]u8 = @splat(0);
    var out = zeroAppImgHeader();

    var hdr = goodHeader();
    hdr.code_size = 0;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.data_size = @as(u32, fw_app.appimg.Format.segment_max) + 1;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.stack_size = @as(u32, fw_app.appimg.Format.stack_min) - 1;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );

    hdr = goodHeader();
    hdr.entry_offset = hdr.code_size;
    serialise(&hdr, &bytes);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, &out),
    );
}

test "appimg: short file refused" {
    const hdr = goodHeader();
    var bytes: [appimg_test_file]u8 = @splat(0);
    serialise(&hdr, &bytes);

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        fw_app.ra8_appimg_parse(&bytes, @sizeOf(fw_app.AppImgHeader) - 1, &out),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        fw_app.ra8_appimg_parse(&bytes, @sizeOf(fw_app.AppImgHeader), &out),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_parse(null, bytes.len, &out),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_parse(&bytes, bytes.len, null),
    );
}

test "appimg: spans cover all but the signature" {
    const hdr = goodHeader();
    var signed_run: fw_app.AppImgSpan = .{};
    var payload: fw_app.AppImgSpan = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_app.ra8_appimg_signed_span(&hdr, appimg_test_file, &signed_run),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_app.ra8_appimg_payload_span(&hdr, appimg_test_file, &payload),
    );

    try std.testing.expectEqual(@as(u32, 0), signed_run.offset);
    try std.testing.expectEqual(
        @as(u32, @offsetOf(fw_app.AppImgHeader, "signature")),
        signed_run.length,
    );
    try std.testing.expectEqual(
        @as(u32, @sizeOf(fw_app.AppImgHeader)),
        payload.offset,
    );
    try std.testing.expectEqual(appimg_test_code + appimg_test_data, payload.length);

    const covered = signed_run.length + payload.length;
    try std.testing.expectEqual(
        @as(u32, appimg_test_file) - @as(u32, fw_app.appimg.Width.signature),
        covered,
    );
}

test "appimg: spans refuse bad input" {
    const hdr = goodHeader();
    var span: fw_app.AppImgSpan = .{ .offset = 7, .length = 9 };

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        fw_app.ra8_appimg_signed_span(&hdr, @sizeOf(fw_app.AppImgHeader) - 1, &span),
    );
    try std.testing.expectEqual(@as(u32, 0), span.offset);
    try std.testing.expectEqual(@as(u32, 0), span.length);

    span.length = 9;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        fw_app.ra8_appimg_payload_span(&hdr, @sizeOf(fw_app.AppImgHeader), &span),
    );
    try std.testing.expectEqual(@as(u32, 0), span.length);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_signed_span(null, appimg_test_file, &span),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_payload_span(&hdr, appimg_test_file, null),
    );
}

test "appimg: capability grant compared" {
    var hdr = goodHeader();
    hdr.capabilities = @as(u32, fw_app.appimg.Capability.display) | @as(u32, fw_app.appimg.Capability.storage);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_app.ra8_appimg_capabilities_permitted(&hdr, fw_app.appimg.Capability.known),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_app.ra8_appimg_capabilities_permitted(&hdr, @intCast(hdr.capabilities)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_access_denied,
        fw_app.ra8_appimg_capabilities_permitted(&hdr, fw_app.appimg.Capability.display),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_capabilities_permitted(&hdr, 0x80000000),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_capabilities_permitted(null, fw_app.appimg.Capability.none),
    );

    hdr.capabilities = fw_app.appimg.Capability.none;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_app.ra8_appimg_capabilities_permitted(&hdr, fw_app.appimg.Capability.none),
    );
}

test "appimg: legacy format v1 and v2 rejected" {
    var v1_bytes: [160 + appimg_test_code]u8 = @splat(0);
    std.mem.writeInt(u32, v1_bytes[0..4], fw_app.appimg.Format.magic, .little);
    std.mem.writeInt(u32, v1_bytes[4..8], 1, .little);

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_parse(&v1_bytes, v1_bytes.len, &out),
    );

    var v2_bytes: [168 + appimg_test_code]u8 = @splat(0);
    std.mem.writeInt(u32, v2_bytes[0..4], fw_app.appimg.Format.magic, .little);
    std.mem.writeInt(u32, v2_bytes[4..8], 2, .little);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_parse(&v2_bytes, v2_bytes.len, &out),
    );
}

test "appimg: format v3 with icon" {
    var hdr = goodHeader();
    hdr.icon_offset = appimg_test_code + appimg_test_data;
    hdr.icon_length = fw_app.appimg.Format.icon_bytes;

    const file_len = appimg_test_file + fw_app.appimg.Format.icon_bytes;
    var bytes: [appimg_test_file + fw_app.appimg.Format.icon_bytes]u8 = @splat(0);
    @memcpy(bytes[0..@sizeOf(fw_app.AppImgHeader)], std.mem.asBytes(&hdr));

    const icon_dst = bytes[@sizeOf(fw_app.AppImgHeader) + hdr.icon_offset ..][0..fw_app.appimg.Format.icon_bytes];
    for (icon_dst, 0..) |*dst, i| {
        dst.* = @as(u8, @truncate(0x5A ^ i));
    }

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(c.k_ra8_ok, fw_app.ra8_appimg_parse(&bytes, file_len, &out));
    try std.testing.expectEqual(@as(u32, fw_app.appimg.Format.version), out.format_version);
    try std.testing.expectEqual(hdr.icon_offset, out.icon_offset);
    try std.testing.expectEqual(@as(u32, fw_app.appimg.Format.icon_bytes), out.icon_length);

    var icon_span: fw_app.AppImgSpan = .{};
    try std.testing.expectEqual(c.k_ra8_ok, fw_app.ra8_appimg_icon_span(&out, file_len, &icon_span));
    try std.testing.expectEqual(
        @as(u32, @sizeOf(fw_app.AppImgHeader)) + hdr.icon_offset,
        icon_span.offset,
    );
    try std.testing.expectEqual(@as(u32, fw_app.appimg.Format.icon_bytes), icon_span.length);

    var got_icon: ?[*]const u8 = null;
    var got_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_app.ra8_appimg_get_icon(&out, &bytes, file_len, &got_icon, &got_len),
    );
    try std.testing.expect(got_icon != null);
    try std.testing.expectEqual(@as(usize, 64), got_len);
    try std.testing.expectEqualSlices(u8, icon_dst, got_icon.?[0..fw_app.appimg.Format.icon_bytes]);
}

test "appimg: invalid icon rejected" {
    const file_len = appimg_test_file + fw_app.appimg.Format.icon_bytes;
    var bytes: [appimg_test_file + fw_app.appimg.Format.icon_bytes]u8 = @splat(0);
    var out = zeroAppImgHeader();

    var hdr = goodHeader();
    hdr.icon_offset = appimg_test_code + appimg_test_data;
    hdr.icon_length = 32;
    serialise(&hdr, bytes[0..appimg_test_file]);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, fw_app.ra8_appimg_parse(&bytes, file_len, &out));

    hdr = goodHeader();
    hdr.icon_offset = appimg_test_code - 8;
    hdr.icon_length = fw_app.appimg.Format.icon_bytes;
    serialise(&hdr, bytes[0..appimg_test_file]);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, fw_app.ra8_appimg_parse(&bytes, file_len, &out));

    hdr = goodHeader();
    hdr.icon_offset = 64;
    hdr.icon_length = 0;
    serialise(&hdr, bytes[0..appimg_test_file]);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_parse(&bytes, file_len, &out),
    );

    hdr = goodHeader();
    hdr.icon_offset = appimg_test_code + appimg_test_data;
    hdr.icon_length = fw_app.appimg.Format.icon_bytes;
    serialise(&hdr, bytes[0..appimg_test_file]);
    const short_len = @sizeOf(fw_app.AppImgHeader) + hdr.icon_offset + 16;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, fw_app.ra8_appimg_parse(&bytes, short_len, &out));

    var span: fw_app.AppImgSpan = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, fw_app.ra8_appimg_icon_span(null, file_len, &span));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, fw_app.ra8_appimg_icon_span(&hdr, file_len, null));

    var icon_ptr: ?[*]const u8 = null;
    var icon_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_get_icon(null, &bytes, file_len, &icon_ptr, &icon_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_get_icon(&hdr, null, file_len, &icon_ptr, &icon_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_get_icon(&hdr, &bytes, file_len, null, &icon_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_get_icon(&hdr, &bytes, file_len, &icon_ptr, null),
    );
}
