//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! LPM WUPEN0 / WUPEN1 wake-source arm + disarm matrix diagnostic.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_led1: u8 = 0;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;

const k_ra8_lpm_wupen0_iwdt: u32 = 65536;
const k_ra8_lpm_wupen0_pvd1: u32 = 262144;
const k_ra8_lpm_wupen0_pvd2: u32 = 524288;
const k_ra8_lpm_wupen0_vbatt: u32 = 1048576;
const k_ra8_lpm_wupen0_rtcalm: u32 = 16777216;
const k_ra8_lpm_wupen0_rtcprd: u32 = 33554432;

const k_ra8_lpm_wupen1_comphs0: u32 = 8;
const k_ra8_lpm_wupen1_sosc: u32 = 128;
const k_ra8_lpm_wupen1_ulpt0u: u32 = 256;
const k_ra8_lpm_wupen1_ulpt0a: u32 = 512;
const k_ra8_lpm_wupen1_ulpt0b: u32 = 1024;
const k_ra8_lpm_wupen1_i3c0: u32 = 2048;

const k_lpm_wupen_all_mask: u32 = 0xFFFFFFFF;
const k_lpm_wake_baud: u32 = 115200;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_lpm_config_t = extern struct {
    io_port_keep: bool,
    opa_bus_keep: bool,
    sscr_fast_return: bool,
    dcdc_softstart: u8,
    sscr_low_power: u8,
};

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(msg, len));
}
inline fn ra8_board_led_on(led: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_lpm_init(cfg: *const ra8_lpm_config_t) callconv(.c) ra8_err_t;
extern fn ra8_lpm_arm_wupen0_bits(bits: u32) callconv(.c) ra8_err_t;
extern fn ra8_lpm_arm_wupen1_bits(bits: u32) callconv(.c) ra8_err_t;
extern fn ra8_lpm_clear_wupen0_bits(bits: u32) callconv(.c) ra8_err_t;
extern fn ra8_lpm_clear_wupen1_bits(bits: u32) callconv(.c) ra8_err_t;
extern fn ra8_lpm_get_exit_cause(out_cause: *u64) callconv(.c) ra8_err_t;

const s_lpm_wake_boot_msg = "lpm_wake_matrix: boot\r\n";
const s_lpm_wake_done_msg = "lpm_wake_matrix: done\r\n";

pub export var g_lpm_wake_matrix_armed: u64 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg: ra8_board_bringup_cfg_t = .{
        .console_baud = k_lpm_wake_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var out: ra8_board_bringup_out_t = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();

    const lpm_cfg: ra8_lpm_config_t = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
        .sscr_low_power = k_ra8_lpm_ss2lp_default,
    };
    if (ra8_lpm_init(&lpm_cfg) != k_ra8_ok) panicHalt();
}

fn snapshotCause() ra8_err_t {
    var cause: u64 = 0;
    const err = ra8_lpm_get_exit_cause(&cause);
    if (err == k_ra8_ok) {
        const p: *volatile u64 = @ptrCast(&g_lpm_wake_matrix_armed);
        p.* = cause;
    }
    return err;
}

fn walkWupen0() ra8_err_t {
    const bits = [_]u32{
        k_ra8_lpm_wupen0_iwdt,
        k_ra8_lpm_wupen0_pvd1,
        k_ra8_lpm_wupen0_pvd2,
        k_ra8_lpm_wupen0_vbatt,
        k_ra8_lpm_wupen0_rtcalm,
        k_ra8_lpm_wupen0_rtcprd,
    };
    for (bits) |b| {
        var err = ra8_lpm_arm_wupen0_bits(b);
        if (err != k_ra8_ok) return err;
        err = snapshotCause();
        if (err != k_ra8_ok) return err;
    }
    return k_ra8_ok;
}

fn walkWupen1() ra8_err_t {
    const bits = [_]u32{
        k_ra8_lpm_wupen1_comphs0,
        k_ra8_lpm_wupen1_sosc,
        k_ra8_lpm_wupen1_ulpt0u,
        k_ra8_lpm_wupen1_ulpt0a,
        k_ra8_lpm_wupen1_ulpt0b,
        k_ra8_lpm_wupen1_i3c0,
    };
    for (bits) |b| {
        var err = ra8_lpm_arm_wupen1_bits(b);
        if (err != k_ra8_ok) return err;
        err = snapshotCause();
        if (err != k_ra8_ok) return err;
    }
    return k_ra8_ok;
}

fn disarmAll() ra8_err_t {
    var err = ra8_lpm_clear_wupen0_bits(k_lpm_wupen_all_mask);
    if (err != k_ra8_ok) return err;
    err = ra8_lpm_clear_wupen1_bits(k_lpm_wupen_all_mask);
    if (err != k_ra8_ok) return err;
    return snapshotCause();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    _ = ra8_board_uart_console_write(s_lpm_wake_boot_msg.ptr, s_lpm_wake_boot_msg.len);

    if (walkWupen0() != k_ra8_ok) panicHalt();
    if (walkWupen1() != k_ra8_ok) panicHalt();
    if (disarmAll() != k_ra8_ok) panicHalt();

    _ = ra8_board_uart_console_write(s_lpm_wake_done_msg.ptr, s_lpm_wake_done_msg.len);
    _ = ra8_board_led_on(k_ra8_board_led1);
    panicHalt();
}
