//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Safe LVD / PVD VCC-monitor demo for the EK-RA8D2.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_ra8_prcr_addr: usize = 0x4001_E3FA;
const k_ra8_prcr_unlock_pvd: u16 = 0xA508;
const k_ra8_prcr_lock_all: u16 = 0xA500;

const k_ra8_lvd_ch1: u8 = 1;
const k_ra8_lvd_pvdlvl_2_80v: u8 = 9;
const k_ra8_lvd_edge_both: u8 = 2;
const k_ra8_lvd_irq_maskable: u8 = 1;
const k_ra8_lvd_response_none: u8 = 0;
const k_ra8_lvd_negate_after_voltage: u8 = 0;
const k_ra8_lvd_hysteresis_lvd: u8 = 0;
const k_ra8_lvd_loco_div_8: u8 = 2;

const k_lvd_demo_baud: u32 = 115200;
const k_lvd_demo_period_ms: u32 = 1000;
const k_lvd_demo_stab_ms: u32 = 1;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_lvd_cfg_t = extern struct {
    threshold: u8,
    edge: u8,
    irq_type: u8,
    response: u8,
    negate: u8,
    hysteresis: u8,
    filter_div: u8,
    filter_en: bool,
    irq_enable: bool,
    clear_status: bool,
};
const ra8_lvd_status_t = extern struct {
    crossed: bool = false,
    above: bool = false,
};

comptime {
    if (@sizeOf(ra8_lvd_cfg_t) != 10) @compileError("ra8_lvd_cfg_t");
    if (@sizeOf(ra8_lvd_status_t) != 2) @compileError("ra8_lvd_status_t");
}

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
inline fn ra8_board_led_toggle(led: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_lvd_channel_init(channel: u8, cfg: *const ra8_lvd_cfg_t) callconv(.c) ra8_err_t;
extern fn ra8_lvd_get_status(channel: u8, out_status: *ra8_lvd_status_t) callconv(.c) ra8_err_t;
extern fn ra8_lvd_clear_status(channel: u8) callconv(.c) ra8_err_t;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_lvd_ok: u32 = 0;
pub export var g_lvd_mon_above: u32 = 0;
pub export var g_lvd_det: u32 = 0;
pub export var g_lvd_cfg_err: u32 = 0;
pub export var g_lvd_heartbeat: u32 = 0;

const s_lvd_demo_ok_msg = "lvd: pvd1 thr=2.80V mon=above det=0 ok=Y\r\n";
const s_lvd_demo_bad_msg = "lvd: pvd1 thr=2.80V mon=below ok=N\r\n";

fn writeVol(ptr: *u32, val: u32) void {
    @as(*volatile u32, @ptrCast(ptr)).* = val;
}

fn readVol(ptr: *const u32) u32 {
    return @as(*const volatile u32, @ptrCast(ptr)).*;
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg: ra8_board_bringup_cfg_t = .{
        .console_baud = k_lvd_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out: ra8_board_bringup_out_t = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn configure() ra8_err_t {
    const cfg: ra8_lvd_cfg_t = .{
        .threshold = k_ra8_lvd_pvdlvl_2_80v,
        .edge = k_ra8_lvd_edge_both,
        .irq_type = k_ra8_lvd_irq_maskable,
        .response = k_ra8_lvd_response_none,
        .negate = k_ra8_lvd_negate_after_voltage,
        .hysteresis = k_ra8_lvd_hysteresis_lvd,
        .filter_div = k_ra8_lvd_loco_div_8,
        .filter_en = false,
        .irq_enable = false,
        .clear_status = true,
    };
    const prcr: *volatile u16 = @ptrFromInt(k_ra8_prcr_addr);
    prcr.* = k_ra8_prcr_unlock_pvd;
    const err = ra8_lvd_channel_init(k_ra8_lvd_ch1, &cfg);
    prcr.* = k_ra8_prcr_lock_all;
    writeVol(&g_lvd_cfg_err, if (err == k_ra8_ok) 0 else err);
    return err;
}

fn clearStartupDet() ra8_err_t {
    const prcr: *volatile u16 = @ptrFromInt(k_ra8_prcr_addr);
    prcr.* = k_ra8_prcr_unlock_pvd;
    const err = ra8_lvd_clear_status(k_ra8_lvd_ch1);
    prcr.* = k_ra8_prcr_lock_all;
    asm volatile ("dsb 0xf" ::: .{ .memory = true });
    return err;
}

fn sample(out_ok: *u8) ra8_err_t {
    var st: ra8_lvd_status_t = .{};
    const err = ra8_lvd_get_status(k_ra8_lvd_ch1, &st);
    if (err != k_ra8_ok) return err;
    writeVol(&g_lvd_mon_above, if (st.above) 1 else 0);
    writeVol(&g_lvd_det, if (st.crossed) 1 else 0);
    out_ok.* = if (st.above and !st.crossed) 1 else 0;
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (configure() != k_ra8_ok) panicHalt();
    ra8_delay_ms(k_lvd_demo_stab_ms);
    if (clearStartupDet() != k_ra8_ok) panicHalt();

    while (true) {
        var ok: u8 = 0;
        const err = sample(&ok);
        const good: u32 = if (err == k_ra8_ok and ok != 0) 1 else 0;
        writeVol(&g_lvd_ok, good);
        if (good != 0) {
            _ = ra8_board_uart_console_write(s_lvd_demo_ok_msg.ptr, s_lvd_demo_ok_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(s_lvd_demo_bad_msg.ptr, s_lvd_demo_bad_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        writeVol(&g_lvd_heartbeat, readVol(&g_lvd_heartbeat) + 1);
        ra8_delay_ms(k_lvd_demo_period_ms);
    }
}
