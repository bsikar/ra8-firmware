//! RTOS + TCP/IP echo demo for EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const nt = @import("net_types");

const k_ra8_ok: u16 = 0;

const k_demo_baud: u32 = 115200;
const k_demo_thread_stack: usize = 8192;
const k_demo_ip_thread_pri: u32 = 1;
const k_demo_app_thread_pri: u32 = 8;
const k_demo_packet_size: u32 = 1568;
const k_demo_packet_count: u32 = 16;
const k_demo_pool_bytes: usize = 32768;
const k_demo_ip_stack: usize = 4096;
const k_demo_arp_cache: usize = 1024;
const k_demo_echo_port: u32 = 7;
const k_demo_recv_window: u32 = 4096;
const k_demo_socket_ttl: u32 = 64;
const k_demo_log_buf_bytes: usize = 80;

const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

const NX_SUCCESS: u32 = 0;
const NX_TRUE: u32 = 1;
const NX_WAIT_FOREVER: u32 = 0xFFFFFFFF;
const NX_NO_WAIT: u32 = 0;
const NX_IP_NORMAL: u32 = 0;
const NX_FRAGMENT_OKAY: u32 = 0;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const TxThread = extern struct { raw: [44]u32 = @splat(0) };
const NxPacketPool = extern struct { raw: [15]u32 = @splat(0) };
const NxIp = extern struct { raw: [949]u32 = @splat(0) };
const NxTcpSocket = extern struct { raw: [79]u32 = @splat(0) };
const NxPacket = extern struct {
    head: [36]u8 = @splat(0),
    nx_packet_length: u32 = 0,
    tail: [20]u8 = @splat(0),
};

comptime {
    if (@sizeOf(TxThread) != 176) @compileError("TxThread size mismatch");
    if (@sizeOf(NxPacketPool) != 60) @compileError("NxPacketPool size mismatch");
    if (@sizeOf(NxIp) != 3796) @compileError("NxIp size mismatch");
    if (@sizeOf(NxTcpSocket) != 316) @compileError("NxTcpSocket size mismatch");
    if (@sizeOf(NxPacket) != 60) @compileError("NxPacket size mismatch");
    if (@offsetOf(NxPacket, "nx_packet_length") != 36) @compileError("NxPacket.nx_packet_length offset mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
const ra8_board_ethernet_init = board.ethernet.init;
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    return @truncate(board.abi.ra8_board_uart_console_write(data, len));
}
const ra8_isr_globals_enable = hal.isr.enableGlobals;
fn nx_ether_driver_ra8_eth(driver_req: ?*anyopaque) callconv(.c) void {
    nt.nx_ether_driver_ra8_eth(@ptrCast(@alignCast(driver_req)));
}
const nx_ether_driver_ra8_eth_set_mac = nt.nx_ether_driver_ra8_eth_set_mac;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _txe_thread_create(t: *TxThread, n: [*:0]u8, e: *const fn (u32) callconv(.c) void, i: u32, s: ?*anyopaque, l: u32, p: u32, r: u32, c: u32, a: u32, sz: u32) callconv(.c) u32;
const _nx_system_initialize = nt._nx_system_initialize;
inline fn _nxe_packet_pool_create(pool: *NxPacketPool, name: [*:0]u8, payload_sz: u32, mem: ?*anyopaque, mem_sz: u32, cb_sz: u32) u32 {
    return nt._nxe_packet_pool_create(@ptrCast(pool), name, payload_sz, mem, mem_sz, cb_sz);
}
inline fn _nxe_ip_create(ip: *NxIp, name: [*:0]u8, addr: u32, mask: u32, pool: *NxPacketPool, drv: *const fn (?*anyopaque) callconv(.c) void, mem: ?*anyopaque, mem_sz: u32, pri: u32, cb_sz: u32) u32 {
    return nt._nxe_ip_create(@ptrCast(ip), name, addr, mask, @ptrCast(pool), @ptrCast(drv), mem, mem_sz, pri, cb_sz);
}
inline fn _nxe_ip_interface_physical_address_set(ip: *NxIp, iface_idx: u32, msw: u32, lsw: u32, update: u32) u32 {
    return nt._nxe_ip_interface_physical_address_set(@ptrCast(ip), iface_idx, msw, lsw, update);
}
inline fn _nxe_arp_enable(ip: *NxIp, cache: ?*anyopaque, cache_sz: u32) u32 {
    return nt._nxe_arp_enable(@ptrCast(ip), cache, cache_sz);
}
inline fn _nxe_tcp_enable(ip: *NxIp) u32 {
    return nt._nxe_tcp_enable(@ptrCast(ip));
}
inline fn _nxe_icmp_enable(ip: *NxIp) u32 {
    return nt._nxe_icmp_enable(@ptrCast(ip));
}
inline fn _nxe_ip_fragment_enable(ip: *NxIp) u32 {
    return nt._nxe_ip_fragment_enable(@ptrCast(ip));
}
inline fn _nxe_tcp_socket_create(ip: *NxIp, sock: *NxTcpSocket, name: [*:0]u8, tos: u32, frag: u32, ttl: u32, win: u32, urg_cb: ?*const anyopaque, disc_cb: ?*const anyopaque, cb_sz: u32) u32 {
    return nt._nxe_tcp_socket_create(@ptrCast(ip), @ptrCast(sock), name, tos, frag, ttl, win, urg_cb, disc_cb, cb_sz);
}
inline fn _nxe_tcp_server_socket_listen(ip: *NxIp, port: u32, sock: *NxTcpSocket, backlog: u32, cb: ?*const anyopaque) u32 {
    return nt._nxe_tcp_server_socket_listen(@ptrCast(ip), port, @ptrCast(sock), backlog, cb);
}
inline fn _nxe_tcp_server_socket_accept(sock: *NxTcpSocket, wait_opt: u32) u32 {
    return nt._nxe_tcp_server_socket_accept(@ptrCast(sock), wait_opt);
}
inline fn _nxe_tcp_server_socket_unaccept(sock: *NxTcpSocket) u32 {
    return nt._nxe_tcp_server_socket_unaccept(@ptrCast(sock));
}
inline fn _nxe_tcp_server_socket_relisten(ip: *NxIp, port: u32, sock: *NxTcpSocket) u32 {
    return nt._nxe_tcp_server_socket_relisten(@ptrCast(ip), port, @ptrCast(sock));
}
inline fn _nxe_tcp_socket_receive(sock: *NxTcpSocket, pkt: *?*NxPacket, wait_opt: u32) u32 {
    return nt._nxe_tcp_socket_receive(@ptrCast(sock), @ptrCast(pkt), wait_opt);
}
inline fn _nxe_tcp_socket_send(sock: *NxTcpSocket, pkt: *?*NxPacket, wait_opt: u32) u32 {
    return nt._nxe_tcp_socket_send(@ptrCast(sock), @ptrCast(pkt), wait_opt);
}
inline fn _nxe_tcp_socket_disconnect(sock: *NxTcpSocket, wait_opt: u32) u32 {
    return nt._nxe_tcp_socket_disconnect(@ptrCast(sock), wait_opt);
}
inline fn _nxe_tcp_socket_peer_info_get(sock: *NxTcpSocket, ip: *u32, port: *u32) u32 {
    return nt._nxe_tcp_socket_peer_info_get(@ptrCast(sock), @ptrCast(ip), @ptrCast(port));
}
inline fn _nxe_packet_release(pkt: *?*NxPacket) u32 {
    return nt._nxe_packet_release(@ptrCast(pkt));
}

const k_demo_mac = [6]u8{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 };
const k_demo_ip = [4]u8{ 192, 168, 1, 42 };
const k_demo_mask = [4]u8{ 255, 255, 255, 0 };

var s_packet_pool: NxPacketPool = .{};
var s_ip: NxIp = .{};
var s_echo_socket: NxTcpSocket = .{};
var s_pool_memory: [k_demo_pool_bytes]u8 = undefined;
var s_ip_stack: [k_demo_ip_stack / 4]u32 = undefined;
var s_arp_cache: [k_demo_arp_cache / 4]u32 = undefined;
var s_demo_thread: TxThread = .{};
var s_demo_stack: [k_demo_thread_stack]u8 align(8) = undefined;

var s_pool_name = "ra8_eth_pool".*;
var s_ip_name = "ra8_eth_ip".*;
var s_socket_name = "echo7".*;
var s_thread_name = "netx_echo".*;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn demoPrint(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn appendByte(buf: []u8, pos_in: usize, value_in: u8) usize {
    var pos = pos_in;
    if (pos >= buf.len) return pos;
    if (value_in == 0) {
        buf[pos] = '0';
        return pos + 1;
    }
    var tmp: [4]u8 = undefined;
    var i: usize = 0;
    var v = value_in;
    while (v > 0 and i < tmp.len) {
        tmp[i] = @as(u8, @intCast('0' + (v % 10)));
        v /= 10;
        i += 1;
    }
    while (i > 0 and pos < buf.len) {
        i -= 1;
        buf[pos] = tmp[i];
        pos += 1;
    }
    return pos;
}

fn appendChar(buf: []u8, pos: usize, ch: u8) usize {
    if (pos >= buf.len) return pos;
    buf[pos] = ch;
    return pos + 1;
}

fn appendSlice(buf: []u8, pos_in: usize, s: []const u8) usize {
    var pos = pos_in;
    for (s) |ch| {
        if (pos >= buf.len) break;
        buf[pos] = ch;
        pos += 1;
    }
    return pos;
}

fn packIp(octets: [4]u8) u32 {
    return (@as(u32, octets[0]) << 24) | (@as(u32, octets[1]) << 16) | (@as(u32, octets[2]) << 8) | @as(u32, octets[3]);
}

fn logEcho(n: u32, peer_ip: u32) void {
    var buf: [k_demo_log_buf_bytes]u8 = undefined;
    var pos: usize = 0;
    pos = appendSlice(&buf, pos, "[netx] echoed ");
    if (n == 0) {
        pos = appendChar(&buf, pos, '0');
    } else {
        var dig: [10]u8 = undefined;
        var di: usize = 0;
        var v = n;
        while (v > 0 and di < dig.len) {
            dig[di] = @as(u8, @intCast('0' + (v % 10)));
            v /= 10;
            di += 1;
        }
        while (di > 0) {
            di -= 1;
            pos = appendChar(&buf, pos, dig[di]);
        }
    }
    pos = appendSlice(&buf, pos, " bytes from ");
    pos = appendByte(&buf, pos, @as(u8, @intCast((peer_ip >> 24) & 0xFF)));
    pos = appendChar(&buf, pos, '.');
    pos = appendByte(&buf, pos, @as(u8, @intCast((peer_ip >> 16) & 0xFF)));
    pos = appendChar(&buf, pos, '.');
    pos = appendByte(&buf, pos, @as(u8, @intCast((peer_ip >> 8) & 0xFF)));
    pos = appendChar(&buf, pos, '.');
    pos = appendByte(&buf, pos, @as(u8, @intCast(peer_ip & 0xFF)));
    pos = appendSlice(&buf, pos, "\r\n");
    demoPrint(buf[0..pos]);
}

fn netxCreateIp() u32 {
    var s = _nxe_packet_pool_create(&s_packet_pool, &s_pool_name, k_demo_packet_size, @ptrCast(&s_pool_memory), s_pool_memory.len, @sizeOf(NxPacketPool));
    if (s != NX_SUCCESS) return s;

    nx_ether_driver_ra8_eth_set_mac(&k_demo_mac);
    s = _nxe_ip_create(&s_ip, &s_ip_name, packIp(k_demo_ip), packIp(k_demo_mask), &s_packet_pool, &nx_ether_driver_ra8_eth, @ptrCast(&s_ip_stack), @sizeOf(@TypeOf(s_ip_stack)), k_demo_ip_thread_pri, @sizeOf(NxIp));
    if (s != NX_SUCCESS) return s;

    const msw: u32 = (@as(u32, k_demo_mac[0]) << 8) | @as(u32, k_demo_mac[1]);
    const lsw: u32 = (@as(u32, k_demo_mac[2]) << 24) | (@as(u32, k_demo_mac[3]) << 16) | (@as(u32, k_demo_mac[4]) << 8) | @as(u32, k_demo_mac[5]);
    _ = _nxe_ip_interface_physical_address_set(&s_ip, 0, msw, lsw, NX_TRUE);
    return NX_SUCCESS;
}

fn netxBringUp() u32 {
    var s = netxCreateIp();
    if (s != NX_SUCCESS) return s;
    s = _nxe_arp_enable(&s_ip, @ptrCast(&s_arp_cache), @sizeOf(@TypeOf(s_arp_cache)));
    if (s != NX_SUCCESS) return s;
    s = _nxe_tcp_enable(&s_ip);
    if (s != NX_SUCCESS) return s;
    _ = _nxe_icmp_enable(&s_ip);
    _ = _nxe_ip_fragment_enable(&s_ip);
    s = _nxe_tcp_socket_create(&s_ip, &s_echo_socket, &s_socket_name, NX_IP_NORMAL, NX_FRAGMENT_OKAY, k_demo_socket_ttl, k_demo_recv_window, null, null, @sizeOf(NxTcpSocket));
    if (s != NX_SUCCESS) return s;
    return _nxe_tcp_server_socket_listen(&s_ip, k_demo_echo_port, &s_echo_socket, k_demo_packet_count, null);
}

fn echoLoop() noreturn {
    while (true) {
        var s = _nxe_tcp_server_socket_accept(&s_echo_socket, NX_WAIT_FOREVER);
        if (s != NX_SUCCESS) {
            demoPrint("[netx] accept failed; relistening\r\n");
            _ = _nxe_tcp_server_socket_unaccept(&s_echo_socket);
            _ = _nxe_tcp_server_socket_relisten(&s_ip, k_demo_echo_port, &s_echo_socket);
            continue;
        }
        while (true) {
            var rx_pkt: ?*NxPacket = null;
            s = _nxe_tcp_socket_receive(&s_echo_socket, &rx_pkt, NX_WAIT_FOREVER);
            if (s != NX_SUCCESS) break;
            const pkt = rx_pkt orelse break;
            var peer_ip: u32 = 0;
            var peer_port: u32 = 0;
            _ = _nxe_tcp_socket_peer_info_get(&s_echo_socket, &peer_ip, &peer_port);
            const length = pkt.nx_packet_length;
            if (_nxe_tcp_socket_send(&s_echo_socket, &rx_pkt, NX_WAIT_FOREVER) != NX_SUCCESS) {
                _ = _nxe_packet_release(&rx_pkt);
            }
            logEcho(length, peer_ip);
        }
        _ = _nxe_tcp_socket_disconnect(&s_echo_socket, NX_NO_WAIT);
        _ = _nxe_tcp_server_socket_unaccept(&s_echo_socket);
        _ = _nxe_tcp_server_socket_relisten(&s_ip, k_demo_echo_port, &s_echo_socket);
    }
}

fn threadEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    demoPrint("[netx] bringing NetX Duo up...\r\n");
    if (netxBringUp() != NX_SUCCESS) {
        demoPrint("[netx] bring-up failed\r\n");
        return;
    }
    demoPrint("[netx] listening on TCP/7 at 192.168.1.42\r\n");
    demoPrint("eth: ip=192.168.1.42 port=7 proto=tcp\r\n");
    demoPrint("eth: ready\r\n");
    echoLoop();
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    _nx_system_initialize();
    _ = _txe_thread_create(&s_demo_thread, &s_thread_name, &threadEntry, 0, @ptrCast(&s_demo_stack), s_demo_stack.len, k_demo_app_thread_pri, k_demo_app_thread_pri, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread));
}

pub fn main() void {
    const cfg = BringupCfg{ .console_baud = k_demo_baud };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_board_ethernet_init() != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    demoPrint("[netx] booting RTOS + TCP/IP...\r\n");
    _tx_initialize_kernel_enter();
    panicHalt();
}
