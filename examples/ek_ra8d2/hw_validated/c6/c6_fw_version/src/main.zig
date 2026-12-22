//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Complete an esp-hosted RPC round-trip against the ESP32-C6 and verify version.

const std = @import("std");
const con = @import("c6_fwver_console.zig");
const lnk = @import("c6_fwver_link.zig");
const prv = @import("c6_fwver_priv.zig");
const rpc = @import("c6_fwver_rpc.zig");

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
const k_ra8_err_not_initialized: u16 = 0x10F;
const k_ra8_board_pmod1_sci_channel: u8 = 2;
const ESP_PRIV_IF: u8 = 5;
const ESP_SERIAL_IF: u8 = 3;

const k_c6_fwver_uart_baud: u32 = 115200;
const k_c6_fwver_edge_poll_ms: u16 = 2;
const k_c6_fwver_boot_wait_ms: u32 = 200;
const k_c6_fwver_heartbeat_ms: u32 = 5000;
const k_c6_fwver_worker_stack: usize = 8192;
const k_c6_fwver_worker_prio: u32 = 8;
const k_c6_fwver_tx_max: usize = 512;
const k_c6_fwver_caps_transfers: u16 = 8;
const k_c6_fwver_max_transfers: u16 = 64;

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
extern fn ra8_esp_hosted_port_init(cfg: *const Ra8EspHostedPortCfg) callconv(.c) u16;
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

var s_c6_fwver_cpuclk_hz: u32 = 0;
var s_c6_fwver_pclka_hz: u32 = 0;
var s_c6_fwver_init_err: u16 = k_ra8_err_not_initialized;
var s_c6_fwver_worker = TxThread{};
var s_c6_fwver_worker_name = "c6_fw_version".*;
var s_c6_fwver_worker_stack: [k_c6_fwver_worker_stack]u8 align(8) = @splat(0);
var s_c6_fwver_txbuf: [k_c6_fwver_tx_max]u8 = @splat(0);

fn c6FwverPanicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn c6FwverSetupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_c6_fwver_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) c6FwverPanicHalt();
    s_c6_fwver_cpuclk_hz = out.cpuclk0_hz;
    s_c6_fwver_pclka_hz = out.pclka_hz;
}

fn dispatchBridge(if_type: u8, if_num: u8, payload: [*]const u8, len: u16) callconv(.c) bool {
    return rpc.c6_fwver_dispatch(if_type, if_num, payload, len);
}

fn c6FwverPhaseCaps() void {
    var len: u16 = 0;
    const err = prv.c6_fwver_priv_host_caps(&s_c6_fwver_txbuf, k_c6_fwver_tx_max, &len);
    con.c6_fwver_puts("c6_fwver: host caps build=");
    con.c6_fwver_puts(ra8_err_to_str(err));
    con.c6_fwver_puts(" bytes=");
    con.c6_fwver_put_u32(len);
    con.c6_fwver_puts("\r\n");
    if (err != k_ra8_ok) return;

    var stats = con.C6FwverPumpStats{};
    const ran = lnk.c6_fwver_link_pump(ESP_PRIV_IF, 0, &s_c6_fwver_txbuf, len, k_c6_fwver_caps_transfers, dispatchBridge, &stats);
    con.c6_fwver_print_pump("caps", &stats);
    if (ran != k_ra8_ok) {
        con.c6_fwver_puts("c6_fwver: caps pump=");
        con.c6_fwver_puts(ra8_err_to_str(ran));
        con.c6_fwver_puts("\r\n");
    }
}

fn c6FwverPhaseRequest() void {
    var len: u16 = 0;
    const err = rpc.c6_fwver_rpc_request(&s_c6_fwver_txbuf, k_c6_fwver_tx_max, &len);
    con.c6_fwver_puts("c6_fwver: request build=");
    con.c6_fwver_puts(ra8_err_to_str(err));
    con.c6_fwver_puts(" bytes=");
    con.c6_fwver_put_u32(len);
    con.c6_fwver_puts("\r\n");
    if (err != k_ra8_ok) return;

    var stats = con.C6FwverPumpStats{};
    const ran = lnk.c6_fwver_link_pump(ESP_SERIAL_IF, 0, &s_c6_fwver_txbuf, len, k_c6_fwver_max_transfers, dispatchBridge, &stats);
    con.c6_fwver_print_pump("rpc", &stats);
    if (ran != k_ra8_ok) {
        con.c6_fwver_puts("c6_fwver: rpc pump=");
        con.c6_fwver_puts(ra8_err_to_str(ran));
        con.c6_fwver_puts("\r\n");
    }
}

fn c6FwverHeartbeat(passed: bool) noreturn {
    var beat: u32 = 0;
    while (true) {
        con.c6_fwver_puts("c6_fwver: heartbeat n=");
        con.c6_fwver_put_u32(beat);
        con.c6_fwver_puts(if (passed) " verdict=PASS\r\n" else " verdict=FAIL\r\n");
        beat +%= 1;
        _ = _tx_thread_sleep(k_c6_fwver_heartbeat_ms);
    }
}

fn c6FwverWorkerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    con.c6_fwver_puts("c6_fwver: port_init=");
    con.c6_fwver_puts(ra8_err_to_str(s_c6_fwver_init_err));
    con.c6_fwver_puts("\r\n");
    if (s_c6_fwver_init_err != k_ra8_ok) {
        con.c6_fwver_puts("c6_fwver: FAIL port init failed -- no transaction attempted\r\n");
        c6FwverHeartbeat(false);
    }
    ra8_delay_ms(k_c6_fwver_boot_wait_ms);
    c6FwverPhaseCaps();
    c6FwverPhaseRequest();
    const passed = rpc.c6_fwver_rpc_report();
    ra8_esp_hosted_mem_dump("c6_fw_version");
    c6FwverHeartbeat(passed);
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    const cfg = Ra8EspHostedPortCfg{
        .pclk_hz = s_c6_fwver_pclka_hz,
        .sck_hz = con.k_c6_fwver_sck_hz,
        .edge_poll_ms = k_c6_fwver_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    s_c6_fwver_init_err = ra8_esp_hosted_port_init(&cfg);
    if (_txe_thread_create(
        &s_c6_fwver_worker,
        &s_c6_fwver_worker_name,
        c6FwverWorkerEntry,
        0,
        &s_c6_fwver_worker_stack,
        s_c6_fwver_worker_stack.len,
        k_c6_fwver_worker_prio,
        k_c6_fwver_worker_prio,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    ) != TX_SUCCESS) {
        con.c6_fwver_puts("c6_fwver: worker thread creation failed\r\n");
    }
}

pub fn main() void {
    c6FwverSetupOrHalt();
    ra8_isr_globals_enable();
    con.c6_fwver_print_banner(s_c6_fwver_cpuclk_hz, s_c6_fwver_pclka_hz);
    con.c6_fwver_puts("c6_fwver: entering ThreadX; port init runs from tx_application_define\r\n");
    _tx_initialize_kernel_enter();
    c6FwverPanicHalt();
}
