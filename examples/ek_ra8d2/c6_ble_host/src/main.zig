//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig `ra8_ble_host` GATT peripheral over ESP32-C6 SPI HCI on EK-RA8D2.

const fw_rtos = @import("fw_rtos");
const rtos_rt = @import("rtos_runtime");
const core_fw = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const c6proto = @import("ra8_c6proto");
const ble = @import("ra8_ble_host");
const console = @import("c6_ble_host_console.zig");
const core = @import("c6_ble_host_core.zig");

const Ra8EspHostedPortCfg = c6proto.esp_port.types.Ra8EspHostedPortCfg;

const ok: u16 = 0;
const not_initialized: u16 = 271;
const ra8_board_pmod1_sci_channel: u8 = 2;

const c6_ble_host_uart_baud: u32 = 115200;
const c6_ble_host_sck_hz: u32 = 5000000;
const c6_ble_host_edge_poll_ms: u16 = 2;
const c6_ble_host_boot_wait_ms: u32 = 200;
const c6_ble_host_pump_sleep_ms: u32 = 2;
const c6_ble_host_heartbeat_ms: u32 = 5000;
const c6_ble_host_stack_bytes: usize = 8192;
const c6_ble_pump_stack_bytes: usize = 8192;
const c6_ble_beat_stack_bytes: usize = 4096;
const c6_ble_arena_bytes: usize = 4096;

const ra8_esp_hosted_port_init = c6proto.esp_port.port.ra8_esp_hosted_port_init;
fn ra8_esp_hosted_c6link_bind(out: *core.Ra8C6linkTransport) u16 {
    return c6proto.esp_port.c6link.ra8_esp_hosted_c6link_bind(@ptrCast(@alignCast(out)));
}
const ra8_esp_hosted_mem_dump = c6proto.esp_port.log.ra8_esp_hosted_mem_dump;

var cpuclk_hz: u32 = 0;
var pclka_hz_val: u32 = 0;
var init_err: u16 = not_initialized;
var host_thread: fw_rtos.fw_os_rtos.ThreadStorage = .{};
var pump_thread: fw_rtos.fw_os_rtos.ThreadStorage = .{};
var beat_thread: fw_rtos.fw_os_rtos.ThreadStorage = .{};
var host_stack: [c6_ble_host_stack_bytes]u8 align(8) = @splat(0);
var pump_stack: [c6_ble_pump_stack_bytes]u8 align(8) = @splat(0);
var beat_stack: [c6_ble_beat_stack_bytes]u8 align(8) = @splat(0);
var arena_val: [c6_ble_arena_bytes]u8 align(8) = @splat(0);
var link_val: [3392]u8 align(64) = @splat(0);

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg = board.bringup.Cfg{ .console_baud = c6_ble_host_uart_baud, .leds_mask = board.bringup.Leds.none, .enable_interrupts = false };
    var bringup_out = board.bringup.Rates{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
    cpuclk_hz = bringup_out.cpuclk0_hz;
    pclka_hz_val = bringup_out.pclka_hz;
}

fn logNotify(ctx: ?*anyopaque, evt: core.Evt, st: *const core.State) void {
    _ = ctx;
    console.consoleLock();
    defer console.consoleUnlock();
    switch (evt) {
        .sync_ok => {
            console.puts("c6_ble_host: sync_ok bd_addr=");
            console.putBdAddrLe(&st.bd_addr);
            console.puts(" own_addr_type=");
            console.putU32(st.own_addr_type);
            console.puts("\r\n");
        },
        .adv_ok => {
            console.puts("c6_ble_host: adv_start=ok name=EK-RA8D2\r\n");
            console.puts("c6_ble_host: PASS ble_host_c6_peripheral ready (advertising)\r\n");
        },
        .adv_fail => {
            console.puts("c6_ble_host: FAIL sync/adv status=");
            console.putI32(st.last_status);
            console.puts("\r\n");
        },
        .connected => {
            console.puts("c6_ble_host: PASS central connected conn_handle=");
            console.putU32(st.conn_handle);
            console.puts(" peer_addr=");
            console.putBdAddrLe(&st.peer_addr);
            console.puts("\r\n");
        },
        .conn_fail => {
            console.puts("c6_ble_host: connect failed status=");
            console.putI32(st.last_status);
            console.puts("; restarting adv\r\n");
        },
        .disconn => {
            console.puts("c6_ble_host: disconnected conn_handle=");
            console.putU32(st.conn_handle);
            console.puts(" reason=");
            console.putI32(st.last_status);
            console.puts("; restarting adv\r\n");
        },
        .subscribe => {
            console.puts("c6_ble_host: subscribe attr_handle=");
            console.putU32(st.subscribe_attr_handle);
            console.puts(" count=");
            console.putU32(st.subscribe_count);
            console.puts("\r\n");
        },
        .mtu => {
            console.puts("c6_ble_host: mtu=");
            console.putU32(st.mtu);
            console.puts(" conn_handle=");
            console.putU32(st.conn_handle);
            console.puts("\r\n");
        },
        .host_reset => {
            console.puts("c6_ble_host: host reset reason=");
            console.putI32(st.reset_reason);
            console.puts("\r\n");
        },
    }
}

fn pumpEntry(_: ?*anyopaque) void {
    while (true) {
        _ = ble.hci_ra8_ble.dispatch();
        rtos_rt.FwOs.threadSleepMs(c6_ble_host_pump_sleep_ms);
    }
}

fn beatEntry(_: ?*anyopaque) void {
    var beat: u32 = 0;
    while (true) {
        var st = core.State{};
        core.getState(&st);
        console.consoleLock();
        console.puts("c6_ble_host: heartbeat n=");
        console.putU32(beat);
        console.puts(" synced=");
        console.putU32(if (st.synced) 1 else 0);
        console.puts(" adv=");
        console.putU32(if (st.advertising) 1 else 0);
        console.puts(" conn=");
        console.putU32(if (st.connected) 1 else 0);
        console.puts(" connects=");
        console.putU32(st.connect_count);
        console.puts("\r\n");
        console.consoleUnlock();
        beat +%= 1;
        rtos_rt.FwOs.threadSleepMs(c6_ble_host_heartbeat_ms);
    }
}

fn hostEntry(_: ?*anyopaque) void {
    console.consoleLock();
    console.puts("c6_ble_host: port_init=");
    console.puts(core_fw.err.toStr(init_err));
    console.puts("\r\n");
    console.consoleUnlock();
    if (init_err != ok) {
        console.puts("c6_ble_host: FAIL port init failed\r\n");
        return;
    }
    core_fw.time.delayMs(c6_ble_host_boot_wait_ms);
    var lcfg = core.LinkCfg{
        .link = &link_val,
        .arena = &arena_val,
        .arena_bytes = arena_val.len,
    };
    if (ra8_esp_hosted_c6link_bind(&lcfg.transport) != ok) {
        console.puts("c6_ble_host: FAIL esp_hosted c6link bind failed\r\n");
        return;
    }
    if (!core.bindLink(&lcfg)) {
        var st = core.State{};
        core.getState(&st);
        const fail_err = if (!st.link_opened) st.open_err else if (!st.ready_ok) st.ready_err else st.ble_err;
        console.puts("c6_ble_host: FAIL transport setup err=");
        console.puts(core_fw.err.toStr(fail_err));
        console.puts("\r\n");
        return;
    }
    var fw_st = core.State{};
    core.getState(&fw_st);
    console.puts("c6_ble_host: coprocessor fw=");
    console.putU32(fw_st.fw.major);
    console.puts(".");
    console.putU32(fw_st.fw.minor);
    console.puts(".");
    console.putU32(fw_st.fw.patch);
    console.puts("\r\n");

    const acfg = core.AppCfg{
        .device_name = "EK-RA8D2",
        .initial_battery_pct = core.battery_init,
        .notify_cb = logNotify,
        .notify_ctx = null,
    };
    if (!core.stackInit(&acfg)) {
        console.puts("c6_ble_host: FAIL BLE host stack init failed\r\n");
        return;
    }
    const pump_cfg = fw_rtos.fw_os_rtos.ThreadCfgC{
        .name = "hci_pump",
        .entry = pumpEntry,
        .arg = null,
        .stack = &pump_stack,
        .stack_bytes = pump_stack.len,
        .priority = 3,
    };
    if (rtos_rt.FwOs.threadCreate(&pump_thread, &pump_cfg) != fw_rtos.fw_os_rtos.Err.ok) {
        console.puts("c6_ble_host: FAIL pump thread create\r\n");
        return;
    }
    const beat_cfg = fw_rtos.fw_os_rtos.ThreadCfgC{
        .name = "ble_hb",
        .entry = beatEntry,
        .arg = null,
        .stack = &beat_stack,
        .stack_bytes = beat_stack.len,
        .priority = 1,
    };
    if (rtos_rt.FwOs.threadCreate(&beat_thread, &beat_cfg) != fw_rtos.fw_os_rtos.Err.ok) {
        console.puts("c6_ble_host: FAIL heartbeat thread create\r\n");
        return;
    }
    ra8_esp_hosted_mem_dump("c6_ble_host");
    ble.runtime.run();
}

fn appDefine(_: ?*anyopaque) void {
    console.consoleLockInit();
    const cfg = Ra8EspHostedPortCfg{
        .pclk_hz = pclka_hz_val,
        .sck_hz = c6_ble_host_sck_hz,
        .edge_poll_ms = c6_ble_host_edge_poll_ms,
        .sci_channel = ra8_board_pmod1_sci_channel,
    };
    init_err = ra8_esp_hosted_port_init(&cfg);
    const host_cfg = fw_rtos.fw_os_rtos.ThreadCfgC{
        .name = "ble_host",
        .entry = hostEntry,
        .arg = null,
        .stack = &host_stack,
        .stack_bytes = host_stack.len,
        .priority = 2,
    };
    if (rtos_rt.FwOs.threadCreate(&host_thread, &host_cfg) != fw_rtos.fw_os_rtos.Err.ok) {
        console.puts("c6_ble_host: FAIL host thread create\r\n");
    }
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    console.printBanner(cpuclk_hz, pclka_hz_val);
    console.puts("c6_ble_host: entering fw_rtos\r\n");
    rtos_rt.setAppDefine(&appDefine);
    rtos_rt.enterKernel();
}
