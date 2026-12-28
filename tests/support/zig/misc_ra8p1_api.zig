//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/misc/tests/ra8_board_ra8p1_cov.zig`.
//! Kept separate from EK-RA8D2 board constants so RA8P1 board definitions and
//! `ra8p1_test_board_*` prefixed symbols stay cleanly isolated.

const common = @import("host_common_api");
const soc = @import("ra8_regs");

// ---- Re-exports from host_common_api --------------------------------------
pub const Ra8Err = common.Ra8Err;
pub const ok = common.ok;
pub const fail = common.fail;
pub const no_mem = common.no_mem;
pub const invalid_arg = common.invalid_arg;
pub const invalid_state = common.invalid_state;
pub const invalid_size = common.invalid_size;
pub const not_found = common.not_found;
pub const not_supported = common.not_supported;
pub const timeout = common.timeout;
pub const busy = common.busy;
pub const no_data = common.no_data;
pub const would_block = common.would_block;
pub const exists = common.exists;
pub const empty = common.empty;
pub const cancelled = common.cancelled;
pub const not_initialized = common.not_initialized;
pub const hw_init_failed = common.hw_init_failed;
pub const hw_not_ready = common.hw_not_ready;
pub const hw_timeout = common.hw_timeout;
pub const hw_error = common.hw_error;
pub const gpio_conflict = common.gpio_conflict;
pub const gpio_invalid_port = common.gpio_invalid_port;
pub const gpio_invalid_pin = common.gpio_invalid_pin;
pub const out_of_range = common.out_of_range;
pub const hw_unmapped = common.hw_unmapped;
pub const uart_error = common.uart_error;
pub const null_ptr = common.null_ptr;

// ---- ra8_port_constants.h --------------------------------------------------
pub const Ra8Port = u8;
pub const ra8_port_0: Ra8Port = 0;
pub const ra8_port_1: Ra8Port = 1;
pub const ra8_port_2: Ra8Port = 2;
pub const ra8_port_3: Ra8Port = 3;
pub const ra8_port_4: Ra8Port = 4;
pub const ra8_port_5: Ra8Port = 5;
pub const ra8_port_6: Ra8Port = 6;
pub const ra8_port_7: Ra8Port = 7;
pub const ra8_port_8: Ra8Port = 8;
pub const ra8_port_9: Ra8Port = 9;
pub const ra8_port_10: Ra8Port = 10;
pub const ra8_port_11: Ra8Port = 11;
pub const ra8_port_12: Ra8Port = 12;
pub const ra8_port_13: Ra8Port = 13;
pub const ra8_port_14: Ra8Port = 14;

pub const Ra8Pin = u8;
pub const ra8_pin_0: Ra8Pin = 0;
pub const ra8_pin_1: Ra8Pin = 1;
pub const ra8_pin_2: Ra8Pin = 2;
pub const ra8_pin_3: Ra8Pin = 3;
pub const ra8_pin_4: Ra8Pin = 4;
pub const ra8_pin_5: Ra8Pin = 5;
pub const ra8_pin_6: Ra8Pin = 6;
pub const ra8_pin_7: Ra8Pin = 7;
pub const ra8_pin_8: Ra8Pin = 8;
pub const ra8_pin_9: Ra8Pin = 9;
pub const ra8_pin_10: Ra8Pin = 10;
pub const ra8_pin_11: Ra8Pin = 11;
pub const ra8_pin_12: Ra8Pin = 12;
pub const ra8_pin_13: Ra8Pin = 13;
pub const ra8_pin_14: Ra8Pin = 14;
pub const ra8_pin_15: Ra8Pin = 15;

pub const Ra8PortPin = u16;
pub const ra8_pin_none: Ra8PortPin = 0xFFFF;

pub inline fn RA8_PIN(port: anytype, pin: anytype) Ra8PortPin {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}

pub const Ra8Level = u8;
pub const ra8_level_low: Ra8Level = 0;
pub const ra8_level_high: Ra8Level = 1;

pub const Ra8PinPull = u8;
pub const ra8_pull_none: Ra8PinPull = 0;
pub const ra8_pull_up: Ra8PinPull = 1;
pub const ra8_pull_down: Ra8PinPull = 2;

// ---- ra8_gpio_constants.h --------------------------------------------------
pub const Ra8Psel = u8;
pub const ra8_psel_sci_async: Ra8Psel = 0x04;

// ---- ra8_cgc.h -------------------------------------------------------------
pub const Ra8ClockId = u8;
pub const ra8_clock_id_cpuclk0: Ra8ClockId = 0;
pub const ra8_clock_id_cpuclk1: Ra8ClockId = 1;
pub const ra8_clock_id_iclk: Ra8ClockId = 2;
pub const ra8_clock_id_pclka: Ra8ClockId = 3;
pub const ra8_clock_id_pclkb: Ra8ClockId = 4;
pub const ra8_clock_id_pclkc: Ra8ClockId = 5;
pub const ra8_clock_id_pclkd: Ra8ClockId = 6;
pub const ra8_clock_id_pclke: Ra8ClockId = 7;
pub const ra8_clock_id_fclk: Ra8ClockId = 8;
pub const ra8_clock_id_mriclk: Ra8ClockId = 9;

// ---- ra8_icu.h / ra8_isr.h -------------------------------------------------
pub const Ra8IcuIrqCfg = extern struct {
    sense: soc.icu.Ra8IcuIrqmd = 0,
    filter_div: soc.icu.Ra8IcuFclksel = 0,
    filter_en: bool = false,
};

pub const ra8_isr_prio_max: u8 = 15;
pub const ra8_isr_prio_default: u8 = 8;
pub const ra8_isr_slot_none: u16 = 0xFFFF;
pub const Ra8IsrHandler = ?*const fn (?*anyopaque) callconv(.c) void;

// ---- ra8_sci.h -------------------------------------------------------------
pub const Ra8SciParity = u8;
pub const ra8_sci_parity_none: Ra8SciParity = 0;
pub const ra8_sci_parity_even: Ra8SciParity = 1;
pub const ra8_sci_parity_odd: Ra8SciParity = 2;

pub const Ra8SciStopBits = u8;
pub const ra8_sci_stop_1: Ra8SciStopBits = 0;
pub const ra8_sci_stop_2: Ra8SciStopBits = 1;

pub const Ra8SciDataBits = u8;
pub const ra8_sci_data_7: Ra8SciDataBits = 7;
pub const ra8_sci_data_8: Ra8SciDataBits = 8;

pub const Ra8SciCfg = extern struct {
    baud: u32 = 0,
    data_bits: Ra8SciDataBits = 0,
    parity: Ra8SciParity = 0,
    stop_bits: Ra8SciStopBits = 0,
    pclk_hz: u32 = 0,
};

// ---- ra8_device.h ----------------------------------------------------------
pub const ra8_mem_mram_size: u32 = 0x00100000;
pub const ra8_mem_sram_size: u32 = 0x001A0000;
pub const ra8_mem_itcm_size: u32 = 0x00010000;
pub const ra8_mem_dtcm_size: u32 = 0x00010000;

pub const ra8_cap_mram_bytes: u32 = 0x00100000;
pub const ra8_cap_user_sram_bytes: u32 = 0x001A0000;
pub const ra8_cap_m85_itcm_bytes: u32 = 0x00020000;
pub const ra8_cap_m85_dtcm_bytes: u32 = 0x00020000;
pub const ra8_cap_m85_icache_bytes: u32 = 0x00004000;
pub const ra8_cap_m85_dcache_bytes: u32 = 0x00004000;
pub const ra8_cap_m33_ctcm_bytes: u32 = 0x00010000;
pub const ra8_cap_m33_stcm_bytes: u32 = 0x00010000;
pub const ra8_cap_m33_ccache_bytes: u32 = 0x00004000;
pub const ra8_cap_m33_scache_bytes: u32 = 0x00004000;
pub const ra8_cap_sram_island_bytes: u32 = 0x00200000;

// ---- ra8_board_ra8p1.h (prefixed test symbols) -----------------------------
pub const Ra8BoardInfo = extern struct {
    name: ?[*:0]const u8 = null,
    doc_rev: ?[*:0]const u8 = null,
    mcu: ?[*:0]const u8 = null,
};

pub const Ra8BoardLedId = u8;
pub const ra8_board_led1: Ra8BoardLedId = 0;
pub const ra8_board_led2: Ra8BoardLedId = 1;
pub const ra8_board_led3: Ra8BoardLedId = 2;
pub const ra8_board_led_blue: Ra8BoardLedId = ra8_board_led1;
pub const ra8_board_led_green: Ra8BoardLedId = ra8_board_led2;
pub const ra8_board_led_red: Ra8BoardLedId = ra8_board_led3;
pub const ra8_board_led_count: Ra8BoardLedId = 3;

pub const Ra8BoardSwId = u8;
pub const ra8_board_sw1: Ra8BoardSwId = 0;
pub const ra8_board_sw2: Ra8BoardSwId = 1;
pub const ra8_board_sw_count: Ra8BoardSwId = 2;

pub const ra8_board_sw1_irq: u8 = 13;
pub const ra8_board_sw2_irq: u8 = 12;

pub const Ra8BoardSwState = u8;
pub const ra8_board_sw_released: Ra8BoardSwState = 0;
pub const ra8_board_sw_pressed: Ra8BoardSwState = 1;

pub const Ra8BoardSwIrqCb = ?*const fn (?*anyopaque) callconv(.c) void;

pub const ra8_board_uart_console: u8 = 0;
pub const ra8_board_uart_console_sci_channel: u8 = 8;
pub const ra8_board_uart_console_pin_txd: Ra8PortPin = RA8_PIN(ra8_port_13, ra8_pin_2);
pub const ra8_board_uart_console_pin_rxd: Ra8PortPin = RA8_PIN(ra8_port_13, ra8_pin_3);
pub const ra8_board_uart_console_pin_rts: Ra8PortPin = RA8_PIN(ra8_port_13, ra8_pin_4);
pub const ra8_board_uart_console_pin_cts: Ra8PortPin = RA8_PIN(ra8_port_13, ra8_pin_5);

pub const ra8p1_board_cap_mram_bytes: u32 = 0x00100000;
pub const ra8p1_board_cap_user_sram_bytes: u32 = 0x001A0000;
pub const ra8p1_board_cap_sram_island_bytes: u32 = 0x00200000;
pub const ra8p1_board_cap_m85_itcm_bytes: u32 = 0x00020000;
pub const ra8p1_board_cap_m85_dtcm_bytes: u32 = 0x00020000;
pub const ra8p1_board_cap_m85_icache_bytes: u32 = 0x00004000;
pub const ra8p1_board_cap_m85_dcache_bytes: u32 = 0x00004000;
pub const ra8p1_board_cap_m33_ctcm_bytes: u32 = 0x00010000;
pub const ra8p1_board_cap_m33_stcm_bytes: u32 = 0x00010000;
pub const ra8p1_board_cap_m33_ccache_bytes: u32 = 0x00004000;
pub const ra8p1_board_cap_m33_scache_bytes: u32 = 0x00004000;
pub const ra8p1_board_limit_m85_tcm_floor: u32 = 0x00010000;
pub const ra8p1_board_limit_sram0_bytes: u32 = 0x000FFF00;
pub const ra8p1_board_limit_noinit_bytes: u32 = 0x00000100;
pub const ra8p1_board_limit_ns_sram_bytes: u32 = 0x000A0000;
pub const ra8p1_board_limit_cpu1_mram_bytes: u32 = 0x00040000;
pub const ra8p1_board_limit_cpu1_sram_bytes: u32 = 0x00010000;
pub const ra8p1_board_limit_sdram_bytes: u32 = 0x04000000;

pub extern const ra8p1_test_board_name: ?[*:0]const u8;
pub extern const ra8p1_test_board_doc_rev: ?[*:0]const u8;
pub extern const ra8p1_test_board_mcu: ?[*:0]const u8;

pub extern fn ra8p1_test_board_get_info(out: ?*Ra8BoardInfo) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_led_pin(led: Ra8BoardLedId, out_pin: ?*Ra8PortPin) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_led_init(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_led_on(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_led_off(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_led_toggle(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_sw_pin(sw: Ra8BoardSwId, out_pin: ?*Ra8PortPin) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_sw_init(sw: Ra8BoardSwId) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_sw_read(sw: Ra8BoardSwId, out_pressed: ?*Ra8BoardSwState) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_sw_attach_irq(sw: Ra8BoardSwId, cb: Ra8BoardSwIrqCb, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_uart_console_init(baud: u32) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_uart_console_read(out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) Ra8Err;
pub extern fn ra8p1_test_board_uart_console_flush() callconv(.c) Ra8Err;
