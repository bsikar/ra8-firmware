//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TLS client over `fw_tls` + `ra8_net_pal` (`ra8_tcpip` transport) on EK-RA8D2.

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const tls = @import("fw_tls");
const net_types = @import("net_types");
const rtos_rt = @import("rtos_runtime");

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
const demo_tls_port: u16 = 4433;
const demo_recv_window: usize = 4096;
const demo_socket_ttl: u8 = 64;
const demo_recv_timeout: usize = 200;
const demo_connect_ticks: usize = 3000;
const demo_handshake_max: u32 = 20000;
const demo_io_max: u32 = 4000;
const demo_record_cap: usize = 64;
const demo_mtu: u16 = 128;
const demo_verify_unset: u32 = 0xFFFFFFFF;

const TlsSession = ?*tls.abi.Session;
const TlsSessionCfg = tls.cfg.Session;

const demo_mac = [6]u8{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x03 };
const demo_ip = [4]u8{ 192, 168, 1, 42 };
const demo_mask = [4]u8{ 255, 255, 255, 0 };
const demo_gw = [4]u8{ 192, 168, 1, 1 };
const demo_server_name = "endpoint.test";
const demo_record = "PING over fw_tls\n";

var packet_pool: net_types.PacketPool = .{};
var ip_val: net_types.IpStack = .{};
var tls_socket: net_types.TcpSocket = .{};
var rx_pkt: ?*net_types.Packet = null;
var rx_off: usize = 0;
var pool_memory: [demo_pool_bytes]u8 align(8) = @splat(0);
var ip_stack: [demo_ip_stack]u8 align(8) = @splat(0);

var demo_thread: rtos_rt.Thread = .{};
var demo_stack: [demo_thread_stack]u8 align(8) = @splat(0);
var byte_pool: rtos_rt.BytePool = .{};
var byte_pool_memory: [demo_byte_pool_size]u8 align(4) = @splat(0);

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
    net_types.packetReleaseOwned(&rx_pkt);
    rx_off = 0;
}

fn tlsTransportSend(_: ?*anyopaque, buf_opt: ?[*]const u8, len: usize, out_sent_opt: ?*usize) Ra8Err {
    const out_sent = out_sent_opt orelse return invalid_arg;
    out_sent.* = 0;
    const buf = buf_opt orelse return ok;
    if (len == 0) return ok;
    if (len > std.math.maxInt(u32)) return invalid_arg;

    var pkt_opt: ?*net_types.Packet = packet_pool.allocate() catch return comm_error;
    const pkt = pkt_opt orelse return comm_error;

    pkt.append(buf[0..len]) catch {
        net_types.packetReleaseOwned(&pkt_opt);
        return comm_error;
    };
    tls_socket.sendOwned(&pkt_opt, demo_recv_timeout) catch |err| {
        net_types.packetReleaseOwned(&pkt_opt);
        return if (err == error.NoPacket or err == error.WindowOverflow) would_block else comm_error;
    };
    out_sent.* = len;
    return ok;
}

fn tlsTransportRecv(_: ?*anyopaque, buf_opt: ?[*]u8, len: usize, out_received_opt: ?*usize) Ra8Err {
    const out_received = out_received_opt orelse return invalid_arg;
    out_received.* = 0;
    const buf = buf_opt orelse return ok;
    if (len == 0) return ok;

    if (rx_pkt == null) {
        rx_pkt = tls_socket.receive(demo_recv_timeout) catch |err| {
            return if (err == error.NoPacket) would_block else comm_error;
        };
        rx_off = 0;
    }

    const pkt = rx_pkt orelse return comm_error;
    const pkt_len = pkt.len();
    const copied = pkt.extractOffset(rx_off, buf[0..len]) catch {
        tlsTransportReset();
        return comm_error;
    };
    rx_off += copied;
    if (rx_off >= pkt_len) {
        tlsTransportReset();
    }
    out_received.* = copied;
    return ok;
}

fn demoTcpipBringUp() net_types.NetError!void {
    try packet_pool.init("ra8_eth_pool", demo_packet_size, &pool_memory);
    net_types.eth_driver_ra8_set_mac(&demo_mac);
    try ip_val.init(.{
        .name = "ra8_eth_ip",
        .ip_address = demoPackIp(&demo_ip),
        .subnet_mask = demoPackIp(&demo_mask),
        .pool = &packet_pool,
        .driver = net_types.eth_driver_ra8,
        .worker_stack = &ip_stack,
        .worker_priority = demo_ip_thread_pri,
    });
    ip_val.setMac(0, demo_mac) catch {};
    ip_val.setGateway(demoPackIp(&demo_gw)) catch {};

    try ip_val.enableArp(demo_arp_cache);
    try ip_val.enableTcp();
    ip_val.enableIcmp() catch {};
}

fn demoTcpConnect() net_types.NetError!void {
    try tls_socket.init(&ip_val, .{
        .name = "tls4433",
        .recv_window = demo_recv_window,
        .ttl = demo_socket_ttl,
    });
    try tls_socket.bindClient(0);
    try tls_socket.connect(demoPackIp(&demo_gw), demo_tls_port, demo_connect_ticks);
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
    demoTcpipBringUp() catch {
        demoPrint("[tls] ra8_tcpip bring-up failed\r\n");
        return;
    };
    demoPrint("[tls] connecting to 192.168.1.1:4433\r\n");
    demoTcpConnect() catch {
        demoPrint("[tls] TCP connect failed\r\n");
        return;
    };
    if (demoRunTls() != ok) demoPrint("[tls] session failed\r\n");
    demoPrint("[tls] done\r\n");
}

fn rtosAppDefine(_: ?*anyopaque) void {
    byte_pool.init(&byte_pool_memory) catch {};
    demo_thread.spawn(.{
        .name = "tls_worker",
        .entry = &demoThreadEntry,
        .stack = &demo_stack,
        .priority = demo_app_thread_pri,
    }) catch {};
}

pub fn main() void {
    demoSetupOrHalt();
    hal.isr.enableGlobals();
    demoPrint("[tls] booting fw_rtos + ra8_tcpip + fw_tls...\r\n");
    rtos_rt.setAppDefine(&rtosAppDefine);
    rtos_rt.enterKernel();
    demoPanicHalt();
}
