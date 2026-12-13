// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: A/B OTA orchestration demo logic + ra8_ota flow.
//! Mirrors examples/ek_ra8d2/hw_pending/ota_ab_orchestration/src/main.c.

const std = @import("std");
const c = @import("c");

const k_t_outcome_committed: u8 = 0;
const k_t_outcome_rolled_back: u8 = 1;
const k_t_outcome_indeterminate: u8 = 2;

fn tClassify(result: c.ra8_err_t, state: c.ra8_ota_state_t) u8 {
    if (result == c.k_ra8_ok and state == c.k_ra8_ota_state_done) {
        return k_t_outcome_committed;
    }
    if (result != c.k_ra8_ok and state == c.k_ra8_ota_state_error) {
        return k_t_outcome_rolled_back;
    }
    return k_t_outcome_indeterminate;
}

fn tOk(committed: bool, rolled_back: bool) bool {
    return committed and rolled_back;
}

const k_t_image_bytes: u32 = 256;
const k_t_bank_size: u32 = 4096;
const k_t_demo_pubkey: u32 = 0x0A8D_2C0D;

const k_t_bank_a: u8 = 0;
const k_t_bank_b: u8 = 1;
const k_t_sig_bytes: u8 = 32;

const k_t_img_seed_mul: u32 = 7;
const k_t_img_seed_add: u32 = 3;
const k_t_sig_tag_base: u8 = 0xA5;
const k_t_byte_all_ones: u8 = 0xFF;

const TFlash = struct {
    bank: [k_t_image_bytes]u8 = @splat(0),
    bootsel_bank: u8 = 0,
    set_startup_called: bool = false,
};

const TNet = struct {
    data: ?[*]const u8 = null,
    len: u32 = 0,
    pos: u32 = 0,
};

var s_flash: TFlash = .{};
var s_net: TNet = .{};
var s_sha_ctx: c.ra8_rsip_sha256_ctx_t = std.mem.zeroes(c.ra8_rsip_sha256_ctx_t);
var s_image_good: [k_t_image_bytes]u8 = @splat(0);
var s_image_bad: [k_t_image_bytes]u8 = @splat(0);
var s_good_digest: [c.k_ra8_ota_sha256_bytes]u8 = @splat(0);

fn tNetOpen(ctx: ?*anyopaque, url: [*c]const u8, out_len: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = url;
    const n: *TNet = @ptrCast(@alignCast(ctx.?));
    n.pos = 0;
    out_len.* = n.len;
    return c.k_ra8_ok;
}

fn tNetRead(ctx: ?*anyopaque, dst: [*c]u8, cap: u32, out_len: [*c]u32) callconv(.c) c.ra8_err_t {
    const n: *TNet = @ptrCast(@alignCast(ctx.?));
    const rem: u32 = n.len - n.pos;
    const k: u32 = @min(rem, cap);
    if (k > 0) {
        @memcpy(dst[0..k], n.data.?[n.pos .. n.pos + k]);
        n.pos += k;
    }
    out_len.* = k;
    return c.k_ra8_ok;
}

fn tNetClose(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = ctx;
    return c.k_ra8_ok;
}

fn tShaInit(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    return c.ra8_rsip_sha256_init(@ptrCast(@alignCast(ctx.?)));
}

fn tShaUpdate(ctx: ?*anyopaque, data: [*c]const u8, len: u32) callconv(.c) c.ra8_err_t {
    return c.ra8_rsip_sha256_update(@ptrCast(@alignCast(ctx.?)), data, len);
}

fn tShaFinal(ctx: ?*anyopaque, out: [*c]u8) callconv(.c) c.ra8_err_t {
    return c.ra8_rsip_sha256_final(@ptrCast(@alignCast(ctx.?)), out);
}

fn tEcdsa(
    ctx: ?*anyopaque,
    pubkey: u32,
    bound: [*c]const u8,
    sig: [*c]const u8,
    sig_len: u32,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = bound;
    _ = sig;
    if (pubkey != k_t_demo_pubkey or sig_len != k_t_sig_bytes) {
        return c.k_ra8_err_hw_error;
    }
    return c.k_ra8_ok;
}

fn tFlashErase(ctx: ?*anyopaque, addr: u32, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    @memset(s_flash.bank[addr .. addr + len], k_t_byte_all_ones);
    return c.k_ra8_ok;
}

fn tFlashProgram(ctx: ?*anyopaque, addr: u32, src: [*c]const u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    @memcpy(s_flash.bank[addr .. addr + len], src[0..len]);
    return c.k_ra8_ok;
}

fn tFlashReadback(ctx: ?*anyopaque, addr: u32, dst: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    @memcpy(dst[0..len], s_flash.bank[addr .. addr + len]);
    return c.k_ra8_ok;
}

fn tFlashSetStartup(ctx: ?*anyopaque, which_bank: u8, persistent: bool) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = persistent;
    s_flash.set_startup_called = true;
    s_flash.bootsel_bank = which_bank;
    return c.k_ra8_ok;
}

fn tMakeCfg(cfg: *c.ra8_ota_cfg_t) void {
    cfg.* = std.mem.zeroes(c.ra8_ota_cfg_t);
    const url = "local://demo";
    @memcpy(cfg.manifest_url[0..url.len], url);
    cfg.pubkey_handle = k_t_demo_pubkey;
    cfg.net.open = tNetOpen;
    cfg.net.read = tNetRead;
    cfg.net.close = tNetClose;
    cfg.net.ctx = &s_net;
    cfg.crypto.sha256_init = tShaInit;
    cfg.crypto.sha256_update = tShaUpdate;
    cfg.crypto.sha256_final = tShaFinal;
    cfg.crypto.ecdsa_verify = tEcdsa;
    cfg.crypto.ctx = &s_sha_ctx;
    cfg.flash.erase = tFlashErase;
    cfg.flash.program = tFlashProgram;
    cfg.flash.set_startup = tFlashSetStartup;
    cfg.flash.readback = tFlashReadback;
    cfg.flash.inactive_bank_addr = 0;
    cfg.flash.bank_size_bytes = k_t_bank_size;
    cfg.flash.inactive_bank_index = k_t_bank_b;
    cfg.flash.ctx = null;
}

fn tMakeManifest(m: *c.ra8_ota_manifest_t) void {
    m.* = std.mem.zeroes(c.ra8_ota_manifest_t);
    const ver = "1.0.1";
    const img_url = "local://demo/app.bin";
    @memcpy(m.version[0..ver.len], ver);
    @memcpy(m.image_url[0..img_url.len], img_url);
    m.image_size_bytes = k_t_image_bytes;
    @memcpy(&m.image_sha256, &s_good_digest);
    var i: u8 = 0;
    while (i < k_t_sig_bytes) : (i += 1) {
        m.signature[i] = k_t_sig_tag_base ^ i;
    }
    m.signature_len = k_t_sig_bytes;
}

fn tPrepImages() !void {
    var i: u32 = 0;
    while (i < k_t_image_bytes) : (i += 1) {
        s_image_good[i] = @truncate((i *% k_t_img_seed_mul) +% k_t_img_seed_add);
        s_image_bad[i] = s_image_good[i];
    }
    s_image_bad[0] = s_image_good[0] ^ k_t_byte_all_ones;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rsip_sha256(&s_image_good[0], k_t_image_bytes, &s_good_digest[0]),
    );
}

fn tRun(source: []const u8, m: *const c.ra8_ota_manifest_t) !u8 {
    s_flash = .{};
    s_net.data = source.ptr;
    s_net.len = k_t_image_bytes;
    s_net.pos = 0;

    var cfg = std.mem.zeroes(c.ra8_ota_cfg_t);
    tMakeCfg(&cfg);
    _ = c.ra8_ota_deinit();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_init(&cfg));

    var r = c.ra8_ota_download_to_inactive_bank(m);
    if (r == c.k_ra8_ok) {
        r = c.ra8_ota_verify_signature(m);
    }
    if (r == c.k_ra8_ok) {
        r = c.ra8_ota_commit_and_reboot();
    }
    const st = c.ra8_ota_get_state();
    _ = c.ra8_ota_deinit();
    return tClassify(r, st);
}

// MC/DC: Decisions D1 `(result == ok) && (state == done)` and D2 `(result != ok) && (state == error)`.
test "ota_ab: classify MC/DC" {
    _ = k_t_bank_a;
    try std.testing.expectEqual(k_t_outcome_committed, tClassify(c.k_ra8_ok, c.k_ra8_ota_state_done));
    try std.testing.expectEqual(
        k_t_outcome_rolled_back,
        tClassify(c.k_ra8_err_crc_mismatch, c.k_ra8_ota_state_error),
    );
    try std.testing.expectEqual(k_t_outcome_indeterminate, tClassify(c.k_ra8_ok, c.k_ra8_ota_state_error));
    try std.testing.expectEqual(
        k_t_outcome_indeterminate,
        tClassify(c.k_ra8_err_crc_mismatch, c.k_ra8_ota_state_done),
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
    var m = std.mem.zeroes(c.ra8_ota_manifest_t);
    tMakeManifest(&m);

    const out = try tRun(&s_image_good, &m);
    try std.testing.expectEqual(k_t_outcome_committed, out);
    try std.testing.expect(s_flash.set_startup_called);
    try std.testing.expectEqual(k_t_bank_b, s_flash.bootsel_bank);
}

test "ota_ab: rollback path" {
    try tPrepImages();
    var m = std.mem.zeroes(c.ra8_ota_manifest_t);
    tMakeManifest(&m);

    const out = try tRun(&s_image_bad, &m);
    try std.testing.expectEqual(k_t_outcome_rolled_back, out);
    try std.testing.expect(!s_flash.set_startup_called);
}

test "ota_ab: full verdict" {
    try tPrepImages();
    var m = std.mem.zeroes(c.ra8_ota_manifest_t);
    tMakeManifest(&m);

    const committed = (try tRun(&s_image_good, &m)) == k_t_outcome_committed;
    const rolled_back = (try tRun(&s_image_bad, &m)) == k_t_outcome_rolled_back;
    try std.testing.expect(tOk(committed, rolled_back));
}
