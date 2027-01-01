//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TLS client over `fw_tls` + `ra8_net_pal` (`ra8_tcpip` transport) on EK-RA8D2.

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const tls = @import("fw_tls");
const net_types = @import("net_types");
const tx_rt = net_types.tx;

const Ra8Err = u16;
const ok: Ra8Err = 0;
const invalid_arg: Ra8Err = 259;
const not_supported: Ra8Err = 0x107;
const timeout: Ra8Err = 264;
const would_block: Ra8Err = 267;
const comm_error: Ra8Err = 1025;

const PsaStatus = i32;
const psa_success: PsaStatus = 0;
const psa_error_invalid_argument: PsaStatus = -135;
const psa_error_hardware_failure: PsaStatus = -147;

const ra8_tls_cipher_name_cap: usize = 48;

const demo_baud: u32 = 115200;
const demo_thread_stack: usize = 16384;
const demo_ip_thread_pri: u32 = 1;
const demo_app_thread_pri: u32 = 8;
const demo_packet_size: u32 = 1568;
const demo_pool_bytes: usize = 32768;
const demo_byte_pool_size: usize = 65536;
const demo_ip_stack: usize = 4096;
const demo_arp_cache: usize = 1024;
const demo_tls_port: u32 = 4433;
const demo_recv_window: u32 = 4096;
const demo_socket_ttl: u32 = 64;
const demo_recv_timeout: u32 = 200;
const demo_connect_ticks: u32 = 3000;
const demo_handshake_max: u32 = 20000;
const demo_io_max: u32 = 4000;
const demo_record_cap: usize = 64;
const demo_mtu: u16 = 128;
const demo_verify_unset: u32 = 0xFFFFFFFF;

const nx_tcp_packet: u32 = 76;
const nx_ip_normal: u32 = 0;
const nx_fragment_okay: u32 = 0;
const nx_any_port: u32 = 0;

const TlsSession = ?*tls.abi.Session;
const TlsSessionCfg = tls.cfg.Session;

const demo_mac = [6]u8{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x03 };
const demo_ip = [4]u8{ 192, 168, 1, 42 };
const demo_mask = [4]u8{ 255, 255, 255, 0 };
const demo_gw = [4]u8{ 192, 168, 1, 1 };
const demo_server_name = "endpoint.test";
const demo_record = "PING over fw_tls\n";

var packet_pool: net_types.NxPacketPool = .{};
var ip_val: net_types.NxIp = .{};
var tls_socket: net_types.NxTcpSocket = .{};
var rx_pkt: ?*net_types.NxPacket = null;
var rx_off: usize = 0;
var pool_memory: [demo_pool_bytes]u8 align(4) = @splat(0);
var ip_stack: [demo_ip_stack / 4]u32 = @splat(0);
var arp_cache: [demo_arp_cache / 4]u32 = @splat(0);

var demo_thread: tx_rt.TxThread = .{};
var demo_stack: [demo_thread_stack]u8 align(8) = @splat(0);
var byte_pool: tx_rt.TxBytePool = .{};
var byte_pool_memory: [demo_byte_pool_size]u8 align(4) = @splat(0);

var packet_pool_name = "ra8_eth_pool".*;
var ip_name = "ra8_eth_ip".*;
var socket_name = "tls4433".*;
var byte_pool_name = "tls_pool".*;
var thread_name = "tls_worker".*;

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn demoPrint(s: []const u8) void {
    _ = board.console.write(s);
}

fn demoPrintCStr(s: [*]const u8) void {
    demoPrint(std.mem.sliceTo(s, 0));
}

fn demoSetupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = demo_baud,
        .leds_mask = board.bringup.Leds.none,
        .enable_interrupts = false,
    };
    var bringup_out: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) demoPanicHalt();
    if (board.ethernet.init() != ok) {
        demoPrint("[tls] FATAL: board ethernet init failed; halting\r\n");
        demoPanicHalt();
    }
    const rsip_cfg: hal.rsip.Config = .{ .run_bist = false };
    const rsip_rc = hal.rsip.init(&rsip_cfg);
    if (rsip_rc != ok) {
        if (rsip_rc == not_supported) {
            demoPrint("[tls] FATAL: RSIP hardware entropy unavailable (not_supported); halting\r\n");
        } else {
            demoPrint("[tls] FATAL: RSIP init failed; halting\r\n");
        }
        demoPanicHalt();
    }
}

fn demoPackIp(oct: *const [4]u8) u32 {
    return (@as(u32, oct[0]) << 24) | (@as(u32, oct[1]) << 16) | (@as(u32, oct[2]) << 8) | @as(u32, oct[3]);
}

fn demoPackMac(msw: *u32, lsw: *u32) void {
    msw.* = (@as(u32, demo_mac[0]) << 8) | @as(u32, demo_mac[1]);
    lsw.* = (@as(u32, demo_mac[2]) << 24) | (@as(u32, demo_mac[3]) << 16) | (@as(u32, demo_mac[4]) << 8) | @as(u32, demo_mac[5]);
}

fn fwTlsExternalGetRandom(
    _: ?*anyopaque,
    output_opt: ?[*]u8,
    output_size: usize,
    output_length_opt: ?*usize,
) PsaStatus {
    const output = output_opt orelse return psa_error_invalid_argument;
    const output_length = output_length_opt orelse return psa_error_invalid_argument;
    if (hal.abi.ra8_rsip_trng_read(output, @intCast(output_size)) != ok) {
        return psa_error_hardware_failure;
    }
    output_length.* = output_size;
    return psa_success;
}

fn tlsCryptoInit() PsaStatus {
    tls.crypto_api.setExternalRandom(fwTlsExternalGetRandom);
    return tls.crypto_api.fw_tls_crypto_init();
}

fn tlsTransportReset() void {
    if (rx_pkt != null) {
        _ = net_types._nxe_packet_release(&rx_pkt);
    }
    rx_off = 0;
}

fn tlsTransportSend(_: ?*anyopaque, buf_opt: ?[*]const u8, len: usize, out_sent_opt: ?*usize) Ra8Err {
    const out_sent = out_sent_opt orelse return invalid_arg;
    out_sent.* = 0;
    const buf = buf_opt orelse return ok;
    if (len == 0) return ok;
    if (len > std.math.maxInt(u32)) return invalid_arg;

    var pkt_opt: ?*net_types.NxPacket = null;
    var s = net_types._nxe_packet_allocate(&packet_pool, &pkt_opt, nx_tcp_packet, net_types.NX_WAIT_FOREVER);
    if (s != net_types.NX_SUCCESS) return comm_error;
    const pkt = pkt_opt orelse return comm_error;

    s = net_types._nxe_packet_data_append(pkt, @constCast(buf), @intCast(len), &packet_pool, net_types.NX_WAIT_FOREVER);
    if (s != net_types.NX_SUCCESS) {
        _ = net_types._nxe_packet_release(&pkt_opt);
        return comm_error;
    }
    s = net_types._nxe_tcp_socket_send(&tls_socket, &pkt_opt, demo_recv_timeout);
    if (s != net_types.NX_SUCCESS) {
        _ = net_types._nxe_packet_release(&pkt_opt);
        return if (s == net_types.NX_NO_PACKET or s == net_types.NX_WINDOW_OVERFLOW) would_block else comm_error;
    }
    out_sent.* = len;
    return ok;
}

fn tlsTransportRecv(_: ?*anyopaque, buf_opt: ?[*]u8, len: usize, out_received_opt: ?*usize) Ra8Err {
    const out_received = out_received_opt orelse return invalid_arg;
    out_received.* = 0;
    const buf = buf_opt orelse return ok;
    if (len == 0) return ok;

    if (rx_pkt == null) {
        const s = net_types._nxe_tcp_socket_receive(&tls_socket, &rx_pkt, demo_recv_timeout);
        if (s == net_types.NX_NO_PACKET) return would_block;
        if (s != net_types.NX_SUCCESS or rx_pkt == null) return comm_error;
        rx_off = 0;
    }

    const pkt = rx_pkt orelse return comm_error;
    var pkt_len: usize = 0;
    if (net_types.nx_packet_length_get(pkt, &pkt_len) != net_types.NX_SUCCESS) {
        tlsTransportReset();
        return comm_error;
    }

    var copied: usize = 0;
    if (net_types.nx_packet_data_extract_offset(pkt, rx_off, buf, len, &copied) != net_types.NX_SUCCESS) {
        tlsTransportReset();
        return comm_error;
    }
    rx_off += copied;
    if (rx_off >= pkt_len) {
        tlsTransportReset();
    }
    out_received.* = copied;
    return ok;
}

fn demoTcpipBringUp() u32 {
    var s = net_types._nxe_packet_pool_create(
        &packet_pool,
        &packet_pool_name,
        demo_packet_size,
        &pool_memory,
        @intCast(pool_memory.len),
        @sizeOf(net_types.NxPacketPool),
    );
    if (s != net_types.NX_SUCCESS) return s;
    net_types.nx_ether_driver_ra8_eth_set_mac(&demo_mac);
    s = net_types._nxe_ip_create(
        &ip_val,
        &ip_name,
        demoPackIp(&demo_ip),
        demoPackIp(&demo_mask),
        &packet_pool,
        net_types.nx_ether_driver_ra8_eth,
        &ip_stack,
        @intCast(@sizeOf(@TypeOf(ip_stack))),
        demo_ip_thread_pri,
        @sizeOf(net_types.NxIp),
    );
    if (s != net_types.NX_SUCCESS) return s;

    var msw: u32 = 0;
    var lsw: u32 = 0;
    demoPackMac(&msw, &lsw);
    _ = net_types._nxe_ip_interface_physical_address_set(&ip_val, 0, msw, lsw, net_types.NX_TRUE);
    _ = net_types._nxe_ip_gateway_address_set(&ip_val, demoPackIp(&demo_gw));

    s = net_types._nxe_arp_enable(&ip_val, &arp_cache, @intCast(@sizeOf(@TypeOf(arp_cache))));
    if (s != net_types.NX_SUCCESS) return s;
    s = net_types._nxe_tcp_enable(&ip_val);
    if (s != net_types.NX_SUCCESS) return s;
    _ = net_types._nxe_icmp_enable(&ip_val);
    _ = net_types._nxe_ip_fragment_enable(&ip_val);
    return net_types.NX_SUCCESS;
}

fn demoTcpConnect() u32 {
    var s = net_types._nxe_tcp_socket_create(
        &ip_val,
        &tls_socket,
        &socket_name,
        nx_ip_normal,
        nx_fragment_okay,
        demo_socket_ttl,
        demo_recv_window,
        null,
        null,
        @sizeOf(net_types.NxTcpSocket),
    );
    if (s != net_types.NX_SUCCESS) return s;
    s = net_types._nxe_tcp_client_socket_bind(&tls_socket, nx_any_port, net_types.NX_WAIT_FOREVER);
    if (s != net_types.NX_SUCCESS) return s;
    return net_types._nxe_tcp_client_socket_connect(&tls_socket, demoPackIp(&demo_gw), demo_tls_port, demo_connect_ticks);
}

fn demoHandshake(session: TlsSession) Ra8Err {
    for (0..demo_handshake_max) |_| {
        const err = tls.abi.fw_tls_handshake(session);
        if (err != would_block) return err;
    }
    return timeout;
}

fn demoExchange(session: TlsSession, got: []u8) Ra8Err {
    var sent: usize = 0;
    var err: Ra8Err = would_block;
    var i: u32 = 0;
    while (i < demo_io_max and err == would_block) : (i += 1) {
        err = tls.abi.fw_tls_send(session, demo_record.ptr, demo_record.len, &sent);
    }
    if (err != ok) return err;
    var got_n: usize = 0;
    err = would_block;
    i = 0;
    while (i < demo_io_max and err == would_block) : (i += 1) {
        err = tls.abi.fw_tls_recv(session, got.ptr, got.len, &got_n);
    }
    return err;
}

fn demoReport(session: TlsSession) void {
    var id: u16 = 0;
    var name: [ra8_tls_cipher_name_cap]u8 = @splat(0);
    var flags: u32 = demo_verify_unset;
    _ = tls.abi.fw_tls_get_cipher_suite(session, &id, &name, name.len);
    _ = tls.abi.fw_tls_get_verify_result(session, &flags);
    demoPrint("[tls] cipher=");
    demoPrintCStr(&name);
    demoPrint(if (flags == 0) " verify=OK\r\n" else " verify=UNVERIFIED\r\n");
}

fn demoRunTls() Ra8Err {
    var mss: u16 = 0;
    if (tls.abi.fw_tls_mss_clamp(demo_mtu, &mss) != ok) return invalid_arg;
    demoPrint("[tls] MSS clamp applied\r\n");

    var err = tls.abi.fw_tls_global_init();
    if (err != ok) return err;

    const cfg: TlsSessionCfg = .{
        .transport = .{ .send = tlsTransportSend, .recv = tlsTransportRecv, .ctx = &tls_socket },
        .server_name = demo_server_name.ptr,
        .verify_mode = .optional,
    };
    var session: TlsSession = null;
    err = tls.abi.fw_tls_session_open(&session, &cfg);
    if (err != ok) {
        _ = tls.abi.fw_tls_global_deinit();
        return err;
    }
    err = demoHandshake(session);
    if (err == ok) {
        var got: [demo_record_cap]u8 = @splat(0);
        err = demoExchange(session, &got);
        demoReport(session);
    }
    _ = tls.abi.fw_tls_session_close(session);
    tlsTransportReset();
    _ = tls.abi.fw_tls_global_deinit();
    return err;
}

fn demoThreadEntry(_: usize) void {
    if (tlsCryptoInit() != psa_success) {
        demoPrint("[tls] fw_tls_crypto_init failed (hardware entropy unavailable)\r\n");
        return;
    }
    demoPrint("[tls] bringing ra8_tcpip up...\r\n");
    if (demoTcpipBringUp() != net_types.NX_SUCCESS) {
        demoPrint("[tls] ra8_tcpip bring-up failed\r\n");
        return;
    }
    demoPrint("[tls] connecting to 192.168.1.1:4433\r\n");
    if (demoTcpConnect() != net_types.NX_SUCCESS) {
        demoPrint("[tls] TCP connect failed\r\n");
        return;
    }
    if (demoRunTls() != ok) demoPrint("[tls] session failed\r\n");
    demoPrint("[tls] done\r\n");
}

fn rtosAppDefine(_: ?*anyopaque) void {
    _ = tx_rt._tx_byte_pool_create(&byte_pool, &byte_pool_name, &byte_pool_memory, byte_pool_memory.len);
    net_types._nx_system_initialize();
    _ = net_types._txe_thread_create(
        &demo_thread,
        &thread_name,
        demoThreadEntry,
        0,
        &demo_stack,
        @intCast(demo_stack.len),
        demo_app_thread_pri,
        demo_app_thread_pri,
        tx_rt.TX_NO_TIME_SLICE,
        tx_rt.TX_AUTO_START,
        @sizeOf(tx_rt.TxThread),
    );
}

pub fn main() void {
    demoSetupOrHalt();
    hal.isr.enableGlobals();
    demoPrint("[tls] booting fw_rtos + ra8_tcpip + fw_tls...\r\n");
    net_types.setAppDefine(&rtosAppDefine);
    net_types._tx_initialize_kernel_enter();
    demoPanicHalt();
}
