//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared C6 camera-stream application workflow (`c6_cam_app_run` and `tx_application_define`).

const std = @import("std");
const c = @import("c6_api.zig");
const np = @import("network_provision");
const fw_core = @import("fw_core");
const console = @import("console_uart.zig");

var s_cpuclk_hz: u32 = 0;
var s_pclka_hz: u32 = 0;
var s_port_err: c.ra8_err_t = c.k_ra8_err_not_initialized;
var s_worker: c.TX_THREAD = std.mem.zeroes(c.TX_THREAD);
var s_worker_name = "c6_cam_stream".*;
var s_worker_stack: [c.k_c6_cam_worker_stack]u8 align(8) = @splat(0);
var s_arena: [c.k_c6_cam_arena_bytes]u8 = @splat(0);
var s_link: c.fw_c6link_t = std.mem.zeroes(c.fw_c6link_t);
var s_events: u32 = 0;
var s_connected: u8 = 0;
var s_disconnected: u8 = 0;
var s_disconnect_reason: u16 = 0;

fn uartWriteWrapper(data: ?[*]const u8, length: usize) callconv(.c) u16 {
    return c.ra8_board_uart_console_write(data, length);
}

fn uartReadWrapper(data: ?[*]u8, capacity: usize, out_length: ?*usize) callconv(.c) u16 {
    return c.ra8_board_uart_console_read(data, capacity, out_length);
}

fn waitMsWrapper(delay_ms: u32) callconv(.c) void {
    c.ra8_delay_ms(delay_ms);
}

const s_provision_uart: np.Uart = .{
    .write = uartWriteWrapper,
    .read = uartReadWrapper,
    .wait_ms = waitMsWrapper,
};

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    var bringup_cfg = std.mem.zeroes(c.ra8_board_bringup_cfg_t);
    bringup_cfg.console_baud = c.k_c6_cam_uart_baud;
    var bringup_out = std.mem.zeroes(c.ra8_board_bringup_out_t);
    if (c.ra8_board_bringup(&bringup_cfg, &bringup_out) != c.k_ra8_ok or c.ra8_isr_init() != c.k_ra8_ok) {
        halt();
    }
    s_cpuclk_hz = bringup_out.cpuclk0_hz;
    s_pclka_hz = bringup_out.pclka_hz;
    console.puts("c6_cam: entering C6 handshake\r\n");
}

fn onEvent(ctx: ?*anyopaque, event_opt: ?*const c.fw_c6link_event_t) callconv(.c) void {
    _ = ctx;
    const event = event_opt orelse return;
    @atomicStore(u32, &s_events, @atomicLoad(u32, &s_events, .monotonic) + 1, .monotonic);
    if (event.kind == c.k_ra8_c6link_event_sta_connected) {
        @atomicStore(u8, &s_connected, 1, .monotonic);
    } else if (event.kind == c.k_ra8_c6link_event_sta_disconnected) {
        @atomicStore(u8, &s_disconnected, 1, .monotonic);
        @atomicStore(u16, &s_disconnect_reason, event.reason, .monotonic);
    }
}

fn reportFault(stage: [*:0]const u8, err: c.ra8_err_t) void {
    console.puts("c6_cam: FAIL ");
    console.puts(stage);
    console.puts(" err=");
    console.puts(c.ra8_err_to_str(err));
    console.puts("\r\n");
}

fn openLink() c.ra8_err_t {
    var cfg: c.fw_c6link_cfg_t = std.mem.zeroes(c.fw_c6link_cfg_t);
    const err = c.ra8_esp_hosted_c6link_bind(&cfg.transport);
    if (err != c.k_ra8_ok) return err;
    cfg.arena = &s_arena;
    cfg.arena_bytes = s_arena.len;
    cfg.event_cb = onEvent;
    cfg.rx_cb = c.nx_ether_driver_c6_rx;
    cfg.cb_ctx = null;
    return c.fw_c6link_open(&s_link, &cfg);
}

fn waitConnected() bool {
    for (0..c.k_c6_cam_assoc_polls) |_| {
        _ = c.fw_c6link_poll(&s_link, c.k_ra8_c6link_announce_transfers, null);
        if (@atomicLoad(u8, &s_connected, .monotonic) != 0) return true;
        if (@atomicLoad(u8, &s_disconnected, .monotonic) != 0) return false;
        _ = c.tx_thread_sleep(c.k_c6_cam_assoc_gap_ms);
    }
    return false;
}

fn prepareLink() bool {
    const err_open = openLink();
    console.puts("c6_cam: link_open=");
    console.puts(c.ra8_err_to_str(err_open));
    console.puts("\r\n");
    if (err_open != c.k_ra8_ok) return false;

    var version = std.mem.zeroes(c.fw_c6link_fw_version_t);
    const err_ready = c.fw_c6link_await_ready(&s_link, c.k_ra8_c6link_announce_transfers, &version);
    if (err_ready != c.k_ra8_ok) {
        reportFault("await_ready", err_ready);
        return false;
    }
    console.puts("c6_cam: coprocessor fw=");
    console.putU32(version.major);
    console.puts(".");
    console.putU32(version.minor);
    console.puts(".");
    console.putU32(version.patch);
    console.puts("\r\n");
    return true;
}

fn associate(mac: *c.fw_c6link_mac_t, credentials: *const np.Credentials) bool {
    var err = c.fw_c6link_wifi_start(&s_link);
    if (err != c.k_ra8_ok) {
        reportFault("wifi_start", err);
        return false;
    }
    err = c.fw_c6link_wifi_mac(&s_link, mac);
    if (err != c.k_ra8_ok) {
        reportFault("wifi_mac", err);
        return false;
    }
    var station: c.fw_c6link_sta_cfg_t = std.mem.zeroes(c.fw_c6link_sta_cfg_t);
    err = c.fw_c6link_sta_cfg_set(&station, @ptrCast(&credentials.ssid), @ptrCast(&credentials.psk));
    if (err != c.k_ra8_ok) {
        fw_core.secure.memzero(&station, @sizeOf(@TypeOf(station)));
        reportFault("sta_cfg_set", err);
        return false;
    }
    @atomicStore(u8, &s_connected, 0, .monotonic);
    @atomicStore(u8, &s_disconnected, 0, .monotonic);
    @atomicStore(u16, &s_disconnect_reason, 0, .monotonic);
    err = c.fw_c6link_wifi_join(&s_link, &station);
    fw_core.secure.memzero(&station, @sizeOf(@TypeOf(station)));
    if (err != c.k_ra8_ok) {
        reportFault("wifi_join", err);
        return false;
    }
    if (!waitConnected()) {
        console.puts("c6_cam: FAIL association reason=");
        console.putU32(@atomicLoad(u16, &s_disconnect_reason, .monotonic));
        console.puts(" events=");
        console.putU32(@atomicLoad(u32, &s_events, .monotonic));
        console.puts("\r\n");
        return false;
    }
    console.puts("c6_cam: associated events=");
    console.putU32(@atomicLoad(u32, &s_events, .monotonic));
    console.puts("\r\n");
    return true;
}

fn join(lease: *c.c6_cam_lease_t, credentials: *const np.Credentials) bool {
    var mac = std.mem.zeroes(c.fw_c6link_mac_t);
    if (!associate(&mac, credentials)) return false;
    const err = c.c6_cam_net_up(&s_link, &mac, lease);
    if (err != c.k_ra8_ok or !lease.bound) {
        console.puts("c6_cam: FAIL DHCP err=");
        console.puts(c.ra8_err_to_str(err));
        console.puts("\r\n");
        return false;
    }
    return true;
}

fn prepareCamera() bool {
    const cam_err = c.c6_cam_camera_init();
    if (cam_err != c.k_ra8_ok) {
        console.puts("c6_cam: FAIL camera init err=");
        console.puts(c.ra8_err_to_str(cam_err));
        c.c6_cam_camera_report_last_error();
        console.puts("\r\n");
        return false;
    }
    var jpeg: ?[*]const u8 = null;
    var jpeg_bytes: u32 = 0;
    var timing = std.mem.zeroes(c.c6_cam_frame_timing_t);
    const cap_err = c.c6_cam_camera_capture_jpeg(@ptrCast(&jpeg), &jpeg_bytes, &timing);
    if (cap_err != c.k_ra8_ok) {
        console.puts("c6_cam: FAIL camera selftest err=");
        console.puts(c.ra8_err_to_str(cap_err));
        c.c6_cam_camera_report_last_error();
        console.puts("\r\n");
        return false;
    }
    console.puts("c6_cam: camera selftest=PASS jpeg_bytes=");
    console.putU32(jpeg_bytes);
    console.puts(" capture_ms=");
    console.putU32(timing.capture_ms);
    console.puts("\r\n");
    console.puts("c6_cam: camera=PASS ");
    console.puts(c.c6_cam_camera_description());
    console.puts("\r\n");
    return true;
}

fn prepareMedia() bool {
    if (c.ra8_sdramc_init() != c.k_ra8_ok) {
        console.puts("c6_cam: FAIL SDRAM init\r\n");
        return false;
    }
    console.puts("c6_cam: sdram=PASS\r\n");
    const audio_err = c.c6_cam_audio_start();
    if (audio_err != c.k_ra8_ok) {
        console.puts("c6_cam: FAIL audio init err=");
        console.puts(c.ra8_err_to_str(audio_err));
        console.puts("\r\n");
        return false;
    }
    console.puts("c6_cam: audio=PASS mic=MIC1 fs=16000Hz pcm=20bit\r\n");
    return prepareCamera();
}

fn workerEntry(input: c.ULONG) callconv(.c) void {
    _ = input;
    if (s_port_err != c.k_ra8_ok) {
        console.puts("c6_cam: FAIL esp-hosted port init err=");
        console.puts(c.ra8_err_to_str(s_port_err));
        console.puts("\r\n");
        halt();
    }
    c.ra8_delay_ms(c.k_c6_cam_boot_wait_ms);
    var credentials: np.Credentials = .{};
    defer credentials.clear();

    const provisioned = np.receive(&s_provision_uart, np.timeout_ms_default, &credentials);
    if (provisioned != c.k_ra8_ok) {
        reportFault("runtime provisioning", provisioned);
        halt();
    }
    if (!prepareMedia()) halt();
    if (!prepareLink()) halt();

    var lease = std.mem.zeroes(c.c6_cam_lease_t);
    if (!join(&lease, &credentials)) halt();
    credentials.clear();

    console.puts("c6_cam: PASS Wi-Fi and DHCP ip=");
    console.putIp(lease.ip);
    console.puts("\r\n");
    console.puts("\r\nc6_cam: open http://");
    console.putIp(lease.ip);
    console.puts("/\r\n");
    c.c6_cam_http_serve();
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    const cfg: c.ra8_esp_hosted_port_cfg_t = .{
        .pclk_hz = s_pclka_hz,
        .sck_hz = c.k_c6_cam_sck_hz,
        .edge_poll_ms = c.k_c6_cam_edge_poll_ms,
        .sci_channel = c.k_ra8_board_pmod1_sci_channel,
    };
    s_port_err = c.ra8_esp_hosted_port_init(&cfg);
    if (c.tx_thread_create(
        &s_worker,
        &s_worker_name,
        workerEntry,
        0,
        &s_worker_stack,
        s_worker_stack.len,
        c.k_c6_cam_worker_prio,
        c.k_c6_cam_worker_prio,
        c.TX_NO_TIME_SLICE,
        c.TX_AUTO_START,
    ) != c.TX_SUCCESS) {
        console.puts("c6_cam: FAIL worker create\r\n");
    }
}

pub export fn c6_cam_app_run() callconv(.c) i32 {
    setupOrHalt();
    c.ra8_isr_globals_enable();
    console.puts("c6_cam: entering ThreadX\r\n");
    _ = c.tx_kernel_enter();
    halt();
}
