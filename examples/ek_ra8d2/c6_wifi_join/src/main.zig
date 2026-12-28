//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Join the bench Wi-Fi over the ESP32-C6 and obtain an IP by DHCP.

const std = @import("std");
const example_helpers = @import("example_helpers");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const c6proto = @import("ra8_c6proto");
const c6link = @import("fw_c6link");
const nt = @import("net_types");
const con = @import("c6_join_console.zig");
const net = @import("c6_join_net.zig");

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

const Ra8NetCredentials = extern struct {
    ssid: [33]u8 = @splat(0),
    psk: [65]u8 = @splat(0),
    url: [512]u8 = @splat(0),
    url_len: u16 = 0,
    ssid_len: u8 = 0,
    psk_len: u8 = 0,
};

const Ra8NetProvisionUart = extern struct {
    write: ?*const fn ([*]const u8, usize) callconv(.c) u16 = null,
    read: ?*const fn ([*]u8, usize, *usize) callconv(.c) u16 = null,
    wait_ms: ?*const fn (u32) callconv(.c) void = null,
};

const Ra8C6linkTransport = extern struct {
    transfer: ?*const anyopaque = null,
    handshake_active: ?*const anyopaque = null,
    delay_ms: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Ra8C6linkFwVersion = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    chip_id: u32 = 0,
    target: [16]u8 = @splat(0),
    target_len: u8 = 0,
};

const Ra8C6linkEvent = extern struct {
    kind: u8 = 0,
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    reason: u16 = 0,
    wifi_event_id: i32 = 0,
    reset_reason: u32 = 0,
    bssid: con.Ra8C6linkMac = .{},
    ssid: [33]u8 = @splat(0),
};

const Ra8C6linkFault = extern struct {
    rpc_id: u32 = 0,
    resp: i32 = 0,
};

const Ra8C6linkStats = extern struct {
    raw: [11]u16 = @splat(0),
};

const Ra8C6linkCfg = extern struct {
    transport: Ra8C6linkTransport = .{},
    arena: [*]u8 = undefined,
    arena_bytes: u32 = 0,
    event_cb: ?*const fn (?*anyopaque, ?*const Ra8C6linkEvent) callconv(.c) void = null,
    rx_cb: ?*const fn (?*anyopaque, [*]const u8, u16) callconv(.c) void = null,
    cb_ctx: ?*anyopaque = null,
};

const Ra8C6linkStaCfg = extern struct {
    ssid: [33]u8 = @splat(0),
    pass: [65]u8 = @splat(0),
    bssid: con.Ra8C6linkMac = .{},
    ssid_len: u8 = 0,
    pass_len: u8 = 0,
    channel: u8 = 0,
    bssid_set: bool = false,
};

const Ra8C6link = extern struct {
    raw: [3392]u8 align(64) = @splat(0),
};

const k_ra8_ok: u16 = 0;
const k_ra8_err_not_initialized: u16 = 259;
const k_ra8_board_pmod1_sci_channel: u8 = 2;
const k_ra8_c6link_announce_transfers: u16 = 8;
const k_ra8_c6link_event_sta_connected: u8 = 1;
const k_ra8_c6link_event_sta_disconnected: u8 = 2;
const k_ra8_net_provision_timeout_ms: u32 = 30000;

const c6_join_uart_baud: u32 = 115200;
const c6_join_edge_poll_ms: u16 = 2;
const c6_join_boot_wait_ms: u32 = 200;
const c6_join_heartbeat_ms: u32 = 5000;
const c6_join_worker_stack: usize = 8192;
const c6_join_worker_prio: u32 = 8;
const c6_join_arena_bytes: usize = 4096;
const c6_join_assoc_tries: u32 = 200;
const c6_join_assoc_gap_ms: u32 = 50;

const TX_SUCCESS: u32 = 0;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

fn provisionConsoleWrite(data: [*]const u8, len: usize) callconv(.c) u16 {
    return board.console.write(data[0..len]);
}
fn provisionConsoleRead(data: [*]u8, max_len: usize, out_len: *usize) callconv(.c) u16 {
    return board.console.read(data[0..max_len], out_len);
}
fn provisionDelayMs(ms: u32) callconv(.c) void {
    core.time.delayMs(ms);
}
fn ra8_esp_hosted_port_init(cfg: *const Ra8EspHostedPortCfg) u16 {
    return c6proto.esp_port.port.ra8_esp_hosted_port_init(@ptrCast(@alignCast(cfg)));
}
fn ra8_esp_hosted_c6link_bind(out: *Ra8C6linkTransport) u16 {
    return c6proto.esp_port.c6link.ra8_esp_hosted_c6link_bind(@ptrCast(@alignCast(out)));
}
fn fw_c6link_open(link: *Ra8C6link, cfg: *const Ra8C6linkCfg) u16 {
    return c6link.abi.fw_c6link_open(link, cfg);
}
fn fw_c6link_await_ready(link: *Ra8C6link, max_xfers: u16, out: *Ra8C6linkFwVersion) u16 {
    return c6link.abi.fw_c6link_await_ready(link, max_xfers, out);
}
fn fw_c6link_poll(link: *Ra8C6link, max_xfers: u16, stats: ?*Ra8C6linkStats) u16 {
    return c6link.abi.fw_c6link_poll(link, max_xfers, stats);
}
fn fw_c6link_last_fault(link: *const Ra8C6link, out: *Ra8C6linkFault) u16 {
    return c6link.abi.fw_c6link_last_fault(link, out);
}
fn fw_c6link_wifi_start(link: *Ra8C6link) u16 {
    return c6link.abi.fw_c6link_wifi_start(link);
}
fn fw_c6link_wifi_mac(link: *Ra8C6link, out: *con.Ra8C6linkMac) u16 {
    return c6link.abi.fw_c6link_wifi_mac(link, out);
}
fn fw_c6link_sta_cfg_set(cfg: *Ra8C6linkStaCfg, ssid: [*]const u8, pass: [*]const u8) u16 {
    return c6link.abi.fw_c6link_sta_cfg_set(cfg, ssid, pass);
}
fn fw_c6link_wifi_join(link: *Ra8C6link, cfg: *const Ra8C6linkStaCfg) u16 {
    return c6link.abi.fw_c6link_wifi_join(link, cfg);
}
fn nx_ether_driver_c6_rx(ctx: ?*anyopaque, frame: [*]const u8, len: u16) callconv(.c) void {
    nt.nx_ether_driver_c6_rx(ctx, frame, len);
}
extern fn ra8_net_provision_receive(uart: *const Ra8NetProvisionUart, timeout_ms: u32, out: *Ra8NetCredentials) callconv(.c) u16;
extern fn ra8_net_provision_clear(credentials: *Ra8NetCredentials) callconv(.c) void;

var cpuclk_hz: u32 = 0;
var pclka_hz_val: u32 = 0;
var init_err: u16 = k_ra8_err_not_initialized;
var worker = TxThread{};
var worker_name = "c6_wifi_join".*;
var worker_stack: [c6_join_worker_stack]u8 align(8) = @splat(0);
var arena_val: [c6_join_arena_bytes]u8 align(8) = @splat(0);
var link_val = Ra8C6link{};
var events: u32 = 0;
var connected: u8 = 0;
var disconnected: u8 = 0;
var reason_val: u16 = 0;

const provision_uart = Ra8NetProvisionUart{
    .write = provisionConsoleWrite,
    .read = provisionConsoleRead,
    .wait_ms = provisionDelayMs,
};

fn c6JoinPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn c6JoinSetupOrHalt() void {
    const bringup_cfg = board.bringup.Cfg{ .console_baud = c6_join_uart_baud };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) c6JoinPanicHalt();
    cpuclk_hz = bringup_out.cpuclk0_hz;
    pclka_hz_val = bringup_out.pclka_hz;
}

fn c6JoinOnEvent(ctx: ?*anyopaque, ev_opt: ?*const Ra8C6linkEvent) callconv(.c) void {
    _ = ctx;
    const ev = ev_opt orelse return;
    @as(*volatile u32, &events).* +%= 1;
    if (ev.kind == k_ra8_c6link_event_sta_connected) {
        @as(*volatile u8, &connected).* = 1;
    } else if (ev.kind == k_ra8_c6link_event_sta_disconnected) {
        @as(*volatile u8, &disconnected).* = 1;
        @as(*volatile u16, &reason_val).* = ev.reason;
    }
}

fn c6JoinReportFault(what: [:0]const u8, err: u16) void {
    var fault = Ra8C6linkFault{};
    _ = fw_c6link_last_fault(&link_val, &fault);
    con.c6_join_puts("c6_join: FAIL ");
    con.c6_join_puts(what);
    con.c6_join_puts(" err=");
    con.c6_join_puts(core.err.toStr(err));
    con.c6_join_puts("\r\n");
}

fn c6JoinOpenLink() u16 {
    var cfg = Ra8C6linkCfg{};
    const seam = ra8_esp_hosted_c6link_bind(&cfg.transport);
    if (seam != k_ra8_ok) return seam;
    cfg.arena = &arena_val;
    cfg.arena_bytes = arena_val.len;
    cfg.event_cb = c6JoinOnEvent;
    cfg.rx_cb = nx_ether_driver_c6_rx;
    cfg.cb_ctx = null;
    return fw_c6link_open(&link_val, &cfg);
}

fn c6JoinPhaseReady(out: *Ra8C6linkFwVersion) bool {
    const opened = c6JoinOpenLink();
    con.c6_join_puts("c6_join: link_open=");
    con.c6_join_puts(core.err.toStr(opened));
    con.c6_join_puts("\r\n");
    if (opened != k_ra8_ok) return false;

    const ready = fw_c6link_await_ready(&link_val, k_ra8_c6link_announce_transfers, out);
    if (ready != k_ra8_ok) {
        c6JoinReportFault("await_ready", ready);
        return false;
    }
    con.c6_join_puts("c6_join: coprocessor fw=");
    con.c6_join_put_u32(out.major);
    con.c6_join_puts(".");
    con.c6_join_put_u32(out.minor);
    con.c6_join_puts(".");
    con.c6_join_put_u32(out.patch);
    con.c6_join_puts(" chip_id=");
    con.c6_join_put_hex(out.chip_id, con.c6_join_hex_byte);
    con.c6_join_puts("\r\n");
    return true;
}

fn c6JoinWaitConnected() bool {
    for (0..c6_join_assoc_tries) |_| {
        var stats = Ra8C6linkStats{};
        _ = fw_c6link_poll(&link_val, k_ra8_c6link_announce_transfers, &stats);
        if (@as(*const volatile u8, &connected).* != 0) return true;
        if (@as(*const volatile u8, &disconnected).* != 0) return false;
        _ = example_helpers.usb_api._tx_thread_sleep(c6_join_assoc_gap_ms);
    }
    return false;
}

fn c6JoinPhaseAssociate(mac_out: *con.Ra8C6linkMac, credentials: *const Ra8NetCredentials) bool {
    const started = fw_c6link_wifi_start(&link_val);
    if (started != k_ra8_ok) {
        c6JoinReportFault("wifi_start", started);
        return false;
    }
    const got_mac = fw_c6link_wifi_mac(&link_val, mac_out);
    if (got_mac != k_ra8_ok) {
        c6JoinReportFault("wifi_mac", got_mac);
        return false;
    }
    con.c6_join_puts("c6_join: station mac=");
    con.c6_join_put_mac(mac_out);
    con.c6_join_puts("\r\n");

    var sta = Ra8C6linkStaCfg{};
    const set = fw_c6link_sta_cfg_set(&sta, &credentials.ssid, &credentials.psk);
    if (set != k_ra8_ok) {
        core.secure_abi.memzero(&sta, @sizeOf(Ra8C6linkStaCfg));
        c6JoinReportFault("sta_cfg_set", set);
        return false;
    }
    const joined = fw_c6link_wifi_join(&link_val, &sta);
    core.secure_abi.memzero(&sta, @sizeOf(Ra8C6linkStaCfg));
    if (joined != k_ra8_ok) {
        c6JoinReportFault("wifi_join", joined);
        return false;
    }
    if (!c6JoinWaitConnected()) {
        con.c6_join_puts("c6_join: FAIL association did not complete (reason=");
        con.c6_join_put_u32(@as(*const volatile u16, &reason_val).*);
        con.c6_join_puts(")\r\n");
        return false;
    }
    con.c6_join_puts("c6_join: associated\r\n");
    return true;
}

fn c6JoinPhaseIp(mac: *const con.Ra8C6linkMac) bool {
    var lease = net.C6JoinLease{};
    const up = net.c6_join_net_up(&link_val, mac, &lease);
    if (up != k_ra8_ok) {
        con.c6_join_puts("c6_join: FAIL dhcp did not bind err=");
        con.c6_join_puts(core.err.toStr(up));
        con.c6_join_puts("\r\n");
        return false;
    }
    con.c6_join_puts("c6_join: dhcp bound ip=");
    con.c6_join_put_ip(lease.ip);
    con.c6_join_puts(" mask=");
    con.c6_join_put_ip(lease.mask);
    con.c6_join_puts(" gw=");
    con.c6_join_put_ip(lease.gateway);
    con.c6_join_puts(" server=");
    con.c6_join_put_ip(lease.dhcp_server);
    con.c6_join_puts("\r\n");
    con.c6_join_puts("c6_join: reachability gateway ping=");
    con.c6_join_puts(if (lease.ping_ok) "ok" else "no-reply");
    con.c6_join_puts("\r\n");
    return lease.ip != 0;
}

fn c6JoinHeartbeat(passed: bool) noreturn {
    while (true) {
        con.c6_join_puts(if (passed) "c6_join: alive PASS\r\n" else "c6_join: alive FAIL\r\n");
        _ = example_helpers.usb_api._tx_thread_sleep(c6_join_heartbeat_ms);
    }
}

fn c6JoinWorkerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    con.c6_join_puts("c6_join: port_init=");
    con.c6_join_puts(core.err.toStr(init_err));
    con.c6_join_puts("\r\n");
    if (init_err != k_ra8_ok) {
        con.c6_join_puts("c6_join: FAIL port init failed -- no transaction attempted\r\n");
        c6JoinHeartbeat(false);
    }
    core.time.delayMs(c6_join_boot_wait_ms);

    var credentials = Ra8NetCredentials{};
    const provisioned = ra8_net_provision_receive(&provision_uart, k_ra8_net_provision_timeout_ms, &credentials);
    if (provisioned != k_ra8_ok) {
        con.c6_join_puts("c6_join: FAIL runtime provisioning err=");
        con.c6_join_puts(core.err.toStr(provisioned));
        con.c6_join_puts("\r\n");
        ra8_net_provision_clear(&credentials);
        c6JoinHeartbeat(false);
    }

    var fw = Ra8C6linkFwVersion{};
    var mac = con.Ra8C6linkMac{};
    var ok = c6JoinPhaseReady(&fw);
    ok = ok and c6JoinPhaseAssociate(&mac, &credentials);
    ra8_net_provision_clear(&credentials);
    ok = ok and c6JoinPhaseIp(&mac);

    con.c6_join_puts("c6_join: events_seen=");
    con.c6_join_put_u32(@as(*const volatile u32, &events).*);
    con.c6_join_puts("\r\n");
    if (ok) {
        con.c6_join_puts("c6_join: PASS fw_c6link joined the bench Wi-Fi and DHCP leased an address\r\n");
    } else {
        con.c6_join_puts("c6_join: FAIL Wi-Fi join to a DHCP lease did not complete\r\n");
    }
    c6JoinHeartbeat(ok);
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    const cfg = Ra8EspHostedPortCfg{
        .pclk_hz = pclka_hz_val,
        .sck_hz = con.c6_join_sck_hz,
        .edge_poll_ms = c6_join_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    init_err = ra8_esp_hosted_port_init(&cfg);
    if (example_helpers.usb_api._txe_thread_create(
        &worker,
        &worker_name,
        c6JoinWorkerEntry,
        0,
        &worker_stack,
        worker_stack.len,
        c6_join_worker_prio,
        c6_join_worker_prio,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    ) != TX_SUCCESS) {
        con.c6_join_puts("c6_join: worker thread creation failed\r\n");
    }
}

pub fn main() void {
    c6JoinSetupOrHalt();
    hal.isr.enableGlobals();
    con.c6_join_print_banner(cpuclk_hz, pclka_hz_val);
    con.c6_join_puts("c6_join: entering ThreadX; port init runs from tx_application_define\r\n");
    example_helpers.usb_api._tx_initialize_kernel_enter();
    c6JoinPanicHalt();
}
