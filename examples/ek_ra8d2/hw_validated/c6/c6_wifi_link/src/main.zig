//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bring the ESP32-C6 Wi-Fi station up through the fw_c6link facade.

const std = @import("std");
const con = @import("c6_wifi_console.zig");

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

const Ra8C6linkCfg = extern struct {
    transport: Ra8C6linkTransport = .{},
    arena: [*]u8 = undefined,
    arena_bytes: u32 = 0,
    event_cb: ?*const fn (?*anyopaque, *const Ra8C6linkEvent) callconv(.c) void = null,
    rx_cb: ?*const anyopaque = null,
    cb_ctx: ?*anyopaque = null,
};

const Ra8C6linkApInfo = extern struct {
    bssid: con.Ra8C6linkMac = .{},
    ssid: [33]u8 = @splat(0),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,
};

const Ra8C6link = extern struct {
    raw: [3392]u8 align(64) = @splat(0),
};

const Ra8C6linkCapture = extern struct {
    inner: Ra8C6linkTransport = .{},
    sink: ?*const fn (?*anyopaque, [*]const u8, u16) callconv(.c) void = null,
    sink_ctx: ?*anyopaque = null,
    seq: u32 = 0,
    handshake: u8 = 0,
};

const k_ra8_ok: u16 = 0;
const k_ra8_err_not_initialized: u16 = 259;
const k_ra8_board_pmod1_sci_channel: u8 = 2;
const k_ra8_c6link_announce_transfers: u16 = 8;

const k_c6_wifi_uart_baud: u32 = 115200;
const k_c6_wifi_edge_poll_ms: u16 = 2;
const k_c6_wifi_boot_wait_ms: u32 = 200;
const k_c6_wifi_heartbeat_ms: u32 = 5000;
const k_c6_wifi_worker_stack: usize = 8192;
const k_c6_wifi_worker_prio: u32 = 8;
const k_c6_wifi_arena_bytes: usize = 4096;
const k_c6_wifi_expect_chip: u32 = 0x0D;
const k_c6_wifi_drain_polls: u16 = 8;
const k_c6_wifi_scan_max: u16 = 8;
const k_c6_wifi_capture_piece: usize = 128;

const k_esp_hosted_ver_major: u32 = 2;
const k_esp_hosted_ver_minor: u32 = 12;
const k_esp_hosted_ver_patch: u32 = 11;

const TX_SUCCESS: u32 = 0;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

const k_enable_capture: bool = false;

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
extern fn ra8_esp_hosted_c6link_bind(out: *Ra8C6linkTransport) callconv(.c) u16;
extern fn fw_c6link_open(link: *Ra8C6link, cfg: *const Ra8C6linkCfg) callconv(.c) u16;
extern fn fw_c6link_await_ready(link: *Ra8C6link, max_xfers: u16, out: *Ra8C6linkFwVersion) callconv(.c) u16;
extern fn fw_c6link_poll(link: *Ra8C6link, max_xfers: u16, stats: ?*con.Ra8C6linkStats) callconv(.c) u16;
extern fn fw_c6link_last_fault(link: *const Ra8C6link, out: *Ra8C6linkFault) callconv(.c) u16;
extern fn fw_c6link_wifi_start(link: *Ra8C6link) callconv(.c) u16;
extern fn fw_c6link_wifi_stop(link: *Ra8C6link) callconv(.c) u16;
extern fn fw_c6link_wifi_mac(link: *Ra8C6link, out: *con.Ra8C6linkMac) callconv(.c) u16;
extern fn fw_c6link_wifi_scan(link: *Ra8C6link, out: [*]Ra8C6linkApInfo, max: u16, count: *u16) callconv(.c) u16;
extern fn fw_c6link_capture_bind(
    cap: *Ra8C6linkCapture,
    inner: *const Ra8C6linkTransport,
    sink: *const fn (?*anyopaque, [*]const u8, u16) callconv(.c) void,
    sink_ctx: ?*anyopaque,
    out: *Ra8C6linkTransport,
) callconv(.c) u16;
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

var s_c6_wifi_cpuclk_hz: u32 = 0;
var s_c6_wifi_pclka_hz: u32 = 0;
var s_c6_wifi_init_err: u16 = k_ra8_err_not_initialized;
var s_c6_wifi_worker = TxThread{};
var s_c6_wifi_worker_name = "c6_wifi_link".*;
var s_c6_wifi_worker_stack: [k_c6_wifi_worker_stack]u8 align(8) = @splat(0);
var s_c6_wifi_arena: [k_c6_wifi_arena_bytes]u8 align(8) = @splat(0);
var s_c6_wifi_link = Ra8C6link{};
var s_c6_wifi_events: u32 = 0;
var s_c6_wifi_aps: [k_c6_wifi_scan_max]Ra8C6linkApInfo = @splat(.{});
var s_c6_wifi_capture = Ra8C6linkCapture{};

fn c6WifiPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn c6WifiSetupOrHalt() void {
    const bringup_cfg = Ra8BoardBringupCfg{
        .console_baud = k_c6_wifi_uart_baud,
    };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        c6WifiPanicHalt();
    }
    s_c6_wifi_cpuclk_hz = bringup_out.cpuclk0_hz;
    s_c6_wifi_pclka_hz = bringup_out.pclka_hz;
}

fn c6WifiOnEvent(ctx: ?*anyopaque, ev: *const Ra8C6linkEvent) callconv(.c) void {
    _ = ctx;
    s_c6_wifi_events +%= 1;
    con.c6_wifi_puts("c6_wifi: event kind=");
    con.c6_wifi_put_u32(ev.kind);
    con.c6_wifi_puts(" wifi_event_id=");
    con.c6_wifi_put_i32(ev.wifi_event_id);
    con.c6_wifi_puts(" reason=");
    con.c6_wifi_put_u32(ev.reason);
    con.c6_wifi_puts(" ssid=");
    con.c6_wifi_put_text(&ev.ssid, ev.ssid_len);
    con.c6_wifi_puts("\r\n");
}

fn c6WifiReportFault(what: [*:0]const u8, err: u16) void {
    var fault = Ra8C6linkFault{};
    _ = fw_c6link_last_fault(&s_c6_wifi_link, &fault);
    con.c6_wifi_puts("c6_wifi: ");
    con.c6_wifi_puts(what);
    con.c6_wifi_puts(" failed err=");
    con.c6_wifi_puts(ra8_err_to_str(err));
    con.c6_wifi_puts(" rpc_id=");
    con.c6_wifi_put_u32(fault.rpc_id);
    con.c6_wifi_puts(" coprocessor_resp=");
    con.c6_wifi_put_i32(fault.resp);
    con.c6_wifi_puts("\r\n");
}

fn c6WifiPhaseIdentity(fw_in: *const Ra8C6linkFwVersion) bool {
    const fw = fw_in.*;
    con.c6_wifi_puts("c6_wifi: coprocessor fw=");
    con.c6_wifi_put_u32(fw.major);
    con.c6_wifi_puts(".");
    con.c6_wifi_put_u32(fw.minor);
    con.c6_wifi_puts(".");
    con.c6_wifi_put_u32(fw.patch);
    con.c6_wifi_puts(" chip_id=0x");
    con.c6_wifi_put_hex(fw.chip_id, con.k_c6_wifi_hex_byte);
    con.c6_wifi_puts(" idf_target=");
    con.c6_wifi_put_text(&fw.target, fw.target_len);
    con.c6_wifi_puts(" expected=");
    con.c6_wifi_put_u32(k_esp_hosted_ver_major);
    con.c6_wifi_puts(".");
    con.c6_wifi_put_u32(k_esp_hosted_ver_minor);
    con.c6_wifi_puts(".");
    con.c6_wifi_put_u32(k_esp_hosted_ver_patch);
    con.c6_wifi_puts("\r\n");

    const matched = (fw.major == k_esp_hosted_ver_major) and
        (fw.minor == k_esp_hosted_ver_minor) and
        (fw.patch == k_esp_hosted_ver_patch) and
        (fw.chip_id == k_c6_wifi_expect_chip);
    if (!matched) {
        con.c6_wifi_puts("c6_wifi: coprocessor identity is not the one this host was built against\r\n");
    }
    return matched;
}

fn c6WifiPhaseScan() bool {
    var found: u16 = 0;
    const scanned = fw_c6link_wifi_scan(&s_c6_wifi_link, &s_c6_wifi_aps, k_c6_wifi_scan_max, &found);
    if (scanned != k_ra8_ok) {
        c6WifiReportFault("wifi_scan", scanned);
        return false;
    }
    con.c6_wifi_puts("c6_wifi: scan aps=");
    con.c6_wifi_put_u32(found);
    con.c6_wifi_puts("\r\n");
    for (0..found) |i| {
        const ap = &s_c6_wifi_aps[i];
        con.c6_wifi_puts("c6_wifi: ap ssid=");
        con.c6_wifi_put_text(&ap.ssid, ap.ssid_len);
        con.c6_wifi_puts(" channel=");
        con.c6_wifi_put_u32(ap.channel);
        con.c6_wifi_puts(" rssi=");
        con.c6_wifi_put_i32(ap.rssi);
        con.c6_wifi_puts(" authmode=");
        con.c6_wifi_put_i32(ap.authmode);
        con.c6_wifi_puts("\r\n");
    }
    return true;
}

fn c6WifiPhaseStation() bool {
    const started = fw_c6link_wifi_start(&s_c6_wifi_link);
    if (started != k_ra8_ok) {
        c6WifiReportFault("wifi_start", started);
        return false;
    }
    con.c6_wifi_puts("c6_wifi: station started (WifiInit + SetWifiMode + WifiStart accepted)\r\n");

    var drain = con.Ra8C6linkStats{};
    _ = fw_c6link_poll(&s_c6_wifi_link, k_c6_wifi_drain_polls, &drain);
    con.c6_wifi_print_stats("drain", &drain);

    var mac = con.Ra8C6linkMac{};
    const readen = fw_c6link_wifi_mac(&s_c6_wifi_link, &mac);
    if (readen != k_ra8_ok) {
        c6WifiReportFault("wifi_mac", readen);
        _ = fw_c6link_wifi_stop(&s_c6_wifi_link);
        return false;
    }
    con.c6_wifi_puts("c6_wifi: station mac=");
    con.c6_wifi_put_mac(&mac);
    con.c6_wifi_puts("\r\n");

    const scanned = c6WifiPhaseScan();
    const stopped = fw_c6link_wifi_stop(&s_c6_wifi_link);
    if (stopped != k_ra8_ok) {
        c6WifiReportFault("wifi_stop", stopped);
        return false;
    }
    con.c6_wifi_puts("c6_wifi: station stopped (WifiStop + WifiDeinit accepted)\r\n");
    return scanned;
}

fn c6WifiCaptureSink(ctx: ?*anyopaque, text: [*]const u8, len: u16) callconv(.c) void {
    _ = ctx;
    var piece: [k_c6_wifi_capture_piece + 1]u8 = @splat(0);
    const n = @min(@as(usize, len), k_c6_wifi_capture_piece);
    for (0..n) |i| piece[i] = text[i];
    con.c6_wifi_puts(@ptrCast(&piece));
}

fn c6WifiOpenLink() u16 {
    var cfg = Ra8C6linkCfg{};
    const seam = ra8_esp_hosted_c6link_bind(&cfg.transport);
    if (seam != k_ra8_ok) return seam;
    if (k_enable_capture) {
        const port = cfg.transport;
        const bound = fw_c6link_capture_bind(&s_c6_wifi_capture, &port, c6WifiCaptureSink, null, &cfg.transport);
        if (bound != k_ra8_ok) return bound;
    }
    cfg.arena = &s_c6_wifi_arena;
    cfg.arena_bytes = s_c6_wifi_arena.len;
    cfg.event_cb = c6WifiOnEvent;
    cfg.cb_ctx = null;
    return fw_c6link_open(&s_c6_wifi_link, &cfg);
}

fn c6WifiHeartbeat(passed: bool) noreturn {
    var beat: u32 = 0;
    while (true) {
        con.c6_wifi_puts("c6_wifi: heartbeat n=");
        con.c6_wifi_put_u32(beat);
        con.c6_wifi_puts(if (passed) " verdict=PASS\r\n" else " verdict=FAIL\r\n");
        beat +%= 1;
        _ = _tx_thread_sleep(k_c6_wifi_heartbeat_ms);
    }
}

fn c6WifiPhaseReady(out: *Ra8C6linkFwVersion) bool {
    const opened = c6WifiOpenLink();
    con.c6_wifi_puts("c6_wifi: link_open=");
    con.c6_wifi_puts(ra8_err_to_str(opened));
    con.c6_wifi_puts("\r\n");
    if (opened != k_ra8_ok) {
        con.c6_wifi_puts("c6_wifi: FAIL could not open the link\r\n");
        return false;
    }
    const ready = fw_c6link_await_ready(&s_c6_wifi_link, k_ra8_c6link_announce_transfers, out);
    con.c6_wifi_puts("c6_wifi: await_ready=");
    con.c6_wifi_puts(ra8_err_to_str(ready));
    con.c6_wifi_puts("\r\n");
    if (ready != k_ra8_ok) {
        c6WifiReportFault("await_ready", ready);
        con.c6_wifi_puts("c6_wifi: FAIL the coprocessor did not answer the readiness probe\r\n");
        return false;
    }
    return true;
}

fn c6WifiWorkerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    con.c6_wifi_puts("c6_wifi: port_init=");
    con.c6_wifi_puts(ra8_err_to_str(s_c6_wifi_init_err));
    con.c6_wifi_puts("\r\n");
    if (s_c6_wifi_init_err != k_ra8_ok) {
        con.c6_wifi_puts("c6_wifi: FAIL port init failed -- no transaction attempted\r\n");
        c6WifiHeartbeat(false);
    }
    ra8_delay_ms(k_c6_wifi_boot_wait_ms);
    var fw = Ra8C6linkFwVersion{};
    if (!c6WifiPhaseReady(&fw)) {
        c6WifiHeartbeat(false);
    }
    const identity = c6WifiPhaseIdentity(&fw);
    const station = identity and c6WifiPhaseStation();
    con.c6_wifi_puts("c6_wifi: events_seen=");
    con.c6_wifi_put_u32(s_c6_wifi_events);
    con.c6_wifi_puts("\r\n");
    if (station) {
        con.c6_wifi_puts("c6_wifi: PASS fw_c6link drove the coprocessor station up and read its address\r\n");
    } else {
        con.c6_wifi_puts("c6_wifi: FAIL station bring-up through fw_c6link did not complete\r\n");
    }
    ra8_esp_hosted_mem_dump("c6_wifi_link");
    c6WifiHeartbeat(station);
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    const cfg = Ra8EspHostedPortCfg{
        .pclk_hz = s_c6_wifi_pclka_hz,
        .sck_hz = con.k_c6_wifi_sck_hz,
        .edge_poll_ms = k_c6_wifi_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    s_c6_wifi_init_err = ra8_esp_hosted_port_init(&cfg);
    if (_txe_thread_create(
        &s_c6_wifi_worker,
        &s_c6_wifi_worker_name,
        c6WifiWorkerEntry,
        0,
        &s_c6_wifi_worker_stack,
        s_c6_wifi_worker_stack.len,
        k_c6_wifi_worker_prio,
        k_c6_wifi_worker_prio,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    ) != TX_SUCCESS) {
        con.c6_wifi_puts("c6_wifi: worker thread creation failed\r\n");
    }
}

pub fn main() void {
    c6WifiSetupOrHalt();
    ra8_isr_globals_enable();
    con.c6_wifi_print_banner(s_c6_wifi_cpuclk_hz, s_c6_wifi_pclka_hz);
    con.c6_wifi_puts("c6_wifi: entering ThreadX; port init runs from tx_application_define\r\n");
    _tx_initialize_kernel_enter();
    c6WifiPanicHalt();
}
