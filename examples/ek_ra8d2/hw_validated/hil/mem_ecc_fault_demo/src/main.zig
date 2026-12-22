//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deliberate SRAM ECC 1-bit / 2-bit fault-injection demo for EK-RA8D2.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_ra8_sram_bank_count: usize = 4;
const k_ra8_sram_ecc_with_chk: u8 = 2;
const k_ra8_sram_on_error_interrupt: u8 = 0;
const k_ra8_sram_region_128kb: u8 = 1;

const k_mecc_baud: u32 = 115200;
const k_mecc_period_ms: u32 = 1000;
const k_mecc_bank: u8 = 2;
const k_mecc_probe_offset: u32 = 0;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_sram_bank_cfg_t = extern struct {
    ecc_mode: u8 = 0,
    on_error: u8 = 0,
    enable_1bit_latch: bool = false,
    eccrgn: u8 = 0,
    zero_init: bool = false,
};
const ra8_sram_security_cfg_t = extern struct {
    bank_ns: [k_ra8_sram_bank_count]bool = @splat(false),
    wtsc_ns: bool = false,
    ecc_region_ns: bool = false,
    boundary_offset: [k_ra8_sram_bank_count]u32 = @splat(0),
};
const ra8_sram_config_t = extern struct {
    banks: [k_ra8_sram_bank_count]ra8_sram_bank_cfg_t = @splat(.{}),
    security: ra8_sram_security_cfg_t = .{},
    apply_security: bool = false,
};
const ra8_sram_status_t = extern struct {
    raw_esr: u16 = 0,
    one_bit_mask: u8 = 0,
    two_bit_mask: u8 = 0,
    addr_1bit: [k_ra8_sram_bank_count]usize = @splat(0),
    addr_2bit: [k_ra8_sram_bank_count]usize = @splat(0),
};

comptime {
    if (@sizeOf(ra8_sram_config_t) != 48) @compileError("ra8_sram_config_t");
    if (@sizeOf(ra8_sram_status_t) != 36) @compileError("ra8_sram_status_t");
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
extern fn ra8_sram_init(cfg: *const ra8_sram_config_t) callconv(.c) ra8_err_t;
extern fn ra8_sram_self_test(bank: u8, offset: u32, two_bit: bool, out_caught: *bool) callconv(.c) ra8_err_t;
extern fn ra8_sram_get_status(out_st: *ra8_sram_status_t) callconv(.c) ra8_err_t;
extern fn ra8_sram_clear_status(esr_mask: u16) callconv(.c) ra8_err_t;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_mecc_1bit_caught: u32 = 0;
pub export var g_mecc_2bit_caught: u32 = 0;
pub export var g_mecc_1bit_mask: u32 = 0;
pub export var g_mecc_2bit_mask: u32 = 0;
pub export var g_mecc_heartbeat: u32 = 0;

const s_mecc_ok_msg = "ecc: sram2 1bit-inj=caught 2bit-inj=caught ok=Y\r\n";
const s_mecc_bad_msg = "ecc: sram2 fault-inject ok=N\r\n";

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
        .console_baud = k_mecc_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out: ra8_board_bringup_out_t = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn configure() ra8_err_t {
    var cfg: ra8_sram_config_t = .{};
    cfg.banks[k_mecc_bank] = .{
        .ecc_mode = k_ra8_sram_ecc_with_chk,
        .on_error = k_ra8_sram_on_error_interrupt,
        .enable_1bit_latch = true,
        .eccrgn = k_ra8_sram_region_128kb,
        .zero_init = true,
    };
    return ra8_sram_init(&cfg);
}

fn inject(two_bit: bool, out_caught: *u8) ra8_err_t {
    var caught: bool = false;
    const serr = ra8_sram_self_test(k_mecc_bank, k_mecc_probe_offset, two_bit, &caught);
    if (serr != k_ra8_ok) return serr;

    var st: ra8_sram_status_t = .{};
    const gerr = ra8_sram_get_status(&st);
    if (gerr != k_ra8_ok) return gerr;

    if (two_bit) {
        writeVol(&g_mecc_2bit_mask, st.two_bit_mask);
    } else {
        writeVol(&g_mecc_1bit_mask, st.one_bit_mask);
    }

    const cerr = ra8_sram_clear_status(st.raw_esr);
    if (cerr != k_ra8_ok) return cerr;

    out_caught.* = if (caught) 1 else 0;
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (configure() != k_ra8_ok) panicHalt();

    while (true) {
        var c1: u8 = 0;
        var c2: u8 = 0;
        const e1 = inject(false, &c1);
        const e2 = inject(true, &c2);
        const ok1: u32 = if (e1 == k_ra8_ok and c1 != 0) 1 else 0;
        const ok2: u32 = if (e2 == k_ra8_ok and c2 != 0) 1 else 0;
        writeVol(&g_mecc_1bit_caught, ok1);
        writeVol(&g_mecc_2bit_caught, ok2);

        if (ok1 != 0 and ok2 != 0) {
            _ = ra8_board_uart_console_write(s_mecc_ok_msg.ptr, s_mecc_ok_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(s_mecc_bad_msg.ptr, s_mecc_bad_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        writeVol(&g_mecc_heartbeat, readVol(&g_mecc_heartbeat) + 1);
        ra8_delay_ms(k_mecc_period_ms);
    }
}
