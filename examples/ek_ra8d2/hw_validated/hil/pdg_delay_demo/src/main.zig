//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! PDG (PWM Delay Generation Circuit) bring-up demo for EK-RA8D2.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_ra8_pdg_frange_80_160_mhz: u8 = 0;
const k_ra8_pdg_pin_a: u8 = 0;
const k_ra8_pdg_edge_rising: u8 = 0;

const k_pdg_demo_baud: u32 = 115200;
const k_pdg_demo_period_ms: u32 = 1000;
const k_pdg_demo_channel: u8 = 0;
const k_pdg_demo_chan_mask: u8 = 0x01;
const k_pdg_demo_delay_code: u8 = 0x40;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_pdg_config_t = extern struct {
    frange: u8,
    channel_mask: u8,
    auto_tune: u8,
    gptclk_hz: u32,
};
const ra8_pdg_status_full_t = extern struct {
    dll_enabled: u8 = 0,
    in_reset: u8 = 0,
    frange: u8 = 0,
    per_channel_bypass_off: [4]u8 = @splat(0),
    per_channel_powered: [4]u8 = @splat(0),
    raw_gtdlycr: u16 = 0,
    raw_gtdlycr2: u16 = 0,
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
inline fn ra8_board_led_toggle(led: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_pdg_init(cfg: *const ra8_pdg_config_t) callconv(.c) ra8_err_t;
extern fn ra8_pdg_set_delay(channel: u8, pin: u8, edge: u8, code: u8) callconv(.c) ra8_err_t;
extern fn ra8_pdg_get_delay(channel: u8, pin: u8, edge: u8, out_code: *u8) callconv(.c) ra8_err_t;
extern fn ra8_pdg_get_status_full(out_status: *ra8_pdg_status_full_t) callconv(.c) ra8_err_t;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_pdg_cfg_ok: u32 = 0;
pub export var g_pdg_delay_readback: u32 = 0;
pub export var g_pdg_dll: u32 = 0;
pub export var g_pdg_heartbeat: u32 = 0;

const s_pdg_demo_ok_msg = "pdg: dll=on ch0=on delay=0x40 cfg=ok\r\n";
const s_pdg_demo_bad_msg = "pdg: dll/ch0 cfg=BAD\r\n";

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
        .console_baud = k_pdg_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out: ra8_board_bringup_out_t = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn configure() ra8_err_t {
    const cfg: ra8_pdg_config_t = .{
        .frange = k_ra8_pdg_frange_80_160_mhz,
        .channel_mask = k_pdg_demo_chan_mask,
        .auto_tune = 0,
        .gptclk_hz = 0,
    };
    const ierr = ra8_pdg_init(&cfg);
    if (ierr != k_ra8_ok) return ierr;
    return ra8_pdg_set_delay(k_pdg_demo_channel, k_ra8_pdg_pin_a, k_ra8_pdg_edge_rising, k_pdg_demo_delay_code);
}

fn sample(out_ok: *u8) ra8_err_t {
    var code: u8 = 0;
    const derr = ra8_pdg_get_delay(k_pdg_demo_channel, k_ra8_pdg_pin_a, k_ra8_pdg_edge_rising, &code);
    if (derr != k_ra8_ok) return derr;

    var st: ra8_pdg_status_full_t = .{};
    const err = ra8_pdg_get_status_full(&st);
    if (err != k_ra8_ok) return err;

    writeVol(&g_pdg_delay_readback, code);
    writeVol(&g_pdg_dll, if (st.dll_enabled != 0) 1 else 0);

    const powered = st.per_channel_powered[k_pdg_demo_channel] != 0;
    const bypass_n = st.per_channel_bypass_off[k_pdg_demo_channel] != 0;
    out_ok.* = if (st.dll_enabled != 0 and powered and bypass_n) 1 else 0;
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (configure() != k_ra8_ok) panicHalt();

    while (true) {
        var ok: u8 = 0;
        const err = sample(&ok);
        const good: u32 = if (err == k_ra8_ok and ok != 0) 1 else 0;
        writeVol(&g_pdg_cfg_ok, good);
        if (good != 0) {
            _ = ra8_board_uart_console_write(s_pdg_demo_ok_msg.ptr, s_pdg_demo_ok_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(s_pdg_demo_bad_msg.ptr, s_pdg_demo_bad_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        writeVol(&g_pdg_heartbeat, readVol(&g_pdg_heartbeat) + 1);
        ra8_delay_ms(k_pdg_demo_period_ms);
    }
}
