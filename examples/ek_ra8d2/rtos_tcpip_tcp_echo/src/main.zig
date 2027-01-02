//! RTOS + TCP/IP echo demo for EK-RA8D2.

const rtos_rt = @import("rtos_runtime");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const nt = @import("net_types");

const ok: u16 = 0;

const demo_baud: u32 = 115200;
const demo_thread_stack: usize = 8192;
const demo_ip_thread_pri: u32 = 1;
const demo_app_thread_pri: u32 = 8;
const demo_packet_size: u32 = 1568;
const demo_packet_count: u32 = 16;
const demo_pool_bytes: usize = 32768;
const demo_ip_stack: usize = 4096;
const demo_arp_cache: usize = 1024;
const demo_echo_port: u16 = 7;
const demo_recv_window: usize = 4096;
const demo_socket_ttl: u8 = 64;
const demo_log_buf_bytes: usize = 80;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

comptime {}

const ra8_board_ethernet_init = board.ethernet.init;
const ra8_isr_globals_enable = hal.isr.enableGlobals;

const demo_mac = [6]u8{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 };
const demo_ip = [4]u8{ 192, 168, 1, 42 };
const demo_mask = [4]u8{ 255, 255, 255, 0 };

var packet_pool: nt.PacketPool = .{};
var ip_val: nt.IpStack = .{};
var echo_socket: nt.TcpSocket = .{};
var pool_memory: [demo_pool_bytes]u8 align(8) = undefined;
var ip_stack: [demo_ip_stack]u8 align(8) = undefined;
var demo_thread: rtos_rt.Thread = .{};
var demo_stack: [demo_thread_stack]u8 align(8) = undefined;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn demoPrint(s: []const u8) void {
    _ = board.abi.ra8_board_uart_console_write(s.ptr, s.len);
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

fn logEcho(n: usize, peer_ip: u32) void {
    var buf: [demo_log_buf_bytes]u8 = undefined;
    var pos: usize = 0;
    pos = appendSlice(&buf, pos, "[tcpip] echoed ");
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

fn tcpipCreateIp() nt.NetError!void {
    try packet_pool.init("ra8_eth_pool", demo_packet_size, &pool_memory);
    nt.eth_driver_ra8_set_mac(&demo_mac);
    try ip_val.init(.{
        .name = "ra8_eth_ip",
        .ip_address = packIp(demo_ip),
        .subnet_mask = packIp(demo_mask),
        .pool = &packet_pool,
        .driver = nt.eth_driver_ra8,
        .worker_stack = &ip_stack,
        .worker_priority = demo_ip_thread_pri,
    });
    ip_val.setMac(0, demo_mac) catch {};
}

fn tcpipBringUp() nt.NetError!void {
    try tcpipCreateIp();
    try ip_val.enableArp(demo_arp_cache);
    try ip_val.enableTcp();
    ip_val.enableIcmp() catch {};
    try echo_socket.init(&ip_val, .{
        .name = "echo7",
        .recv_window = demo_recv_window,
        .ttl = demo_socket_ttl,
    });
    try echo_socket.listen(&ip_val, demo_echo_port, demo_packet_count);
}

fn echoLoop() noreturn {
    while (true) {
        echo_socket.accept(nt.wait_forever) catch {
            demoPrint("[tcpip] accept failed; relistening\r\n");
            echo_socket.unaccept() catch {};
            echo_socket.relisten(demo_echo_port) catch {};
            continue;
        };
        while (true) {
            var rx_pkt: ?*nt.Packet = echo_socket.receive(nt.wait_forever) catch break;
            const pkt = rx_pkt orelse break;
            const peer = echo_socket.peerInfo() catch nt.PeerEndpoint{};
            const length = pkt.len();
            echo_socket.sendOwned(&rx_pkt, nt.wait_forever) catch {
                nt.packetReleaseOwned(&rx_pkt);
            };
            logEcho(length, peer.ip);
        }
        echo_socket.disconnect(nt.no_wait) catch {};
        echo_socket.unaccept() catch {};
        echo_socket.relisten(demo_echo_port) catch {};
    }
}

fn threadEntry(thread_input: usize) void {
    _ = thread_input;
    demoPrint("[tcpip] bringing ra8_tcpip up...\r\n");
    tcpipBringUp() catch {
        demoPrint("[tcpip] bring-up failed\r\n");
        return;
    };
    demoPrint("[tcpip] listening on TCP/7 at 192.168.1.42\r\n");
    demoPrint("eth: ip=192.168.1.42 port=7 proto=tcp\r\n");
    demoPrint("eth: ready\r\n");
    echoLoop();
}

fn appDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    demo_thread.spawn(.{ .name = "tcpip_echo", .entry = &threadEntry, .stack = &demo_stack, .priority = demo_app_thread_pri }) catch {};
}

pub fn main() void {
    const cfg = BringupCfg{ .console_baud = demo_baud };
    var out = BringupOut{};
    if (board.bringup.run(@ptrCast(@alignCast(&cfg)), @ptrCast(@alignCast(&out))) != ok) panicHalt();
    if (ra8_board_ethernet_init() != ok) panicHalt();
    ra8_isr_globals_enable();
    demoPrint("[tcpip] booting RTOS + TCP/IP...\r\n");
    rtos_rt.setAppDefine(&appDefine);
    rtos_rt.enterKernel();
    panicHalt();
}
