//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared C6 camera-stream application workflow (`c6_cam_app_run` and `tx_application_define`).

const fw_core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const c6proto = @import("ra8_c6proto");
const c6link = @import("fw_c6link");
const nt = @import("net_types");
const np = @import("network_provision");
const audio = @import("audio.zig");
const console = @import("console_uart.zig");
const net = @import("net.zig");

const tx = c6proto.tx_types;
const Ra8Err = fw_core.err.Err;

const c6_cam_uart_baud: u32 = 115200;
const c6_cam_sck_hz: u32 = 10000000;
const c6_cam_edge_poll_ms: u16 = 2;
const c6_cam_boot_wait_ms: u32 = 200;
const c6_cam_assoc_polls: usize = 200;
const c6_cam_assoc_gap_ms: usize = 50;
const c6_cam_worker_stack: usize = 12288;
const c6_cam_worker_prio: u32 = 8;
const c6_cam_arena_bytes: usize = 4096;
const ra8_c6link_announce_transfers: u16 = 8;
const ra8_c6link_event_sta_connected: u8 = 1;
const ra8_c6link_event_sta_disconnected: u8 = 2;

const Ra8EspHostedPortCfg = extern struct {
    pclk_hz: u32 = 0,
    sck_hz: u32 = 0,
    edge_poll_ms: u16 = 0,
    sci_channel: u8 = 0,
};

var cpuclk_hz: u32 = 0;
var pclka_hz_state: u32 = 0;
var port_err: Ra8Err = fw_core.err.not_initialized;
var worker: tx.TxThread = .{};
var worker_name = "c6_cam_stream".*;
var worker_stack: [c6_cam_worker_stack]u8 align(8) = @splat(0);
var arena_state: [c6_cam_arena_bytes]u8 = @splat(0);
var link: c6link.Link = .{};
var events: u32 = 0;
var connected: bool = false;
var disconnected: bool = false;
var disconnect_reason: u16 = 0;

fn uartWriteWrapper(data: ?[*]const u8, length: usize) callconv(.c) u16 {
    return board.abi.ra8_board_uart_console_write(data, length);
}

fn uartReadWrapper(data: ?[*]u8, capacity: usize, out_length: ?*usize) callconv(.c) u16 {
    return board.abi.ra8_board_uart_console_read(data, capacity, out_length);
}

fn waitMsWrapper(delay_ms: u32) callconv(.c) void {
    fw_core.time.delayMs(delay_ms);
}

const provision_uart: np.Uart = .{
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
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = c6_cam_uart_baud,
        .leds_mask = 0,
        .enable_interrupts = false,
    };
    var bringup_out: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bringup_cfg, &bringup_out) != fw_core.err.ok or hal.isr.init() != fw_core.err.ok) {
        halt();
    }
    cpuclk_hz = bringup_out.cpuclk0_hz;
    pclka_hz_state = bringup_out.pclka_hz;
    console.puts("c6_cam: entering C6 handshake\r\n");
}

fn onEvent(ctx: ?*anyopaque, event_opt: ?*const c6link.Event) callconv(.c) void {
    _ = ctx;
    const event = event_opt orelse return;
    _ = @atomicRmw(u32, &events, .Add, 1, .monotonic);
    if (event.kind == ra8_c6link_event_sta_connected) {
        @atomicStore(bool, &connected, true, .monotonic);
    } else if (event.kind == ra8_c6link_event_sta_disconnected) {
        @atomicStore(bool, &disconnected, true, .monotonic);
        @atomicStore(u16, &disconnect_reason, event.reason, .monotonic);
    }
}

fn reportFault(stage: [:0]const u8, err: Ra8Err) void {
    console.puts("c6_cam: FAIL ");
    console.puts(stage.ptr);
    console.puts(" err=");
    console.puts(fw_core.errToStr(err));
    console.puts("\r\n");
}

fn openLink() Ra8Err {
    var cfg: c6link.Cfg = .{};
    const err = c6proto.esp_port.c6link.ra8_esp_hosted_c6link_bind(@ptrCast(@alignCast(&cfg.transport)));
    if (err != fw_core.err.ok) return err;
    cfg.arena = &arena_state;
    cfg.arena_bytes = arena_state.len;
    cfg.event_cb = onEvent;
    cfg.rx_cb = nt.nx_ether_driver_c6_rx;
    cfg.cb_ctx = null;
    return c6link.abi.fw_c6link_open(&link, &cfg);
}

fn waitConnected() bool {
    for (0..c6_cam_assoc_polls) |_| {
        _ = c6link.abi.fw_c6link_poll(&link, ra8_c6link_announce_transfers, null);
        if (@atomicLoad(bool, &connected, .monotonic)) return true;
        if (@atomicLoad(bool, &disconnected, .monotonic)) return false;
        _ = tx._tx_thread_sleep(c6_cam_assoc_gap_ms);
    }
    return false;
}

fn prepareLink() bool {
    const err_open = openLink();
    console.puts("c6_cam: link_open=");
    console.puts(fw_core.errToStr(err_open));
    console.puts("\r\n");
    if (err_open != fw_core.err.ok) return false;

    var version: c6link.FwVersion = .{};
    const err_ready = c6link.abi.fw_c6link_await_ready(&link, ra8_c6link_announce_transfers, &version);
    if (err_ready != fw_core.err.ok) {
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

fn associate(mac: *c6link.Mac, credentials: *const np.Credentials) bool {
    var err = c6link.abi.fw_c6link_wifi_start(&link);
    if (err != fw_core.err.ok) {
        reportFault("wifi_start", err);
        return false;
    }
    err = c6link.abi.fw_c6link_wifi_mac(&link, mac);
    if (err != fw_core.err.ok) {
        reportFault("wifi_mac", err);
        return false;
    }
    var station: c6link.rpc_types.StaCfg = .{};
    err = c6link.abi.fw_c6link_sta_cfg_set(&station, @ptrCast(&credentials.ssid), @ptrCast(&credentials.psk));
    if (err != fw_core.err.ok) {
        fw_core.secure.memzero(&station, @sizeOf(@TypeOf(station)));
        reportFault("sta_cfg_set", err);
        return false;
    }
    @atomicStore(bool, &connected, false, .monotonic);
    @atomicStore(bool, &disconnected, false, .monotonic);
    @atomicStore(u16, &disconnect_reason, 0, .monotonic);
    err = c6link.abi.fw_c6link_wifi_join(&link, &station);
    fw_core.secure.memzero(&station, @sizeOf(@TypeOf(station)));
    if (err != fw_core.err.ok) {
        reportFault("wifi_join", err);
        return false;
    }
    if (!waitConnected()) {
        console.puts("c6_cam: FAIL association reason=");
        console.putU32(@atomicLoad(u16, &disconnect_reason, .monotonic));
        console.puts(" events=");
        console.putU32(@atomicLoad(u32, &events, .monotonic));
        console.puts("\r\n");
        return false;
    }
    console.puts("c6_cam: associated events=");
    console.putU32(@atomicLoad(u32, &events, .monotonic));
    console.puts("\r\n");
    return true;
}

fn join(lease: *net.C6CamLease, credentials: *const np.Credentials) bool {
    var mac: c6link.Mac = .{};
    if (!associate(&mac, credentials)) return false;
    const err = net.netUp(&link, &mac, lease);
    if (err != fw_core.err.ok or !lease.bound) {
        console.puts("c6_cam: FAIL DHCP err=");
        console.puts(fw_core.errToStr(err));
        console.puts("\r\n");
        return false;
    }
    return true;
}

fn prepareCamera() bool {
    const cam_err = net.c6_cam_camera_init();
    if (cam_err != fw_core.err.ok) {
        console.puts("c6_cam: FAIL camera init err=");
        console.puts(fw_core.errToStr(cam_err));
        net.c6_cam_camera_report_last_error();
        console.puts("\r\n");
        return false;
    }
    var jpeg: ?[*]const u8 = null;
    var jpeg_bytes: u32 = 0;
    var timing: net.C6CamFrameTiming = .{};
    const cap_err = net.c6_cam_camera_capture_jpeg(@ptrCast(&jpeg), &jpeg_bytes, &timing);
    if (cap_err != fw_core.err.ok) {
        console.puts("c6_cam: FAIL camera selftest err=");
        console.puts(fw_core.errToStr(cap_err));
        net.c6_cam_camera_report_last_error();
        console.puts("\r\n");
        return false;
    }
    console.puts("c6_cam: camera selftest=PASS jpeg_bytes=");
    console.putU32(jpeg_bytes);
    console.puts(" capture_ms=");
    console.putU32(timing.capture_ms);
    console.puts("\r\n");
    console.puts("c6_cam: camera=PASS ");
    console.puts(net.c6_cam_camera_description());
    console.puts("\r\n");
    return true;
}

fn prepareMedia() bool {
    if (hal.abi.ra8_sdramc_init() != fw_core.err.ok) {
        console.puts("c6_cam: FAIL SDRAM init\r\n");
        return false;
    }
    console.puts("c6_cam: sdram=PASS\r\n");
    const audio_err = audio.start();
    if (audio_err != fw_core.err.ok) {
        console.puts("c6_cam: FAIL audio init err=");
        console.puts(fw_core.errToStr(audio_err));
        console.puts("\r\n");
        return false;
    }
    console.puts("c6_cam: audio=PASS mic=MIC1 fs=16000Hz pcm=20bit\r\n");
    return prepareCamera();
}

fn workerEntry(input: usize) callconv(.c) void {
    _ = input;
    if (port_err != fw_core.err.ok) {
        console.puts("c6_cam: FAIL esp-hosted port init err=");
        console.puts(fw_core.errToStr(port_err));
        console.puts("\r\n");
        halt();
    }
    fw_core.time.delayMs(c6_cam_boot_wait_ms);
    var credentials: np.Credentials = .{};
    defer credentials.clear();

    const provisioned = np.receive(&provision_uart, np.timeout_ms_default, &credentials);
    if (provisioned != fw_core.err.ok) {
        reportFault("runtime provisioning", provisioned);
        halt();
    }
    if (!prepareMedia()) halt();
    if (!prepareLink()) halt();

    var lease: net.C6CamLease = .{};
    if (!join(&lease, &credentials)) halt();
    credentials.clear();

    console.puts("c6_cam: PASS Wi-Fi and DHCP ip=");
    console.putIp(lease.ip);
    console.puts("\r\n");
    console.puts("\r\nc6_cam: open http://");
    console.putIp(lease.ip);
    console.puts("/\r\n");
    net.httpServe();
}

fn txApplicationDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    const cfg: Ra8EspHostedPortCfg = .{
        .pclk_hz = pclka_hz_state,
        .sck_hz = c6_cam_sck_hz,
        .edge_poll_ms = c6_cam_edge_poll_ms,
        .sci_channel = board.pmod1_sci_channel,
    };
    port_err = c6proto.esp_port.port.ra8_esp_hosted_port_init(@ptrCast(@alignCast(&cfg)));
    if (tx._tx_thread_create(
        &worker,
        &worker_name,
        workerEntry,
        0,
        &worker_stack,
        worker_stack.len,
        c6_cam_worker_prio,
        c6_cam_worker_prio,
        tx.TX_NO_TIME_SLICE,
        tx.TX_AUTO_START,
    ) != tx.TX_SUCCESS) {
        console.puts("c6_cam: FAIL worker create\r\n");
    }
}

pub fn run(ops: net.CameraOps) i32 {
    net.setCameraOps(ops);
    setupOrHalt();
    hal.isr.enableGlobals();
    console.puts("c6_cam: entering ThreadX\r\n");
    tx.setAppDefine(&txApplicationDefine);
    _ = tx._tx_initialize_kernel_enter();
    halt();
}
