//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! BLE HCI over ESP32-C6 SPI exercise on EK-RA8D2 (fw_rtos worker).

const core_fw = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const c6proto = @import("ra8_c6proto");
const console = @import("c6_ble_console.zig");
const core = @import("c6_ble_core.zig");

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
const k_ra8_err_not_initialized: u16 = 271;
const k_ra8_board_pmod1_sci_channel: u8 = 2;

const k_c6_ble_uart_baud: u32 = 115200;
const k_c6_ble_sck_hz: u32 = 5000000;
const k_c6_ble_edge_poll_ms: u16 = 2;
const k_c6_ble_boot_wait_ms: u32 = 200;
const k_c6_ble_cmd_poll_budget: u16 = 200;
const k_c6_ble_heartbeat_ms: u32 = 5000;
const k_c6_ble_worker_stack: u32 = 8192;
const k_c6_ble_worker_prio: u32 = 8;
const k_c6_ble_arena_bytes: usize = 4096;

const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

fn ra8_esp_hosted_port_init(cfg: *const Ra8EspHostedPortCfg) u16 {
    return c6proto.esp_port.port.ra8_esp_hosted_port_init(@ptrCast(@alignCast(cfg)));
}
fn ra8_esp_hosted_c6link_bind(out: *core.Ra8C6linkTransport) u16 {
    return c6proto.esp_port.c6link.ra8_esp_hosted_c6link_bind(@ptrCast(@alignCast(out)));
}
const ra8_esp_hosted_mem_dump = c6proto.esp_port.log.ra8_esp_hosted_mem_dump;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_thread_create(
    thread_ptr: *TxThread,
    name_ptr: [*:0]u8,
    entry_function: ?*const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: ?*anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    thread_control_block_size: u32,
) callconv(.c) u32;

var s_cpuclk_hz: u32 = 0;
var s_pclka_hz: u32 = 0;
var s_init_err: u16 = k_ra8_err_not_initialized;
var s_worker = TxThread{};
var s_worker_name = "c6_ble_hci".*;
var s_worker_stack: [k_c6_ble_worker_stack]u8 align(8) = @splat(0);
var s_arena: [k_c6_ble_arena_bytes]u8 align(8) = @splat(0);
var s_link: [3392]u8 align(64) = @splat(0);

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg = board.bringup.Cfg{ .console_baud = k_c6_ble_uart_baud };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    s_cpuclk_hz = bringup_out.cpuclk0_hz;
    s_pclka_hz = bringup_out.pclka_hz;
}

fn waitCb(ctx: ?*anyopaque, ms: u32) callconv(.c) void {
    _ = ctx;
    core_fw.time.delayMs(ms);
}

fn heartbeat(passed: bool) void {
    var beat: u32 = 0;
    while (true) {
        console.c6_ble_puts("c6_ble: heartbeat n=");
        console.c6_ble_put_u32(beat);
        console.c6_ble_puts(if (passed) " verdict=PASS\r\n" else " verdict=FAIL\r\n");
        beat +%= 1;
        _ = _tx_thread_sleep(k_c6_ble_heartbeat_ms);
    }
}

fn reportResult(res: *const core.C6BleResult) void {
    if (res.ready_ok) {
        console.c6_ble_puts("c6_ble: coprocessor fw=");
        console.c6_ble_put_u32(res.fw.major);
        console.c6_ble_puts(".");
        console.c6_ble_put_u32(res.fw.minor);
        console.c6_ble_puts(".");
        console.c6_ble_put_u32(res.fw.patch);
        console.c6_ble_puts(" chip_id=0x");
        console.c6_ble_put_hex(res.fw.chip_id, 2);
        console.c6_ble_puts("\r\n");
    }
    console.c6_ble_puts("c6_ble: hci_reset=");
    console.c6_ble_puts(if (res.reset_ok) "ok" else "fail");
    if (res.bd_addr_ok) {
        console.c6_ble_puts(" bd_addr=");
        console.c6_ble_put_bd_addr(&res.bd_addr);
    }
    console.c6_ble_puts(" adv=");
    console.c6_ble_puts(if (res.adv_enable_ok) "ok" else "fail");
    console.c6_ble_puts(" events=");
    console.c6_ble_put_u32(res.events_seen);
    console.c6_ble_puts("\r\n");
    if (res.passed) {
        console.c6_ble_puts("c6_ble: PASS ble_hci_c6link reset, bd_addr, and advertising accepted\r\n");
        return;
    }
    const fail_err = if (!res.link_opened) res.open_err else if (!res.ready_ok) res.ready_err else res.cmd_err;
    console.c6_ble_puts("c6_ble: FAIL err=");
    console.c6_ble_puts(core_fw.err.toStr(fail_err));
    console.c6_ble_puts(" hci_status=0x");
    console.c6_ble_put_hex(res.hci_status, 2);
    console.c6_ble_puts("\r\n");
}

fn workerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    console.c6_ble_puts("c6_ble: port_init=");
    console.c6_ble_puts(core_fw.err.toStr(s_init_err));
    console.c6_ble_puts("\r\n");
    if (s_init_err != k_ra8_ok) {
        console.c6_ble_puts("c6_ble: FAIL port init failed -- no HCI frame sent\r\n");
        heartbeat(false);
        return;
    }
    core_fw.time.delayMs(k_c6_ble_boot_wait_ms);
    var rcfg = core.C6BleRunCfg{
        .link = &s_link,
        .arena = &s_arena,
        .arena_bytes = s_arena.len,
        .wait_ms = waitCb,
        .wait_ctx = null,
        .poll_budget = k_c6_ble_cmd_poll_budget,
    };
    const bound = ra8_esp_hosted_c6link_bind(&rcfg.transport);
    if (bound != k_ra8_ok) {
        console.c6_ble_puts("c6_ble: FAIL transport bind err=");
        console.c6_ble_puts(core_fw.err.toStr(bound));
        console.c6_ble_puts("\r\n");
        heartbeat(false);
        return;
    }
    var res = core.C6BleResult{};
    const ok = core.c6_ble_hci_run(&rcfg, &res);
    reportResult(&res);
    ra8_esp_hosted_mem_dump("c6_ble_hci");
    heartbeat(ok);
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    const cfg = Ra8EspHostedPortCfg{
        .pclk_hz = s_pclka_hz,
        .sck_hz = k_c6_ble_sck_hz,
        .edge_poll_ms = k_c6_ble_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    s_init_err = ra8_esp_hosted_port_init(&cfg);
    if (_txe_thread_create(
        &s_worker,
        &s_worker_name,
        workerEntry,
        0,
        &s_worker_stack,
        s_worker_stack.len,
        k_c6_ble_worker_prio,
        k_c6_ble_worker_prio,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    ) != 0) {
        console.c6_ble_puts("c6_ble: worker thread creation failed\r\n");
    }
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    console.c6_ble_print_banner(s_cpuclk_hz, s_pclka_hz);
    console.c6_ble_puts("c6_ble: entering ThreadX; port init runs from tx_application_define\r\n");
    _tx_initialize_kernel_enter();
}
