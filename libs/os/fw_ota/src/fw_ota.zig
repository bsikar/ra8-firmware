//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module root for `fw_ota` (no C-ABI exports or weak symbols).

const ota = @import("ota.zig");
const impl = ota.internal;

pub const parse = ota.parse;
pub const internal = impl;
pub const RuntimeState = ota.RuntimeState;
pub const ra8_mram_bank = @import("ra8_mram_bank.zig");
pub const c6_coprocessor_ota = @import("c6_coprocessor_ota.zig");

pub const MramBankAdapter = ra8_mram_bank.MramBankAdapter;
pub const BankLayout = ra8_mram_bank.BankLayout;
pub const MramHalOps = ra8_mram_bank.MramHalOps;
pub const CoprocessorOta = c6_coprocessor_ota.CoprocessorOta;

pub const err = impl.err;
pub const state = impl.state;
pub const trial_state = impl.trial_state;
pub const default_trial_wdt_timeout_ms = impl.default_trial_wdt_timeout_ms;
pub const default_trial_max_ticks = impl.default_trial_max_ticks;
pub const chunk_bytes = impl.chunk_bytes;
pub const manifest_max_bytes = impl.manifest_max_bytes;
pub const sha256_bytes = impl.sha256_bytes;
pub const signature_max_bytes = impl.signature_max_bytes;
pub const url_max_bytes = impl.url_max_bytes;
pub const version_str_bytes = impl.version_str_bytes;
pub const max_image_bytes = impl.max_image_bytes;

pub const ResetHook = impl.ResetHook;
pub const NetIface = impl.NetIface;
pub const CryptoIface = impl.CryptoIface;
pub const FlashIface = impl.FlashIface;
pub const TrialWdtIface = impl.TrialWdtIface;
pub const Cfg = impl.Cfg;
pub const Manifest = impl.Manifest;
pub const Progress = impl.Progress;

pub const init = ota.init;
pub const deinit = ota.deinit;
pub const getState = ota.getState;
pub const checkForUpdate = ota.checkForUpdate;
pub const downloadToInactiveBank = ota.downloadToInactiveBank;
pub const verifySignature = ota.verifySignature;
pub const commitAndReboot = ota.commitAndReboot;
pub const runStep = ota.runStep;
pub const runFullUpdate = ota.runFullUpdate;
pub const setState = ota.setState;
pub const setResetHook = ota.setResetHook;
pub const setErrorLogHook = ota.setErrorLogHook;
pub const stateView = ota.stateView;
pub const stateMut = ota.stateMut;
pub const pipelineState = ota.pipelineState;
pub const beginTrialBoot = ota.beginTrialBoot;
pub const tickTrialBoot = ota.tickTrialBoot;
pub const confirmTrialBoot = ota.confirmTrialBoot;
pub const rollbackTrialBoot = ota.rollbackTrialBoot;
pub const getTrialState = ota.getTrialState;
pub const trialTicksRemaining = ota.trialTicksRemaining;
pub const trialWdtFeeds = ota.trialWdtFeeds;

test "single-image RA8U bundle download, verify, commit, and tamper rejection" {
    try initOtaEnv();

    var container: [1024]u8 = @splat(0);
    var payload: [test_image_bytes]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @as(u8, @truncate(i)) ^ test_payload_mask;
    }
    const pay_off: u32 = fw_bundle.header_bytes + fw_bundle.desc_bytes + fw_bundle.sig_slot_bytes;
    const total: u32 = pay_off + test_image_bytes;

    const hdr: fw_bundle.Header = .{
        .magic = fw_bundle.magic,
        .format_version = fw_bundle.format_version,
        .header_bytes = fw_bundle.header_bytes,
        .bundle_version = 2,
        .image_count = 1,
        .flags = 0,
        .total_bytes = total,
        .payloads_offset = pay_off,
        .sig_len = fw_bundle.sig_slot_bytes,
        .reserved = 0,
    };
    var desc: fw_bundle.ImageDesc = .{
        .target = @backingInt(fw_bundle.Target.fw_app),
        .format = @backingInt(fw_bundle.PayloadFmt.rot1_img),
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

    @memcpy(container[0..@sizeOf(fw_bundle.Header)], std.mem.asBytes(&hdr));
    @memcpy(container[fw_bundle.header_bytes..][0..@sizeOf(fw_bundle.ImageDesc)], std.mem.asBytes(&desc));
    @memset(container[fw_bundle.header_bytes + fw_bundle.desc_bytes ..][0..fw_bundle.sig_slot_bytes], test_sig_fill);
    @memcpy(container[pay_off..][0..test_image_bytes], &payload);

    var m: fw_ota.Manifest = .{};
    m.image_size_bytes = total;
    m.signature_len = fw_bundle.sig_slot_bytes;
    @memcpy(m.version[0..5], "2.0.0");
    const url = "https://example.invalid/update.ra8u";
    @memcpy(m.image_url[0..url.len], url);

    s_env.stream = container[0..total];
    try std.testing.expectEqual(err_code.ok, ota.downloadToInactiveBank(&m));
    try std.testing.expectEqual(fw_ota.state.verifying, ota.getState());
    try std.testing.expectEqualSlices(u8, &payload, s_env.bank[0..test_image_bytes]);

    try std.testing.expectEqual(err_code.ok, ota.verifySignature(&m));
    try std.testing.expectEqual(fw_ota.state.committing, ota.getState());
    try std.testing.expectEqual(@as(u32, fw_bundle.sig_slot_bytes), s_env.ecdsa_sig_len);

    try std.testing.expectEqual(err_code.ok, ota.commitAndReboot());
    try std.testing.expectEqual(fw_ota.state.done, ota.getState());
    try std.testing.expectEqual(test_bank_index, s_env.startup_idx);
    try std.testing.expectEqual(@as(u32, 1), s_reset_calls);

    // Corrupting the staged payload on verify fails without committing.
    try initOtaEnv();
    s_env.stream = container[0..total];
    try std.testing.expectEqual(err_code.ok, ota.downloadToInactiveBank(&m));
    s_env.bank[12] ^= 0xFF;
    try std.testing.expectEqual(err_code.crc_mismatch, ota.verifySignature(&m));
    try std.testing.expectEqual(fw_ota.state.failed, ota.getState());
    try std.testing.expectEqual(@as(u8, 0xFF), s_env.startup_idx);
    try std.testing.expectEqual(@as(u32, 0), s_reset_calls);

    // Signature rejection stops before commit.
    try initOtaEnv();
    s_env.stream = container[0..total];
    s_env.reject_sig = true;
    try std.testing.expectEqual(err_code.ok, ota.downloadToInactiveBank(&m));
    try std.testing.expectEqual(err_code.validation_failed, ota.verifySignature(&m));
    try std.testing.expectEqual(fw_ota.state.failed, ota.getState());
}

test "unadvertised streaming manifest at or above manifest_max_bytes is rejected instead of truncated" {
    try initOtaEnv();
    var huge_manifest: [fw_ota.manifest_max_bytes + 16]u8 = @splat(' ');
    const prefix = "{\"version\":\"1.0.0\"}";
    @memcpy(huge_manifest[0..prefix.len], prefix);
    s_env.stream = &huge_manifest;
    s_env.advertised_len_override = 0;

    var manifest: fw_ota.Manifest = .{};
    try std.testing.expectEqual(err_code.invalid_size, ota.checkForUpdate(&manifest));
    try std.testing.expectEqual(fw_ota.state.failed, ota.getState());
}

test "verify rejects zero or oversized manifest signature_len before calling ecdsa" {
    try initOtaEnv();
    var raw: [256]u8 = @splat(0x33);
    var m: fw_ota.Manifest = .{};
    @memcpy(m.version[0..5], "1.2.3");
    const url = "https://example.invalid/fw.bin";
    @memcpy(m.image_url[0..url.len], url);
    m.image_size_bytes = raw.len;
    computeMockSha(&raw, &m.image_sha256);

    s_env.stream = &raw;
    try std.testing.expectEqual(err_code.ok, ota.downloadToInactiveBank(&m));
    m.signature_len = 0;
    try std.testing.expectEqual(err_code.invalid_size, ota.verifySignature(&m));
    try std.testing.expectEqual(fw_ota.state.failed, ota.getState());
    try std.testing.expectEqual(@as(u32, 0), s_env.ecdsa_sig_len);

    try initOtaEnv();
    s_env.stream = &raw;
    try std.testing.expectEqual(err_code.ok, ota.downloadToInactiveBank(&m));
    m.signature_len = fw_ota.internal.signature_max_bytes + 1;
    try std.testing.expectEqual(err_code.invalid_size, ota.verifySignature(&m));
    try std.testing.expectEqual(fw_ota.state.failed, ota.getState());
    try std.testing.expectEqual(@as(u32, 0), s_env.ecdsa_sig_len);
}

test "flash address overflow in inactive_bank_addr + bank_off is rejected before flash program" {
    _ = ota.deinit();
    s_env = .{};
    s_reset_calls = 0;
    ota.setResetHook(testResetHook);

    const manifest_url = "https://example.invalid/manifest.json";
    var cfg: fw_ota.Cfg = .{};
    cfg.pubkey_handle = test_pubkey;
    cfg.net = .{ .open = mockNetOpen, .read = mockNetRead, .close = mockNetClose, .ctx = &s_env };
    cfg.crypto = .{
        .sha256_init = mockShaInit,
        .sha256_update = mockShaUpdate,
        .sha256_final = mockShaFinal,
        .ecdsa_verify = mockEcdsa,
        .ctx = &s_env,
    };
    cfg.flash = .{
        .erase = mockFlashErase,
        .program = mockFlashProgram,
        .set_startup = mockFlashSetStartup,
        .readback = mockFlashReadback,
        .inactive_bank_addr = 0xFFFF_F800,
        .bank_size_bytes = test_bank_bytes,
        .inactive_bank_index = test_bank_index,
        .ctx = &s_env,
    };
    @memcpy(cfg.manifest_url[0..manifest_url.len], manifest_url);
    try std.testing.expectEqual(err_code.ok, ota.init(&cfg));

    var raw: [test_bank_bytes]u8 = @splat(0x55);
    var m: fw_ota.Manifest = .{};
    @memcpy(m.version[0..5], "1.2.3");
    const url = "https://example.invalid/fw.bin";
    @memcpy(m.image_url[0..url.len], url);
    m.image_size_bytes = raw.len;
    m.signature_len = 64;
    s_env.stream = &raw;
    try std.testing.expectEqual(err_code.invalid_size, ota.downloadToInactiveBank(&m));
    try std.testing.expectEqual(fw_ota.state.failed, ota.getState());
    try std.testing.expectEqual(@as(usize, 0), s_env.programmed);
}

const std = @import("std");
const fw_core = @import("fw_core");
const fw_ota = @This();
const fw_bundle = @import("bundle");

const err_code = fw_core.err;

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
    advertised_len_override: ?u32 = null,
    programmed: usize = 0,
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

fn testResetHook() void {
    s_reset_calls += 1;
}

fn mockNetOpen(ctx: ?*anyopaque, _: [*:0]const u8, out_len: *u32) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    out_len.* = env.advertised_len_override orelse @as(u32, @intCast(env.stream.len));
    env.stream_pos = 0;
    return err_code.ok;
}

fn mockNetRead(ctx: ?*anyopaque, dst: [*]u8, cap: u32, out_got: *u32) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    const left = env.stream.len - env.stream_pos;
    const take = @min(left, cap);
    if (take > 0) {
        @memcpy(dst[0..take], env.stream[env.stream_pos..][0..take]);
        env.stream_pos += take;
    }
    out_got.* = @intCast(take);
    return err_code.ok;
}

fn mockNetClose(_: ?*anyopaque) u16 {
    return err_code.ok;
}

fn mockShaInit(ctx: ?*anyopaque) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    env.sha_acc = 0x811C9DC5;
    env.sha_count = 0;
    return err_code.ok;
}

fn mockShaUpdate(ctx: ?*anyopaque, data: [*]const u8, len: u32) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        env.sha_acc ^= data[i];
        env.sha_acc *%= 0x01000193;
        env.sha_count += 1;
    }
    return err_code.ok;
}

fn mockShaFinal(ctx: ?*anyopaque, out_digest: [*]u8) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    var i: u32 = 0;
    while (i < fw_ota.sha256_bytes) : (i += 1) {
        const shift: u5 = @intCast((i % 4) * 8);
        out_digest[i] = @truncate((env.sha_acc >> shift) ^ (env.sha_count + i));
    }
    return err_code.ok;
}

fn computeMockSha(data: []const u8, out32: *[fw_ota.sha256_bytes]u8) void {
    var tmp: OtaBundleEnv = .{};
    _ = mockShaInit(&tmp);
    _ = mockShaUpdate(&tmp, data.ptr, @intCast(data.len));
    _ = mockShaFinal(&tmp, out32);
}

fn mockEcdsa(
    ctx: ?*anyopaque,
    pubkey: u32,
    _: [*]const u8,
    _: [*]const u8,
    sig_len: u32,
) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    if (pubkey != test_pubkey) return err_code.validation_failed;
    env.ecdsa_sig_len = sig_len;
    return if (env.reject_sig) err_code.validation_failed else err_code.ok;
}

fn mockFlashErase(ctx: ?*anyopaque, _: u32, len: u32) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    if (len > test_bank_bytes) return err_code.invalid_size;
    @memset(&env.bank, 0xFF);
    return err_code.ok;
}

fn mockFlashProgram(ctx: ?*anyopaque, addr: u32, data: [*]const u8, len: u32) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    const off: usize = addr - test_bank_addr;
    if (off + len > test_bank_bytes) return err_code.invalid_size;
    @memcpy(env.bank[off..][0..len], data[0..len]);
    env.programmed += len;
    return err_code.ok;
}

fn mockFlashSetStartup(ctx: ?*anyopaque, idx: u8, enable: bool) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    env.startup_idx = idx;
    env.startup_en = enable;
    return err_code.ok;
}

fn mockFlashReadback(ctx: ?*anyopaque, addr: u32, dst: [*]u8, len: u32) u16 {
    const env: *OtaBundleEnv = @ptrCast(@alignCast(ctx.?));
    const off: usize = addr - test_bank_addr;
    if (off + len > test_bank_bytes) return err_code.invalid_size;
    @memcpy(dst[0..len], env.bank[off..][0..len]);
    return err_code.ok;
}

fn initOtaEnv() !void {
    _ = ota.deinit();
    s_env = .{};
    s_reset_calls = 0;
    ota.setResetHook(testResetHook);

    const manifest_url = "https://example.invalid/manifest.json";
    var cfg: fw_ota.Cfg = .{};
    cfg.pubkey_handle = test_pubkey;
    cfg.net = .{ .open = mockNetOpen, .read = mockNetRead, .close = mockNetClose, .ctx = &s_env };
    cfg.crypto = .{
        .sha256_init = mockShaInit,
        .sha256_update = mockShaUpdate,
        .sha256_final = mockShaFinal,
        .ecdsa_verify = mockEcdsa,
        .ctx = &s_env,
    };
    cfg.flash = .{
        .erase = mockFlashErase,
        .program = mockFlashProgram,
        .set_startup = mockFlashSetStartup,
        .readback = mockFlashReadback,
        .inactive_bank_addr = test_bank_addr,
        .bank_size_bytes = test_bank_bytes,
        .inactive_bank_index = test_bank_index,
        .ctx = &s_env,
    };
    @memcpy(cfg.manifest_url[0..manifest_url.len], manifest_url);
    try std.testing.expectEqual(err_code.ok, ota.init(&cfg));
}

test {
    std.testing.refAllDecls(ra8_mram_bank);
    std.testing.refAllDecls(c6_coprocessor_ota);
}
