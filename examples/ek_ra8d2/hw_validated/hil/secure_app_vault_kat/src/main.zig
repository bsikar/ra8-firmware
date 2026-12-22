// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! fw_secure_app consumer: key-vault + OTA-commit contract self-check.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_arg: ra8_err_t = 259;
const k_ra8_err_invalid_state: ra8_err_t = 260;
const k_ra8_err_invalid_size: ra8_err_t = 261;
const k_ra8_err_not_found: ra8_err_t = 262;
const k_ra8_err_not_supported: ra8_err_t = 263;
const k_ra8_err_no_data: ra8_err_t = 266;
const k_ra8_err_null_ptr: ra8_err_t = 1284;

const k_ra8_key_vault_slots: u16 = 8;
const k_ra8_key_vault_key_bytes: usize = 32;
const k_ra8_key_vault_chal_bytes: usize = 32;
const k_ra8_key_vault_digest_bytes: usize = 32;
const k_ra8_key_vault_mac_key_bytes: usize = 32;

const k_ra8_ota_bank_a: u8 = 0;
const k_ra8_ota_bank_b: u8 = 1;

const k_kat_baud: u32 = 115200;
const k_kat_period_ms: u32 = 500;
const k_kat_radix: u32 = 10;
const k_kat_dec_max: usize = 10;
const k_kat_bad_slot: u16 = k_ra8_key_vault_slots;
const k_kat_bad_mac_len: u16 = 24;
const k_kat_short_mac_cap: u16 = 16;
const k_kat_bad_bank: u8 = 2;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn fw_key_vault_init() callconv(.c) ra8_err_t;
extern fn fw_key_vault_store(slot: u16, key: ?[*]const u8) callconv(.c) ra8_err_t;
extern fn fw_key_vault_sha256_xor_challenge(slot: u16, challenge: ?[*]const u8, out: ?[*]u8) callconv(.c) ra8_err_t;
extern fn fw_key_vault_set_mac_key(key: ?[*]const u8, key_len: u16) callconv(.c) ra8_err_t;
extern fn fw_key_vault_load_mac_key(out: ?[*]u8, out_cap: u16, out_len: *u16) callconv(.c) ra8_err_t;
extern fn fw_ota_commit_reset() callconv(.c) ra8_err_t;
extern fn fw_ota_commit_swap_bank(target: u8) callconv(.c) ra8_err_t;
extern fn fw_ota_commit_pending(out_target: ?*u8) callconv(.c) ra8_err_t;
extern fn fw_ota_commit_set_bank_config(raw_value: u32) callconv(.c) ra8_err_t;
extern fn fw_ota_commit_get_bank_config(out_value: ?*u32) callconv(.c) ra8_err_t;

const k_kat_key = [k_ra8_key_vault_key_bytes]u8{
    0xA5, 0xA4, 0xA7, 0xA6, 0xA1, 0xA0, 0xA3, 0xA2, 0xAD, 0xAC, 0xAF,
    0xAE, 0xA9, 0xA8, 0xAB, 0xAA, 0xB5, 0xB4, 0xB7, 0xB6, 0xB1, 0xB0,
    0xB3, 0xB2, 0xBD, 0xBC, 0xBF, 0xBE, 0xB9, 0xB8, 0xBB, 0xBA,
};

const k_kat_challenge = [k_ra8_key_vault_chal_bytes]u8{
    0x5A, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F, 0x60, 0x61, 0x62, 0x63, 0x64,
    0x65, 0x66, 0x67, 0x68, 0x69, 0x6A, 0x6B, 0x6C, 0x6D, 0x6E, 0x6F,
    0x70, 0x71, 0x72, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79,
};

const k_kat_expect_digest = [k_ra8_key_vault_digest_bytes]u8{
    0xD5, 0xF1, 0xEC, 0x45, 0x7E, 0xE9, 0x1A, 0x9B, 0xC2, 0x30, 0x02,
    0x03, 0x70, 0xA7, 0x73, 0x55, 0xD7, 0x04, 0xC3, 0xC9, 0xAF, 0xE4,
    0x10, 0x07, 0x43, 0xCB, 0xD8, 0x4B, 0x75, 0xDF, 0x48, 0x77,
};

const k_kat_mac_key = [k_ra8_key_vault_mac_key_bytes]u8{
    0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B,
    0x1C, 0x1D, 0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26,
    0x27, 0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F, 0x30,
};

const k_kat_mode_dev_eval = "kat: mode=dev-eval (stub crypto on)\r\n";
const k_kat_mode_prod = "kat: mode=production (fail-closed)\r\n";

fn katPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn katWrite(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn katWriteU32(val: u32) void {
    if (val == 0) {
        katWrite("0");
        return;
    }
    var tmp: [k_kat_dec_max]u8 = @splat(0);
    var n: usize = 0;
    var v = val;
    while (v != 0) {
        tmp[n] = '0' + @as(u8, @intCast(v % k_kat_radix));
        v /= k_kat_radix;
        n += 1;
    }
    var rev: [k_kat_dec_max]u8 = @splat(0);
    for (0..n) |i| rev[i] = tmp[n - 1 - i];
    katWrite(rev[0..n]);
}

fn katStep(step: u32, expect: ra8_err_t, actual: ra8_err_t) bool {
    const ok = (actual == expect);
    katWrite("kat: step=");
    katWriteU32(step);
    katWrite(" rc=");
    katWriteU32(actual);
    katWrite(if (ok) " PASS\r\n" else " FAIL\r\n");
    return ok;
}

fn katStepBool(step: u32, ok: bool) bool {
    return katStep(step, k_ra8_ok, if (ok) k_ra8_ok else k_ra8_err_invalid_state);
}

fn katBytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (x != y) return false;
    }
    return true;
}

fn katRunVaultGroup(dev_eval: bool, init_rc: ra8_err_t) bool {
    const exp_ok: ra8_err_t = if (dev_eval) k_ra8_ok else k_ra8_err_not_supported;
    const exp_bad_slot: ra8_err_t = if (dev_eval) k_ra8_err_invalid_arg else k_ra8_err_not_supported;
    const exp_bad_mac_len: ra8_err_t = if (dev_eval) k_ra8_err_invalid_arg else k_ra8_err_not_supported;
    const exp_unset_mac: ra8_err_t = if (dev_eval) k_ra8_err_not_found else k_ra8_err_not_supported;
    const exp_short_cap: ra8_err_t = if (dev_eval) k_ra8_err_invalid_size else k_ra8_err_not_supported;

    var ok = true;
    ok = katStep(1, exp_ok, init_rc) and ok;
    ok = katStep(2, exp_ok, fw_key_vault_store(0, &k_kat_key)) and ok;
    ok = katStep(3, exp_bad_slot, fw_key_vault_store(k_kat_bad_slot, &k_kat_key)) and ok;
    ok = katStep(4, k_ra8_err_null_ptr, fw_key_vault_store(0, null)) and ok;

    var digest: [k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    ok = katStep(5, exp_ok, fw_key_vault_sha256_xor_challenge(0, &k_kat_challenge, &digest)) and ok;
    if (dev_eval) {
        ok = katStepBool(6, katBytesEqual(&digest, &k_kat_expect_digest)) and ok;
    } else {
        const zeroes: [k_ra8_key_vault_digest_bytes]u8 = @splat(0);
        ok = katStepBool(6, katBytesEqual(&digest, &zeroes)) and ok;
    }
    ok = katStep(7, k_ra8_err_null_ptr, fw_key_vault_sha256_xor_challenge(0, null, &digest)) and ok;
    ok = katStep(8, k_ra8_err_null_ptr, fw_key_vault_sha256_xor_challenge(0, &k_kat_challenge, null)) and ok;
    ok = katStep(9, exp_bad_slot, fw_key_vault_sha256_xor_challenge(k_kat_bad_slot, &k_kat_challenge, &digest)) and ok;

    var mac_read: [k_ra8_key_vault_mac_key_bytes]u8 = @splat(0);
    var mac_len: u16 = 0;
    ok = katStep(10, exp_unset_mac, fw_key_vault_load_mac_key(&mac_read, @intCast(mac_read.len), &mac_len)) and ok;
    ok = katStep(11, k_ra8_err_null_ptr, fw_key_vault_set_mac_key(null, 0)) and ok;
    ok = katStep(12, exp_bad_mac_len, fw_key_vault_set_mac_key(&k_kat_mac_key, k_kat_bad_mac_len)) and ok;
    ok = katStep(13, exp_ok, fw_key_vault_set_mac_key(&k_kat_mac_key, @intCast(k_ra8_key_vault_mac_key_bytes))) and ok;
    ok = katStep(14, exp_short_cap, fw_key_vault_load_mac_key(&mac_read, k_kat_short_mac_cap, &mac_len)) and ok;
    const load_err = fw_key_vault_load_mac_key(&mac_read, @intCast(mac_read.len), &mac_len);
    ok = katStep(15, exp_ok, load_err) and ok;
    if (dev_eval) {
        ok = katStepBool(16, mac_len == k_ra8_key_vault_mac_key_bytes and katBytesEqual(&mac_read, &k_kat_mac_key)) and ok;
    } else {
        ok = katStepBool(16, mac_len == 0) and ok;
    }
    return ok;
}

fn katRunOtaGroup() bool {
    var ok = true;
    ok = katStep(17, k_ra8_ok, fw_ota_commit_reset()) and ok;

    var pending: u8 = k_ra8_ota_bank_a;
    ok = katStep(18, k_ra8_err_no_data, fw_ota_commit_pending(&pending)) and ok;
    ok = katStep(19, k_ra8_err_null_ptr, fw_ota_commit_pending(null)) and ok;
    ok = katStep(20, k_ra8_err_invalid_arg, fw_ota_commit_swap_bank(k_kat_bad_bank)) and ok;
    ok = katStep(21, k_ra8_err_not_supported, fw_ota_commit_swap_bank(k_ra8_ota_bank_b)) and ok;
    ok = katStep(22, k_ra8_err_no_data, fw_ota_commit_pending(&pending)) and ok;

    var bank_cfg: u32 = 0;
    ok = katStep(23, k_ra8_ok, fw_ota_commit_get_bank_config(&bank_cfg)) and ok;
    ok = katStepBool(24, bank_cfg == 0) and ok;
    ok = katStep(25, k_ra8_err_not_supported, fw_ota_commit_set_bank_config(0xFFFFFFFF)) and ok;
    const cfg_err = fw_ota_commit_get_bank_config(&bank_cfg);
    ok = katStepBool(26, cfg_err == k_ra8_ok and bank_cfg == 0) and ok;
    ok = katStep(27, k_ra8_err_null_ptr, fw_ota_commit_get_bank_config(null)) and ok;
    return ok;
}

fn katSetupOrHalt() void {
    const bringup_cfg = ra8_board_bringup_cfg_t{ .console_baud = k_kat_baud };
    var bringup_out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) katPanicHalt();
}

pub fn main() void {
    katSetupOrHalt();
    const init_rc = fw_key_vault_init();
    const dev_eval = (init_rc != k_ra8_err_not_supported);
    katWrite(if (dev_eval) k_kat_mode_dev_eval else k_kat_mode_prod);

    var ok = katRunVaultGroup(dev_eval, init_rc);
    ok = katRunOtaGroup() and ok;

    while (true) {
        katWrite(if (ok) "kat: secure_app PASS\r\n" else "kat: secure_app FAIL\r\n");
        ra8_delay_ms(k_kat_period_ms);
    }
}
