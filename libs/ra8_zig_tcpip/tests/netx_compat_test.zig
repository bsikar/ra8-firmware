//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const pool_compat = @import("netx_compat_pool");
const nt = pool_compat.nt;

test "netx_compat_pool create, allocate, append, extract, release" {
    var mem: [8192]u8 align(8) = @splat(0);
    var pool: nt.NxPacketPool = .{};
    try std.testing.expectEqual(nt.NX_SUCCESS, pool_compat._nxe_packet_pool_create(&pool, null, 1536, &mem, mem.len, @sizeOf(nt.NxPacketPool)));
    try std.testing.expect(pool.nx_packet_pool_total >= 4);

    var pkt_opt: ?*nt.NxPacket = null;
    try std.testing.expectEqual(nt.NX_SUCCESS, pool_compat.nx_packet_allocate(&pool, &pkt_opt, 0, nt.NX_NO_WAIT));
    const pkt = pkt_opt orelse return error.OutOfMemory;

    const msg = "hello-netx";
    try std.testing.expectEqual(nt.NX_SUCCESS, pool_compat.nx_packet_data_append(pkt, msg.ptr, msg.len, &pool, nt.NX_NO_WAIT));
    var len: c_ulong = 0;
    try std.testing.expectEqual(nt.NX_SUCCESS, pool_compat.nx_packet_length_get(pkt, &len));
    try std.testing.expectEqual(@as(c_ulong, msg.len), len);

    var out: [16]u8 = @splat(0);
    var copied: c_ulong = 0;
    try std.testing.expectEqual(nt.NX_SUCCESS, pool_compat.nx_packet_data_retrieve(pkt, &out, &copied));
    try std.testing.expectEqualSlices(u8, msg, out[0..@intCast(copied)]);

    var rel_ptr: ?*nt.NxPacket = pkt;
    try std.testing.expectEqual(nt.NX_SUCCESS, pool_compat._nxe_packet_release(&rel_ptr));
    try std.testing.expect(rel_ptr == null);
    try std.testing.expectEqual(nt.NX_SUCCESS, pool_compat.nx_packet_pool_delete(&pool));
}
