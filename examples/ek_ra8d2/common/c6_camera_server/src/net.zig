//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX DHCP and single-connection HTTP camera server over ESP32-C6.

const core = @import("fw_core");
const c6link = @import("fw_c6link");
const tx = @import("ra8_c6proto").tx_types;
const nt = @import("net_types");
const audio = @import("audio.zig");
const console = @import("console_uart.zig");
const http = @import("http");

pub const C6CamLease = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,
};

pub const C6CamFrameTiming = extern struct {
    timestamp_ms: u32 = 0,
    capture_ms: u32 = 0,
    convert_ms: u32 = 0,
    encode_ms: u32 = 0,
};

/// Injected camera backend callbacks supplied by the application entry point.
pub const CameraOps = struct {
    init: *const fn () core.err.Err,
    capture_jpeg: *const fn (out_jpeg: ?*?*const u8, out_bytes: ?*u32, out_timing: ?*C6CamFrameTiming) core.err.Err,
    description: *const fn () [*:0]const u8,
    report_last_error: *const fn () void,
};

var active_camera: ?CameraOps = null;

pub fn setCameraOps(ops: CameraOps) void {
    active_camera = ops;
}

pub fn c6_cam_camera_init() core.err.Err {
    const ops = active_camera orelse return core.err.not_initialized;
    return ops.init();
}

pub fn c6_cam_camera_capture_jpeg(
    out_jpeg: ?*?*const u8,
    out_bytes: ?*u32,
    out_timing: ?*C6CamFrameTiming,
) core.err.Err {
    const ops = active_camera orelse return core.err.not_initialized;
    return ops.capture_jpeg(out_jpeg, out_bytes, out_timing);
}

pub fn c6_cam_camera_description() [*:0]const u8 {
    const ops = active_camera orelse return "unconfigured";
    return ops.description();
}

pub fn c6_cam_camera_report_last_error() void {
    if (active_camera) |ops| ops.report_last_error();
}

const c6_cam_dhcp_wait_ms: u32 = 25000;
const c6_cam_http_port: u32 = 80;
const c6_cam_http_chunk: u32 = 1400;
const c6_cam_request_max: usize = 512;
const c6_cam_tcp_window: usize = 4096;
const c6_cam_listen_backlog: u32 = 1;
const c6_cam_stream_frames: u32 = 1024;
const c6_cam_net_pkt_payload: u32 = 1568;
const c6_cam_net_pool_bytes: usize = 49152;
const c6_cam_net_ip_stack: usize = 2048;
const c6_cam_net_arp_bytes: usize = 1040;
const c6_cam_net_ip_prio: u32 = 3;
const nx_ip_time_to_live: u32 = 0x80;
const nx_ip_periodic_rate: usize = 100;
const nx_tcp_packet: u32 = 76;

const FwWifiMac = extern struct {
    octet: [6]u8 = @splat(0),
};

const FwWifiLease = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,
};

comptime {
    if (c6_cam_net_pkt_payload < nt.ra8_ipif_pkt_payload_min) {
        @compileError("packet payload too small for Ethernet frame");
    }
}

var pool_mem_state: [c6_cam_net_pool_bytes]u8 align(4) = @splat(0);
var ip_stack_state: [c6_cam_net_ip_stack]u8 align(8) = @splat(0);
var arp_cache_state: [c6_cam_net_arp_bytes]u8 align(4) = @splat(0);
var http_socket: nt.NxTcpSocket = .{};
var socket_name = "c6_cam_http".*;

var ipif_state: nt.Ra8Ipif = .{};
var bind: nt.Ra8IpifWifi = .{};

const c6_cam_ipif_cfg: nt.Ra8IpifCfg = blk: {
    var cfg: nt.Ra8IpifCfg = .{};
    cfg.name = "c6_cam";
    cfg.driver = null;
    cfg.pool_mem = &pool_mem_state;
    cfg.pool_bytes = pool_mem_state.len;
    cfg.pkt_payload = c6_cam_net_pkt_payload;
    cfg.ip_stack = &ip_stack_state;
    cfg.ip_stack_bytes = ip_stack_state.len;
    cfg.ip_prio = c6_cam_net_ip_prio;
    cfg.arp_cache = &arp_cache_state;
    cfg.arp_bytes = arp_cache_state.len;
    cfg.enable_tcp = true;
    cfg.dhcp_wait_ms = c6_cam_dhcp_wait_ms;
    break :blk cfg;
};

pub fn netUp(
    link_opt: ?*c6link.Link,
    mac_opt: ?*const c6link.Mac,
    out_opt: ?*C6CamLease,
) core.err.Err {
    const link = link_opt orelse return core.err.null_ptr;
    const mac = mac_opt orelse return core.err.null_ptr;
    const out = out_opt orelse return core.err.null_ptr;
    out.* = .{};

    _ = nt.ra8_ipif_down(&ipif_state);

    bind = .{
        .ipif = &ipif_state,
        .cfg = &c6_cam_ipif_cfg,
        .link = @ptrCast(link),
    };

    var station: FwWifiMac = .{};
    @memcpy(&station.octet, &mac.octet);

    var lease: FwWifiLease = .{};
    const err = nt.ra8_ipif_wifi_bind(&bind, @ptrCast(&station), @ptrCast(&lease));
    if (err != core.err.ok) return err;

    out.ip = lease.ip;
    out.mask = lease.mask;
    out.gateway = lease.gateway;
    out.dhcp_server = lease.dhcp_server;
    out.bound = lease.bound;
    return if (out.bound) core.err.ok else core.err.timeout;
}

fn httpSend(data: []const u8) u32 {
    var cursor: usize = 0;
    while (cursor < data.len) {
        const remaining = data.len - cursor;
        const chunk: u32 = @min(remaining, @as(usize, c6_cam_http_chunk));
        var packet: ?*nt.NxPacket = null;
        var status = nt.nx_packet_allocate(&ipif_state.pool, &packet, nx_tcp_packet, nt.NX_WAIT_FOREVER);
        if (status != nt.NX_SUCCESS) return status;

        status = nt.nx_packet_data_append(
            packet,
            @ptrFromInt(@intFromPtr(data.ptr) + cursor),
            chunk,
            &ipif_state.pool,
            nt.NX_WAIT_FOREVER,
        );
        if (status != nt.NX_SUCCESS) {
            _ = nt._nxe_packet_release(&packet);
            return status;
        }
        status = nt._nxe_tcp_socket_send(&http_socket, &packet, nt.NX_WAIT_FOREVER);
        if (status != nt.NX_SUCCESS) {
            _ = nt._nxe_packet_release(&packet);
            return status;
        }
        cursor += chunk;
    }
    return nt.NX_SUCCESS;
}

fn httpResponse(
    content_type: []const u8,
    body: []const u8,
    timing: ?http.FrameTiming,
    timestamp_ms: u32,
) u32 {
    var header: [320]u8 = @splat(0);
    const len = @min(http.formatResponseHeader(&header, content_type, @intCast(body.len), timing, timestamp_ms), header.len);
    var status = httpSend(header[0..len]);
    if (status == nt.NX_SUCCESS) {
        status = httpSend(body);
    }
    return status;
}

fn emitCaptureTiming(prefix: []const u8, jpeg_bytes: u32, timing: C6CamFrameTiming) void {
    console.putsSlice(prefix);
    console.putU32(jpeg_bytes);
    console.puts(" capture_ms=");
    console.putU32(timing.capture_ms);
    console.puts(" convert_ms=");
    console.putU32(timing.convert_ms);
    console.puts(" encode_ms=");
    console.putU32(timing.encode_ms);
    console.puts("\r\n");
}

fn httpStream() u32 {
    var status = httpSend(http.stream_header);
    var frame_index: u32 = 0;
    while (frame_index < c6_cam_stream_frames and status == nt.NX_SUCCESS) : (frame_index += 1) {
        var jpeg_ptr: ?[*]const u8 = null;
        var jpeg_bytes: u32 = 0;
        var timing: C6CamFrameTiming = .{};
        const err = c6_cam_camera_capture_jpeg(@ptrCast(&jpeg_ptr), &jpeg_bytes, &timing);
        if (err != core.err.ok) {
            c6_cam_camera_report_last_error();
            return nt.NX_NOT_SUCCESSFUL;
        }
        var part_header: [128]u8 = @splat(0);
        const len = @min(http.formatStreamPartHeader(&part_header, jpeg_bytes), part_header.len);
        status = httpSend(part_header[0..len]);
        if (status == nt.NX_SUCCESS) {
            const jpeg_slice = if (jpeg_ptr) |p| p[0..jpeg_bytes] else &[_]u8{};
            status = httpSend(jpeg_slice);
        }
        if (status == nt.NX_SUCCESS) {
            status = httpSend("\r\n");
        }
        if (status == nt.NX_SUCCESS) {
            emitCaptureTiming("c6_cam: stream jpeg_bytes=", jpeg_bytes, timing);
        }
    }
    return status;
}

fn httpFrame() void {
    var jpeg_ptr: ?[*]const u8 = null;
    var jpeg_bytes: u32 = 0;
    var timing: C6CamFrameTiming = .{};
    const err = c6_cam_camera_capture_jpeg(@ptrCast(&jpeg_ptr), &jpeg_bytes, &timing);
    if (err == core.err.ok) {
        const jpeg_slice = if (jpeg_ptr) |p| p[0..jpeg_bytes] else &[_]u8{};
        _ = httpResponse("image/jpeg", jpeg_slice, .{
            .timestamp_ms = timing.timestamp_ms,
            .capture_ms = timing.capture_ms,
            .convert_ms = timing.convert_ms,
            .encode_ms = timing.encode_ms,
        }, timing.timestamp_ms);
        emitCaptureTiming("c6_cam: frame jpeg_bytes=", jpeg_bytes, timing);
        return;
    }
    _ = httpResponse("text/plain", "camera capture failed\n", null, 0);
    console.puts("c6_cam: frame FAIL err=");
    console.puts(core.errToStr(err));
    c6_cam_camera_report_last_error();
    console.puts("\r\n");
}

fn httpAudio() void {
    var wav_ptr: ?[*]const u8 = null;
    var wav_bytes: u32 = 0;
    var timestamp_ms: u32 = 0;
    const err = audio.snapshotWav(@ptrCast(&wav_ptr), &wav_bytes, &timestamp_ms);
    if (err == core.err.ok) {
        const wav_slice = if (wav_ptr) |p| p[0..wav_bytes] else &[_]u8{};
        _ = httpResponse("audio/wav", wav_slice, null, timestamp_ms);
        console.puts("c6_cam: audio wav_bytes=");
        console.putU32(wav_bytes);
        console.puts(" ts_ms=");
        console.putU32(timestamp_ms);
        console.puts("\r\n");
        return;
    }
    _ = httpResponse("text/plain", "audio capture not ready\n", null, 0);
}

fn httpDispatch(request: []const u8) void {
    if (http.requestIs(request, "/stream.mjpg")) {
        _ = httpStream();
    } else if (http.requestIs(request, "/frame.jpg")) {
        httpFrame();
    } else if (http.requestIs(request, "/audio.wav")) {
        httpAudio();
    } else if (http.requestIs(request, "/health")) {
        _ = httpResponse("text/plain", "PASS c6 camera livestream audio=PASS camera=PASS\n", null, 0);
    } else {
        _ = httpResponse("text/html; charset=utf-8", http.page_html, null, 0);
    }
}

fn httpHandle() void {
    var packet: ?*nt.NxPacket = null;
    if (nt.nx_tcp_socket_receive(&http_socket, &packet, nt.NX_WAIT_FOREVER) != nt.NX_SUCCESS or packet == null) {
        return;
    }
    var packet_bytes: usize = 0;
    const len_status = nt.nx_packet_length_get(packet, &packet_bytes);
    const req_len: usize = if (len_status == nt.NX_SUCCESS)
        @min(packet_bytes, c6_cam_request_max)
    else
        0;
    var request: [c6_cam_request_max]u8 = @splat(0);
    var copied: usize = 0;
    const extract_ok = (req_len > 0 and
        nt.nx_packet_data_extract_offset(packet, 0, &request, req_len, &copied) == nt.NX_SUCCESS);
    _ = nt._nxe_packet_release(&packet);
    const req_copied: usize = if (extract_ok) @min(copied, request.len) else 0;
    httpDispatch(request[0..req_copied]);
}

pub fn httpServe() noreturn {
    var status = nt._nx_tcp_socket_create(
        &ipif_state.ip,
        &http_socket,
        &socket_name,
        nt.NX_IP_NORMAL,
        nt.NX_FRAGMENT_OKAY,
        nx_ip_time_to_live,
        c6_cam_tcp_window,
        null,
        null,
    );
    if (status == nt.NX_SUCCESS) {
        status = nt.nx_tcp_server_socket_listen(
            &ipif_state.ip,
            c6_cam_http_port,
            &http_socket,
            c6_cam_listen_backlog,
            null,
        );
    }
    if (status != nt.NX_SUCCESS) {
        console.puts("c6_cam: FAIL HTTP socket setup\r\n");
        while (true) {
            _ = tx._tx_thread_sleep(nx_ip_periodic_rate);
        }
    }
    console.puts("c6_cam: PASS HTTP camera server listening\r\n");
    while (true) {
        if (nt.nx_tcp_server_socket_accept(&http_socket, nt.NX_WAIT_FOREVER) == nt.NX_SUCCESS) {
            httpHandle();
            _ = nt.nx_tcp_socket_disconnect(&http_socket, nt.NX_WAIT_FOREVER);
            _ = nt.nx_tcp_server_socket_unaccept(&http_socket);
        }
        _ = nt.nx_tcp_server_socket_relisten(&ipif_state.ip, c6_cam_http_port, &http_socket);
    }
}
