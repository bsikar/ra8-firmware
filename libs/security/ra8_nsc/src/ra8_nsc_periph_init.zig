//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: secure peripheral substrate bring-up.

const nsc_options = @import("nsc_options");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCPRH";
const k_ra8_clock_id_cpuclk0: u8 = 0;
const k_ra8_nsc_uart_log_baud: u32 = 115200;

extern fn ra8_mstp_init() callconv(.c) abi.Err;
extern fn ra8_pwr_init() callconv(.c) abi.Err;
extern fn ra8_isr_init() callconv(.c) abi.Err;
extern fn ra8_dma_init() callconv(.c) abi.Err;
extern fn ra8_cgc_get_clock_hz(id: u8, hz_out: *u32) callconv(.c) abi.Err;
extern fn ra8_time_init(cpuclk_hz: u32) callconv(.c) abi.Err;
extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) abi.Err;
extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) abi.Err;
extern fn ra8_log_set_byte_sink(
    sink: ?*const fn (?*anyopaque, u8) callconv(.c) void,
    ctx: ?*anyopaque,
) callconv(.c) void;

var s_initialized: bool = false;

fn uartLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = ra8_board_uart_console_write(@ptrCast(&byte), 1);
}

fn periphInit() callconv(.c) abi.Err {
    if (s_initialized) return abi.k_ra8_ok;

    var err = ra8_mstp_init();
    if (err != abi.k_ra8_ok) {
        abi.ra8_log_emit_error_val(s_tag, "ra8_mstp_init", err);
        return abi.k_ra8_err_hw_init_failed;
    }

    err = ra8_pwr_init();
    if (err != abi.k_ra8_ok) {
        abi.ra8_log_emit_error_val(s_tag, "ra8_pwr_init", err);
        return abi.k_ra8_err_hw_init_failed;
    }

    err = ra8_isr_init();
    if (err != abi.k_ra8_ok) {
        abi.ra8_log_emit_error_val(s_tag, "ra8_isr_init", err);
        return abi.k_ra8_err_hw_init_failed;
    }

    err = ra8_dma_init();
    if (err != abi.k_ra8_ok) {
        abi.ra8_log_emit_error_val(s_tag, "ra8_dma_init", err);
        return abi.k_ra8_err_hw_init_failed;
    }

    var cpuclk0_hz: u32 = 0;
    if (ra8_cgc_get_clock_hz(k_ra8_clock_id_cpuclk0, &cpuclk0_hz) == abi.k_ra8_ok and cpuclk0_hz > 0) {
        _ = ra8_time_init(cpuclk0_hz);
    }

    if (nsc_options.app_uart_log) {
        if (ra8_board_uart_console_init(k_ra8_nsc_uart_log_baud) == abi.k_ra8_ok) {
            ra8_log_set_byte_sink(&uartLogSink, null);
        }
    }

    s_initialized = true;
    abi.ra8_log_emit_info(s_tag, "secure substrate up");
    return abi.k_ra8_ok;
}

comptime {
    cmse.exportVeneer("ra8_nsc_periph_init", &periphInit, .u16_err);
}
