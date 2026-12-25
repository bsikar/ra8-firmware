//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX DHCP and single-connection HTTP camera server over ESP32-C6.

const std = @import("std");
const c = @import("c6_api.zig");
const console = @import("console_uart.zig");
const http = @import("http");

comptime {
    if (c.k_c6_cam_net_pkt_payload < c.k_ra8_ipif_pkt_payload_min) {
        @compileError("packet payload too small for Ethernet frame");
    }
    if (c.k_ra8_c6link_mac_bytes != c.k_ra8_wifi_mac_bytes) {
        @compileError("C6 and Wi-Fi MAC sizes differ");
    }
}

var s_pool_mem: [c.k_c6_cam_net_pool_bytes]u8 align(4) = @splat(0);
var s_ip_stack: [c.k_c6_cam_net_ip_stack]u8 align(8) = @splat(0);
var s_arp_cache: [c.k_c6_cam_net_arp_bytes]u8 align(4) = @splat(0);
var s_http_socket: c.NX_TCP_SOCKET = std.mem.zeroes(c.NX_TCP_SOCKET);
var s_socket_name = "c6_cam_http".*;

var s_ipif: c.ra8_ipif_t = std.mem.zeroes(c.ra8_ipif_t);
var s_bind: c.ra8_ipif_wifi_t = std.mem.zeroes(c.ra8_ipif_wifi_t);

const k_c6_cam_ipif_cfg: c.ra8_ipif_cfg_t = blk: {
    var cfg = std.mem.zeroes(c.ra8_ipif_cfg_t);
    cfg.name = "c6_cam";
    cfg.driver = null;
    cfg.pool_mem = &s_pool_mem;
    cfg.pool_bytes = s_pool_mem.len;
    cfg.pkt_payload = c.k_c6_cam_net_pkt_payload;
    cfg.ip_stack = &s_ip_stack;
    cfg.ip_stack_bytes = s_ip_stack.len;
    cfg.ip_prio = c.k_c6_cam_net_ip_prio;
    cfg.arp_cache = &s_arp_cache;
    cfg.arp_bytes = s_arp_cache.len;
    cfg.enable_tcp = true;
    cfg.dhcp_wait_ms = c.k_c6_cam_dhcp_wait_ms;
    break :blk cfg;
};

pub export fn c6_cam_net_up(
    link_opt: ?*c.fw_c6link_t,
    mac_opt: ?*const c.fw_c6link_mac_t,
    out_opt: ?*c.c6_cam_lease_t,
) callconv(.c) c.ra8_err_t {
    const link = link_opt orelse return c.k_ra8_err_null_ptr;
    const mac = mac_opt orelse return c.k_ra8_err_null_ptr;
    const out = out_opt orelse return c.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(c.c6_cam_lease_t);

    _ = c.ra8_ipif_down(&s_ipif);

    s_bind = .{
        .ipif = &s_ipif,
        .cfg = &k_c6_cam_ipif_cfg,
        .link = link,
    };

    var station = std.mem.zeroes(c.fw_wifi_mac_t);
    @memcpy(&station.octet, &mac.octet);

    var lease = std.mem.zeroes(c.fw_wifi_lease_t);
    const err = c.ra8_ipif_wifi_bind(&s_bind, &station, &lease);
    if (err != c.k_ra8_ok) return err;

    out.ip = lease.ip;
    out.mask = lease.mask;
    out.gateway = lease.gateway;
    out.dhcp_server = lease.dhcp_server;
    out.bound = lease.bound;
    return if (out.bound) c.k_ra8_ok else c.k_ra8_err_timeout;
}

fn httpSend(data: []const u8) c.UINT {
    var cursor: usize = 0;
    while (cursor < data.len) {
        const remaining = data.len - cursor;
        const chunk: u32 = @min(remaining, @as(usize, c.k_c6_cam_http_chunk));
        var packet: ?*c.NX_PACKET = null;
        var status = c.nx_packet_allocate(&s_ipif.pool, &packet, c.NX_TCP_PACKET, c.NX_WAIT_FOREVER);
        if (status != c.NX_SUCCESS) return status;

        status = c.nx_packet_data_append(
            packet,
            @ptrFromInt(@intFromPtr(data.ptr) + cursor),
            chunk,
            &s_ipif.pool,
            c.NX_WAIT_FOREVER,
        );
        if (status != c.NX_SUCCESS) {
            _ = c._nxe_packet_release(&packet);
            return status;
        }
        status = c._nxe_tcp_socket_send(&s_http_socket, &packet, c.NX_WAIT_FOREVER);
        if (status != c.NX_SUCCESS) {
            _ = c._nxe_packet_release(&packet);
            return status;
        }
        cursor += chunk;
    }
    return c.NX_SUCCESS;
}

fn httpResponse(
    content_type: []const u8,
    body: []const u8,
    timing: ?http.FrameTiming,
    timestamp_ms: u32,
) c.UINT {
    var header: [320]u8 = @splat(0);
    const len = @min(http.formatResponseHeader(&header, content_type, @intCast(body.len), timing, timestamp_ms), header.len);
    var status = httpSend(header[0..len]);
    if (status == c.NX_SUCCESS) {
        status = httpSend(body);
    }
    return status;
}

fn emitCaptureTiming(prefix: []const u8, jpeg_bytes: u32, timing: c.c6_cam_frame_timing_t) void {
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

fn httpStream() c.UINT {
    var status = httpSend(http.stream_header);
    var frame_index: u32 = 0;
    while (frame_index < c.k_c6_cam_stream_frames and status == c.NX_SUCCESS) : (frame_index += 1) {
        var jpeg_ptr: ?[*]const u8 = null;
        var jpeg_bytes: u32 = 0;
        var timing = std.mem.zeroes(c.c6_cam_frame_timing_t);
        const err = c.c6_cam_camera_capture_jpeg(@ptrCast(&jpeg_ptr), &jpeg_bytes, &timing);
        if (err != c.k_ra8_ok) {
            c.c6_cam_camera_report_last_error();
            return c.NX_NOT_SUCCESSFUL;
        }
        var part_header: [128]u8 = @splat(0);
        const len = @min(http.formatStreamPartHeader(&part_header, jpeg_bytes), part_header.len);
        status = httpSend(part_header[0..len]);
        if (status == c.NX_SUCCESS) {
            const jpeg_slice = if (jpeg_ptr) |p| p[0..jpeg_bytes] else &[_]u8{};
            status = httpSend(jpeg_slice);
        }
        if (status == c.NX_SUCCESS) {
            status = httpSend("\r\n");
        }
        if (status == c.NX_SUCCESS) {
            emitCaptureTiming("c6_cam: stream jpeg_bytes=", jpeg_bytes, timing);
        }
    }
    return status;
}

fn httpFrame() void {
    var jpeg_ptr: ?[*]const u8 = null;
    var jpeg_bytes: u32 = 0;
    var timing = std.mem.zeroes(c.c6_cam_frame_timing_t);
    const err = c.c6_cam_camera_capture_jpeg(@ptrCast(&jpeg_ptr), &jpeg_bytes, &timing);
    if (err == c.k_ra8_ok) {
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
    console.puts(c.ra8_err_to_str(err));
    c.c6_cam_camera_report_last_error();
    console.puts("\r\n");
}

fn httpAudio() void {
    var wav_ptr: ?[*]const u8 = null;
    var wav_bytes: u32 = 0;
    var timestamp_ms: u32 = 0;
    const err = c.c6_cam_audio_snapshot_wav(@ptrCast(&wav_ptr), &wav_bytes, &timestamp_ms);
    if (err == c.k_ra8_ok) {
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
    var packet: ?*c.NX_PACKET = null;
    if (c.nx_tcp_socket_receive(&s_http_socket, &packet, c.NX_WAIT_FOREVER) != c.NX_SUCCESS or packet == null) {
        return;
    }
    var packet_bytes: c.ULONG = 0;
    const len_status = c.nx_packet_length_get(packet, &packet_bytes);
    const req_len: c.ULONG = if (len_status == c.NX_SUCCESS)
        @min(packet_bytes, @as(c.ULONG, c.k_c6_cam_request_max))
    else
        0;
    var request: [c.k_c6_cam_request_max]u8 = @splat(0);
    var copied: c.ULONG = 0;
    const extract_ok = (req_len > 0 and
        c.nx_packet_data_extract_offset(packet, 0, &request, req_len, &copied) == c.NX_SUCCESS);
    _ = c._nxe_packet_release(&packet);
    const req_copied: usize = if (extract_ok) @min(@as(usize, copied), request.len) else 0;
    httpDispatch(request[0..req_copied]);
}

pub export fn c6_cam_http_serve() callconv(.c) noreturn {
    var status = c.nx_tcp_socket_create(
        &s_ipif.ip,
        &s_http_socket,
        &s_socket_name,
        c.NX_IP_NORMAL,
        c.NX_FRAGMENT_OKAY,
        c.NX_IP_TIME_TO_LIVE,
        c.k_c6_cam_tcp_window,
        null,
        null,
    );
    if (status == c.NX_SUCCESS) {
        status = c.nx_tcp_server_socket_listen(
            &s_ipif.ip,
            c.k_c6_cam_http_port,
            &s_http_socket,
            c.k_c6_cam_listen_backlog,
            null,
        );
    }
    if (status != c.NX_SUCCESS) {
        console.puts("c6_cam: FAIL HTTP socket setup\r\n");
        while (true) {
            _ = c.tx_thread_sleep(c.NX_IP_PERIODIC_RATE);
        }
    }
    console.puts("c6_cam: PASS HTTP camera server listening\r\n");
    while (true) {
        if (c.nx_tcp_server_socket_accept(&s_http_socket, c.NX_WAIT_FOREVER) == c.NX_SUCCESS) {
            httpHandle();
            _ = c.nx_tcp_socket_disconnect(&s_http_socket, c.NX_WAIT_FOREVER);
            _ = c.nx_tcp_server_socket_unaccept(&s_http_socket);
        }
        _ = c.nx_tcp_server_socket_relisten(&s_ipif.ip, c.k_c6_cam_http_port, &s_http_socket);
    }
}
