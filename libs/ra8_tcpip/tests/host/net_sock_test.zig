//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests verifying `net_sock.zig` close/delete paths propagate stack
//! errors instead of silently swallowing them with `catch {}`.

const std = @import("std");
const testing = std.testing;
const tcpip = @import("ra8_tcpip");
const nt = @import("net_types");
const rt = @import("net_runtime");
const net_ip = rt.net_ip;
const net_sock = rt.net_sock;

export fn _tx_thread_create(_: *anyopaque, _: [*]u8, _: *const fn (usize) callconv(.c) void, _: usize, _: ?*anyopaque, _: usize, _: u32, _: u32, _: usize, _: u32) callconv(.c) u32 {
    return 0;
}
export fn _tx_thread_terminate(_: *anyopaque) callconv(.c) u32 {
    return 0;
}
export fn _tx_thread_delete(_: *anyopaque) callconv(.c) u32 {
    return 0;
}
export fn _tx_thread_sleep(_: usize) callconv(.c) u32 {
    return 0;
}
export fn _tx_mutex_create(_: *anyopaque, _: [*]u8, _: u32) callconv(.c) u32 {
    return 0;
}
export fn _tx_mutex_delete(_: *anyopaque) callconv(.c) u32 {
    return 0;
}
export fn _tx_mutex_get(_: *anyopaque, _: usize) callconv(.c) u32 {
    return 0;
}
export fn _tx_mutex_put(_: *anyopaque) callconv(.c) u32 {
    return 0;
}

fn setupIpSlot(ip: *nt.NxIp) *net_ip.IpSlot {
    const slot = &net_ip.s_ip_slots[0];
    slot.* = .{
        .in_use = true,
        .ip_ptr = ip,
        .stack = tcpip.stack.Stack.init(.{
            .mac = tcpip.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x02 }),
            .ip = tcpip.types.Ipv4Addr.init(192, 0, 2, 20),
            .subnet_mask = tcpip.types.Ipv4Addr.init(255, 255, 255, 0),
            .gateway = tcpip.types.Ipv4Addr.init(192, 0, 2, 1),
        }),
        .udp_enabled = true,
        .tcp_enabled = true,
    };
    return slot;
}

test "nx_tcp_socket_disconnect, unaccept, and delete propagate stale handle errors" {
    var ip: nt.NxIp = .{};
    const slot = setupIpSlot(&ip);
    defer slot.in_use = false;

    var sock: nt.NxTcpSocket = .{};
    try testing.expectEqual(nt.NX_SUCCESS, net_sock._nx_tcp_socket_create(&ip, &sock, null, 0, 0, 64, 1024, null, null));

    // Start a non-blocking TCP connect so conn_handle is populated, then abort it directly in the stack.
    try testing.expectEqual(
        nt.NX_NOT_SUCCESSFUL,
        net_sock.nx_tcp_client_socket_connect(&sock, 0xC000_0201, 8080, nt.NX_NO_WAIT),
    );
    try slot.stack.tcpAbort(.{ .index = 0, .generation = 1 });
    try testing.expectEqual(nt.NX_NOT_CONNECTED, net_sock.nx_tcp_socket_disconnect(&sock, nt.NX_NO_WAIT));

    // Re-connect and stale-abort for unaccept path.
    try testing.expectEqual(
        nt.NX_NOT_SUCCESSFUL,
        net_sock.nx_tcp_client_socket_connect(&sock, 0xC000_0201, 8081, nt.NX_NO_WAIT),
    );
    try slot.stack.tcpAbort(.{ .index = 0, .generation = 2 });
    try testing.expectEqual(nt.NX_NOT_CONNECTED, net_sock.nx_tcp_server_socket_unaccept(&sock));

    // Re-connect and stale-abort for delete path; slot must still be cleared.
    try testing.expectEqual(
        nt.NX_NOT_SUCCESSFUL,
        net_sock.nx_tcp_client_socket_connect(&sock, 0xC000_0201, 8082, nt.NX_NO_WAIT),
    );
    try slot.stack.tcpAbort(.{ .index = 0, .generation = 3 });
    try testing.expectEqual(nt.NX_NOT_CONNECTED, net_sock.nx_tcp_socket_delete(&sock));
    try testing.expectEqual(@as(usize, 0), sock.nx_tcp_socket_id);
}

test "nx_udp_socket_delete succeeds on unbound socket and clears socket id" {
    var ip: nt.NxIp = .{};
    const slot = setupIpSlot(&ip);
    defer slot.in_use = false;

    var sock: nt.NxUdpSocket = .{};
    try testing.expectEqual(nt.NX_SUCCESS, net_sock._nx_udp_socket_create(&ip, &sock, null, 0, 0, 64, 4));
    try testing.expectEqual(nt.NX_SUCCESS, net_sock.nx_udp_socket_delete(&sock));
    try testing.expectEqual(@as(usize, 0), sock.nx_udp_socket_id);
}
