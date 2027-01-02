//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! AES-128-GCM NIST SP 800-38D KAT + round-trip + tamper rejection demo
//! for EK-RA8D2.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const crypto = @import("fw_crypto");

const crc_mismatch: u16 = 0x405;
const tamper_not_rejected: u16 = 0x501;

const ra8_psa_gcm_nonce_len: usize = 12;
const ra8_psa_gcm_tag_len: usize = 16;
const ra8_psa_key_type_aes: u8 = 1;
const ra8_psa_alg_aes_gcm: u8 = 2;
const aes_demo_usage_aead: u32 = 0x04 | 0x08;

const aes_demo_baud: u32 = 115_200;
const aes_demo_period_ms: u32 = 1000;
const aes_demo_plain_bytes: usize = 8;

const Ra8PsaKeyAttr = extern struct {
    type: u8,
    alg: u8,
    usage: u32,
};

const kat_key: [16]u8 = @splat(0);
const kat_iv: [12]u8 = @splat(0);
const kat_pt: [16]u8 = @splat(0);
const kat_expected_ct = [_]u8{
    0x03, 0x88, 0xDA, 0xCE, 0x60, 0xB6, 0xA3, 0x92,
    0xF3, 0x28, 0xC2, 0xB9, 0x71, 0xB2, 0xFE, 0x78,
};
const kat_expected_tag = [_]u8{
    0xAB, 0x6E, 0x47, 0xD4, 0x2C, 0xEC, 0x13, 0xBD,
    0xF5, 0x3A, 0x67, 0xB2, 0x12, 0x57, 0xBD, 0xDF,
};

const key_state = [_]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF,
};
const nonce = [_]u8{ 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xAB };
const plain = "RA8D2_OK";
const aad = "AEAD";

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = aes_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt();
    if (crypto.abi.fw_crypto_init() != core.err.ok) panicHalt();
}

fn runNistKat() u16 {
    const attr: Ra8PsaKeyAttr = .{
        .type = ra8_psa_key_type_aes,
        .alg = ra8_psa_alg_aes_gcm,
        .usage = aes_demo_usage_aead,
    };
    var key: ?*anyopaque = null;
    var err = crypto.abi.fw_psa_key_import(&key, &attr, &kat_key, kat_key.len);
    if (err != core.err.ok) return err;
    defer _ = crypto.abi.fw_psa_key_destroy(key);

    var ct: [kat_pt.len + ra8_psa_gcm_tag_len]u8 = @splat(0);
    var ct_len: usize = 0;
    const empty_aad = [_]u8{};
    err = crypto.abi.fw_psa_aead_encrypt(
        key,
        ra8_psa_alg_aes_gcm,
        &kat_iv,
        kat_iv.len,
        &empty_aad,
        0,
        &kat_pt,
        kat_pt.len,
        &ct,
        ct.len,
        &ct_len,
    );
    if (err != core.err.ok) return err;
    if (ct_len != ct.len) return core.err.invalid_size;
    if (!std.mem.eql(u8, ct[0..kat_pt.len], &kat_expected_ct)) return crc_mismatch;
    if (!std.mem.eql(u8, ct[kat_pt.len..ct.len], &kat_expected_tag)) return crc_mismatch;
    return core.err.ok;
}

fn oneRoundTrip() u16 {
    const attr: Ra8PsaKeyAttr = .{
        .type = ra8_psa_key_type_aes,
        .alg = ra8_psa_alg_aes_gcm,
        .usage = aes_demo_usage_aead,
    };
    var key: ?*anyopaque = null;
    var err = crypto.abi.fw_psa_key_import(&key, &attr, &key_state, key_state.len);
    if (err != core.err.ok) return err;
    defer _ = crypto.abi.fw_psa_key_destroy(key);

    var ct: [aes_demo_plain_bytes + ra8_psa_gcm_tag_len]u8 = @splat(0);
    var ct_len: usize = 0;
    err = crypto.abi.fw_psa_aead_encrypt(
        key,
        ra8_psa_alg_aes_gcm,
        &nonce,
        ra8_psa_gcm_nonce_len,
        aad.ptr,
        aad.len,
        plain.ptr,
        plain.len,
        &ct,
        ct.len,
        &ct_len,
    );
    if (err != core.err.ok) return err;
    if (std.mem.eql(u8, ct[0..plain.len], plain)) return crc_mismatch;

    var recovered: [aes_demo_plain_bytes]u8 = @splat(0);
    var rec_len: usize = 0;
    err = crypto.abi.fw_psa_aead_decrypt(
        key,
        ra8_psa_alg_aes_gcm,
        &nonce,
        ra8_psa_gcm_nonce_len,
        aad.ptr,
        aad.len,
        &ct,
        ct_len,
        &recovered,
        recovered.len,
        &rec_len,
    );
    if (err != core.err.ok) return err;
    if (rec_len != aes_demo_plain_bytes) return core.err.invalid_size;
    if (!std.mem.eql(u8, &recovered, plain)) return crc_mismatch;

    ct[ct_len - 1] ^= 0x01;
    var bad_rec: [aes_demo_plain_bytes]u8 = @splat(0);
    var bad_len: usize = 0;
    const tamper_err = crypto.abi.fw_psa_aead_decrypt(
        key,
        ra8_psa_alg_aes_gcm,
        &nonce,
        ra8_psa_gcm_nonce_len,
        aad.ptr,
        aad.len,
        &ct,
        ct_len,
        &bad_rec,
        bad_rec.len,
        &bad_len,
    );
    if (tamper_err == core.err.ok) return tamper_not_rejected;

    return core.err.ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const backend = hal.rsip.backendName(hal.rsip.getBackend(0));

    while (true) {
        if (runNistKat() == core.err.ok and oneRoundTrip() == core.err.ok) {
            _ = board.console.write("aes: round-trip OK kat=PASS tamper=PASS backend=");
            _ = board.console.write(backend);
            _ = board.console.write("\r\n");
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write("aes: round-trip FAIL\r\n");
            _ = board.leds.toggle(board.leds.led2);
        }
        core.time.delayMs(aes_demo_period_ms);
    }
}
