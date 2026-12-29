//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wi-Fi join + DHCP demo over ESP32-C6 SPI using the fw_wifi facade.

const tx_rt = @import("ra8_c6proto").tx_types;
const core_fw = @import("fw_core");
const net_prov = @import("network_provision");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const c6proto = @import("ra8_c6proto");
const fw_wifi = @import("fw_wifi");
const nt = @import("net_types");
const console = @import("wifi_hal_console.zig");
const core = @import("wifi_hal_core.zig");
const ip = @import("wifi_hal_ip.zig");

const TxThread = extern struct {
    words: [44]u32 = @splat(0),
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

const Ra8WifiC6linkCfg = extern struct {
    link: ?*anyopaque = null,
    transport: Ra8C6linkTransport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    rx_cb: ?*const anyopaque = null,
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

const ra8_ok: u16 = 0;
const not_initialized: u16 = 271;
const ra8_board_pmod1_sci_channel: u8 = 2;
const ra8_net_provision_timeout_ms: u32 = 30000;

const wifi_hal_uart_baud: u32 = 115200;
const wifi_hal_sck_hz: u32 = 5000000;
const wifi_hal_edge_poll_ms: u16 = 2;
const wifi_hal_boot_wait_ms: u32 = 200;
const wifi_hal_heartbeat_ms: u32 = 5000;
const wifi_hal_worker_stack: usize = 8192;
const wifi_hal_worker_prio: u32 = 8;
const wifi_hal_arena_bytes: usize = 4096;
const wifi_hal_scan_max: usize = 8;
const wifi_hal_assoc_polls: u32 = 200;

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
    core_fw.time.delayMs(ms);
}
fn ra8_esp_hosted_port_init(cfg: *const Ra8EspHostedPortCfg) u16 {
    return c6proto.esp_port.port.ra8_esp_hosted_port_init(@ptrCast(@alignCast(cfg)));
}
fn ra8_esp_hosted_c6link_bind(out: *Ra8C6linkTransport) u16 {
    return c6proto.esp_port.c6link.ra8_esp_hosted_c6link_bind(@ptrCast(@alignCast(out)));
}
fn fw_wifi_c6link_setup(self: *anyopaque, cfg: *const Ra8WifiC6linkCfg, out_wcfg: *core.Ra8WifiCfg) u16 {
    return fw_wifi.abi.fw_wifi_c6link_setup(self, cfg, out_wcfg);
}
fn ra8_net_provision_receive(uart: *const Ra8NetProvisionUart, timeout_ms: u32, out: *Ra8NetCredentials) u16 {
    return net_prov.ra8_net_provision_receive(@ptrCast(uart), timeout_ms, @ptrCast(out));
}
fn ra8_net_provision_clear(creds: *Ra8NetCredentials) void {
    net_prov.ra8_net_provision_clear(@ptrCast(creds));
}
const nx_ether_driver_c6_rx = nt.nx_ether_driver_c6_rx;

var cpuclk_hz: u32 = 0;
var pclka_hz_val: u32 = 0;
var init_err_val: u16 = not_initialized;
var worker = TxThread{};
var worker_name = "wifi_hal_join".*;
var worker_stack: [wifi_hal_worker_stack]u8 align(8) = @splat(0);
var arena_val: [wifi_hal_arena_bytes]u8 align(8) = @splat(0);
var link_val: [3392]u8 align(64) = @splat(0);
var c6: [36]u8 align(4) = @splat(0);
var wifi_val = core.Ra8Wifi{};
var scan_aps: [wifi_hal_scan_max]core.Ra8WifiAp = @splat(.{});

const provision_uart = Ra8NetProvisionUart{
    .write = provisionConsoleWrite,
    .read = provisionConsoleRead,
    .wait_ms = provisionDelayMs,
};

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg = board.bringup.Cfg{ .console_baud = wifi_hal_uart_baud };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ra8_ok) panicHalt();
    cpuclk_hz = bringup_out.cpuclk0_hz;
    pclka_hz_val = bringup_out.pclka_hz;
}

fn makeCfg(out: *core.Ra8WifiCfg) u16 {
    var bcfg = Ra8WifiC6linkCfg{
        .link = &link_val,
        .arena = &arena_val,
        .arena_bytes = arena_val.len,
        .rx_cb = &nx_ether_driver_c6_rx,
    };
    const bound = ra8_esp_hosted_c6link_bind(&bcfg.transport);
    if (bound != ra8_ok) return bound;
    const wired = fw_wifi_c6link_setup(&c6, &bcfg, out);
    if (wired != ra8_ok) return wired;
    out.ip_bind = ip.wifi_hal_ip_bind;
    out.ip_ctx = &link_val;
    return ra8_ok;
}

fn printLease(lease: *const core.Ra8WifiLease) void {
    console.wifi_hal_puts("wifi_hal: dhcp bound ip=");
    console.wifi_hal_put_ip(lease.ip);
    console.wifi_hal_puts(" mask=");
    console.wifi_hal_put_ip(lease.mask);
    console.wifi_hal_puts(" gw=");
    console.wifi_hal_put_ip(lease.gateway);
    console.wifi_hal_puts(" server=");
    console.wifi_hal_put_ip(lease.dhcp_server);
    console.wifi_hal_puts("\r\n");
}

fn report(res: *const core.WifiHalResult, joined: bool) bool {
    console.wifi_hal_puts("wifi_hal: init=");
    console.wifi_hal_puts(core_fw.err.toStr(res.init_err));
    console.wifi_hal_puts("\r\n");
    if (!res.init_ok) return false;
    if (!res.associated) {
        console.wifi_hal_puts("wifi_hal: FAIL association did not complete connect=");
        console.wifi_hal_puts(core_fw.err.toStr(res.connect_err));
        console.wifi_hal_puts("\r\n");
        return false;
    }
    console.wifi_hal_puts("wifi_hal: associated mac=");
    console.wifi_hal_put_mac(@ptrCast(&res.mac));
    console.wifi_hal_puts(" chan=");
    console.wifi_hal_put_u32(res.ap.channel);
    console.wifi_hal_puts("\r\n");
    if (!res.ip_bound) {
        console.wifi_hal_puts("wifi_hal: FAIL dhcp did not bind err=");
        console.wifi_hal_puts(core_fw.err.toStr(res.ip_err));
        console.wifi_hal_puts("\r\n");
        return false;
    }
    printLease(&res.lease);
    if (!joined) {
        console.wifi_hal_puts("wifi_hal: FAIL join_run failed with every stage reported ok\r\n");
    }
    return joined;
}

fn heartbeat(passed: bool) void {
    var beat: u32 = 0;
    while (true) {
        console.wifi_hal_puts("wifi_hal: heartbeat n=");
        console.wifi_hal_put_u32(beat);
        console.wifi_hal_puts(if (passed) " verdict=PASS\r\n" else " verdict=FAIL\r\n");
        beat +%= 1;
        _ = tx_rt._tx_thread_sleep(wifi_hal_heartbeat_ms);
    }
}

fn scanAndLog() void {
    var cfg = core.Ra8WifiCfg{};
    const made = makeCfg(&cfg);
    if (made != ra8_ok) {
        console.wifi_hal_puts("wifi_scan: FAIL transport setup err=");
        console.wifi_hal_puts(core_fw.err.toStr(made));
        console.wifi_hal_puts("\r\n");
        return;
    }
    const scfg = core.WifiHalScanCfg{
        .wifi_cfg = &cfg,
        .wifi = &wifi_val,
        .out_aps = &scan_aps,
        .max_aps = wifi_hal_scan_max,
    };
    var res = core.WifiHalScanResult{};
    if (!core.wifi_hal_scan_run(&scfg, &res)) {
        console.wifi_hal_puts("wifi_scan: FAIL init=");
        console.wifi_hal_puts(core_fw.err.toStr(res.init_err));
        console.wifi_hal_puts(" scan=");
        console.wifi_hal_puts(core_fw.err.toStr(res.scan_err));
        console.wifi_hal_puts("\r\n");
        return;
    }
    console.wifi_hal_puts("wifi_scan: aps=");
    console.wifi_hal_put_u32(res.count);
    console.wifi_hal_puts("\r\n");
    for (scan_aps[0..res.count]) |ap| {
        console.wifi_hal_puts("wifi_scan: ap ssid=");
        console.wifi_hal_put_text(&ap.ssid, ap.ssid_len);
        console.wifi_hal_puts(" channel=");
        console.wifi_hal_put_u32(ap.channel);
        console.wifi_hal_puts(" rssi=");
        console.wifi_hal_put_i32(ap.rssi);
        console.wifi_hal_puts(" authmode=");
        console.wifi_hal_put_i32(ap.authmode);
        console.wifi_hal_puts("\r\n");
    }
}

fn wifiHalRun(credentials: *const Ra8NetCredentials) bool {
    var cfg = core.Ra8WifiCfg{};
    const made = makeCfg(&cfg);
    if (made != ra8_ok) {
        console.wifi_hal_puts("wifi_hal: FAIL transport setup err=");
        console.wifi_hal_puts(core_fw.err.toStr(made));
        console.wifi_hal_puts("\r\n");
        return false;
    }
    const rcfg = core.WifiHalRunCfg{
        .wifi_cfg = &cfg,
        .wifi = &wifi_val,
        .ssid = @ptrCast(&credentials.ssid),
        .psk = if (credentials.psk[0] != 0) @ptrCast(&credentials.psk) else null,
        .poll_budget = wifi_hal_assoc_polls,
    };
    var res = core.WifiHalResult{};
    const joined = core.wifi_hal_join_run(&rcfg, &res);
    return report(&res, joined);
}

fn workerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    console.wifi_hal_puts("wifi_hal: port_init=");
    console.wifi_hal_puts(core_fw.err.toStr(init_err_val));
    console.wifi_hal_puts("\r\n");
    if (init_err_val != ra8_ok) {
        console.wifi_hal_puts("wifi_hal: FAIL port init failed -- no transaction attempted\r\n");
        heartbeat(false);
        return;
    }
    core_fw.time.delayMs(wifi_hal_boot_wait_ms);
    scanAndLog();
    var credentials = Ra8NetCredentials{};
    const provisioned = ra8_net_provision_receive(&provision_uart, ra8_net_provision_timeout_ms, &credentials);
    if (provisioned != ra8_ok) {
        console.wifi_hal_puts("wifi_hal: FAIL runtime provisioning err=");
        console.wifi_hal_puts(core_fw.err.toStr(provisioned));
        console.wifi_hal_puts("\r\n");
        ra8_net_provision_clear(&credentials);
        console.wifi_hal_puts(&core.wifi_hal_fail_line);
        heartbeat(false);
        return;
    }
    const ok = wifiHalRun(&credentials);
    ra8_net_provision_clear(&credentials);
    console.wifi_hal_puts(if (ok) &core.wifi_hal_pass_line else &core.wifi_hal_fail_line);
    heartbeat(ok);
}

fn txApplicationDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    const cfg = Ra8EspHostedPortCfg{
        .pclk_hz = pclka_hz_val,
        .sck_hz = wifi_hal_sck_hz,
        .edge_poll_ms = wifi_hal_edge_poll_ms,
        .sci_channel = ra8_board_pmod1_sci_channel,
    };
    init_err_val = ra8_esp_hosted_port_init(&cfg);
    if (tx_rt._txe_thread_create(@ptrCast(@alignCast(&worker)), &worker_name, @ptrCast(&workerEntry), 0, &worker_stack, worker_stack.len, wifi_hal_worker_prio, wifi_hal_worker_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
        console.wifi_hal_puts("wifi_hal: worker thread creation failed\r\n");
    }
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    console.wifi_hal_print_banner(cpuclk_hz, pclka_hz_val);
    console.wifi_hal_puts("wifi_hal: entering ThreadX; port init runs from tx_application_define\r\n");
    tx_rt.setAppDefine(&txApplicationDefine);
    tx_rt._tx_initialize_kernel_enter();
}
