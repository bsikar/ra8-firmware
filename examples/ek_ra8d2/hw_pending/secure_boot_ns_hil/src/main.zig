// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Secure side: authenticate the NS image, then BLXNS -- the TrustZone RoT proof.

const psa_verify_rng = @import("psa_verify_rng.zig");
comptime {
    _ = psa_verify_rng;
}

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_exists: ra8_err_t = 268;

const k_sbns_heap_bytes: usize = 0x10000;
const k_sbns_uart_baud: u32 = 115200;
const k_sbns_ns_run_base: usize = 0x32100000;

const k_sbns_step_idle: u32 = 0;
const k_sbns_step_crypto: u32 = 1;
const k_sbns_step_armed: u32 = 2;
const k_sbns_step_denied: u32 = 3;
const k_sbns_step_psa_fail: u32 = 9;

extern fn fw_tls_mem_init(buf: [*]u8, len: usize) callconv(.c) void;
extern fn fw_crypto_init() callconv(.c) ra8_err_t;
extern fn ra8_mstp_init() callconv(.c) ra8_err_t;
inline fn ra8_board_uart_console_init(baud: u32) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_tz_secure_boot_jump_ns(ns_vector_table: *const u32) callconv(.c) ra8_err_t;

pub export var g_sbns_step: u32 = k_sbns_step_idle;
pub export var g_sbns_denied: u32 = 0;
pub export var g_sbns_jump_err: u32 = 0;

var s_sbns_heap: [k_sbns_heap_bytes]u8 align(4) = @splat(0);
var s_sbns_console_up: bool = false;

fn setStep(v: u32) void {
    @as(*volatile u32, &g_sbns_step).* = v;
}

fn sbnsPark() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn sbnsConsoleBringup() void {
    if (ra8_mstp_init() != k_ra8_ok) return;
    if (ra8_board_uart_console_init(k_sbns_uart_baud) != k_ra8_ok) return;
    s_sbns_console_up = true;
}

fn sbnsConsoleSay(msg: []const u8) void {
    if (!s_sbns_console_up) return;
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn sbnsConsolePrintHex32(value: u32) void {
    if (!s_sbns_console_up) return;
    var buf: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0xF);
        buf[i] = if (nib <= 9) ('0' + nib) else ('a' + (nib - 10));
    }
    var first: usize = 0;
    while (first < 7 and buf[first] == '0') : (first += 1) {}
    _ = ra8_board_uart_console_write(buf[first..].ptr, 8 - first);
}

fn sbnsConsoleSayReject(err: ra8_err_t) void {
    sbnsConsoleSay("sbns: NS REJECTED err=0x");
    sbnsConsolePrintHex32(err);
    sbnsConsoleSay("\r\n");
}

pub fn main() void {
    fw_tls_mem_init(&s_sbns_heap, s_sbns_heap.len);
    const psa_err = fw_crypto_init();
    if (psa_err != k_ra8_ok and psa_err != k_ra8_err_exists) {
        setStep(k_sbns_step_psa_fail);
        sbnsPark();
    }
    setStep(k_sbns_step_crypto);
    sbnsConsoleBringup();
    sbnsConsoleSay("sbns: crypto ready\r\n");

    setStep(k_sbns_step_armed);
    sbnsConsoleSay("sbns: verify+enter NS\r\n");
    const jump_err = ra8_tz_secure_boot_jump_ns(@ptrFromInt(k_sbns_ns_run_base));

    @as(*volatile u32, &g_sbns_jump_err).* = jump_err;
    @as(*volatile u32, &g_sbns_denied).* = 1;
    setStep(k_sbns_step_denied);
    sbnsConsoleSayReject(jump_err);
    sbnsPark();
}
