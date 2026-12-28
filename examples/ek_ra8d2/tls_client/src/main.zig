// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! TLS client over `fw_tls` + `ra8_net_pal` (NetX Duo transport).

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const tls = @import("fw_tls");
const net_types = @import("net_types");

const Ra8Err = u16;
const k_ra8_ok: Ra8Err = 0;
const k_ra8_err_invalid_arg: Ra8Err = 259;
const k_ra8_err_timeout: Ra8Err = 264;
const k_ra8_err_would_block: Ra8Err = 267;
const k_ra8_err_comm_error: Ra8Err = 1025;

const PsaStatus = i32;
const PSA_SUCCESS: PsaStatus = 0;
const PSA_ERROR_INVALID_ARGUMENT: PsaStatus = -135;
const PSA_ERROR_HARDWARE_FAILURE: PsaStatus = -147;

const TX_NO_WAIT: u32 = 0;
const TX_AUTO_START: u32 = 1;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_SUCCESS: u32 = 0;

const NX_SUCCESS: u32 = 0;
const NX_NO_PACKET: u32 = 1;
const NX_WINDOW_OVERFLOW: u32 = 0x39;
const NX_WAIT_FOREVER: u32 = 0xFFFFFFFF;
const NX_TRUE: u32 = 1;
const NX_TCP_PACKET: u32 = 76;
const NX_IP_NORMAL: u32 = 0;
const NX_FRAGMENT_OKAY: u32 = 0;
const NX_ANY_PORT: u32 = 0;

const k_ra8_tls_cipher_name_cap: usize = 48;
const k_ra8_tls_verify_optional: u8 = 2;

const k_demo_baud: u32 = 115200;
const k_demo_thread_stack: usize = 16384;
const k_demo_ip_thread_pri: u32 = 1;
const k_demo_app_thread_pri: u32 = 8;
const k_demo_packet_size: u32 = 1568;
const k_demo_pool_bytes: usize = 32768;
const k_demo_byte_pool_size: usize = 65536;
const k_demo_ip_stack: usize = 4096;
const k_demo_arp_cache: usize = 1024;
const k_demo_tls_port: u32 = 4433;
const k_demo_recv_window: u32 = 4096;
const k_demo_socket_ttl: u32 = 64;
const k_demo_recv_timeout: u32 = 200;
const k_demo_connect_ticks: u32 = 3000;
const k_demo_handshake_max: u32 = 20000;
const k_demo_io_max: u32 = 4000;
const k_demo_record_cap: usize = 64;
const k_demo_mtu: u16 = 128;
const k_demo_verify_unset: u32 = 0xFFFFFFFF;

const TX_THREAD = extern struct { raw: [44]u32 = @splat(0) };
const TX_BYTE_POOL = extern struct { raw: [13]u32 = @splat(0) };
const NX_PACKET_POOL = extern struct { raw: [15]u32 = @splat(0) };
const NX_IP = extern struct { raw: [949]u32 = @splat(0) };
const NX_TCP_SOCKET = extern struct { raw: [79]u32 = @splat(0) };
const NX_PACKET = opaque {};
const NX_IP_DRIVER = opaque {};

comptime {
    if (@sizeOf(TX_THREAD) != 176) @compileError("TX_THREAD size");
    if (@sizeOf(TX_BYTE_POOL) != 52) @compileError("TX_BYTE_POOL size");
    if (@sizeOf(NX_PACKET_POOL) != 60) @compileError("NX_PACKET_POOL size");
    if (@sizeOf(NX_IP) != 3796) @compileError("NX_IP size");
    if (@sizeOf(NX_TCP_SOCKET) != 316) @compileError("NX_TCP_SOCKET size");
}

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8RsipConfig = extern struct {
    run_bist: bool = false,
};

const FwTlsTransport = extern struct {
    send: ?*const fn (?*anyopaque, ?[*]const u8, usize, ?*usize) callconv(.c) Ra8Err = null,
    recv: ?*const fn (?*anyopaque, ?[*]u8, usize, ?*usize) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

const FwTlsSessionCfg = extern struct {
    transport: FwTlsTransport = .{},
    server_name: ?[*:0]const u8 = null,
    verify_mode: u8 = 0,
    ca_pem: ?[*:0]const u8 = null,
    ca_pem_len: usize = 0,
};

const fw_tls_session_handle = opaque {};
const FwTlsSession = ?*fw_tls_session_handle;

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) Ra8Err {
    return board.bringup.run(@ptrCast(cfg), @ptrCast(out));
}
inline fn ra8_board_ethernet_init() Ra8Err {
    return board.ethernet.init();
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) Ra8Err {
    return board.console.write(data[0..len]);
}
const ra8_isr_globals_enable = hal.isr.enableGlobals;
inline fn ra8_rsip_init(cfg: *const Ra8RsipConfig) Ra8Err {
    return hal.rsip.init(@ptrCast(cfg));
}
const ra8_rsip_trng_read = hal.abi.ra8_rsip_trng_read;
fn fw_tls_crypto_init() PsaStatus {
    tls.crypto_api.setExternalRandom(fw_tls_external_get_random);
    return tls.crypto_api.fw_tls_crypto_init();
}

inline fn _tx_initialize_kernel_enter() noreturn {
    net_types._tx_initialize_kernel_enter();
    while (true) {}
}
extern fn _txe_byte_pool_create(pool: *TX_BYTE_POOL, name: [*:0]u8, start: *anyopaque, size: u32, cb_size: u32) callconv(.c) u32;
extern fn _txe_byte_allocate(pool: *TX_BYTE_POOL, ptr: *?*anyopaque, size: u32, wait_opt: u32) callconv(.c) u32;
extern fn _txe_byte_release(ptr: ?*anyopaque) callconv(.c) u32;
inline fn _txe_thread_create(
    thread: *TX_THREAD,
    name: [*:0]u8,
    entry: *const fn (u32) callconv(.c) void,
    input: u32,
    stack_start: *anyopaque,
    stack_size: u32,
    prio: u32,
    preempt: u32,
    time_slice: u32,
    auto_start: u32,
    cb_size: u32,
) u32 {
    return net_types._txe_thread_create(@ptrCast(thread), name, entry, input, stack_start, stack_size, prio, preempt, time_slice, auto_start, cb_size);
}

const _nx_system_initialize = net_types._nx_system_initialize;
inline fn _nxe_packet_pool_create(pool: *NX_PACKET_POOL, name: [*:0]u8, payload_size: u32, mem: *anyopaque, mem_size: u32, cb_size: u32) u32 {
    return net_types._nxe_packet_pool_create(@ptrCast(pool), name, payload_size, mem, mem_size, cb_size);
}
fn nx_ether_driver_ra8_eth(req: *NX_IP_DRIVER) callconv(.c) void {
    net_types.nx_ether_driver_ra8_eth(@ptrCast(@alignCast(req)));
}
fn nx_ether_driver_ra8_eth_set_mac(mac: *const [6]u8) void {
    net_types.nx_ether_driver_ra8_eth_set_mac(mac);
}
inline fn _nxe_ip_create(
    ip: *NX_IP,
    name: [*:0]u8,
    ip_addr: u32,
    mask: u32,
    pool: *NX_PACKET_POOL,
    driver: *const fn (*NX_IP_DRIVER) callconv(.c) void,
    mem: *anyopaque,
    mem_size: u32,
    prio: u32,
    cb_size: u32,
) u32 {
    return net_types._nxe_ip_create(@ptrCast(ip), name, ip_addr, mask, @ptrCast(pool), @ptrCast(driver), mem, mem_size, prio, cb_size);
}
inline fn _nxe_ip_interface_physical_address_set(ip: *NX_IP, idx: u32, msw: u32, lsw: u32, update: u32) u32 {
    return net_types._nxe_ip_interface_physical_address_set(@ptrCast(ip), idx, msw, lsw, update);
}
inline fn _nxe_ip_gateway_address_set(ip: *NX_IP, gw: u32) u32 {
    return net_types._nxe_ip_gateway_address_set(@ptrCast(ip), gw);
}
inline fn _nxe_arp_enable(ip: *NX_IP, cache: *anyopaque, size: u32) u32 {
    return net_types._nxe_arp_enable(@ptrCast(ip), cache, size);
}
inline fn _nxe_tcp_enable(ip: *NX_IP) u32 {
    return net_types._nxe_tcp_enable(@ptrCast(ip));
}
inline fn _nxe_icmp_enable(ip: *NX_IP) u32 {
    return net_types._nxe_icmp_enable(@ptrCast(ip));
}
inline fn _nxe_ip_fragment_enable(ip: *NX_IP) u32 {
    return net_types._nxe_ip_fragment_enable(@ptrCast(ip));
}
inline fn _nxe_tcp_socket_create(
    ip: *NX_IP,
    sock: *NX_TCP_SOCKET,
    name: [*:0]u8,
    tos: u32,
    frag: u32,
    ttl: u32,
    win: u32,
    urgent_cb: ?*const anyopaque,
    disc_cb: ?*const anyopaque,
    cb_size: u32,
) u32 {
    return net_types._nxe_tcp_socket_create(@ptrCast(ip), @ptrCast(sock), name, tos, frag, ttl, win, urgent_cb, disc_cb, cb_size);
}
inline fn _nxe_tcp_client_socket_bind(sock: *NX_TCP_SOCKET, port: u32, wait_opt: u32) u32 {
    return net_types._nxe_tcp_client_socket_bind(@ptrCast(sock), port, wait_opt);
}
inline fn _nxe_tcp_client_socket_connect(sock: *NX_TCP_SOCKET, ip_addr: u32, port: u32, wait_opt: u32) u32 {
    return net_types._nxe_tcp_client_socket_connect(@ptrCast(sock), ip_addr, port, wait_opt);
}
inline fn _nxe_packet_allocate(pool: *NX_PACKET_POOL, pkt: *?*NX_PACKET, pkt_type: u32, wait_opt: u32) u32 {
    return net_types._nxe_packet_allocate(@ptrCast(pool), @ptrCast(pkt), pkt_type, wait_opt);
}
inline fn _nxe_packet_data_append(pkt: *NX_PACKET, data: *const anyopaque, size: u32, pool: *NX_PACKET_POOL, wait_opt: u32) u32 {
    return net_types._nxe_packet_data_append(@ptrCast(@alignCast(pkt)), @constCast(data), size, @ptrCast(pool), wait_opt);
}
inline fn _nxe_packet_release(pkt: *?*NX_PACKET) u32 {
    return net_types._nxe_packet_release(@ptrCast(pkt));
}
inline fn nx_packet_length_get(pkt: *const NX_PACKET, length: *usize) u32 {
    return net_types.nx_packet_length_get(@ptrCast(@alignCast(pkt)), length);
}
inline fn nx_packet_data_extract_offset(pkt: *const NX_PACKET, offset: usize, buf: *anyopaque, buf_len: usize, copied: *usize) u32 {
    return net_types.nx_packet_data_extract_offset(@ptrCast(@alignCast(pkt)), offset, buf, buf_len, copied);
}
inline fn _nxe_tcp_socket_send(sock: *NX_TCP_SOCKET, pkt: *?*NX_PACKET, wait_opt: u32) u32 {
    return net_types._nxe_tcp_socket_send(@ptrCast(sock), @ptrCast(pkt), wait_opt);
}
inline fn _nxe_tcp_socket_receive(sock: *NX_TCP_SOCKET, pkt: *?*NX_PACKET, wait_opt: u32) u32 {
    return net_types._nxe_tcp_socket_receive(@ptrCast(sock), @ptrCast(pkt), wait_opt);
}

const fw_tls_mss_clamp = tls.abi.fw_tls_mss_clamp;
const fw_tls_global_init = tls.abi.fw_tls_global_init;
const fw_tls_global_deinit = tls.abi.fw_tls_global_deinit;
inline fn fw_tls_session_open(out_session: *FwTlsSession, cfg: *const FwTlsSessionCfg) Ra8Err {
    return tls.abi.fw_tls_session_open(@ptrCast(@alignCast(out_session)), @ptrCast(@alignCast(cfg)));
}
inline fn fw_tls_session_close(session: FwTlsSession) Ra8Err {
    return tls.abi.fw_tls_session_close(@ptrCast(@alignCast(session)));
}
inline fn fw_tls_handshake(session: FwTlsSession) Ra8Err {
    return tls.abi.fw_tls_handshake(@ptrCast(@alignCast(session)));
}
inline fn fw_tls_send(session: FwTlsSession, buf: [*]const u8, len: usize, out_sent: *usize) Ra8Err {
    return tls.abi.fw_tls_send(@ptrCast(@alignCast(session)), buf, len, out_sent);
}
inline fn fw_tls_recv(session: FwTlsSession, buf: [*]u8, len: usize, out_recv: *usize) Ra8Err {
    return tls.abi.fw_tls_recv(@ptrCast(@alignCast(session)), buf, len, out_recv);
}
inline fn fw_tls_get_cipher_suite(session: FwTlsSession, out_id: *u16, out_name: [*]u8, name_cap: usize) Ra8Err {
    return tls.abi.fw_tls_get_cipher_suite(@ptrCast(@alignCast(session)), out_id, out_name, name_cap);
}
inline fn fw_tls_get_verify_result(session: FwTlsSession, out_flags: *u32) Ra8Err {
    return tls.abi.fw_tls_get_verify_result(@ptrCast(@alignCast(session)), out_flags);
}

const k_demo_mac = [6]u8{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x03 };
const k_demo_ip = [4]u8{ 192, 168, 1, 42 };
const k_demo_mask = [4]u8{ 255, 255, 255, 0 };
const k_demo_gw = [4]u8{ 192, 168, 1, 1 };
const k_demo_server_name = "endpoint.test";
const k_demo_record = "PING over fw_tls\n";

var s_packet_pool: NX_PACKET_POOL = .{};
var s_ip: NX_IP = .{};
var s_tls_socket: NX_TCP_SOCKET = .{};
var s_rx_pkt: ?*NX_PACKET = null;
var s_rx_off: usize = 0;
var s_pool_memory: [k_demo_pool_bytes]u8 align(4) = @splat(0);
var s_ip_stack: [k_demo_ip_stack / 4]u32 = @splat(0);
var s_arp_cache: [k_demo_arp_cache / 4]u32 = @splat(0);

var s_demo_thread: TX_THREAD = .{};
var s_demo_stack: [k_demo_thread_stack]u8 align(8) = @splat(0);
var s_byte_pool: TX_BYTE_POOL = .{};
var s_byte_pool_memory: [k_demo_byte_pool_size]u8 align(4) = @splat(0);

var s_packet_pool_name = "ra8_eth_pool".*;
var s_ip_name = "ra8_eth_ip".*;
var s_socket_name = "tls4433".*;
var s_byte_pool_name = "mbedtls_pool".*;
var s_thread_name = "tls_worker".*;

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn demoSetupOrHalt() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .console_baud = k_demo_baud };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) demoPanicHalt();
    if (ra8_board_ethernet_init() != k_ra8_ok) demoPanicHalt();
    const rsip_cfg = Ra8RsipConfig{ .run_bist = true };
    if (ra8_rsip_init(&rsip_cfg) != k_ra8_ok) demoPanicHalt();
}

fn demoPrint(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn demoPrintCStr(s: [*]const u8) void {
    demoPrint(std.mem.sliceTo(s, 0));
}

fn demoPackIp(oct: *const [4]u8) u32 {
    return (@as(u32, oct[0]) << 24) | (@as(u32, oct[1]) << 16) | (@as(u32, oct[2]) << 8) | @as(u32, oct[3]);
}

fn demoPackMac(msw: *u32, lsw: *u32) void {
    msw.* = (@as(u32, k_demo_mac[0]) << 8) | @as(u32, k_demo_mac[1]);
    lsw.* = (@as(u32, k_demo_mac[2]) << 24) | (@as(u32, k_demo_mac[3]) << 16) | (@as(u32, k_demo_mac[4]) << 8) | @as(u32, k_demo_mac[5]);
}

fn fw_tls_external_get_random(
    _: ?*anyopaque,
    output_opt: ?[*]u8,
    output_size: usize,
    output_length_opt: ?*usize,
) PsaStatus {
    const output = output_opt orelse return PSA_ERROR_INVALID_ARGUMENT;
    const output_length = output_length_opt orelse return PSA_ERROR_INVALID_ARGUMENT;
    if (ra8_rsip_trng_read(output, @intCast(output_size)) != k_ra8_ok) {
        return PSA_ERROR_HARDWARE_FAILURE;
    }
    output_length.* = output_size;
    return PSA_SUCCESS;
}

fn tlsTransportReset() void {
    if (s_rx_pkt != null) {
        _ = _nxe_packet_release(&s_rx_pkt);
    }
    s_rx_off = 0;
}

fn tlsTransportSend(_: ?*anyopaque, buf_opt: ?[*]const u8, len: usize, out_sent_opt: ?*usize) callconv(.c) Ra8Err {
    const out_sent = out_sent_opt orelse return k_ra8_err_invalid_arg;
    out_sent.* = 0;
    const buf = buf_opt orelse return k_ra8_ok;
    if (len == 0) return k_ra8_ok;
    if (len > std.math.maxInt(u32)) return k_ra8_err_invalid_arg;

    var pkt_opt: ?*NX_PACKET = null;
    var s = _nxe_packet_allocate(&s_packet_pool, &pkt_opt, NX_TCP_PACKET, NX_WAIT_FOREVER);
    if (s != NX_SUCCESS) return k_ra8_err_comm_error;
    const pkt = pkt_opt orelse return k_ra8_err_comm_error;

    s = _nxe_packet_data_append(pkt, buf, @intCast(len), &s_packet_pool, NX_WAIT_FOREVER);
    if (s != NX_SUCCESS) {
        _ = _nxe_packet_release(&pkt_opt);
        return k_ra8_err_comm_error;
    }
    s = _nxe_tcp_socket_send(&s_tls_socket, &pkt_opt, k_demo_recv_timeout);
    if (s != NX_SUCCESS) {
        _ = _nxe_packet_release(&pkt_opt);
        return if (s == NX_NO_PACKET or s == NX_WINDOW_OVERFLOW) k_ra8_err_would_block else k_ra8_err_comm_error;
    }
    out_sent.* = len;
    return k_ra8_ok;
}

fn tlsTransportRecv(_: ?*anyopaque, buf_opt: ?[*]u8, len: usize, out_received_opt: ?*usize) callconv(.c) Ra8Err {
    const out_received = out_received_opt orelse return k_ra8_err_invalid_arg;
    out_received.* = 0;
    const buf = buf_opt orelse return k_ra8_ok;
    if (len == 0) return k_ra8_ok;

    if (s_rx_pkt == null) {
        const s = _nxe_tcp_socket_receive(&s_tls_socket, &s_rx_pkt, k_demo_recv_timeout);
        if (s == NX_NO_PACKET) return k_ra8_err_would_block;
        if (s != NX_SUCCESS or s_rx_pkt == null) return k_ra8_err_comm_error;
        s_rx_off = 0;
    }

    const pkt = s_rx_pkt orelse return k_ra8_err_comm_error;
    var pkt_len: usize = 0;
    if (nx_packet_length_get(pkt, &pkt_len) != NX_SUCCESS) {
        tlsTransportReset();
        return k_ra8_err_comm_error;
    }

    var copied: usize = 0;
    if (nx_packet_data_extract_offset(pkt, s_rx_off, buf, len, &copied) != NX_SUCCESS) {
        tlsTransportReset();
        return k_ra8_err_comm_error;
    }
    s_rx_off += copied;
    if (s_rx_off >= pkt_len) {
        tlsTransportReset();
    }
    out_received.* = copied;
    return k_ra8_ok;
}

fn demoNetxBringUp() u32 {
    var s = _nxe_packet_pool_create(&s_packet_pool, &s_packet_pool_name, k_demo_packet_size, &s_pool_memory, @intCast(s_pool_memory.len), @sizeOf(NX_PACKET_POOL));
    if (s != NX_SUCCESS) return s;
    nx_ether_driver_ra8_eth_set_mac(&k_demo_mac);
    s = _nxe_ip_create(&s_ip, &s_ip_name, demoPackIp(&k_demo_ip), demoPackIp(&k_demo_mask), &s_packet_pool, nx_ether_driver_ra8_eth, &s_ip_stack, @intCast(@sizeOf(@TypeOf(s_ip_stack))), k_demo_ip_thread_pri, @sizeOf(NX_IP));
    if (s != NX_SUCCESS) return s;

    var msw: u32 = 0;
    var lsw: u32 = 0;
    demoPackMac(&msw, &lsw);
    _ = _nxe_ip_interface_physical_address_set(&s_ip, 0, msw, lsw, NX_TRUE);
    _ = _nxe_ip_gateway_address_set(&s_ip, demoPackIp(&k_demo_gw));

    s = _nxe_arp_enable(&s_ip, &s_arp_cache, @intCast(@sizeOf(@TypeOf(s_arp_cache))));
    if (s != NX_SUCCESS) return s;
    s = _nxe_tcp_enable(&s_ip);
    if (s != NX_SUCCESS) return s;
    _ = _nxe_icmp_enable(&s_ip);
    _ = _nxe_ip_fragment_enable(&s_ip);
    return NX_SUCCESS;
}

fn demoTcpConnect() u32 {
    var s = _nxe_tcp_socket_create(&s_ip, &s_tls_socket, &s_socket_name, NX_IP_NORMAL, NX_FRAGMENT_OKAY, k_demo_socket_ttl, k_demo_recv_window, null, null, @sizeOf(NX_TCP_SOCKET));
    if (s != NX_SUCCESS) return s;
    s = _nxe_tcp_client_socket_bind(&s_tls_socket, NX_ANY_PORT, NX_WAIT_FOREVER);
    if (s != NX_SUCCESS) return s;
    return _nxe_tcp_client_socket_connect(&s_tls_socket, demoPackIp(&k_demo_gw), k_demo_tls_port, k_demo_connect_ticks);
}

fn demoHandshake(session: FwTlsSession) Ra8Err {
    for (0..k_demo_handshake_max) |_| {
        const err = fw_tls_handshake(session);
        if (err != k_ra8_err_would_block) return err;
    }
    return k_ra8_err_timeout;
}

fn demoExchange(session: FwTlsSession, got: []u8) Ra8Err {
    var sent: usize = 0;
    var err: Ra8Err = k_ra8_err_would_block;
    var i: u32 = 0;
    while (i < k_demo_io_max and err == k_ra8_err_would_block) : (i += 1) {
        err = fw_tls_send(session, k_demo_record.ptr, k_demo_record.len, &sent);
    }
    if (err != k_ra8_ok) return err;
    var got_n: usize = 0;
    err = k_ra8_err_would_block;
    i = 0;
    while (i < k_demo_io_max and err == k_ra8_err_would_block) : (i += 1) {
        err = fw_tls_recv(session, got.ptr, got.len, &got_n);
    }
    return err;
}

fn demoReport(session: FwTlsSession) void {
    var id: u16 = 0;
    var name: [k_ra8_tls_cipher_name_cap]u8 = @splat(0);
    var flags: u32 = k_demo_verify_unset;
    _ = fw_tls_get_cipher_suite(session, &id, &name, name.len);
    _ = fw_tls_get_verify_result(session, &flags);
    demoPrint("[tls] cipher=");
    demoPrintCStr(&name);
    demoPrint(if (flags == 0) " verify=OK\r\n" else " verify=UNVERIFIED\r\n");
}

fn demoRunTls() Ra8Err {
    var mss: u16 = 0;
    if (fw_tls_mss_clamp(k_demo_mtu, &mss) != k_ra8_ok) return k_ra8_err_invalid_arg;
    demoPrint("[tls] MSS clamp applied\r\n");

    var err = fw_tls_global_init();
    if (err != k_ra8_ok) return err;

    const cfg = FwTlsSessionCfg{
        .transport = .{ .send = tlsTransportSend, .recv = tlsTransportRecv, .ctx = &s_tls_socket },
        .server_name = k_demo_server_name.ptr,
        .verify_mode = k_ra8_tls_verify_optional,
    };
    var session: FwTlsSession = null;
    err = fw_tls_session_open(&session, &cfg);
    if (err != k_ra8_ok) {
        _ = fw_tls_global_deinit();
        return err;
    }
    err = demoHandshake(session);
    if (err == k_ra8_ok) {
        var got: [k_demo_record_cap]u8 = @splat(0);
        err = demoExchange(session, &got);
        demoReport(session);
    }
    _ = fw_tls_session_close(session);
    tlsTransportReset();
    _ = fw_tls_global_deinit();
    return err;
}

fn demoThreadEntry(_: u32) callconv(.c) void {
    if (fw_tls_crypto_init() != PSA_SUCCESS) {
        demoPrint("[tls] fw_tls_crypto_init failed\r\n");
        return;
    }
    demoPrint("[tls] bringing NetX Duo up...\r\n");
    if (demoNetxBringUp() != NX_SUCCESS) {
        demoPrint("[tls] NetX bring-up failed\r\n");
        return;
    }
    demoPrint("[tls] connecting to 192.168.1.1:4433\r\n");
    if (demoTcpConnect() != NX_SUCCESS) {
        demoPrint("[tls] TCP connect failed\r\n");
        return;
    }
    if (demoRunTls() != k_ra8_ok) demoPrint("[tls] session failed\r\n");
    demoPrint("[tls] done\r\n");
}

pub export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    _ = _txe_byte_pool_create(&s_byte_pool, &s_byte_pool_name, &s_byte_pool_memory, @intCast(s_byte_pool_memory.len), @sizeOf(TX_BYTE_POOL));
    _nx_system_initialize();
    _ = _txe_thread_create(&s_demo_thread, &s_thread_name, demoThreadEntry, 0, &s_demo_stack, @intCast(s_demo_stack.len), k_demo_app_thread_pri, k_demo_app_thread_pri, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TX_THREAD));
}

pub fn main() void {
    demoSetupOrHalt();
    ra8_isr_globals_enable();
    demoPrint("[tls] booting ThreadX + NetX Duo + fw_tls...\r\n");
    _tx_initialize_kernel_enter();
}
