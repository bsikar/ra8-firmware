//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bring the esp-hosted RA8 port up against the ESP32-C6 over SPI.

const std = @import("std");
const con = @import("c6_hosted_console.zig");
const rep = @import("c6_hosted_report.zig");
const frm = @import("c6_hosted_frame.zig");

pub const panic = std.debug.no_panic;

const TxThread = extern struct {
    words: [44]u32 = @splat(0),
};

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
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

const k_c6_hosted_uart_baud: u32 = 115200;
const k_c6_hosted_sck_hz: u32 = 5_000_000;
const k_c6_hosted_edge_poll_ms: u16 = 2;
const k_c6_hosted_boot_wait_ms: u32 = 200;
const k_c6_hosted_heartbeat_ms: u32 = 2000;
const k_c6_hosted_worker_stack: usize = 4096;
const k_c6_hosted_worker_prio: u32 = 8;

const TX_SUCCESS: u32 = 0;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_err_to_str(err: u16) callconv(.c) [*:0]const u8;
extern fn ra8_esp_hosted_port_set_event_cb(cb: *const anyopaque, ctx: ?*anyopaque) callconv(.c) u16;
extern fn ra8_esp_hosted_port_init(cfg: *const Ra8EspHostedPortCfg) callconv(.c) u16;
extern fn ra8_esp_hosted_port_is_ready() callconv(.c) bool;
extern fn ra8_esp_hosted_mem_dump(label: [*:0]const u8) callconv(.c) void;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_sleep(ticks: u32) callconv(.c) u32;
extern fn _txe_thread_create(
    thread_ptr: *TxThread,
    name_ptr: [*:0]u8,
    entry_function: *const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: *anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    thread_cb_size: u32,
) callconv(.c) u32;

var s_c6_hosted_cpuclk_hz: u32 = 0;
var s_c6_hosted_pclka_hz: u32 = 0;
var s_c6_hosted_init_err: u16 = k_ra8_err_not_initialized;
var s_c6_hosted_worker = TxThread{};
var s_c6_hosted_worker_name = "c6_hosted_init".*;
var s_c6_hosted_worker_stack: [k_c6_hosted_worker_stack]u8 align(8) = @splat(0);

fn c6HostedPanicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn c6HostedSetupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_c6_hosted_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) c6HostedPanicHalt();
    s_c6_hosted_cpuclk_hz = out.cpuclk0_hz;
    s_c6_hosted_pclka_hz = out.pclka_hz;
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
        _ = _tx_thread_sleep(k_c6_hosted_heartbeat_ms);
    }
}

fn c6HostedWorkerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    con.c6_hosted_puts("c6_hosted_init: port_init=");
    con.c6_hosted_puts(ra8_err_to_str(s_c6_hosted_init_err));
    con.c6_hosted_puts("\r\n");
    if (s_c6_hosted_init_err != k_ra8_ok) {
        con.c6_hosted_puts("c6_hosted_init: FAIL port init failed -- no transaction attempted\r\n");
        c6HostedHeartbeat();
    }
    ra8_delay_ms(k_c6_hosted_boot_wait_ms);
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
        .pclk_hz = s_c6_hosted_pclka_hz,
        .sck_hz = k_c6_hosted_sck_hz,
        .edge_poll_ms = k_c6_hosted_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    s_c6_hosted_init_err = ra8_esp_hosted_port_init(&cfg);
    if (_txe_thread_create(
        &s_c6_hosted_worker,
        &s_c6_hosted_worker_name,
        c6HostedWorkerEntry,
        0,
        &s_c6_hosted_worker_stack,
        s_c6_hosted_worker_stack.len,
        k_c6_hosted_worker_prio,
        k_c6_hosted_worker_prio,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    ) != TX_SUCCESS) {
        con.c6_hosted_puts("c6_hosted_init: worker thread creation failed\r\n");
    }
}

pub fn main() void {
    c6HostedSetupOrHalt();
    ra8_isr_globals_enable();
    rep.c6_hosted_print_banner(s_c6_hosted_cpuclk_hz, s_c6_hosted_pclka_hz);
    rep.c6_hosted_print_pin_map();
    con.c6_hosted_puts("c6_hosted_init: entering ThreadX; port init runs from tx_application_define\r\n");
    _tx_initialize_kernel_enter();
    c6HostedPanicHalt();
}
