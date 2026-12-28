// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_appimg_verify`.

const std = @import("std");
const c = @import("misc_part1_api");
const fw_app = @import("fw_app");

extern fn ra8_appimg_ed25519_verify(
    ctx: ?*anyopaque,
    msg: *const fw_app.AppImgMsg,
    signature: ?[*]const u8,
    public_key: ?[*]const u8,
) callconv(.c) c.Ra8Err;

const verify_test_code: u32 = 256;
const verify_test_data: u32 = 128;
const verify_test_stack: u32 = 2048;
const verify_test_file: usize = @sizeOf(fw_app.AppImgHeader) + verify_test_code + verify_test_data;

const VerifySpy = struct {
    calls: u32 = 0,
    head_len: u32 = 0,
    tail_len: u32 = 0,
    first_byte: u8 = 0,
    key_byte: u8 = 0,
    answer: c.Ra8Err = c.k_ra8_ok,
};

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

fn spyVerify(
    ctx: ?*anyopaque,
    msg: *const fw_app.AppImgMsg,
    signature: ?[*]const u8,
    public_key: ?[*]const u8,
) callconv(.c) c.Ra8Err {
    _ = signature;
    const spy: *VerifySpy = @ptrCast(@alignCast(ctx.?));
    spy.calls += 1;
    spy.head_len = msg.head_len;
    spy.tail_len = msg.tail_len;
    spy.first_byte = msg.head.?[0];
    spy.key_byte = public_key.?[0];
    return spy.answer;
}

fn copyBytes(dst: []u8, src: []const u8) void {
    @memset(dst, 0);
    @memcpy(dst[0..src.len], src);
}

fn goodHeader() fw_app.AppImgHeader {
    var hdr = zeroAppImgHeader();
    hdr.magic = fw_app.appimg.Format.magic;
    hdr.format_version = fw_app.appimg.Format.version;
    hdr.entry_offset = 0;
    hdr.code_size = verify_test_code;
    hdr.data_size = verify_test_data;
    hdr.stack_size = verify_test_stack;
    hdr.abi_major = fw_app.appimg.Format.api_version_current;
    hdr.abi_minor = fw_app.appimg.Format.api_minor_current;
    hdr.capabilities = fw_app.appimg.Capability.display;
    copyBytes(&hdr.app_id, "com.ra8.reader");
    copyBytes(&hdr.display_name, "Reader");
    for (&hdr.signature, 0..) |*b, i| {
        b.* = @as(u8, @truncate(i + 1));
    }
    return hdr;
}

fn buildImage(hdr: *const fw_app.AppImgHeader, image: []u8) void {
    for (@sizeOf(fw_app.AppImgHeader)..verify_test_file) |i| {
        image[i] = @as(u8, @truncate(i & 0xFF));
    }
    var copy = hdr.*;
    std.crypto.hash.sha2.Sha256.hash(image[@sizeOf(fw_app.AppImgHeader)..verify_test_file], &copy.payload_sha256, .{});
    @memcpy(image[0..@sizeOf(fw_app.AppImgHeader)], std.mem.asBytes(&copy));
}

test "valid image admitted" {
    var image: [verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var key: [fw_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0xA5;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = fw_app.appimg.Capability.display,
    };

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(c.k_ra8_ok, fw_app.ra8_appimg_verify(&gate, &image, image.len, &out));
    try std.testing.expectEqual(@as(u32, fw_app.appimg.Format.magic), out.magic);
    try std.testing.expectEqual(verify_test_code, out.code_size);
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
    try std.testing.expectEqual(@as(u8, 0xA5), spy.key_byte);
}

test "message is two runs" {
    var image: [verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var key: [fw_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x11;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = fw_app.appimg.Capability.display,
    };

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(c.k_ra8_ok, fw_app.ra8_appimg_verify(&gate, &image, image.len, &out));
    try std.testing.expectEqual(@as(u32, @offsetOf(fw_app.AppImgHeader, "signature")), spy.head_len);
    try std.testing.expectEqual(verify_test_code + verify_test_data, spy.tail_len);
    try std.testing.expectEqual(
        @as(u32, verify_test_file),
        spy.head_len + spy.tail_len + @as(u32, fw_app.appimg.Width.signature),
    );
}

test "unsigned image refused" {
    var image: [verify_test_file]u8 = @splat(0);
    var hdr = goodHeader();
    @memset(&hdr.signature, 0);
    buildImage(&hdr, &image);

    var key: [fw_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x22;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = fw_app.appimg.Capability.display,
    };

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
    try std.testing.expectEqual(@as(u32, 0), out.magic);
}

test "tampered image refused" {
    var image: [verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var key: [fw_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x33;
    var spy: VerifySpy = .{ .answer = c.k_ra8_err_validation_failed };
    const gate: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = fw_app.appimg.Capability.display,
    };

    // Backend signature rejection reaches the spy and reports crc_mismatch.
    var out = zeroAppImgHeader();
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        fw_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
    try std.testing.expectEqual(@as(u32, 0), out.magic);

    // Payload tamper fails SHA-256 integrity before consulting the backend.
    image[@sizeOf(fw_app.AppImgHeader) + 4] ^= 0xFF;
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        fw_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
    try std.testing.expectEqual(@as(u32, 0), out.magic);
}

test "withheld capability refused first" {
    var image: [verify_test_file]u8 = @splat(0);
    var hdr = goodHeader();
    hdr.capabilities = @as(u32, fw_app.appimg.Capability.display) | @as(u32, fw_app.appimg.Capability.network);
    buildImage(&hdr, &image);

    var key: [fw_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x44;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = fw_app.appimg.Capability.display,
    };

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(
        c.k_ra8_err_access_denied,
        fw_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "malformed container refused first" {
    var image: [verify_test_file]u8 = @splat(0);
    var hdr = goodHeader();
    hdr.magic = 0xDEADBEEF;
    buildImage(&hdr, &image);

    var key: [fw_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x55;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    const gate: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = fw_app.appimg.Capability.display,
    };

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "absent backend reported" {
    var image: [verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var key: [fw_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x66;
    var spy: VerifySpy = .{ .answer = c.k_ra8_err_not_supported };
    const gate: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = fw_app.appimg.Capability.display,
    };

    var out = zeroAppImgHeader();
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        fw_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), out.magic);
}

test "incomplete verifier refused" {
    var image: [verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var key: [fw_app.appimg_verify.pubkey_bytes]u8 = @splat(0);
    key[0] = 0x77;
    var spy: VerifySpy = .{ .answer = c.k_ra8_ok };
    var out = zeroAppImgHeader();

    const no_backend: fw_app.AppImgVerifier = .{
        .verify = null,
        .verify_ctx = &spy,
        .public_key = &key,
        .granted = 0,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_verify(&no_backend, &image, image.len, &out),
    );

    const no_key: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&spyVerify),
        .verify_ctx = &spy,
        .public_key = null,
        .granted = 0,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_verify(&no_key, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "signed message truncated" {
    var image: [verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    var msg: fw_app.AppImgMsg = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        fw_app.ra8_appimg_signed_message(&hdr, &image, @sizeOf(fw_app.AppImgHeader), &msg),
    );
    try std.testing.expect(msg.head == null);
    try std.testing.expectEqual(@as(u32, 0), msg.tail_len);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        fw_app.ra8_appimg_signed_message(&hdr, null, image.len, &msg),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_app.ra8_appimg_signed_message(&hdr, &image, image.len, &msg),
    );
    try std.testing.expect(msg.head != null);
    try std.testing.expect(msg.tail != null);
}

test "production Ed25519 backend admits valid and refuses tampered/unsigned/wrong key" {
    const Ed25519 = std.crypto.sign.Ed25519;
    const seed: [Ed25519.KeyPair.seed_length]u8 = @splat(0x24);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const pubkey = kp.public_key.toBytes();

    var image: [verify_test_file]u8 = @splat(0);
    const hdr = goodHeader();
    buildImage(&hdr, &image);

    const sig_off = @offsetOf(fw_app.AppImgHeader, "signature");
    const hdr_size = @sizeOf(fw_app.AppImgHeader);
    var signed_buf: [sig_off + verify_test_code + verify_test_data]u8 = undefined;
    @memcpy(signed_buf[0..sig_off], image[0..sig_off]);
    @memcpy(signed_buf[sig_off..], image[hdr_size..verify_test_file]);
    const sig = (try kp.sign(&signed_buf, null)).toBytes();
    @memcpy(image[sig_off..][0..fw_app.appimg.Width.signature], &sig);

    const gate: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&ra8_appimg_ed25519_verify),
        .verify_ctx = null,
        .public_key = &pubkey,
        .granted = fw_app.appimg.Capability.display,
    };
    var out = zeroAppImgHeader();
    try std.testing.expectEqual(c.k_ra8_ok, fw_app.ra8_appimg_verify(&gate, &image, image.len, &out));
    try std.testing.expectEqual(@as(u32, fw_app.appimg.Format.magic), out.magic);

    image[image.len - 1] ^= 0x01;
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        fw_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), out.magic);
    image[image.len - 1] ^= 0x01;

    var wrong_key = pubkey;
    wrong_key[0] ^= 0x01;
    const wrong_gate: fw_app.AppImgVerifier = .{
        .verify = @ptrCast(&ra8_appimg_ed25519_verify),
        .verify_ctx = null,
        .public_key = &wrong_key,
        .granted = fw_app.appimg.Capability.display,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        fw_app.ra8_appimg_verify(&wrong_gate, &image, image.len, &out),
    );

    @memset(image[sig_off..][0..fw_app.appimg.Width.signature], 0);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        fw_app.ra8_appimg_verify(&gate, &image, image.len, &out),
    );
}
