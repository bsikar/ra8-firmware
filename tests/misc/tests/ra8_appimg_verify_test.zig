// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_appimg_verify.c`.

const std = @import("std");
const c = @import("c");
const ra8_app = @import("ra8_app");

extern fn ra8_appimg_ed25519_verify(
    ctx: ?*anyopaque,
    msg: *const ra8_app.AppImgMsg,
    signature: [*c]const u8,
    public_key: [*c]const u8,
) callconv(.c) c.ra8_err_t;

const k_verify_test_code: u32 = 256;
const k_verify_test_data: u32 = 128;
const k_verify_test_stack: u32 = 2048;
const k_verify_test_file: usize = @sizeOf(ra8_app.AppImgHeader) + k_verify_test_code + k_verify_test_data;

const VerifySpy = struct {
    calls: u32 = 0,
    head_len: u32 = 0,
    tail_len: u32 = 0,
    first_byte: u8 = 0,
    key_byte: u8 = 0,
    answer: c.ra8_err_t = c.k_ra8_ok,
};

fn spyVerify(
    ctx: ?*anyopaque,
    msg: *const ra8_app.AppImgMsg,
    signature: [*c]const u8,
    public_key: [*c]const u8,
) callconv(.c) c.ra8_err_t {
    _ = signature;
    const spy: *VerifySpy = @ptrCast(@alignCast(ctx.?));
    spy.calls += 1;
    spy.head_len = msg.head_len;
    spy.tail_len = msg.tail_len;
    spy.first_byte = msg.head.?[0];
    spy.key_byte = public_key[0];
    return spy.answer;
}

fn copyBytes(dst: []u8, src: []const u8) void {
    @memset(dst, 0);
    @memcpy(dst[0..src.len], src);
}

fn goodHeader() ra8_app.AppImgHeader {
    var hdr = std.mem.zeroes(ra8_app.AppImgHeader);
    hdr.magic = ra8_app.appimg.Format.magic;
    hdr.format_version = ra8_app.appimg.Format.version;
    hdr.entry_offset = 0;
    hdr.code_size = k_verify_test_code;
    hdr.data_size = k_verify_test_data;
    hdr.stack_size = k_verify_test_stack;
    hdr.min_api_version = ra8_app.appimg.Format.api_version_current;
    hdr.capabilities = ra8_app.appimg.Capability.display;
    copyBytes(&hdr.app_id, "com.ra8.reader");
    copyBytes(&hdr.display_name, "Reader");
    for (&hdr.signature, 0..) |*b, i| {
        b.* = @as(u8, @truncate(i + 1));
    }
    return hdr;
}

fn buildImage(hdr: *const ra8_app.AppImgHeader, image: []u8) void {
    @memcpy(image[0..@sizeOf(ra8_app.AppImgHeader)], std.mem.asBytes(hdr));
    for (@sizeOf(ra8_app.AppImgHeader)..k_verify_test_file) |i| {
        image[i] = @as(u8, @truncate(i & 0xFF));
    }
}

test "valid image admitted" {
    var image: [k_verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var key: [ra8_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0xA5;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = ra8_app.appimg.Capability.display,
    };

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out));
    try std.testing.expectEqual(@as(u32, ra8_app.appimg.Format.magic), out.magic);
    try std.testing.expectEqual(k_verify_test_code, out.code_size);
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
    try std.testing.expectEqual(@as(u8, 0xA5), spy.key_byte);
}

test "message is two runs" {
    var image: [k_verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var key: [ra8_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x11;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = ra8_app.appimg.Capability.display,
    };

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out));
    try std.testing.expectEqual(@as(u32, @offsetOf(ra8_app.AppImgHeader, "signature")), spy.head_len);
    try std.testing.expectEqual(k_verify_test_code + k_verify_test_data, spy.tail_len);
    try std.testing.expectEqual(
        @as(u32, k_verify_test_file),
        spy.head_len + spy.tail_len + @as(u32, ra8_app.appimg.Width.signature),
    );
}

test "unsigned image refused" {
    var image: [k_verify_test_file]u8 = @splat(0);
    var hdr = goodHeader();
    @memset(&hdr.signature, 0);
    buildImage(&hdr, &image);

    var key: [ra8_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x22;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = ra8_app.appimg.Capability.display,
    };

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
    try std.testing.expectEqual(@as(u32, 0), out.magic);
}

test "tampered image refused" {
    var image: [k_verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);
    image[@sizeOf(ra8_app.AppImgHeader) + 4] ^= 0xFF;

    var key: [ra8_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x33;
    var spy: VerifySpy = .{ .answer = c.k_ra8_err_validation_failed };
    const gate: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = ra8_app.appimg.Capability.display,
    };

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
    try std.testing.expectEqual(@as(u32, 0), out.magic);
}

test "withheld capability refused first" {
    var image: [k_verify_test_file]u8 = @splat(0);
    var hdr = goodHeader();
    hdr.capabilities = @as(u32, ra8_app.appimg.Capability.display) | @as(u32, ra8_app.appimg.Capability.network);
    buildImage(&hdr, &image);

    var key: [ra8_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x44;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = ra8_app.appimg.Capability.display,
    };

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(
        c.k_ra8_err_access_denied,
        ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "malformed container refused first" {
    var image: [k_verify_test_file]u8 = @splat(0);
    var hdr = goodHeader();
    hdr.magic = 0xDEADBEEF;
    buildImage(&hdr, &image);

    var key: [ra8_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x55;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = ra8_app.appimg.Capability.display,
    };

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "absent backend reported" {
    var image: [k_verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var key: [ra8_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x66;
    var spy: VerifySpy = .{ .answer = c.k_ra8_err_not_supported };
    const gate: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = ra8_app.appimg.Capability.display,
    };

    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), out.magic);
}

test "incomplete verifier refused" {
    var image: [k_verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var key: [ra8_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x77;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    var out = std.mem.zeroes(ra8_app.AppImgHeader);

    const no_backend: ra8_app.AppImgVerifier = .{
        .verify = null,
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = 0,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_verify(&no_backend, &image, image.len, &out),
    );

    const no_key: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = null,
        .granted = 0,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_verify(&no_key, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "signed message truncated" {
    var image: [k_verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var msg = std.mem.zeroes(ra8_app.AppImgMsg);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        ra8_app.ra8_appimg_signed_message(&hdr, &image, @sizeOf(ra8_app.AppImgHeader), &msg),
    );
    try std.testing.expect(msg.head == null);
    try std.testing.expectEqual(@as(u32, 0), msg.tail_len);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ra8_app.ra8_appimg_signed_message(&hdr, null, image.len, &msg),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        ra8_app.ra8_appimg_signed_message(&hdr, &image, image.len, &msg),
    );
    try std.testing.expect(msg.head != null);
    try std.testing.expect(msg.tail != null);
}

const k_prod_test_pubkey = [ra8_app.appimg_verify.pubkey_bytes]u8{
    0x58, 0x93, 0x66, 0x04, 0xAB, 0xDA, 0x11, 0x2B, 0xC9, 0x49, 0x33,
    0x56, 0x9C, 0x82, 0xF8, 0xD0, 0xCC, 0x0D, 0xDF, 0x92, 0xA3, 0xF8,
    0x32, 0x9F, 0x2F, 0x44, 0x8F, 0x7F, 0x48, 0x4A, 0x59, 0x4C,
};

const k_prod_valid_sig = [ra8_app.appimg.Width.signature]u8{
    0x28, 0x81, 0x20, 0x67, 0x28, 0x37, 0x20, 0x76, 0x1C, 0xEA, 0x2C, 0x5B,
    0x85, 0x56, 0xBF, 0x1C, 0x13, 0x00, 0xF2, 0x52, 0x54, 0x9C, 0x25, 0xEC,
    0x43, 0x57, 0xC1, 0x68, 0xD5, 0xEC, 0xCB, 0x78, 0x98, 0x64, 0x10, 0xCB,
    0x02, 0x3C, 0x76, 0x95, 0x78, 0xD2, 0x3C, 0xA0, 0xE3, 0x58, 0xB3, 0x13,
    0xDC, 0x80, 0xFA, 0xDD, 0x1A, 0xB5, 0xF3, 0x49, 0x85, 0x3C, 0xD9, 0x68,
    0x88, 0xA5, 0xE4, 0x00,
};

test "production Ed25519 backend admits valid and refuses tampered/unsigned/wrong key" {
    var image: [k_verify_test_file]u8 = @splat(0);
    var hdr = goodHeader();
    @memcpy(&hdr.signature, &k_prod_valid_sig);
    buildImage(&hdr, &image);

    const gate: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&ra8_appimg_ed25519_verify),
        .verify_ctx = null,
        .public_key = &k_prod_test_pubkey,
        .granted = ra8_app.appimg.Capability.display,
    };
    var out = std.mem.zeroes(ra8_app.AppImgHeader);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out));
    try std.testing.expectEqual(@as(u32, ra8_app.appimg.Format.magic), out.magic);

    image[image.len - 1] ^= 0x01;
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), out.magic);
    image[image.len - 1] ^= 0x01;

    var wrong_key = k_prod_test_pubkey;
    wrong_key[0] ^= 0x01;
    const wrong_gate: ra8_app.AppImgVerifier = .{
        .verify = @ptrCast(&ra8_appimg_ed25519_verify),
        .verify_ctx = null,
        .public_key = &wrong_key,
        .granted = ra8_app.appimg.Capability.display,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        ra8_app.ra8_appimg_verify(&wrong_gate, &image, image.len, &out),
    );

    const sig_off = @offsetOf(ra8_app.AppImgHeader, "signature");
    @memset(image[sig_off..][0..ra8_app.appimg.Width.signature], 0);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ra8_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
}
