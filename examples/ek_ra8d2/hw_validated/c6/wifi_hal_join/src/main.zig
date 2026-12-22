//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wi-Fi join + DHCP demo over ESP32-C6 SPI using the fw_wifi facade.

const console = @import("wifi_hal_console.zig");
const core = @import("wifi_hal_core.zig");
const ip = @import("wifi_hal_ip.zig");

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

const k_ra8_ok: u16 = 0;
const k_ra8_err_not_initialized: u16 = 271;
const k_ra8_board_pmod1_sci_channel: u8 = 2;
const k_ra8_net_provision_timeout_ms: u32 = 30000;

const k_wifi_hal_uart_baud: u32 = 115200;
const k_wifi_hal_sck_hz: u32 = 5000000;
const k_wifi_hal_edge_poll_ms: u16 = 2;
const k_wifi_hal_boot_wait_ms: u32 = 200;
const k_wifi_hal_heartbeat_ms: u32 = 5000;
const k_wifi_hal_worker_stack: usize = 8192;
const k_wifi_hal_worker_prio: u32 = 8;
const k_wifi_hal_arena_bytes: usize = 4096;
const k_wifi_hal_scan_max: usize = 8;
const k_wifi_hal_assoc_polls: u32 = 200;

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
extern fn ra8_board_uart_console_read(data: ?[*]u8, max_len: usize, out_len: ?*usize) callconv(.c) u32;

fn provisionConsoleRead(data: [*]u8, max_len: usize, out_len: *usize) callconv(.c) u16 {
    const err = ra8_board_uart_console_read(data, max_len, out_len);
    if (err == 0) return 0;
    return if (err <= 0xFFFF) @intCast(err) else 0xFFFF;
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_err_to_str(err: u16) callconv(.c) [*:0]const u8;
extern fn ra8_esp_hosted_port_init(cfg: *const Ra8EspHostedPortCfg) callconv(.c) u16;
extern fn ra8_esp_hosted_c6link_bind(out: *Ra8C6linkTransport) callconv(.c) u16;
extern fn fw_wifi_c6link_setup(self: *anyopaque, cfg: *const Ra8WifiC6linkCfg, out_wcfg: *core.Ra8WifiCfg) callconv(.c) u16;
extern fn ra8_net_provision_receive(uart: *const Ra8NetProvisionUart, timeout_ms: u32, out: *Ra8NetCredentials) callconv(.c) u16;
extern fn ra8_net_provision_clear(creds: *Ra8NetCredentials) callconv(.c) void;
extern fn nx_ether_driver_c6_rx(_: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void;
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
var s_worker = TxThread{};
var s_worker_name = "wifi_hal_join".*;
var s_worker_stack: [k_wifi_hal_worker_stack]u8 align(8) = @splat(0);
var s_arena: [k_wifi_hal_arena_bytes]u8 align(8) = @splat(0);
var s_link: [3392]u8 align(64) = @splat(0);
var s_c6: [36]u8 align(4) = @splat(0);
var s_wifi = core.Ra8Wifi{};
var s_scan_aps: [k_wifi_hal_scan_max]core.Ra8WifiAp = @splat(.{});

const s_provision_uart = Ra8NetProvisionUart{
    .write = ra8_board_uart_console_write,
    .read = provisionConsoleRead,
    .wait_ms = ra8_delay_ms,
};

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .console_baud = k_wifi_hal_uart_baud };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    s_cpuclk_hz = bringup_out.cpuclk0_hz;
    s_pclka_hz = bringup_out.pclka_hz;
}

fn makeCfg(out: *core.Ra8WifiCfg) u16 {
    var bcfg = Ra8WifiC6linkCfg{
        .link = &s_link,
        .arena = &s_arena,
        .arena_bytes = s_arena.len,
        .rx_cb = &nx_ether_driver_c6_rx,
    };
    const bound = ra8_esp_hosted_c6link_bind(&bcfg.transport);
    if (bound != k_ra8_ok) return bound;
    const wired = fw_wifi_c6link_setup(&s_c6, &bcfg, out);
    if (wired != k_ra8_ok) return wired;
    out.ip_bind = ip.wifi_hal_ip_bind;
    out.ip_ctx = &s_link;
    return k_ra8_ok;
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
    console.wifi_hal_puts(ra8_err_to_str(res.init_err));
    console.wifi_hal_puts("\r\n");
    if (!res.init_ok) return false;
    if (!res.associated) {
        console.wifi_hal_puts("wifi_hal: FAIL association did not complete connect=");
        console.wifi_hal_puts(ra8_err_to_str(res.connect_err));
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
        console.wifi_hal_puts(ra8_err_to_str(res.ip_err));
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
        _ = _tx_thread_sleep(k_wifi_hal_heartbeat_ms);
    }
}

fn scanAndLog() void {
    var cfg = core.Ra8WifiCfg{};
    const made = makeCfg(&cfg);
    if (made != k_ra8_ok) {
        console.wifi_hal_puts("wifi_scan: FAIL transport setup err=");
        console.wifi_hal_puts(ra8_err_to_str(made));
        console.wifi_hal_puts("\r\n");
        return;
    }
    const scfg = core.WifiHalScanCfg{
        .wifi_cfg = &cfg,
        .wifi = &s_wifi,
        .out_aps = &s_scan_aps,
        .max_aps = k_wifi_hal_scan_max,
    };
    var res = core.WifiHalScanResult{};
    if (!core.wifi_hal_scan_run(&scfg, &res)) {
        console.wifi_hal_puts("wifi_scan: FAIL init=");
        console.wifi_hal_puts(ra8_err_to_str(res.init_err));
        console.wifi_hal_puts(" scan=");
        console.wifi_hal_puts(ra8_err_to_str(res.scan_err));
        console.wifi_hal_puts("\r\n");
        return;
    }
    console.wifi_hal_puts("wifi_scan: aps=");
    console.wifi_hal_put_u32(res.count);
    console.wifi_hal_puts("\r\n");
    for (s_scan_aps[0..res.count]) |ap| {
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
    if (made != k_ra8_ok) {
        console.wifi_hal_puts("wifi_hal: FAIL transport setup err=");
        console.wifi_hal_puts(ra8_err_to_str(made));
        console.wifi_hal_puts("\r\n");
        return false;
    }
    const rcfg = core.WifiHalRunCfg{
        .wifi_cfg = &cfg,
        .wifi = &s_wifi,
        .ssid = @ptrCast(&credentials.ssid),
        .psk = if (credentials.psk[0] != 0) @ptrCast(&credentials.psk) else null,
        .poll_budget = k_wifi_hal_assoc_polls,
    };
    var res = core.WifiHalResult{};
    const joined = core.wifi_hal_join_run(&rcfg, &res);
    return report(&res, joined);
}

fn workerEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    console.wifi_hal_puts("wifi_hal: port_init=");
    console.wifi_hal_puts(ra8_err_to_str(s_init_err));
    console.wifi_hal_puts("\r\n");
    if (s_init_err != k_ra8_ok) {
        console.wifi_hal_puts("wifi_hal: FAIL port init failed -- no transaction attempted\r\n");
        heartbeat(false);
        return;
    }
    ra8_delay_ms(k_wifi_hal_boot_wait_ms);
    scanAndLog();
    var credentials = Ra8NetCredentials{};
    const provisioned = ra8_net_provision_receive(&s_provision_uart, k_ra8_net_provision_timeout_ms, &credentials);
    if (provisioned != k_ra8_ok) {
        console.wifi_hal_puts("wifi_hal: FAIL runtime provisioning err=");
        console.wifi_hal_puts(ra8_err_to_str(provisioned));
        console.wifi_hal_puts("\r\n");
        ra8_net_provision_clear(&credentials);
        console.wifi_hal_puts(&core.k_wifi_hal_fail_line);
        heartbeat(false);
        return;
    }
    const ok = wifiHalRun(&credentials);
    ra8_net_provision_clear(&credentials);
    console.wifi_hal_puts(if (ok) &core.k_wifi_hal_pass_line else &core.k_wifi_hal_fail_line);
    heartbeat(ok);
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    const cfg = Ra8EspHostedPortCfg{
        .pclk_hz = s_pclka_hz,
        .sck_hz = k_wifi_hal_sck_hz,
        .edge_poll_ms = k_wifi_hal_edge_poll_ms,
        .sci_channel = k_ra8_board_pmod1_sci_channel,
    };
    s_init_err = ra8_esp_hosted_port_init(&cfg);
    if (_txe_thread_create(&s_worker, &s_worker_name, workerEntry, 0, &s_worker_stack, s_worker_stack.len, k_wifi_hal_worker_prio, k_wifi_hal_worker_prio, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
        console.wifi_hal_puts("wifi_hal: worker thread creation failed\r\n");
    }
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    console.wifi_hal_print_banner(s_cpuclk_hz, s_pclka_hz);
    console.wifi_hal_puts("wifi_hal: entering ThreadX; port init runs from tx_application_define\r\n");
    _tx_initialize_kernel_enter();
}
