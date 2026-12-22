//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Join the bench Wi-Fi over the ESP32-C6 and obtain an IP by DHCP.

const std = @import("std");
const con = @import("c6_join_console.zig");
const net = @import("c6_join_net.zig");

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

const k_c6_join_uart_baud: u32 = 115200;
const k_c6_join_edge_poll_ms: u16 = 2;
const k_c6_join_boot_wait_ms: u32 = 200;
const k_c6_join_heartbeat_ms: u32 = 5000;
const k_c6_join_worker_stack: usize = 8192;
const k_c6_join_worker_prio: u32 = 8;
const k_c6_join_arena_bytes: usize = 4096;
const k_c6_join_assoc_tries: u32 = 200;
const k_c6_join_assoc_gap_ms: u32 = 50;

const TX_SUCCESS: u32 = 0;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
fn ra8_board_uart_console_read(data: [*]u8, max_len: usize, out_len: *usize) callconv(.c) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_read(data: [*]u8, max_len: usize, out_len: *usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_read(data, max_len, out_len));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_err_to_str(err: u16) callconv(.c) [*:0]const u8;
extern fn ra8_secure_memzero(ptr: *anyopaque, bytes: usize) callconv(.c) void;
extern fn ra8_esp_hosted_port_init(cfg: *const Ra8EspHostedPortCfg) callconv(.c) u16;
extern fn ra8_esp_hosted_c6link_bind(out: *Ra8C6linkTransport) callconv(.c) u16;
extern fn fw_c6link_open(link: *Ra8C6link, cfg: *const Ra8C6linkCfg) callconv(.c) u16;
extern fn fw_c6link_await_ready(link: *Ra8C6link, max_xfers: u16, out: *Ra8C6linkFwVersion) callconv(.c) u16;
extern fn fw_c6link_poll(link: *Ra8C6link, max_xfers: u16, stats: ?*Ra8C6linkStats) callconv(.c) u16;
extern fn fw_c6link_last_fault(link: *const Ra8C6link, out: *Ra8C6linkFault) callconv(.c) u16;
extern fn fw_c6link_wifi_start(link: *Ra8C6link) callconv(.c) u16;
extern fn fw_c6link_wifi_mac(link: *Ra8C6link, out: *con.Ra8C6linkMac) callconv(.c) u16;
extern fn fw_c6link_sta_cfg_set(cfg: *Ra8C6linkStaCfg, ssid: [*]const u8, pass: [*]const u8) callconv(.c) u16;
extern fn fw_c6link_wifi_join(link: *Ra8C6link, cfg: *const Ra8C6linkStaCfg) callconv(.c) u16;
extern fn nx_ether_driver_c6_rx(ctx: ?*anyopaque, frame: [*]const u8, len: u16) callconv(.c) void;
extern fn ra8_net_provision_receive(uart: *const Ra8NetProvisionUart, timeout_ms: u32, out: *Ra8NetCredentials) callconv(.c) u16;
extern fn ra8_net_provision_clear(credentials: *Ra8NetCredentials) callconv(.c) void;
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

var s_cpuclk_hz: u32 = 0;
var s_pclka_hz: u32 = 0;
var s_init_err: u16 = k_ra8_err_not_initialized;
var s_worker = TxThread{};
var s_worker_name = "c6_wifi_join".*;
var s_worker_stack: [k_c6_join_worker_stack]u8 align(8) = @splat(0);
var s_arena: [k_c6_join_arena_bytes]u8 align(8) = @splat(0);
var s_link = Ra8C6link{};
var s_events: u32 = 0;
var s_connected: u8 = 0;
var s_disconnected: u8 = 0;
var s_reason: u16 = 0;

const s_provision_uart = Ra8NetProvisionUart{
    .write = ra8_board_uart_console_write,
    .read = ra8_board_uart_console_read,
    .wait_ms = ra8_delay_ms,
};

fn c6JoinPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn c6JoinSetupOrHalt() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .console_baud = k_c6_join_uart_baud };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) c6JoinPanicHalt();
    s_cpuclk_hz = bringup_out.cpuclk0_hz;
    s_pclka_hz = bringup_out.pclka_hz;
}

fn c6JoinOnEvent(ctx: ?*anyopaque, ev_opt: ?*const Ra8C6linkEvent) callconv(.c) void {
    _ = ctx;
    const ev = ev_opt orelse return;
    @as(*volatile u32, &s_events).* +%= 1;
    if (ev.kind == k_ra8_c6link_event_sta_connected) {
        @as(*volatile u8, &s_connected).* = 1;
    } else if (ev.kind == k_ra8_c6link_event_sta_disconnected) {
        @as(*volatile u8, &s_disconnected).* = 1;
        @as(*volatile u16, &s_reason).* = ev.reason;
    }
}

fn c6JoinReportFault(what: [*:0]const u8, err: u16) void {
    var fault = Ra8C6linkFault{};
    _ = fw_c6link_last_fault(&s_link, &fault);
    con.c6_join_puts("c6_join: FAIL ");
    con.c6_join_puts(what);
    con.c6_join_puts(" err=");
    con.c6_join_puts(ra8_err_to_str(err));
    con.c6_join_puts("\r\n");
}

fn c6JoinOpenLink() u16 {
    var cfg = Ra8C6linkCfg{};
    const seam = ra8_esp_hosted_c6link_bind(&cfg.transport);
    if (seam != k_ra8_ok) return seam;
    cfg.arena = &s_arena;
    cfg.arena_bytes = s_arena.len;
    cfg.event_cb = c6JoinOnEvent;
    cfg.rx_cb = nx_ether_driver_c6_rx;
    cfg.cb_ctx = null;
    return fw_c6link_open(&s_link, &cfg);
}

fn c6JoinPhaseReady(out: *Ra8C6linkFwVersion) bool {
    const opened = c6JoinOpenLink();
    con.c6_join_puts("c6_join: link_open=");
    con.c6_join_puts(ra8_err_to_str(opened));
    con.c6_join_puts("\r\n");
    if (opened != k_ra8_ok) return false;

    const ready = fw_c6link_await_ready(&s_link, k_ra8_c6link_announce_transfers, out);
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
    con.c6_join_put_hex(out.chip_id, con.k_c6_join_hex_byte);
    con.c6_join_puts("\r\n");
    return true;
}

fn c6JoinWaitConnected() bool {
    for (0..k_c6_join_assoc_tries) |_| {
        var stats = Ra8C6linkStats{};
        _ = fw_c6link_poll(&s_link, k_ra8_c6link_announce_transfers, &stats);
        if (@as(*const volatile u8, &s_connected).* != 0) return true;
        if (@as(*const volatile u8, &s_disconnected).* != 0) return false;
        _ = _tx_thread_sleep(k_c6_join_assoc_gap_ms);
    }
    return false;
}

fn c6JoinPhaseAssociate(mac_out: *con.Ra8C6linkMac, credentials: *const Ra8NetCredentials) bool {
    const started = fw_c6link_wifi_start(&s_link);
    if (started != k_ra8_ok) {
        c6JoinReportFault("wifi_start", started);
        return false;
    }
    const got_mac = fw_c6link_wifi_mac(&s_link, mac_out);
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
        ra8_secure_memzero(&sta, @sizeOf(Ra8C6linkStaCfg));
        c6JoinReportFault("sta_cfg_set", set);
        return false;
    }
    const joined = fw_c6link_wifi_join(&s_link, &sta);
    ra8_secure_memzero(&sta, @sizeOf(Ra8C6linkStaCfg));
    if (joined != k_ra8_ok) {
        c6JoinReportFault("wifi_join", joined);
        return false;
    }
    if (!c6JoinWaitConnected()) {
        con.c6_join_puts("c6_join: FAIL association did not complete (reason=");
        con.c6_join_put_u32(@as(*const volatile u16, &s_reason).*);
        con.c6_join_puts(")\r\n");
        return false;
    }
    con.c6_join_puts("c6_join: associated\r\n");
    return true;
}

fn c6JoinPhaseIp(mac: *const con.Ra8C6linkMac) bool {
    var lease = net.C6JoinLease{};
    const up = net.c6_join_net_up(&s_link, mac, &lease);
    if (up != k_ra8_ok) {
        con.c6_join_puts("c6_join: FAIL dhcp did not bind err=");
        con.c6_join_puts(ra8_err_to_str(up));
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
        _ = _tx_thread_sleep(k_c6_join_heartbeat_ms);
    }
}

fn c6JoinWorkerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    con.c6_join_puts("c6_join: port_init=");
    con.c6_join_puts(ra8_err_to_str(s_init_err));
    con.c6_join_puts("\r\n");
    if (s_init_err != k_ra8_ok) {
        con.c6_join_puts("c6_join: FAIL port init failed -- no transaction attempted\r\n");
        c6JoinHeartbeat(false);
    }
    ra8_delay_ms(k_c6_join_boot_wait_ms);

    var credentials = Ra8NetCredentials{};
    const provisioned = ra8_net_provision_receive(&s_provision_uart, k_ra8_net_provision_timeout_ms, &credentials);
    if (provisioned != k_ra8_ok) {
        con.c6_join_puts("c6_join: FAIL runtime provisioning err=");
        con.c6_join_puts(ra8_err_to_str(provisioned));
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
    con.c6_join_put_u32(@as(*const volatile u32, &s_events).*);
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
        .pclk_hz = s_pclka_hz,
        .sck_hz = con.k_c6_join_sck_hz,
        .edge_poll_ms = k_c6_join_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    s_init_err = ra8_esp_hosted_port_init(&cfg);
    if (_txe_thread_create(
        &s_worker,
        &s_worker_name,
        c6JoinWorkerEntry,
        0,
        &s_worker_stack,
        s_worker_stack.len,
        k_c6_join_worker_prio,
        k_c6_join_worker_prio,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    ) != TX_SUCCESS) {
        con.c6_join_puts("c6_join: worker thread creation failed\r\n");
    }
}

pub fn main() void {
    c6JoinSetupOrHalt();
    ra8_isr_globals_enable();
    con.c6_join_print_banner(s_cpuclk_hz, s_pclka_hz);
    con.c6_join_puts("c6_join: entering ThreadX; port init runs from tx_application_define\r\n");
    _tx_initialize_kernel_enter();
    c6JoinPanicHalt();
}
