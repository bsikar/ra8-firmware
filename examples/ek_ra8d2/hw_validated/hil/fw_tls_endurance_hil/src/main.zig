//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 Cortex-M85 HIL endurance test for `fw_tls` (`RA8FW-1726`).
//! Exercises `fw_tls_global_init`, `fw_tls_mss_clamp`, `fw_tls_crypto_init`,
//! and 1,000 TLS-record crypto cycles (`fw_tls_aes_crypt_ctr` +
//! `fw_tls_hash_compute` SHA-256 + `fw_tls_aead_encrypt`/`decrypt` AES-128-GCM)
//! with real Armv8-M DWT `CYCCNT` timing and strict round-trip checks.

const std = @import("std");
pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_baud: u32 = 115_200;
const k_sessions: u32 = 1000;
const PSA_SUCCESS: i32 = 0;
const PSA_ALG_SHA_256: u32 = 0x0200_0009;
const PSA_ALG_GCM: u32 = 0x0550_0200;
const PSA_KEY_TYPE_AES: u16 = 0x2400;
const PSA_KEY_USAGE_ENCRYPT: u32 = 0x0000_0100;
const PSA_KEY_USAGE_DECRYPT: u32 = 0x0000_0200;

const k_demcr: *volatile u32 = @ptrFromInt(0xE000_EDFC);
const k_dwt_ctrl: *volatile u32 = @ptrFromInt(0xE000_1000);
const k_dwt_cyccnt: *volatile u32 = @ptrFromInt(0xE000_1004);

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const MbedtlsAesContext = extern struct {
    words: [128]u32 = @splat(0),
};

const PsaKeyPolicy = extern struct {
    usage: u32 = 0,
    alg: u32 = 0,
    alg2: u32 = 0,
};

const PsaKeyAttributes = extern struct {
    type: u16 = 0,
    bits: u16 = 0,
    lifetime: u32 = 0,
    policy: PsaKeyPolicy = .{},
    id: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}

extern fn fw_tls_global_init() callconv(.c) u16;
extern fn fw_tls_global_deinit() callconv(.c) u16;
extern fn fw_tls_mss_clamp(mtu: u16, out_mss: *u16) callconv(.c) u16;

extern fn fw_tls_crypto_init() callconv(.c) i32;
extern fn fw_tls_key_attributes_init() callconv(.c) PsaKeyAttributes;
extern fn fw_tls_set_key_usage_flags(attr: *PsaKeyAttributes, usage: u32) callconv(.c) void;
extern fn fw_tls_set_key_algorithm(attr: *PsaKeyAttributes, alg: u32) callconv(.c) void;
extern fn fw_tls_set_key_type(attr: *PsaKeyAttributes, key_type: u16) callconv(.c) void;
extern fn fw_tls_set_key_bits(attr: *PsaKeyAttributes, bits: usize) callconv(.c) void;
extern fn fw_tls_key_import(attr: *const PsaKeyAttributes, data: [*]const u8, len: usize, key: *u32) callconv(.c) i32;
extern fn fw_tls_key_destroy(key: u32) callconv(.c) i32;
extern fn fw_tls_hash_compute(alg: u32, input: [*]const u8, input_len: usize, hash: [*]u8, hash_size: usize, hash_len: *usize) callconv(.c) i32;
extern fn fw_tls_aead_encrypt(
    key: u32,
    alg: u32,
    nonce: [*]const u8,
    nonce_len: usize,
    aad: [*]const u8,
    aad_len: usize,
    pt: [*]const u8,
    pt_len: usize,
    ct: [*]u8,
    ct_size: usize,
    ct_len: *usize,
) callconv(.c) i32;
extern fn fw_tls_aead_decrypt(
    key: u32,
    alg: u32,
    nonce: [*]const u8,
    nonce_len: usize,
    aad: [*]const u8,
    aad_len: usize,
    ct: [*]const u8,
    ct_len: usize,
    pt: [*]u8,
    pt_size: usize,
    pt_len: *usize,
) callconv(.c) i32;

extern fn fw_tls_aes_init(ctx: *MbedtlsAesContext) callconv(.c) void;
extern fn fw_tls_aes_free(ctx: *MbedtlsAesContext) callconv(.c) void;
extern fn fw_tls_aes_setkey_enc(ctx: *MbedtlsAesContext, key: [*]const u8, keybits: u32) callconv(.c) i32;
extern fn fw_tls_aes_crypt_ctr(
    ctx: *MbedtlsAesContext,
    length: usize,
    nc_off: *usize,
    nonce_counter: *[16]u8,
    stream_block: *[16]u8,
    input: [*]const u8,
    output: [*]u8,
) callconv(.c) i32;

fn emit(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
    _ = ra8_board_uart_console_flush();
}

fn emitU32(val_in: u32) void {
    var buf: [12]u8 = undefined;
    var n: usize = 0;
    var v = val_in;
    if (v == 0) {
        buf[0] = '0';
        n = 1;
    } else {
        while (v > 0 and n < buf.len) : (n += 1) {
            buf[n] = @intCast('0' + (v % 10));
            v /= 10;
        }
    }
    var rev: [12]u8 = undefined;
    for (0..n) |i| rev[i] = buf[n - 1 - i];
    emit(rev[0..n]);
}

fn dwtEnable() void {
    k_demcr.* |= (1 << 24);
    k_dwt_cyccnt.* = 0;
    k_dwt_ctrl.* |= 1;
    asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
}

fn runTlsEndurance(cpu_hz: u32) bool {
    if (fw_tls_global_init() != k_ra8_ok) return false;
    var mss: u16 = 0;
    if (fw_tls_mss_clamp(1500, &mss) != k_ra8_ok or mss == 0) return false;
    if (fw_tls_crypto_init() != PSA_SUCCESS) return false;

    const key = [16]u8{
        0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6,
        0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c,
    };
    const pt = "EK-RA8D2 TLS1.3 endurance frame!";
    const aad = "TLS13-AAD";
    var ct: [pt.len + 16]u8 = undefined;
    var rt: [pt.len + 16]u8 = undefined;
    var digest: [32]u8 = undefined;
    var digest_ref: [32]u8 = undefined;

    var attr = fw_tls_key_attributes_init();
    fw_tls_set_key_usage_flags(&attr, PSA_KEY_USAGE_ENCRYPT | PSA_KEY_USAGE_DECRYPT);
    fw_tls_set_key_algorithm(&attr, PSA_ALG_GCM);
    fw_tls_set_key_type(&attr, PSA_KEY_TYPE_AES);
    fw_tls_set_key_bits(&attr, 128);
    var key_id: u32 = 0;
    if (fw_tls_key_import(&attr, &key, key.len, &key_id) != PSA_SUCCESS) return false;

    var dlen: usize = 0;
    if (fw_tls_hash_compute(PSA_ALG_SHA_256, pt.ptr, pt.len, &digest_ref, digest_ref.len, &dlen) != PSA_SUCCESS or dlen != 32) {
        return false;
    }

    var aes: MbedtlsAesContext = .{};
    fw_tls_aes_init(&aes);
    if (fw_tls_aes_setkey_enc(&aes, &key, 128) != 0) return false;

    dwtEnable();
    const t0 = k_dwt_cyccnt.*;
    var i: u32 = 0;
    while (i < k_sessions) : (i += 1) {
        var nonce: [12]u8 = @splat(0);
        nonce[0] = @truncate(i);
        nonce[1] = @truncate(i >> 8);
        var ct_len: usize = 0;
        if (fw_tls_aead_encrypt(key_id, PSA_ALG_GCM, &nonce, nonce.len, aad.ptr, aad.len, pt.ptr, pt.len, &ct, ct.len, &ct_len) != PSA_SUCCESS) {
            return false;
        }
        var rt_len: usize = 0;
        if (fw_tls_aead_decrypt(key_id, PSA_ALG_GCM, &nonce, nonce.len, aad.ptr, aad.len, &ct, ct_len, &rt, rt.len, &rt_len) != PSA_SUCCESS) {
            return false;
        }
        if (rt_len != pt.len or !std.mem.eql(u8, rt[0..rt_len], pt)) return false;

        var ctr_nonce_e: [16]u8 = @splat(0);
        var ctr_stream_e: [16]u8 = @splat(0);
        var nc_e: usize = 0;
        ctr_nonce_e[0] = @truncate(i);
        if (fw_tls_aes_crypt_ctr(&aes, pt.len, &nc_e, &ctr_nonce_e, &ctr_stream_e, pt.ptr, &ct) != 0) return false;
        var ctr_nonce_d: [16]u8 = @splat(0);
        var ctr_stream_d: [16]u8 = @splat(0);
        var nc_d: usize = 0;
        ctr_nonce_d[0] = @truncate(i);
        if (fw_tls_aes_crypt_ctr(&aes, pt.len, &nc_d, &ctr_nonce_d, &ctr_stream_d, &ct, &rt) != 0) return false;
        if (!std.mem.eql(u8, rt[0..pt.len], pt)) return false;

        if (fw_tls_hash_compute(PSA_ALG_SHA_256, rt[0..pt.len].ptr, pt.len, &digest, digest.len, &dlen) != PSA_SUCCESS) return false;
        if (!std.mem.eql(u8, &digest, &digest_ref)) return false;
    }
    const cyc = k_dwt_cyccnt.* -% t0;
    fw_tls_aes_free(&aes);
    _ = fw_tls_key_destroy(key_id);
    _ = fw_tls_global_deinit();

    emit("TLS_METRIC|cpu_hz=");
    emitU32(cpu_hz);
    emit("|sessions=");
    emitU32(k_sessions);
    emit("|mss=");
    emitU32(mss);
    emit("|cyccnt=");
    emitU32(cyc);
    emit("|cyc_per_session=");
    emitU32(cyc / k_sessions);
    emit("\r\n");
    emit("fw_tls_endurance_hil: sessions=1000 PASS\r\n");
    return true;
}

pub fn main() void {
    const cfg: BringupCfg = .{ .console_baud = k_baud };
    var out: BringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
        emit("fw_tls_endurance_hil: FAIL bringup\r\n");
        while (true) asm volatile ("wfi");
    }
    if (!runTlsEndurance(out.cpuclk0_hz)) {
        emit("fw_tls_endurance_hil: FAIL check\r\n");
    }
    while (true) asm volatile ("wfi");
}
