//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Apache NimBLE GATT peripheral over ESP32-C6 SPI HCI on EK-RA8D2.

const core_fw = @import("fw_core");
const example_helpers = @import("example_helpers");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const c6proto = @import("ra8_c6proto");
const ble = @import("ra8_ble_host");
const console = @import("c6_ble_nimble_console.zig");
const core = @import("c6_ble_nimble_core.zig");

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

const c6_ble_nimble_uart_baud: u32 = 115200;
const c6_ble_nimble_sck_hz: u32 = 5000000;
const c6_ble_nimble_edge_poll_ms: u16 = 2;
const c6_ble_nimble_boot_wait_ms: u32 = 200;
const c6_ble_nimble_pump_sleep_ms: u32 = 2;
const c6_ble_nimble_heartbeat_ms: u32 = 5000;
const c6_ble_nimble_host_stack: usize = 8192;
const c6_ble_nimble_pump_stack: usize = 8192;
const c6_ble_nimble_beat_stack: usize = 4096;
const c6_ble_nimble_pump_prio: u32 = 7;
const c6_ble_nimble_host_prio: u32 = 8;
const c6_ble_nimble_beat_prio: u32 = 10;
const c6_ble_nimble_arena_bytes: usize = 4096;
const c6_ble_nimble_battery_init: u8 = 85;

const TX_SUCCESS: u32 = 0;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

fn ra8_esp_hosted_port_init(cfg: *const Ra8EspHostedPortCfg) u16 {
    return c6proto.esp_port.port.ra8_esp_hosted_port_init(@ptrCast(@alignCast(cfg)));
}
fn ra8_esp_hosted_c6link_bind(out: *core.Ra8C6linkTransport) u16 {
    return c6proto.esp_port.c6link.ra8_esp_hosted_c6link_bind(@ptrCast(@alignCast(out)));
}
const ra8_esp_hosted_mem_dump = c6proto.esp_port.log.ra8_esp_hosted_mem_dump;
const ble_hci_ra8_ble_dispatch = ble.hci_ra8_ble.ble_hci_ra8_ble_dispatch;
const nimble_port_run = ble.runtime.nimble_port_run;

var cpuclk_hz: u32 = 0;
var pclka_hz_val: u32 = 0;
var init_err: u16 = k_ra8_err_not_initialized;
var host_thread = TxThread{};
var pump_thread = TxThread{};
var beat_thread = TxThread{};
var host_name = "nimble_hs".*;
var pump_name = "hci_pump".*;
var beat_name = "nimble_hb".*;
var host_stack: [c6_ble_nimble_host_stack]u8 align(8) = @splat(0);
var pump_stack: [c6_ble_nimble_pump_stack]u8 align(8) = @splat(0);
var beat_stack: [c6_ble_nimble_beat_stack]u8 align(8) = @splat(0);
var arena_val: [c6_ble_nimble_arena_bytes]u8 align(8) = @splat(0);
var link_val: [3392]u8 align(64) = @splat(0);

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg = board.bringup.Cfg{ .console_baud = c6_ble_nimble_uart_baud };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    cpuclk_hz = bringup_out.cpuclk0_hz;
    pclka_hz_val = bringup_out.pclka_hz;
}

fn logNotify(ctx: ?*anyopaque, evt_raw: u8, st: *const core.C6BleNimbleState) callconv(.c) void {
    _ = ctx;
    const evt: core.Evt = @fromBackingInt(@intCast(evt_raw));
    console.c6_ble_nimble_console_lock();
    defer console.c6_ble_nimble_console_unlock();
    switch (evt) {
        .sync_ok => {
            console.c6_ble_nimble_puts("c6_nimble: sync_ok bd_addr=");
            console.c6_ble_nimble_put_bd_addr_le(&st.bd_addr);
            console.c6_ble_nimble_puts(" own_addr_type=");
            console.c6_ble_nimble_put_u32(st.own_addr_type);
            console.c6_ble_nimble_puts("\r\n");
        },
        .adv_ok => {
            console.c6_ble_nimble_puts("c6_nimble: adv_start=ok name=EK-RA8D2\r\n");
            console.c6_ble_nimble_puts("c6_nimble: PASS nimble_c6_peripheral ready (advertising)\r\n");
        },
        .adv_fail => {
            console.c6_ble_nimble_puts("c6_nimble: FAIL sync/adv status=");
            console.c6_ble_nimble_put_i32(st.last_status);
            console.c6_ble_nimble_puts("\r\n");
        },
        .connected => {
            console.c6_ble_nimble_puts("c6_nimble: PASS central connected conn_handle=");
            console.c6_ble_nimble_put_u32(st.conn_handle);
            console.c6_ble_nimble_puts(" peer_addr=");
            console.c6_ble_nimble_put_bd_addr_le(&st.peer_addr);
            console.c6_ble_nimble_puts("\r\n");
        },
        .conn_fail => {
            console.c6_ble_nimble_puts("c6_nimble: connect failed status=");
            console.c6_ble_nimble_put_i32(st.last_status);
            console.c6_ble_nimble_puts("; restarting adv\r\n");
        },
        .disconn => {
            console.c6_ble_nimble_puts("c6_nimble: disconnected conn_handle=");
            console.c6_ble_nimble_put_u32(st.conn_handle);
            console.c6_ble_nimble_puts(" reason=");
            console.c6_ble_nimble_put_i32(st.last_status);
            console.c6_ble_nimble_puts("; restarting adv\r\n");
        },
        .subscribe => {
            console.c6_ble_nimble_puts("c6_nimble: subscribe attr_handle=");
            console.c6_ble_nimble_put_u32(st.subscribe_attr_handle);
            console.c6_ble_nimble_puts(" count=");
            console.c6_ble_nimble_put_u32(st.subscribe_count);
            console.c6_ble_nimble_puts("\r\n");
        },
        .mtu => {
            console.c6_ble_nimble_puts("c6_nimble: mtu=");
            console.c6_ble_nimble_put_u32(st.mtu);
            console.c6_ble_nimble_puts(" conn_handle=");
            console.c6_ble_nimble_put_u32(st.conn_handle);
            console.c6_ble_nimble_puts("\r\n");
        },
        .host_reset => {
            console.c6_ble_nimble_puts("c6_nimble: host reset reason=");
            console.c6_ble_nimble_put_i32(st.reset_reason);
            console.c6_ble_nimble_puts("\r\n");
        },
    }
}

fn pumpEntry(arg: u32) callconv(.c) void {
    _ = arg;
    while (true) {
        _ = ble_hci_ra8_ble_dispatch();
        _ = example_helpers.usb_api._tx_thread_sleep(c6_ble_nimble_pump_sleep_ms);
    }
}

fn beatEntry(arg: u32) callconv(.c) void {
    _ = arg;
    var beat: u32 = 0;
    while (true) {
        var st = core.C6BleNimbleState{};
        core.c6_ble_nimble_get_state(&st);
        console.c6_ble_nimble_console_lock();
        console.c6_ble_nimble_puts("c6_nimble: heartbeat n=");
        console.c6_ble_nimble_put_u32(beat);
        console.c6_ble_nimble_puts(" synced=");
        console.c6_ble_nimble_put_u32(if (st.synced) 1 else 0);
        console.c6_ble_nimble_puts(" adv=");
        console.c6_ble_nimble_put_u32(if (st.advertising) 1 else 0);
        console.c6_ble_nimble_puts(" conn=");
        console.c6_ble_nimble_put_u32(if (st.connected) 1 else 0);
        console.c6_ble_nimble_puts(" connects=");
        console.c6_ble_nimble_put_u32(st.connect_count);
        console.c6_ble_nimble_puts("\r\n");
        console.c6_ble_nimble_console_unlock();
        beat +%= 1;
        _ = example_helpers.usb_api._tx_thread_sleep(c6_ble_nimble_heartbeat_ms);
    }
}

fn hostEntry(arg: u32) callconv(.c) void {
    _ = arg;
    console.c6_ble_nimble_console_lock();
    console.c6_ble_nimble_puts("c6_nimble: port_init=");
    console.c6_ble_nimble_puts(core_fw.err.toStr(init_err));
    console.c6_ble_nimble_puts("\r\n");
    console.c6_ble_nimble_console_unlock();
    if (init_err != k_ra8_ok) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL port init failed\r\n");
        return;
    }
    core_fw.time.delayMs(c6_ble_nimble_boot_wait_ms);
    var lcfg = core.C6BleNimbleLinkCfg{
        .link = &link_val,
        .arena = &arena_val,
        .arena_bytes = arena_val.len,
    };
    if (ra8_esp_hosted_c6link_bind(&lcfg.transport) != k_ra8_ok) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL esp_hosted c6link bind failed\r\n");
        return;
    }
    if (!core.c6_ble_nimble_bind_link(&lcfg)) {
        var st = core.C6BleNimbleState{};
        core.c6_ble_nimble_get_state(&st);
        const fail_err = if (!st.link_opened) st.open_err else if (!st.ready_ok) st.ready_err else st.ble_err;
        console.c6_ble_nimble_puts("c6_nimble: FAIL transport setup err=");
        console.c6_ble_nimble_puts(core_fw.err.toStr(fail_err));
        console.c6_ble_nimble_puts("\r\n");
        return;
    }
    var fw_st = core.C6BleNimbleState{};
    core.c6_ble_nimble_get_state(&fw_st);
    console.c6_ble_nimble_puts("c6_nimble: coprocessor fw=");
    console.c6_ble_nimble_put_u32(fw_st.fw.major);
    console.c6_ble_nimble_puts(".");
    console.c6_ble_nimble_put_u32(fw_st.fw.minor);
    console.c6_ble_nimble_puts(".");
    console.c6_ble_nimble_put_u32(fw_st.fw.patch);
    console.c6_ble_nimble_puts("\r\n");

    const acfg = core.C6BleNimbleAppCfg{
        .device_name = "EK-RA8D2",
        .initial_battery_pct = c6_ble_nimble_battery_init,
        .notify_cb = logNotify,
        .notify_ctx = null,
    };
    if (!core.c6_ble_nimble_stack_init(&acfg)) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL NimBLE stack init failed\r\n");
        return;
    }
    if (example_helpers.usb_api._txe_thread_create(&pump_thread, &pump_name, pumpEntry, 0, &pump_stack, pump_stack.len, c6_ble_nimble_pump_prio, c6_ble_nimble_pump_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL pump thread create\r\n");
        return;
    }
    if (example_helpers.usb_api._txe_thread_create(&beat_thread, &beat_name, beatEntry, 0, &beat_stack, beat_stack.len, c6_ble_nimble_beat_prio, c6_ble_nimble_beat_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL heartbeat thread create\r\n");
        return;
    }
    ra8_esp_hosted_mem_dump("c6_ble_nimble");
    nimble_port_run();
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    console.c6_ble_nimble_console_lock_init();
    const cfg = Ra8EspHostedPortCfg{
        .pclk_hz = pclka_hz_val,
        .sck_hz = c6_ble_nimble_sck_hz,
        .edge_poll_ms = c6_ble_nimble_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    init_err = ra8_esp_hosted_port_init(&cfg);
    if (example_helpers.usb_api._txe_thread_create(&host_thread, &host_name, hostEntry, 0, &host_stack, host_stack.len, c6_ble_nimble_host_prio, c6_ble_nimble_host_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL host thread create\r\n");
    }
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    console.c6_ble_nimble_print_banner(cpuclk_hz, pclka_hz_val);
    console.c6_ble_nimble_puts("c6_nimble: entering ThreadX\r\n");
    example_helpers.usb_api._tx_initialize_kernel_enter();
}
