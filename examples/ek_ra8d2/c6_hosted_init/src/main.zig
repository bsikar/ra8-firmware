//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bring the esp-hosted RA8 port up against the ESP32-C6 over SPI.

const std = @import("std");
const example_helpers = @import("example_helpers");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const c6proto = @import("ra8_c6proto");
const con = @import("c6_hosted_console.zig");
const rep = @import("c6_hosted_report.zig");
const frm = @import("c6_hosted_frame.zig");

pub const panic = std.debug.no_panic;

const TxThread = extern struct {
    words: [44]u32 = @splat(0),
};

const Ra8EspHostedPortCfg = extern struct {
    pclk_hz: u32 = 0,
    sck_hz: u32 = 0,
    edge_poll_ms: u16 = 0,
    sci_channel: u8 = 0,
};

const k_ra8_ok: u16 = 0;
const k_ra8_err_not_initialized: u16 = 259;
const k_ra8_board_pmod1_sci_channel: u8 = 2;

const c6_hosted_uart_baud: u32 = 115200;
const c6_hosted_sck_hz: u32 = 5_000_000;
const c6_hosted_edge_poll_ms: u16 = 2;
const c6_hosted_boot_wait_ms: u32 = 200;
const c6_hosted_heartbeat_ms: u32 = 2000;
const c6_hosted_worker_stack: usize = 4096;
const c6_hosted_worker_prio: u32 = 8;

const TX_SUCCESS: u32 = 0;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

fn ra8_esp_hosted_port_set_event_cb(cb: *const anyopaque, ctx: ?*anyopaque) u16 {
    return c6proto.esp_port.osi.ra8_esp_hosted_port_set_event_cb(@ptrCast(@alignCast(cb)), ctx);
}
fn ra8_esp_hosted_port_init(cfg: *const Ra8EspHostedPortCfg) u16 {
    return c6proto.esp_port.port.ra8_esp_hosted_port_init(@ptrCast(@alignCast(cfg)));
}
const ra8_esp_hosted_port_is_ready = c6proto.esp_port.port.ra8_esp_hosted_port_is_ready;
const ra8_esp_hosted_mem_dump = c6proto.esp_port.log.ra8_esp_hosted_mem_dump;

var c6_hosted_cpuclk_hz: u32 = 0;
var c6_hosted_pclka_hz: u32 = 0;
var c6_hosted_init_err: u16 = k_ra8_err_not_initialized;
var c6_hosted_worker = TxThread{};
var c6_hosted_worker_name = "c6_hosted_init".*;
var c6_hosted_worker_stack_val: [c6_hosted_worker_stack]u8 align(8) = @splat(0);

fn c6HostedPanicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn c6HostedSetupOrHalt() void {
    const cfg = board.bringup.Cfg{ .console_baud = c6_hosted_uart_baud };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) c6HostedPanicHalt();
    c6_hosted_cpuclk_hz = out.cpuclk0_hz;
    c6_hosted_pclka_hz = out.pclka_hz;
}

fn c6HostedHeartbeat() noreturn {
    var beat: u32 = 0;
    while (true) {
        con.c6_hosted_puts("c6_hosted_init: heartbeat n=");
        con.c6_hosted_put_u32(beat);
        con.c6_hosted_puts(" events=");
        con.c6_hosted_put_u32(rep.c6_hosted_event_count());
        con.c6_hosted_puts("\r\n");
        if (ra8_esp_hosted_port_is_ready()) {
            rep.c6_hosted_report_sideband();
        } else {
            con.c6_hosted_puts("c6_hosted_init: port down -- side-band cannot be read\r\n");
        }
        beat +%= 1;
        _ = example_helpers.usb_api._tx_thread_sleep(c6_hosted_heartbeat_ms);
    }
}

fn c6HostedWorkerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    con.c6_hosted_puts("c6_hosted_init: port_init=");
    con.c6_hosted_puts(core.err.toStr(c6_hosted_init_err));
    con.c6_hosted_puts("\r\n");
    if (c6_hosted_init_err != k_ra8_ok) {
        con.c6_hosted_puts("c6_hosted_init: FAIL port init failed -- no transaction attempted\r\n");
        c6HostedHeartbeat();
    }
    core.time.delayMs(c6_hosted_boot_wait_ms);
    rep.c6_hosted_report_sideband();
    frm.c6_hosted_run_transaction();
    ra8_esp_hosted_mem_dump("c6_hosted_init");
    c6HostedHeartbeat();
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    if (ra8_esp_hosted_port_set_event_cb(&rep.c6_hosted_on_event, null) != k_ra8_ok) {
        con.c6_hosted_puts("c6_hosted_init: event handler registration refused\r\n");
    }
    const cfg = Ra8EspHostedPortCfg{
        .pclk_hz = c6_hosted_pclka_hz,
        .sck_hz = c6_hosted_sck_hz,
        .edge_poll_ms = c6_hosted_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    c6_hosted_init_err = ra8_esp_hosted_port_init(&cfg);
    if (example_helpers.usb_api._txe_thread_create(
        &c6_hosted_worker,
        &c6_hosted_worker_name,
        c6HostedWorkerEntry,
        0,
        &c6_hosted_worker_stack_val,
        c6_hosted_worker_stack_val.len,
        c6_hosted_worker_prio,
        c6_hosted_worker_prio,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    ) != TX_SUCCESS) {
        con.c6_hosted_puts("c6_hosted_init: worker thread creation failed\r\n");
    }
}

pub fn main() void {
    c6HostedSetupOrHalt();
    hal.isr.enableGlobals();
    rep.c6_hosted_print_banner(c6_hosted_cpuclk_hz, c6_hosted_pclka_hz);
    rep.c6_hosted_print_pin_map();
    con.c6_hosted_puts("c6_hosted_init: entering ThreadX; port init runs from tx_application_define\r\n");
    example_helpers.usb_api._tx_initialize_kernel_enter();
    c6HostedPanicHalt();
}
