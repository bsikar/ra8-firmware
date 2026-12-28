// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: A/B OTA orchestration demo logic + fw_ota flow.
//! Mirrors examples/ek_ra8d2/ota_ab_orchestration/src/main.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const fw_ota = @import("fw_ota");
const defs = @import("mock_test_defs.zig");

const t_outcome_committed: u8 = 0;
const t_outcome_rolled_back: u8 = 1;
const t_outcome_indeterminate: u8 = 2;

fn tClassify(result: fw_err.Err, state: u8) u8 {
    if (result == fw_err.ok and state == fw_ota.state.done) {
        return t_outcome_committed;
    }
    if (result != fw_err.ok and state == fw_ota.state.failed) {
        return t_outcome_rolled_back;
    }
    return t_outcome_indeterminate;
}

fn tOk(committed: bool, rolled_back: bool) bool {
    return committed and rolled_back;
}

const t_image_bytes: u32 = 256;
const t_bank_size: u32 = 4096;
const t_demo_pubkey: u32 = 0x0A8D_2C0D;

const t_bank_a: u8 = 0;
const t_bank_b: u8 = 1;
const t_sig_bytes: u8 = 32;

const t_img_seed_mul: u32 = 7;
const t_img_seed_add: u32 = 3;
const t_sig_tag_base: u8 = 0xA5;
const t_byte_all_ones: u8 = 0xFF;

const TFlash = struct {
    bank: [t_image_bytes]u8 = @splat(0),
    bootsel_bank: u8 = 0,
    set_startup_called: bool = false,
};

const TNet = struct {
    data: ?[*]const u8 = null,
    len: u32 = 0,
    pos: u32 = 0,
};

var state_flash: TFlash = .{};
var state_net: TNet = .{};
var sha_ctx: defs.Ra8RsipSha256Ctx = .{};
var image_good: [t_image_bytes]u8 = @splat(0);
var image_bad: [t_image_bytes]u8 = @splat(0);
var good_digest: [fw_ota.sha256_bytes]u8 = @splat(0);

fn tNetOpen(ctx: ?*anyopaque, url: ?[*:0]const u8, out_len: ?*u32) callconv(.c) fw_err.Err {
    _ = url;
    const n: *TNet = @ptrCast(@alignCast(ctx.?));
    n.pos = 0;
    out_len.?.* = n.len;
    return fw_err.ok;
}

fn tNetRead(ctx: ?*anyopaque, dst: ?[*]u8, cap: u32, out_len: ?*u32) callconv(.c) fw_err.Err {
    const n: *TNet = @ptrCast(@alignCast(ctx.?));
    const rem: u32 = n.len - n.pos;
    const k: u32 = @min(rem, cap);
    if (k > 0) {
        @memcpy(dst.?[0..k], n.data.?[n.pos .. n.pos + k]);
        n.pos += k;
    }
    out_len.?.* = k;
    return fw_err.ok;
}

fn tNetClose(ctx: ?*anyopaque) callconv(.c) fw_err.Err {
    _ = ctx;
    return fw_err.ok;
}

fn tShaInit(ctx: ?*anyopaque) callconv(.c) fw_err.Err {
    return hal.abi.ra8_rsip_sha256_init(@ptrCast(@alignCast(ctx.?)));
}

fn tShaUpdate(ctx: ?*anyopaque, data: ?[*]const u8, len: u32) callconv(.c) fw_err.Err {
    return hal.abi.ra8_rsip_sha256_update(@ptrCast(@alignCast(ctx.?)), data, len);
}

fn tShaFinal(ctx: ?*anyopaque, out: ?[*]u8) callconv(.c) fw_err.Err {
    return hal.abi.ra8_rsip_sha256_final(@ptrCast(@alignCast(ctx.?)), out);
}

fn tEcdsa(
    ctx: ?*anyopaque,
    pubkey: u32,
    bound: ?[*]const u8,
    sig: ?[*]const u8,
    sig_len: u32,
) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = bound;
    _ = sig;
    if (pubkey != t_demo_pubkey or sig_len != t_sig_bytes) {
        return fw_err.hw_error;
    }
    return fw_err.ok;
}

fn tFlashErase(ctx: ?*anyopaque, addr: u32, len: u32) callconv(.c) fw_err.Err {
    _ = ctx;
    @memset(state_flash.bank[addr .. addr + len], t_byte_all_ones);
    return fw_err.ok;
}

fn tFlashProgram(ctx: ?*anyopaque, addr: u32, src: ?[*]const u8, len: u32) callconv(.c) fw_err.Err {
    _ = ctx;
    @memcpy(state_flash.bank[addr .. addr + len], src.?[0..len]);
    return fw_err.ok;
}

fn tFlashReadback(ctx: ?*anyopaque, addr: u32, dst: ?[*]u8, len: u32) callconv(.c) fw_err.Err {
    _ = ctx;
    @memcpy(dst.?[0..len], state_flash.bank[addr .. addr + len]);
    return fw_err.ok;
}

fn tFlashSetStartup(ctx: ?*anyopaque, which_bank: u8, persistent: bool) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = persistent;
    state_flash.set_startup_called = true;
    state_flash.bootsel_bank = which_bank;
    return fw_err.ok;
}

fn tMakeCfg(cfg: *fw_ota.Cfg) void {
    cfg.* = .{};
    const url = "local://demo";
    @memcpy(cfg.manifest_url[0..url.len], url);
    cfg.pubkey_handle = t_demo_pubkey;
    cfg.net.open = tNetOpen;
    cfg.net.read = tNetRead;
    cfg.net.close = tNetClose;
    cfg.net.ctx = &state_net;
    cfg.crypto.sha256_init = tShaInit;
    cfg.crypto.sha256_update = tShaUpdate;
    cfg.crypto.sha256_final = tShaFinal;
    cfg.crypto.ecdsa_verify = tEcdsa;
    cfg.crypto.ctx = &sha_ctx;
    cfg.flash.erase = tFlashErase;
    cfg.flash.program = tFlashProgram;
    cfg.flash.set_startup = tFlashSetStartup;
    cfg.flash.readback = tFlashReadback;
    cfg.flash.inactive_bank_addr = 0;
    cfg.flash.bank_size_bytes = t_bank_size;
    cfg.flash.inactive_bank_index = t_bank_b;
    cfg.flash.ctx = null;
}

fn tMakeManifest(m: *fw_ota.Manifest) void {
    m.* = .{};
    const ver = "1.0.1";
    const img_url = "local://demo/app.bin";
    @memcpy(m.version[0..ver.len], ver);
    @memcpy(m.image_url[0..img_url.len], img_url);
    m.image_size_bytes = t_image_bytes;
    @memcpy(&m.image_sha256, &good_digest);
    var i: u8 = 0;
    while (i < t_sig_bytes) : (i += 1) {
        m.signature[i] = t_sig_tag_base ^ i;
    }
    m.signature_len = t_sig_bytes;
}

fn tPrepImages() !void {
    var i: u32 = 0;
    while (i < t_image_bytes) : (i += 1) {
        image_good[i] = @truncate((i *% t_img_seed_mul) +% t_img_seed_add);
        image_bad[i] = image_good[i];
    }
    image_bad[0] = image_good[0] ^ t_byte_all_ones;
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rsip_sha256(@ptrCast(&image_good[0]), t_image_bytes, @ptrCast(&good_digest)),
    );
}

fn tRun(source: []const u8, m: *const fw_ota.Manifest) !u8 {
    state_flash = .{};
    state_net.data = source.ptr;
    state_net.len = t_image_bytes;
    state_net.pos = 0;

    var cfg: fw_ota.Cfg = .{};
    tMakeCfg(&cfg);
    _ = fw_ota.deinit();
    try std.testing.expectEqual(fw_err.ok, fw_ota.init(&cfg));

    var r = fw_ota.downloadToInactiveBank(m);
    if (r == fw_err.ok) {
        r = fw_ota.verifySignature(m);
    }
    if (r == fw_err.ok) {
        r = fw_ota.commitAndReboot();
    }
    const st = fw_ota.getState();
    _ = fw_ota.deinit();
    return tClassify(r, st);
}

// MC/DC: Decisions D1 `(result == ok) && (state == done)` and D2 `(result != ok) && (state == error)`.
test "ota_ab: classify MC/DC" {
    _ = t_bank_a;
    try std.testing.expectEqual(t_outcome_committed, tClassify(fw_err.ok, fw_ota.state.done));
    try std.testing.expectEqual(
        t_outcome_rolled_back,
        tClassify(fw_err.crc_mismatch, fw_ota.state.failed),
    );
    try std.testing.expectEqual(t_outcome_indeterminate, tClassify(fw_err.ok, fw_ota.state.failed));
    try std.testing.expectEqual(
        t_outcome_indeterminate,
        tClassify(fw_err.crc_mismatch, fw_ota.state.done),
    );
}

// MC/DC: Decision `committed && rolled_back` (2 conditions, N+1 = 3 vectors).
test "ota_ab: verdict MC/DC" {
    try std.testing.expect(tOk(true, true));
    try std.testing.expect(!tOk(false, true));
    try std.testing.expect(!tOk(true, false));
}

test "ota_ab: commit path" {
    try tPrepImages();
    var m: fw_ota.Manifest = .{};
    tMakeManifest(&m);

    const out = try tRun(&image_good, &m);
    try std.testing.expectEqual(t_outcome_committed, out);
    try std.testing.expect(state_flash.set_startup_called);
    try std.testing.expectEqual(t_bank_b, state_flash.bootsel_bank);
}

test "ota_ab: rollback path" {
    try tPrepImages();
    var m: fw_ota.Manifest = .{};
    tMakeManifest(&m);

    const out = try tRun(&image_bad, &m);
    try std.testing.expectEqual(t_outcome_rolled_back, out);
    try std.testing.expect(!state_flash.set_startup_called);
}

test "ota_ab: full verdict" {
    try tPrepImages();
    var m: fw_ota.Manifest = .{};
    tMakeManifest(&m);

    const committed = (try tRun(&image_good, &m)) == t_outcome_committed;
    const rolled_back = (try tRun(&image_bad, &m)) == t_outcome_rolled_back;
    try std.testing.expect(tOk(committed, rolled_back));
}
