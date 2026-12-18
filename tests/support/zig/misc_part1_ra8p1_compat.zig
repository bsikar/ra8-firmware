//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/misc/tests/ra8_board_ra8p1_cov_test.zig`.
//! Kept separate from EK-RA8D2 board constants so RA8P1 board definitions and
//! `ra8p1_test_board_*` prefixed symbols stay cleanly isolated.

const common = @import("ui_common_compat");
const soc = @import("soc_ra8");

// ---- Re-exports from ui_common_compat --------------------------------------
pub const ra8_err_t = common.ra8_err_t;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_fail = common.k_ra8_fail;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_would_block = common.k_ra8_err_would_block;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_empty = common.k_ra8_err_empty;
pub const k_ra8_err_cancelled = common.k_ra8_err_cancelled;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_not_ready = common.k_ra8_err_hw_not_ready;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_gpio_conflict = common.k_ra8_err_gpio_conflict;
pub const k_ra8_err_gpio_invalid_port = common.k_ra8_err_gpio_invalid_port;
pub const k_ra8_err_gpio_invalid_pin = common.k_ra8_err_gpio_invalid_pin;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_hw_unmapped = common.k_ra8_err_hw_unmapped;
pub const k_ra8_err_uart_error = common.k_ra8_err_uart_error;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

// ---- ra8_port_constants.h --------------------------------------------------
pub const ra8_port_t = u8;
pub const k_ra8_port_0: ra8_port_t = 0;
pub const k_ra8_port_1: ra8_port_t = 1;
pub const k_ra8_port_2: ra8_port_t = 2;
pub const k_ra8_port_3: ra8_port_t = 3;
pub const k_ra8_port_4: ra8_port_t = 4;
pub const k_ra8_port_5: ra8_port_t = 5;
pub const k_ra8_port_6: ra8_port_t = 6;
pub const k_ra8_port_7: ra8_port_t = 7;
pub const k_ra8_port_8: ra8_port_t = 8;
pub const k_ra8_port_9: ra8_port_t = 9;
pub const k_ra8_port_10: ra8_port_t = 10;
pub const k_ra8_port_11: ra8_port_t = 11;
pub const k_ra8_port_12: ra8_port_t = 12;
pub const k_ra8_port_13: ra8_port_t = 13;
pub const k_ra8_port_14: ra8_port_t = 14;

pub const ra8_pin_t = u8;
pub const k_ra8_pin_0: ra8_pin_t = 0;
pub const k_ra8_pin_1: ra8_pin_t = 1;
pub const k_ra8_pin_2: ra8_pin_t = 2;
pub const k_ra8_pin_3: ra8_pin_t = 3;
pub const k_ra8_pin_4: ra8_pin_t = 4;
pub const k_ra8_pin_5: ra8_pin_t = 5;
pub const k_ra8_pin_6: ra8_pin_t = 6;
pub const k_ra8_pin_7: ra8_pin_t = 7;
pub const k_ra8_pin_8: ra8_pin_t = 8;
pub const k_ra8_pin_9: ra8_pin_t = 9;
pub const k_ra8_pin_10: ra8_pin_t = 10;
pub const k_ra8_pin_11: ra8_pin_t = 11;
pub const k_ra8_pin_12: ra8_pin_t = 12;
pub const k_ra8_pin_13: ra8_pin_t = 13;
pub const k_ra8_pin_14: ra8_pin_t = 14;
pub const k_ra8_pin_15: ra8_pin_t = 15;

pub const ra8_port_pin_t = u16;
pub const k_ra8_pin_none: ra8_port_pin_t = 0xFFFF;

pub inline fn RA8_PIN(port: anytype, pin: anytype) ra8_port_pin_t {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}

pub const ra8_level_t = u8;
pub const k_ra8_level_low: ra8_level_t = 0;
pub const k_ra8_level_high: ra8_level_t = 1;

pub const ra8_pin_pull_t = u8;
pub const k_ra8_pull_none: ra8_pin_pull_t = 0;
pub const k_ra8_pull_up: ra8_pin_pull_t = 1;
pub const k_ra8_pull_down: ra8_pin_pull_t = 2;

// ---- ra8_gpio_constants.h --------------------------------------------------
pub const ra8_psel_t = u8;
pub const k_ra8_psel_sci_async: ra8_psel_t = 0x04;

// ---- ra8_cgc.h -------------------------------------------------------------
pub const ra8_clock_id_t = u8;
pub const k_ra8_clock_id_cpuclk0: ra8_clock_id_t = 0;
pub const k_ra8_clock_id_cpuclk1: ra8_clock_id_t = 1;
pub const k_ra8_clock_id_iclk: ra8_clock_id_t = 2;
pub const k_ra8_clock_id_pclka: ra8_clock_id_t = 3;
pub const k_ra8_clock_id_pclkb: ra8_clock_id_t = 4;
pub const k_ra8_clock_id_pclkc: ra8_clock_id_t = 5;
pub const k_ra8_clock_id_pclkd: ra8_clock_id_t = 6;
pub const k_ra8_clock_id_pclke: ra8_clock_id_t = 7;
pub const k_ra8_clock_id_fclk: ra8_clock_id_t = 8;
pub const k_ra8_clock_id_mriclk: ra8_clock_id_t = 9;

// ---- ra8_icu.h / ra8_isr.h -------------------------------------------------
pub const ra8_icu_irq_cfg_t = extern struct {
    sense: soc.icu.ra8_icu_irqmd_t = 0,
    filter_div: soc.icu.ra8_icu_fclksel_t = 0,
    filter_en: bool = false,
};

pub const k_ra8_isr_prio_max: u8 = 15;
pub const k_ra8_isr_prio_default: u8 = 8;
pub const k_ra8_isr_slot_none: u16 = 0xFFFF;
pub const ra8_isr_handler_t = ?*const fn (?*anyopaque) callconv(.c) void;

// ---- ra8_sci.h -------------------------------------------------------------
pub const ra8_sci_parity_t = u8;
pub const k_ra8_sci_parity_none: ra8_sci_parity_t = 0;
pub const k_ra8_sci_parity_even: ra8_sci_parity_t = 1;
pub const k_ra8_sci_parity_odd: ra8_sci_parity_t = 2;

pub const ra8_sci_stop_bits_t = u8;
pub const k_ra8_sci_stop_1: ra8_sci_stop_bits_t = 0;
pub const k_ra8_sci_stop_2: ra8_sci_stop_bits_t = 1;

pub const ra8_sci_data_bits_t = u8;
pub const k_ra8_sci_data_7: ra8_sci_data_bits_t = 7;
pub const k_ra8_sci_data_8: ra8_sci_data_bits_t = 8;

pub const ra8_sci_cfg_t = extern struct {
    baud: u32 = 0,
    data_bits: ra8_sci_data_bits_t = 0,
    parity: ra8_sci_parity_t = 0,
    stop_bits: ra8_sci_stop_bits_t = 0,
    pclk_hz: u32 = 0,
};

// ---- ra8_device.h ----------------------------------------------------------
pub const k_ra8_mem_mram_size: u32 = 0x00100000;
pub const k_ra8_mem_sram_size: u32 = 0x001A0000;
pub const k_ra8_mem_itcm_size: u32 = 0x00010000;
pub const k_ra8_mem_dtcm_size: u32 = 0x00010000;

pub const k_ra8_cap_mram_bytes: u32 = 0x00100000;
pub const k_ra8_cap_user_sram_bytes: u32 = 0x001A0000;
pub const k_ra8_cap_m85_itcm_bytes: u32 = 0x00020000;
pub const k_ra8_cap_m85_dtcm_bytes: u32 = 0x00020000;
pub const k_ra8_cap_m85_icache_bytes: u32 = 0x00004000;
pub const k_ra8_cap_m85_dcache_bytes: u32 = 0x00004000;
pub const k_ra8_cap_m33_ctcm_bytes: u32 = 0x00010000;
pub const k_ra8_cap_m33_stcm_bytes: u32 = 0x00010000;
pub const k_ra8_cap_m33_ccache_bytes: u32 = 0x00004000;
pub const k_ra8_cap_m33_scache_bytes: u32 = 0x00004000;
pub const k_ra8_cap_sram_island_bytes: u32 = 0x00200000;

// ---- ra8_board_ra8p1.h (prefixed test symbols) -----------------------------
pub const ra8_board_info_t = extern struct {
    name: [*c]const u8 = null,
    doc_rev: [*c]const u8 = null,
    mcu: [*c]const u8 = null,
};

pub const ra8_board_led_id_t = u8;
pub const k_ra8_board_led1: ra8_board_led_id_t = 0;
pub const k_ra8_board_led2: ra8_board_led_id_t = 1;
pub const k_ra8_board_led3: ra8_board_led_id_t = 2;
pub const k_ra8_board_led_blue: ra8_board_led_id_t = k_ra8_board_led1;
pub const k_ra8_board_led_green: ra8_board_led_id_t = k_ra8_board_led2;
pub const k_ra8_board_led_red: ra8_board_led_id_t = k_ra8_board_led3;
pub const k_ra8_board_led_count: ra8_board_led_id_t = 3;

pub const ra8_board_sw_id_t = u8;
pub const k_ra8_board_sw1: ra8_board_sw_id_t = 0;
pub const k_ra8_board_sw2: ra8_board_sw_id_t = 1;
pub const k_ra8_board_sw_count: ra8_board_sw_id_t = 2;

pub const k_ra8_board_sw1_irq: u8 = 13;
pub const k_ra8_board_sw2_irq: u8 = 12;

pub const ra8_board_sw_state_t = u8;
pub const k_ra8_board_sw_released: ra8_board_sw_state_t = 0;
pub const k_ra8_board_sw_pressed: ra8_board_sw_state_t = 1;

pub const ra8_board_sw_irq_cb_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub const k_ra8_board_uart_console: u8 = 0;
pub const k_ra8_board_uart_console_sci_channel: u8 = 8;
pub const k_ra8_board_uart_console_pin_txd: ra8_port_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_2);
pub const k_ra8_board_uart_console_pin_rxd: ra8_port_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_3);
pub const k_ra8_board_uart_console_pin_rts: ra8_port_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_4);
pub const k_ra8_board_uart_console_pin_cts: ra8_port_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_5);

pub const k_ra8p1_board_cap_mram_bytes: u32 = 0x00100000;
pub const k_ra8p1_board_cap_user_sram_bytes: u32 = 0x001A0000;
pub const k_ra8p1_board_cap_sram_island_bytes: u32 = 0x00200000;
pub const k_ra8p1_board_cap_m85_itcm_bytes: u32 = 0x00020000;
pub const k_ra8p1_board_cap_m85_dtcm_bytes: u32 = 0x00020000;
pub const k_ra8p1_board_cap_m85_icache_bytes: u32 = 0x00004000;
pub const k_ra8p1_board_cap_m85_dcache_bytes: u32 = 0x00004000;
pub const k_ra8p1_board_cap_m33_ctcm_bytes: u32 = 0x00010000;
pub const k_ra8p1_board_cap_m33_stcm_bytes: u32 = 0x00010000;
pub const k_ra8p1_board_cap_m33_ccache_bytes: u32 = 0x00004000;
pub const k_ra8p1_board_cap_m33_scache_bytes: u32 = 0x00004000;
pub const k_ra8p1_board_limit_m85_tcm_floor: u32 = 0x00010000;
pub const k_ra8p1_board_limit_sram0_bytes: u32 = 0x000FFF00;
pub const k_ra8p1_board_limit_noinit_bytes: u32 = 0x00000100;
pub const k_ra8p1_board_limit_ns_sram_bytes: u32 = 0x000A0000;
pub const k_ra8p1_board_limit_cpu1_mram_bytes: u32 = 0x00040000;
pub const k_ra8p1_board_limit_cpu1_sram_bytes: u32 = 0x00010000;
pub const k_ra8p1_board_limit_sdram_bytes: u32 = 0x04000000;

pub extern const k_ra8p1_test_board_name: [*c]const u8;
pub extern const k_ra8p1_test_board_doc_rev: [*c]const u8;
pub extern const k_ra8p1_test_board_mcu: [*c]const u8;

pub extern fn ra8p1_test_board_get_info(out: [*c]ra8_board_info_t) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_led_pin(led: ra8_board_led_id_t, out_pin: [*c]ra8_port_pin_t) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_led_init(led: ra8_board_led_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_led_on(led: ra8_board_led_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_led_off(led: ra8_board_led_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_led_toggle(led: ra8_board_led_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_sw_pin(sw: ra8_board_sw_id_t, out_pin: [*c]ra8_port_pin_t) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_sw_init(sw: ra8_board_sw_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_sw_read(sw: ra8_board_sw_id_t, out_pressed: [*c]ra8_board_sw_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_sw_attach_irq(sw: ra8_board_sw_id_t, cb: ra8_board_sw_irq_cb_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_uart_console_init(baud: u32) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_uart_console_write(data: [*c]const u8, len: usize) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_uart_console_read(out: [*c]u8, cap: usize, out_len: [*c]usize) callconv(.c) ra8_err_t;
pub extern fn ra8p1_test_board_uart_console_flush() callconv(.c) ra8_err_t;
