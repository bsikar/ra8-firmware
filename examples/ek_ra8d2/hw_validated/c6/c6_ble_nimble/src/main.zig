//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Apache NimBLE GATT peripheral over ESP32-C6 SPI HCI on EK-RA8D2.

const console = @import("c6_ble_nimble_console.zig");
const core = @import("c6_ble_nimble_core.zig");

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
const k_ra8_err_not_initialized: u16 = 271;
const k_ra8_board_pmod1_sci_channel: u8 = 2;

const k_c6_ble_nimble_uart_baud: u32 = 115200;
const k_c6_ble_nimble_sck_hz: u32 = 5000000;
const k_c6_ble_nimble_edge_poll_ms: u16 = 2;
const k_c6_ble_nimble_boot_wait_ms: u32 = 200;
const k_c6_ble_nimble_pump_sleep_ms: u32 = 2;
const k_c6_ble_nimble_heartbeat_ms: u32 = 5000;
const k_c6_ble_nimble_host_stack: usize = 8192;
const k_c6_ble_nimble_pump_stack: usize = 8192;
const k_c6_ble_nimble_beat_stack: usize = 4096;
const k_c6_ble_nimble_pump_prio: u32 = 7;
const k_c6_ble_nimble_host_prio: u32 = 8;
const k_c6_ble_nimble_beat_prio: u32 = 10;
const k_c6_ble_nimble_arena_bytes: usize = 4096;
const k_c6_ble_nimble_battery_init: u8 = 85;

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
extern fn ra8_esp_hosted_c6link_bind(out: *core.Ra8C6linkTransport) callconv(.c) u16;
extern fn ra8_esp_hosted_mem_dump(tag: [*:0]const u8) callconv(.c) void;
extern fn ble_hci_ra8_ble_dispatch() callconv(.c) u16;
extern fn nimble_port_run() callconv(.c) void;
inline fn _tx_initialize_kernel_enter() noreturn {
    const Abi = struct {
        extern fn _tx_initialize_kernel_enter() callconv(.c) void;
    };
    Abi._tx_initialize_kernel_enter();
    while (true) {}
}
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
var s_host_thread = TxThread{};
var s_pump_thread = TxThread{};
var s_beat_thread = TxThread{};
var s_host_name = "nimble_hs".*;
var s_pump_name = "hci_pump".*;
var s_beat_name = "nimble_hb".*;
var s_host_stack: [k_c6_ble_nimble_host_stack]u8 align(8) = @splat(0);
var s_pump_stack: [k_c6_ble_nimble_pump_stack]u8 align(8) = @splat(0);
var s_beat_stack: [k_c6_ble_nimble_beat_stack]u8 align(8) = @splat(0);
var s_arena: [k_c6_ble_nimble_arena_bytes]u8 align(8) = @splat(0);
var s_link: [3392]u8 align(64) = @splat(0);

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .console_baud = k_c6_ble_nimble_uart_baud };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    s_cpuclk_hz = bringup_out.cpuclk0_hz;
    s_pclka_hz = bringup_out.pclka_hz;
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
        _ = _tx_thread_sleep(k_c6_ble_nimble_pump_sleep_ms);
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
        _ = _tx_thread_sleep(k_c6_ble_nimble_heartbeat_ms);
    }
}

fn hostEntry(arg: u32) callconv(.c) void {
    _ = arg;
    console.c6_ble_nimble_console_lock();
    console.c6_ble_nimble_puts("c6_nimble: port_init=");
    console.c6_ble_nimble_puts(ra8_err_to_str(s_init_err));
    console.c6_ble_nimble_puts("\r\n");
    console.c6_ble_nimble_console_unlock();
    if (s_init_err != k_ra8_ok) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL port init failed\r\n");
        return;
    }
    ra8_delay_ms(k_c6_ble_nimble_boot_wait_ms);
    var lcfg = core.C6BleNimbleLinkCfg{
        .link = &s_link,
        .arena = &s_arena,
        .arena_bytes = s_arena.len,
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
        console.c6_ble_nimble_puts(ra8_err_to_str(fail_err));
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
        .initial_battery_pct = k_c6_ble_nimble_battery_init,
        .notify_cb = logNotify,
        .notify_ctx = null,
    };
    if (!core.c6_ble_nimble_stack_init(&acfg)) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL NimBLE stack init failed\r\n");
        return;
    }
    if (_txe_thread_create(&s_pump_thread, &s_pump_name, pumpEntry, 0, &s_pump_stack, s_pump_stack.len, k_c6_ble_nimble_pump_prio, k_c6_ble_nimble_pump_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL pump thread create\r\n");
        return;
    }
    if (_txe_thread_create(&s_beat_thread, &s_beat_name, beatEntry, 0, &s_beat_stack, s_beat_stack.len, k_c6_ble_nimble_beat_prio, k_c6_ble_nimble_beat_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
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
        .pclk_hz = s_pclka_hz,
        .sck_hz = k_c6_ble_nimble_sck_hz,
        .edge_poll_ms = k_c6_ble_nimble_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    s_init_err = ra8_esp_hosted_port_init(&cfg);
    if (_txe_thread_create(&s_host_thread, &s_host_name, hostEntry, 0, &s_host_stack, s_host_stack.len, k_c6_ble_nimble_host_prio, k_c6_ble_nimble_host_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
        console.c6_ble_nimble_puts("c6_nimble: FAIL host thread create\r\n");
    }
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    console.c6_ble_nimble_print_banner(s_cpuclk_hz, s_pclka_hz);
    console.c6_ble_nimble_puts("c6_nimble: entering ThreadX\r\n");
    _tx_initialize_kernel_enter();
}
