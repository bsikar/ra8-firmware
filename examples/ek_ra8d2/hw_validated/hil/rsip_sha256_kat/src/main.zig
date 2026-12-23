//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-silicon RSIP backend qualification and FIPS 180-4 SHA-256 KAT.
//! [Ring 6 / APP] {World: S}

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const k_ra8_ok: u16 = 0;
const k_ra8_err_not_supported: u16 = 0x107;
const k_ra8_err_null_ptr: u16 = 0x504;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led2: u32 = 2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_rsip_op_sha256: u8 = 1;
const k_ra8_rsip_backend_hardware: u8 = 2;
const k_kat_baud: u32 = 115200;
const k_kat_period_ms: u32 = 1000;
const k_kat_trng_bytes: usize = 32;
const k_digest_bytes: usize = 32;

const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u32 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) u32 {
    return board.abi.ra8_board_uart_console_write(buf, len);
}
const ra8_board_led_toggle = board.leds.toggle;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;
const ra8_rsip_get_backend = hal.abi.ra8_rsip_get_backend;
inline fn ra8_rsip_sha256(msg: ?[*]const u8, len: u32, out_digest: ?[*]u8) u16 {
    return hal.abi.ra8_rsip_sha256(msg.?, len, out_digest.?);
}
const ra8_rsip_trng_read = hal.abi.ra8_rsip_trng_read;

const s_msg_abc = "abc";
const s_msg_two_block = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq";
const s_exp_empty = [k_digest_bytes]u8{
    0xE3, 0xB0, 0xC4, 0x42, 0x98, 0xFC, 0x1C, 0x14, 0x9A, 0xFB, 0xF4,
    0xC8, 0x99, 0x6F, 0xB9, 0x24, 0x27, 0xAE, 0x41, 0xE4, 0x64, 0x9B,
    0x93, 0x4C, 0xA4, 0x95, 0x99, 0x1B, 0x78, 0x52, 0xB8, 0x55,
};
const s_exp_abc = [k_digest_bytes]u8{
    0xBA, 0x78, 0x16, 0xBF, 0x8F, 0x01, 0xCF, 0xEA, 0x41, 0x41, 0x40,
    0xDE, 0x5D, 0xAE, 0x22, 0x23, 0xB0, 0x03, 0x61, 0xA3, 0x96, 0x17,
    0x7A, 0x9C, 0xB4, 0x10, 0xFF, 0x61, 0xF2, 0x00, 0x15, 0xAD,
};
const s_exp_two_block = [k_digest_bytes]u8{
    0x24, 0x8D, 0x6A, 0x61, 0xD2, 0x06, 0x38, 0xB8, 0xE5, 0xC0, 0x26,
    0x93, 0x0C, 0x3E, 0x60, 0x39, 0xA3, 0x3C, 0xE4, 0x59, 0x64, 0xFF,
    0x21, 0x67, 0xF6, 0xEC, 0xED, 0xD4, 0x19, 0xDB, 0x06, 0xC1,
};

const s_diag_backend_sw = "rsip backend: sha256=software trng=unsupported\r\n";
const s_diag_hw_status = "rsip hardware: NOT QUALIFIED (requires closed Renesas FSP librsip.a)\r\n";
const s_kat_msg_sw_ok = "rsip sha256: backend=software KAT OK\r\n";
const s_kat_msg_sw_fail = "rsip sha256: backend=software KAT FAIL\r\n";
const s_kat_msg_hw_ok = "rsip sha256: backend=hardware KAT OK\r\n";
const s_kat_msg_hw_fail = "rsip sha256: backend=hardware KAT FAIL\r\n";

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const cfg: Ra8BoardBringupCfg = .{ .console_baud = k_kat_baud, .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2 };
    var out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn katOne(msg: ?[*]const u8, len: u32, expect: *const [k_digest_bytes]u8) bool {
    var digest: [k_digest_bytes]u8 = @splat(0);
    if (ra8_rsip_sha256(msg, len, &digest) != k_ra8_ok) return false;
    return std.mem.eql(u8, &digest, expect);
}

fn katTrngFailClosed() bool {
    var buf: [k_kat_trng_bytes]u8 = @splat(0);
    if (ra8_rsip_trng_read(&buf, buf.len) != k_ra8_err_not_supported) return false;
    for (buf) |b| if (b != 0) return false;
    return true;
}

fn katReport(ok: bool, backend: u8) void {
    if (backend == k_ra8_rsip_backend_hardware) {
        if (ok) {
            _ = ra8_board_uart_console_write(s_kat_msg_hw_ok, s_kat_msg_hw_ok.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(s_kat_msg_hw_fail, s_kat_msg_hw_fail.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
    } else {
        if (ok) {
            _ = ra8_board_uart_console_write(s_kat_msg_sw_ok, s_kat_msg_sw_ok.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(s_kat_msg_sw_fail, s_kat_msg_sw_fail.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
    }
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    const sha_backend = ra8_rsip_get_backend(k_ra8_rsip_op_sha256);
    _ = ra8_board_uart_console_write(s_diag_backend_sw, s_diag_backend_sw.len);
    _ = ra8_board_uart_console_write(s_diag_hw_status, s_diag_hw_status.len);

    while (true) {
        var ok = true;
        if (!katTrngFailClosed()) ok = false;
        if (!katOne(s_msg_abc.ptr, 0, &s_exp_empty)) ok = false;
        if (!katOne(s_msg_abc.ptr, s_msg_abc.len, &s_exp_abc)) ok = false;
        if (!katOne(s_msg_two_block.ptr, s_msg_two_block.len, &s_exp_two_block)) ok = false;
        var dummy: [k_digest_bytes]u8 = @splat(0);
        if (ra8_rsip_sha256(null, 4, &dummy) != k_ra8_err_null_ptr) ok = false;
        if (ra8_rsip_sha256(s_msg_abc.ptr, 3, null) != k_ra8_err_null_ptr) ok = false;
        katReport(ok, sha_backend);
        ra8_delay_ms(k_kat_period_ms);
    }
}
