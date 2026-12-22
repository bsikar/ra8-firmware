// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! A/B OTA orchestration demo: stage -> verify -> commit / rollback over MRAM.

const k_app_uart_baud: u32 = 115200;
const k_app_image_bytes: usize = 256;
const k_app_bank_size_bytes: u32 = 4096;
const k_app_report_delay: u32 = 4000000;
const k_app_bootsel_magic: u32 = 0xB007A8B1;
const k_app_demo_pubkey: u32 = 0x0A8D2C0D;

const k_ra8_flash_code_start: usize = 0x02000000;
const k_ra8_flash_code_size: usize = 0x00100000;
const k_app_bank_addr: usize = k_ra8_flash_code_start + 0x00080000;
const k_app_bootsel_addr: usize = k_ra8_flash_code_start + 0x00082000;

const k_app_bank_a: u8 = 0;
const k_app_bank_b: u8 = 1;
const k_app_mram_block_bytes: u32 = 32;
const k_app_sig_bytes: usize = 32;
const k_app_rec_off_magic: usize = 0;
const k_app_rec_off_bank: usize = 4;
const k_app_rec_off_seq: usize = 5;
const k_app_octet_bits: u5 = 8;

const k_app_mrcfreq_mhz: u16 = 200;
const k_app_mrefreq_mhz: u8 = 100;

const k_app_img_seed_mul: u32 = 7;
const k_app_img_seed_add: u32 = 3;
const k_app_sig_tag_base: u8 = 0xA5;
const k_app_byte_all_ones: u8 = 0xFF;

const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 516;
const k_ra8_err_null_ptr: u16 = 1284;
const k_ra8_flash_world_s: u8 = 1;
const k_ra8_ota_sha256_bytes: usize = 32;
const k_ra8_ota_state_done: u8 = 5;
const k_ra8_ota_state_error: u8 = 6;

comptime {
    if ((k_app_bank_addr % k_app_mram_block_bytes) != 0) @compileError("bank addr alignment");
    if ((k_app_bootsel_addr % k_app_mram_block_bytes) != 0) @compileError("bootsel addr alignment");
    if (k_app_bank_addr < k_ra8_flash_code_start) @compileError("bank addr below MRAM");
    if ((k_app_bootsel_addr + k_app_mram_block_bytes) > (k_ra8_flash_code_start + k_ra8_flash_code_size)) {
        @compileError("bootsel exceeds Code MRAM");
    }
    if (k_app_bootsel_addr < (k_app_bank_addr + k_app_bank_size_bytes)) {
        @compileError("bootsel overlaps bank");
    }
}

const AppOutcome = enum(u8) {
    committed = 0,
    rolled_back = 1,
    indeterminate = 2,
};

const AppNetSource = struct {
    data: ?[*]const u8 = null,
    len: u32 = 0,
    pos: u32 = 0,
};

const FlashCfg = extern struct {
    mrcfreq_mhz: u16 = 0,
    mrefreq_mhz: u8 = 0,
    prefetch_en: bool = false,
    ecc_encoder_enable: bool = false,
    ecc_decoder_enable: bool = false,
};

const RsipSha256Ctx = extern struct {
    state: [8]u32 = @splat(0),
    block: [64]u8 = @splat(0),
    total_bytes: u64 = 0,
    used: u32 = 0,
    initialized: u8 = 0,
};

const OtaManifest = extern struct {
    version: [32]u8 = @splat(0),
    image_url: [256]u8 = @splat(0),
    image_size_bytes: u32 = 0,
    image_sha256: [32]u8 = @splat(0),
    signature: [96]u8 = @splat(0),
    signature_len: u16 = 0,
};

const OtaNetIface = extern struct {
    open: ?*const fn (?*anyopaque, [*:0]const u8, *u32) callconv(.c) u16 = null,
    read: ?*const fn (?*anyopaque, [*]u8, u32, *u32) callconv(.c) u16 = null,
    close: ?*const fn (?*anyopaque) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

const OtaCryptoIface = extern struct {
    sha256_init: ?*const fn (?*anyopaque) callconv(.c) u16 = null,
    sha256_update: ?*const fn (?*anyopaque, [*]const u8, u32) callconv(.c) u16 = null,
    sha256_final: ?*const fn (?*anyopaque, [*]u8) callconv(.c) u16 = null,
    ecdsa_verify: ?*const fn (?*anyopaque, u32, [*]const u8, [*]const u8, u32) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

const OtaFlashIface = extern struct {
    erase: ?*const fn (?*anyopaque, u32, u32) callconv(.c) u16 = null,
    program: ?*const fn (?*anyopaque, u32, [*]const u8, u32) callconv(.c) u16 = null,
    set_startup: ?*const fn (?*anyopaque, u8, bool) callconv(.c) u16 = null,
    readback: ?*const fn (?*anyopaque, u32, [*]u8, u32) callconv(.c) u16 = null,
    inactive_bank_addr: u32 = 0,
    bank_size_bytes: u32 = 0,
    inactive_bank_index: u8 = 0,
    ctx: ?*anyopaque = null,
};

const OtaCfg = extern struct {
    manifest_url: [256]u8 = @splat(0),
    pubkey_handle: u32 = 0,
    on_progress: ?*const anyopaque = null,
    net: OtaNetIface = .{},
    crypto: OtaCryptoIface = .{},
    flash: OtaFlashIface = .{},
    run_as_thread: bool = false,
};

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const ota = @import("fw_ota");

const ra8_cgc_init = hal.abi.ra8_cgc_init;
inline fn ra8_board_uart_console_init(baud: u32) u16 {
    return board.console.init(baud);
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    return board.console.write(data[0..len]);
}
const ra8_flash_init = hal.abi.ra8_flash_init;
const ra8_flash_set_window = hal.abi.ra8_flash_set_window;
extern fn ra8_flash_erase_block(addr: u32, world: u8) callconv(.c) u16;
const ra8_flash_write_block = hal.abi.ra8_flash_write_block;
const ra8_rsip_sha256 = hal.abi.ra8_rsip_sha256;
inline fn ra8_rsip_sha256_init(ctx: *RsipSha256Ctx) u16 {
    return hal.rsip.sha256Init(@ptrCast(ctx));
}
inline fn ra8_rsip_sha256_update(ctx: *RsipSha256Ctx, data: [*]const u8, len: u32) u16 {
    return hal.rsip.sha256Update(@ptrCast(ctx), data[0..len]);
}
inline fn ra8_rsip_sha256_final(ctx: *RsipSha256Ctx, digest_out: [*]u8) u16 {
    return hal.rsip.sha256Final(@ptrCast(ctx), digest_out[0..32]);
}
inline fn fw_ota_init(cfg: *const OtaCfg) u16 {
    return ota.abi.fw_ota_init(@ptrCast(cfg));
}
const fw_ota_deinit = ota.abi.fw_ota_deinit;
inline fn fw_ota_download_to_inactive_bank(manifest: *const OtaManifest) u16 {
    return ota.abi.fw_ota_download_to_inactive_bank(@ptrCast(manifest));
}
inline fn fw_ota_verify_signature(manifest: *const OtaManifest) u16 {
    return ota.abi.fw_ota_verify_signature(@ptrCast(manifest));
}
const fw_ota_commit_and_reboot = ota.abi.fw_ota_commit_and_reboot;
const fw_ota_get_state = ota.abi.fw_ota_get_state;

var s_net_source: AppNetSource = .{};
var s_sha_ctx: RsipSha256Ctx = .{};
var s_bootsel_seq: u32 = 0;
var s_image_good: [k_app_image_bytes]u8 = @splat(0);
var s_image_bad: [k_app_image_bytes]u8 = @splat(0);
var s_image_good_digest: [k_ra8_ota_sha256_bytes]u8 = @splat(0);

fn appPrint(text: []const u8) void {
    if (text.len == 0) return;
    _ = ra8_board_uart_console_write(text.ptr, text.len);
}

fn appNetOpen(ctx_opt: ?*anyopaque, _: [*:0]const u8, out_content_len: *u32) callconv(.c) u16 {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    const src: *AppNetSource = @ptrCast(@alignCast(ctx));
    src.pos = 0;
    out_content_len.* = src.len;
    return k_ra8_ok;
}

fn appNetRead(ctx_opt: ?*anyopaque, dst: [*]u8, cap: u32, out_len: *u32) callconv(.c) u16 {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    const src: *AppNetSource = @ptrCast(@alignCast(ctx));
    const remaining = src.len - src.pos;
    const n = @min(remaining, cap);
    if (n > 0) {
        const ptr = src.data orelse return k_ra8_err_null_ptr;
        @memcpy(dst[0..n], ptr[src.pos..][0..n]);
        src.pos += n;
    }
    out_len.* = n;
    return k_ra8_ok;
}

fn appNetClose(ctx_opt: ?*anyopaque) callconv(.c) u16 {
    if (ctx_opt == null) return k_ra8_err_null_ptr;
    return k_ra8_ok;
}

fn appShaInit(ctx_opt: ?*anyopaque) callconv(.c) u16 {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    return ra8_rsip_sha256_init(@ptrCast(@alignCast(ctx)));
}

fn appShaUpdate(ctx_opt: ?*anyopaque, data: [*]const u8, len: u32) callconv(.c) u16 {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    return ra8_rsip_sha256_update(@ptrCast(@alignCast(ctx)), data, len);
}

fn appShaFinal(ctx_opt: ?*anyopaque, out: [*]u8) callconv(.c) u16 {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    return ra8_rsip_sha256_final(@ptrCast(@alignCast(ctx)), out);
}

fn appEcdsaVerify(_: ?*anyopaque, pubkey: u32, _: [*]const u8, _: [*]const u8, sig_len: u32) callconv(.c) u16 {
    if (pubkey != k_app_demo_pubkey or sig_len != k_app_sig_bytes) {
        return k_ra8_err_hw_error;
    }
    return k_ra8_ok;
}

fn appFlashErase(_: ?*anyopaque, addr: u32, len: u32) callconv(.c) u16 {
    var off: u32 = 0;
    while (off < len) : (off += k_app_mram_block_bytes) {
        const e = ra8_flash_erase_block(addr + off, k_ra8_flash_world_s);
        if (e != k_ra8_ok) return e;
    }
    return k_ra8_ok;
}

fn appFlashProgram(_: ?*anyopaque, addr: u32, src: [*]const u8, len: u32) callconv(.c) u16 {
    var off: u32 = 0;
    while (off < len) : (off += k_app_mram_block_bytes) {
        const n = @min(len - off, k_app_mram_block_bytes);
        const e = ra8_flash_write_block(addr + off, src + off, n, k_ra8_flash_world_s);
        if (e != k_ra8_ok) return e;
    }
    return k_ra8_ok;
}

fn appFlashReadback(_: ?*anyopaque, addr: u32, dst: [*]u8, len: u32) callconv(.c) u16 {
    const src: [*]const u8 = @ptrFromInt(addr);
    @memcpy(dst[0..len], src[0..len]);
    return k_ra8_ok;
}

fn appWriteBootsel(bank: u8) u16 {
    var rec: [k_app_mram_block_bytes]u8 = @splat(0);
    for (0..k_app_rec_off_bank) |i| {
        const shift: u5 = @intCast(i * k_app_octet_bits);
        rec[k_app_rec_off_magic + i] = @truncate(k_app_bootsel_magic >> shift);
    }
    rec[k_app_rec_off_bank] = bank;
    s_bootsel_seq +%= 1;
    for (0..k_app_rec_off_bank) |i| {
        const shift: u5 = @intCast(i * k_app_octet_bits);
        rec[k_app_rec_off_seq + i] = @truncate(s_bootsel_seq >> shift);
    }
    const e = ra8_flash_erase_block(@intCast(k_app_bootsel_addr), k_ra8_flash_world_s);
    if (e != k_ra8_ok) return e;
    return ra8_flash_write_block(@intCast(k_app_bootsel_addr), &rec, rec.len, k_ra8_flash_world_s);
}

fn appFlashSetStartup(_: ?*anyopaque, which_bank: u8, _: bool) callconv(.c) u16 {
    return appWriteBootsel(which_bank);
}

fn appReadBootsel(out_bank: *u8, out_valid: *bool) u16 {
    const rec: [*]const u8 = @ptrFromInt(k_app_bootsel_addr);
    var magic: u32 = 0;
    for (0..k_app_rec_off_bank) |i| {
        const shift: u5 = @intCast(i * k_app_octet_bits);
        magic |= @as(u32, rec[k_app_rec_off_magic + i]) << shift;
    }
    out_valid.* = (magic == k_app_bootsel_magic);
    out_bank.* = rec[k_app_rec_off_bank];
    return k_ra8_ok;
}

fn appAbClassify(result: u16, state: u8) AppOutcome {
    if (result == k_ra8_ok and state == k_ra8_ota_state_done) return .committed;
    if (result != k_ra8_ok and state == k_ra8_ota_state_error) return .rolled_back;
    return .indeterminate;
}

fn appAbOk(committed: bool, rolled_back: bool) bool {
    return committed and rolled_back;
}

fn appMakeCfg(cfg: *OtaCfg) void {
    cfg.* = .{};
    const url = "local://demo/manifest";
    @memcpy(cfg.manifest_url[0 .. url.len + 1], url[0 .. url.len + 1]);
    cfg.pubkey_handle = k_app_demo_pubkey;
    cfg.net = .{
        .open = appNetOpen,
        .read = appNetRead,
        .close = appNetClose,
        .ctx = &s_net_source,
    };
    cfg.crypto = .{
        .sha256_init = appShaInit,
        .sha256_update = appShaUpdate,
        .sha256_final = appShaFinal,
        .ecdsa_verify = appEcdsaVerify,
        .ctx = &s_sha_ctx,
    };
    cfg.flash = .{
        .erase = appFlashErase,
        .program = appFlashProgram,
        .set_startup = appFlashSetStartup,
        .readback = appFlashReadback,
        .inactive_bank_addr = @intCast(k_app_bank_addr),
        .bank_size_bytes = k_app_bank_size_bytes,
        .inactive_bank_index = k_app_bank_b,
        .ctx = null,
    };
}

fn appMakeManifest(m: *OtaManifest) void {
    m.* = .{};
    const ver = "1.0.1";
    const img_url = "local://demo/app.bin";
    @memcpy(m.version[0 .. ver.len + 1], ver[0 .. ver.len + 1]);
    @memcpy(m.image_url[0 .. img_url.len + 1], img_url[0 .. img_url.len + 1]);
    m.image_size_bytes = @intCast(k_app_image_bytes);
    @memcpy(&m.image_sha256, &s_image_good_digest);
    for (0..k_app_sig_bytes) |i| {
        m.signature[i] = k_app_sig_tag_base ^ @as(u8, @intCast(i));
    }
    m.signature_len = @intCast(k_app_sig_bytes);
}

fn appRunAttempt(source: [*]const u8, m: *const OtaManifest, out_bank: *u8) AppOutcome {
    out_bank.* = k_app_bank_a;
    if (appWriteBootsel(k_app_bank_a) != k_ra8_ok) return .indeterminate;
    s_net_source = .{ .data = source, .len = @intCast(k_app_image_bytes), .pos = 0 };

    var cfg = OtaCfg{};
    appMakeCfg(&cfg);
    _ = fw_ota_deinit();
    if (fw_ota_init(&cfg) != k_ra8_ok) return .indeterminate;

    var result = fw_ota_download_to_inactive_bank(m);
    if (result == k_ra8_ok) result = fw_ota_verify_signature(m);
    if (result == k_ra8_ok) result = fw_ota_commit_and_reboot();
    const state = fw_ota_get_state();

    var valid = false;
    _ = appReadBootsel(out_bank, &valid);
    _ = fw_ota_deinit();
    return appAbClassify(result, state);
}

fn appStageImages() u16 {
    for (0..k_app_image_bytes) |i| {
        s_image_good[i] = @truncate((@as(u32, @intCast(i)) *% k_app_img_seed_mul) +% k_app_img_seed_add);
        s_image_bad[i] = s_image_good[i];
    }
    s_image_bad[0] = s_image_good[0] ^ k_app_byte_all_ones;
    return ra8_rsip_sha256(&s_image_good, @intCast(k_app_image_bytes), &s_image_good_digest);
}

fn appSetup() u16 {
    if (ra8_cgc_init() != k_ra8_ok) return k_ra8_err_hw_error;
    if (ra8_board_uart_console_init(k_app_uart_baud) != k_ra8_ok) return k_ra8_err_hw_error;
    const fcfg = FlashCfg{
        .mrcfreq_mhz = k_app_mrcfreq_mhz,
        .mrefreq_mhz = k_app_mrefreq_mhz,
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
    const init_err = ra8_flash_init(&fcfg);
    if (init_err != k_ra8_ok) return init_err;
    return ra8_flash_set_window(k_app_bank_addr, k_app_bootsel_addr + k_app_mram_block_bytes);
}

fn appPrintBanner(staged: bool, committed: bool, rolled_back: bool) void {
    appPrint("ota_ab: stage=");
    appPrint(if (staged) "ok" else "fail");
    appPrint(" commit=");
    appPrint(if (committed) "Y" else "N");
    appPrint(" rollback=");
    appPrint(if (rolled_back) "Y" else "N");
    appPrint(" ok=");
    appPrint(if (appAbOk(committed, rolled_back)) "Y" else "N");
    appPrint("\r\n");
}

pub fn main() void {
    if (appSetup() != k_ra8_ok) {
        while (true) {}
    }

    const staged = appStageImages() == k_ra8_ok;
    var committed = false;
    var rolled_back = false;
    if (staged) {
        var m = OtaManifest{};
        appMakeManifest(&m);

        var bank_after: u8 = k_app_bank_a;
        const good = appRunAttempt(&s_image_good, &m, &bank_after);
        committed = (good == .committed) and (bank_after == k_app_bank_b);

        const bad = appRunAttempt(&s_image_bad, &m, &bank_after);
        rolled_back = (bad == .rolled_back) and (bank_after == k_app_bank_a);
    }

    appPrint("\r\nra8d2 ota_ab_orchestration (A/B stage/verify/commit/rollback)\r\n");
    while (true) {
        appPrintBanner(staged, committed, rolled_back);
        var d: u32 = 0;
        while (d < k_app_report_delay) : (d += 1) {
            asm volatile ("" ::: .{ .memory = true });
        }
    }
}
