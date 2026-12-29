//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: secure peripheral substrate bring-up.

const nsc_options = @import("nsc_options");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag = "NSCPRH";
const ra8_clock_id_cpuclk0: u8 = 0;
const ra8_nsc_uart_log_baud: u32 = 115200;

const hal_abi = @import("ra8_hal").abi;
const board_abi = @import("ra8_board_ek_ra8d2").abi;
const core = @import("fw_core");

const ra8_mstp_init = hal_abi.ra8_mstp_init;
const ra8_pwr_init = hal_abi.ra8_pwr_init;
const ra8_isr_init = hal_abi.ra8_isr_init;
const ra8_dma_init = hal_abi.ra8_dma_init;
const ra8_cgc_get_clock_hz = hal_abi.ra8_cgc_get_clock_hz;
const ra8_time_init = core.time.init;
const ra8_board_uart_console_init = board_abi.ra8_board_uart_console_init;
const ra8_board_uart_console_write = board_abi.ra8_board_uart_console_write;
const ra8_log_set_byte_sink = core.log.setByteSink;

var s_initialized: bool = false;

// Temporary W5A->W5C C-ABI callback matching `fw_core.log.ByteSinkFn`.
fn uartLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = ra8_board_uart_console_write(@ptrCast(&byte), 1);
}

// Permanent TrustZone CMSE NSC entry veneer (AAPCS across SG gateway).
pub fn periphInit() callconv(.c) abi.Err {
    if (s_initialized) return abi.ok;

    var err = ra8_mstp_init();
    if (err != abi.ok) {
        abi.ra8_log_emit_error_val(s_tag, "ra8_mstp_init", err);
        return abi.hw_init_failed;
    }

    err = ra8_pwr_init();
    if (err != abi.ok) {
        abi.ra8_log_emit_error_val(s_tag, "ra8_pwr_init", err);
        return abi.hw_init_failed;
    }

    err = ra8_isr_init();
    if (err != abi.ok) {
        abi.ra8_log_emit_error_val(s_tag, "ra8_isr_init", err);
        return abi.hw_init_failed;
    }

    err = ra8_dma_init();
    if (err != abi.ok) {
        abi.ra8_log_emit_error_val(s_tag, "ra8_dma_init", err);
        return abi.hw_init_failed;
    }

    var cpuclk0_hz: u32 = 0;
    if (ra8_cgc_get_clock_hz(ra8_clock_id_cpuclk0, &cpuclk0_hz) == abi.ok and cpuclk0_hz > 0) {
        _ = ra8_time_init(cpuclk0_hz);
    }

    if (nsc_options.app_uart_log) {
        if (ra8_board_uart_console_init(ra8_nsc_uart_log_baud) == abi.ok) {
            ra8_log_set_byte_sink(&uartLogSink, null);
        }
    }

    s_initialized = true;
    abi.ra8_log_emit_info(s_tag, "secure substrate up");
    return abi.ok;
}

comptime {
    cmse.exportVeneer("ra8_nsc_periph_init", &periphInit, .u16_err);
}
