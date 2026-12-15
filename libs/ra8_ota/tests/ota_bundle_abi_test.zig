// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `libs/ra8_ota/tests/src/test_ota_bundle_abi.c`.
//! Exercises `ra8_ota.h` and `ra8_bundle.h` C ABI linking `libra8_ota.a`.

const std = @import("std");
const c = @import("c");
const ra8_bundle = @import("ra8_bundle");

const test_bank_bytes: usize = 4096;
const test_pubkey: u32 = 0x0A8D2C0D;
const test_bank_addr: u32 = 0x02080000;
const test_bank_index: u8 = 1;
const test_sig_fill: u8 = 0x5A;
const test_image_bytes: usize = 256;
const test_payload_mask: u8 = 0x5A;

const OtaBundleEnv = struct {
    stream: []const u8 = &.{},
    stream_pos: usize = 0,
    bank: [test_bank_bytes]u8 = @splat(0),
    sha_acc: u32 = 0,
    sha_count: u32 = 0,
    ecdsa_sig_len: u32 = 0,
    reject_sig: bool = false,
    startup_idx: u8 = 0xFF,
    startup_en: bool = false,
};

var s_env: OtaBundleEnv = .{};
var s_reset_calls: u32 = 0;

export fn ra8_log_emit_error(_: [*c]const u8, _: [*c]const u8) callconv(.c) void {}

export fn ra8_ota_system_reset_hook() callconv(.c) void {
    s_reset_calls += 1;
}

fn mockNetOpen(ctx: ?*anyopaque, _: [*c]const u8, out_len: ?*u32) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    out_len.?.* = @intCast(env.stream.len);
    env.stream_pos = 0;
    return c.k_ra8_ok;
}

fn mockNetRead(ctx: ?*anyopaque, dst: [*c]u8, cap: u32, out_got: ?*u32) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    const left = env.stream.len - env.stream_pos;
    const take = @min(left, cap);
    if (take > 0) {
        @memcpy(dst[0..take], env.stream[env.stream_pos..][0..take]);
        env.stream_pos += take;
    }
    out_got.?.* = @intCast(take);
    return c.k_ra8_ok;
}

fn mockNetClose(_: ?*anyopaque) callconv(.c) c.ra8_err_t {
    return c.k_ra8_ok;
}

fn mockShaInit(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    env.sha_acc = 0x811C9DC5;
    env.sha_count = 0;
    return c.k_ra8_ok;
}

fn mockShaUpdate(ctx: ?*anyopaque, data: [*c]const u8, len: u32) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        env.sha_acc ^= data[i];
        env.sha_acc *%= 0x01000193;
        env.sha_count += 1;
    }
    return c.k_ra8_ok;
}

fn mockShaFinal(ctx: ?*anyopaque, out_digest: [*c]u8) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    var i: u32 = 0;
    while (i < c.k_ra8_ota_sha256_bytes) : (i += 1) {
        const shift: u5 = @intCast((i % 4) * 8);
        out_digest[i] = @truncate((env.sha_acc >> shift) ^ (env.sha_count + i));
    }
    return c.k_ra8_ok;
}

fn computeMockSha(data: []const u8, out32: *[c.k_ra8_ota_sha256_bytes]u8) void {
    var tmp: OtaBundleEnv = .{};
    _ = mockShaInit(&tmp);
    _ = mockShaUpdate(&tmp, data.ptr, @intCast(data.len));
    _ = mockShaFinal(&tmp, out32);
}

fn mockEcdsa(
    ctx: ?*anyopaque,
    pubkey: u32,
    _: [*c]const u8,
    _: [*c]const u8,
    sig_len: u32,
) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    if (pubkey != test_pubkey) return c.k_ra8_err_validation_failed;
    env.ecdsa_sig_len = sig_len;
    return if (env.reject_sig) c.k_ra8_err_validation_failed else c.k_ra8_ok;
}

fn mockFlashErase(ctx: ?*anyopaque, _: u32, len: u32) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    if (len > test_bank_bytes) return c.k_ra8_err_invalid_size;
    @memset(&env.bank, 0xFF);
    return c.k_ra8_ok;
}

fn mockFlashProgram(ctx: ?*anyopaque, addr: u32, data: [*c]const u8, len: u32) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    const off: usize = addr - test_bank_addr;
    if (off + len > test_bank_bytes) return c.k_ra8_err_invalid_size;
    @memcpy(env.bank[off..][0..len], data[0..len]);
    return c.k_ra8_ok;
}

fn mockFlashSetStartup(ctx: ?*anyopaque, idx: u8, enable: bool) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    env.startup_idx = idx;
    env.startup_en = enable;
    return c.k_ra8_ok;
}

fn mockFlashReadback(ctx: ?*anyopaque, addr: u32, dst: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    const off: usize = addr - test_bank_addr;
    if (off + len > test_bank_bytes) return c.k_ra8_err_invalid_size;
    @memcpy(dst[0..len], env.bank[off..][0..len]);
    return c.k_ra8_ok;
}

fn initOtaEnv() !void {
    _ = c.ra8_ota_deinit();
    s_env = .{};
    s_reset_calls = 0;

    const manifest_url = "https://example.invalid/manifest.json";
    var cfg: c.ra8_ota_cfg_t = .{
        .pubkey_handle = test_pubkey,
        .net = .{ .open = mockNetOpen, .read = mockNetRead, .close = mockNetClose, .ctx = &s_env },
        .crypto = .{
            .sha256_init = mockShaInit,
            .sha256_update = mockShaUpdate,
            .sha256_final = mockShaFinal,
            .ecdsa_verify = mockEcdsa,
            .ctx = &s_env,
        },
        .flash = .{
            .erase = mockFlashErase,
            .program = mockFlashProgram,
            .set_startup = mockFlashSetStartup,
            .readback = mockFlashReadback,
            .inactive_bank_addr = test_bank_addr,
            .bank_size_bytes = test_bank_bytes,
            .inactive_bank_index = test_bank_index,
            .ctx = &s_env,
        },
    };
    @memcpy(cfg.manifest_url[0..manifest_url.len], manifest_url);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_init(&cfg));
}

test "single-image RA8U bundle download, verify, commit, and tamper rejection" {
    try initOtaEnv();

    var container: [1024]u8 = @splat(0);
    var payload: [test_image_bytes]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @as(u8, @truncate(i)) ^ test_payload_mask;
    }
    const pay_off: u32 = ra8_bundle.header_bytes + ra8_bundle.desc_bytes + ra8_bundle.sig_slot_bytes;
    const total: u32 = pay_off + test_image_bytes;

    const hdr: ra8_bundle.Header = .{
        .magic = ra8_bundle.magic,
        .format_version = ra8_bundle.format_version,
        .header_bytes = ra8_bundle.header_bytes,
        .bundle_version = 2,
        .image_count = 1,
        .flags = 0,
        .total_bytes = total,
        .payloads_offset = pay_off,
        .sig_len = ra8_bundle.sig_slot_bytes,
        .reserved = 0,
    };
    var desc: ra8_bundle.ImageDesc = .{
        .target = @backingInt(ra8_bundle.Target.ra8_app),
        .format = @backingInt(ra8_bundle.PayloadFmt.rot1_img),
        .flags = 0,
        .image_version = 2,
        .compat_proto_ver = 1,
        .offset = pay_off,
        .size = test_image_bytes,
        .reserved0 = 0,
        .reserved1 = 0,
        .sha256 = @splat(0),
    };
    computeMockSha(&payload, &desc.sha256);

    @memcpy(container[0..@sizeOf(ra8_bundle.Header)], std.mem.asBytes(&hdr));
    @memcpy(container[ra8_bundle.header_bytes..][0..@sizeOf(ra8_bundle.ImageDesc)], std.mem.asBytes(&desc));
    @memset(container[ra8_bundle.header_bytes + ra8_bundle.desc_bytes ..][0..ra8_bundle.sig_slot_bytes], test_sig_fill);
    @memcpy(container[pay_off..][0..test_image_bytes], &payload);

    var m: c.ra8_ota_manifest_t = .{
        .version = undefined,
        .image_url = undefined,
        .image_size_bytes = total,
        .signature_len = ra8_bundle.sig_slot_bytes,
    };
    @memset(&m.version, 0);
    @memcpy(m.version[0..5], "2.0.0");
    @memset(&m.image_url, 0);
    const url = "https://example.invalid/update.ra8u";
    @memcpy(m.image_url[0..url.len], url);

    s_env.stream = container[0..total];
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_download_to_inactive_bank(&m));
    try std.testing.expectEqual(c.k_ra8_ota_state_verifying, c.ra8_ota_get_state());
    try std.testing.expectEqualSlices(u8, &payload, s_env.bank[0..test_image_bytes]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_verify_signature(&m));
    try std.testing.expectEqual(c.k_ra8_ota_state_committing, c.ra8_ota_get_state());
    try std.testing.expectEqual(@as(u32, ra8_bundle.sig_slot_bytes), s_env.ecdsa_sig_len);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_and_reboot());
    try std.testing.expectEqual(c.k_ra8_ota_state_done, c.ra8_ota_get_state());
    try std.testing.expectEqual(test_bank_index, s_env.startup_idx);
    try std.testing.expectEqual(@as(u32, 1), s_reset_calls);

    // Corrupting the staged payload on verify fails without committing.
    try initOtaEnv();
    s_env.stream = container[0..total];
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_download_to_inactive_bank(&m));
    s_env.bank[12] ^= 0xFF;
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_ota_verify_signature(&m));
    try std.testing.expectEqual(c.k_ra8_ota_state_error, c.ra8_ota_get_state());
    try std.testing.expectEqual(@as(u8, 0xFF), s_env.startup_idx);
    try std.testing.expectEqual(@as(u32, 0), s_reset_calls);

    // Signature rejection stops before commit.
    try initOtaEnv();
    s_env.stream = container[0..total];
    s_env.reject_sig = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_download_to_inactive_bank(&m));
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_ota_verify_signature(&m));
    try std.testing.expectEqual(c.k_ra8_ota_state_error, c.ra8_ota_get_state());
}
