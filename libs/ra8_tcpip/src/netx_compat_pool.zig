//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo C-ABI packet pool compatibility layer over caller-supplied memory.

const std = @import("std");
pub const nt = @import("netx_compat_types");

const k_headroom: usize = 32;

fn alignUp(v: usize, align_bytes: usize) usize {
    return (v + align_bytes - 1) & ~(align_bytes - 1);
}

pub export fn _nx_packet_pool_create(
    pool_opt: ?*nt.NxPacketPool,
    name_opt: ?[*:0]u8,
    payload_size: c_ulong,
    pool_start_opt: ?*anyopaque,
    pool_size: c_ulong,
) callconv(.c) c_uint {
    const pool = pool_opt orelse return nt.NX_PTR_ERROR;
    const raw_mem = pool_start_opt orelse return nt.NX_PTR_ERROR;
    if (payload_size == 0 or pool_size == 0) return nt.NX_SIZE_ERROR;

    const base_addr = alignUp(@intFromPtr(raw_mem), @alignOf(nt.NxPacket));
    const end_addr = @intFromPtr(raw_mem) + @as(usize, @intCast(pool_size));
    if (base_addr >= end_addr) return nt.NX_SIZE_ERROR;

    const pkt_hdr_sz = alignUp(@sizeOf(nt.NxPacket), 8);
    const data_stride = alignUp(@as(usize, @intCast(payload_size)) + k_headroom, 8);
    const slot_stride = pkt_hdr_sz + data_stride;
    if (end_addr - base_addr < slot_stride) return nt.NX_SIZE_ERROR;

    const count: usize = (end_addr - base_addr) / slot_stride;
    pool.* = .{};
    pool.nx_packet_pool_id = nt.NX_POOL_ID;
    pool.nx_packet_pool_name = name_opt;
    pool.nx_packet_pool_payload_size = payload_size;
    pool.nx_packet_pool_start = @ptrFromInt(base_addr);
    pool.nx_packet_pool_size = pool_size;
    pool.nx_packet_pool_total = @intCast(count);
    pool.nx_packet_pool_available = @intCast(count);

    var head: ?*nt.NxPacket = null;
    var i: usize = count;
    while (i > 0) {
        i -= 1;
        const slot_addr = base_addr + i * slot_stride;
        const pkt: *nt.NxPacket = @ptrFromInt(slot_addr);
        const data_ptr: [*]u8 = @ptrFromInt(slot_addr + pkt_hdr_sz);
        pkt.* = .{
            .nx_packet_pool_owner = pool,
            .nx_packet_queue_next = head,
            .nx_packet_data_start = data_ptr,
            .nx_packet_data_end = data_ptr + data_stride,
            .nx_packet_prepend_ptr = data_ptr + k_headroom,
            .nx_packet_append_ptr = data_ptr + k_headroom,
        };
        head = pkt;
    }
    pool.nx_packet_pool_available_list = head;
    return nt.NX_SUCCESS;
}

pub export fn _nxe_packet_pool_create(
    pool_opt: ?*nt.NxPacketPool,
    name_opt: ?[*:0]u8,
    payload_size: c_ulong,
    pool_start_opt: ?*anyopaque,
    pool_size: c_ulong,
    cb_size: c_uint,
) callconv(.c) c_uint {
    if (cb_size != @sizeOf(nt.NxPacketPool)) return nt.NX_PTR_ERROR;
    return _nx_packet_pool_create(pool_opt, name_opt, payload_size, pool_start_opt, pool_size);
}

pub export fn nx_packet_pool_delete(pool_opt: ?*nt.NxPacketPool) callconv(.c) c_uint {
    const pool = pool_opt orelse return nt.NX_PTR_ERROR;
    if (pool.nx_packet_pool_id != nt.NX_POOL_ID) return nt.NX_PTR_ERROR;
    pool.* = .{};
    return nt.NX_SUCCESS;
}

pub export fn _nxe_packet_pool_delete(pool_opt: ?*nt.NxPacketPool) callconv(.c) c_uint {
    return nx_packet_pool_delete(pool_opt);
}

pub export fn nx_packet_allocate(
    pool_opt: ?*nt.NxPacketPool,
    packet_ptr_opt: ?*?*nt.NxPacket,
    _: c_uint,
    _: c_ulong,
) callconv(.c) c_uint {
    const pool = pool_opt orelse return nt.NX_PTR_ERROR;
    const out = packet_ptr_opt orelse return nt.NX_PTR_ERROR;
    if (pool.nx_packet_pool_id != nt.NX_POOL_ID) return nt.NX_PTR_ERROR;
    const pkt = pool.nx_packet_pool_available_list orelse {
        out.* = null;
        return nt.NX_NO_PACKET;
    };
    pool.nx_packet_pool_available_list = pkt.nx_packet_queue_next;
    pool.nx_packet_pool_available -= 1;
    pkt.nx_packet_queue_next = null;
    pkt.nx_packet_next = null;
    pkt.nx_packet_last = null;
    if (pkt.nx_packet_data_start) |ds| {
        pkt.nx_packet_prepend_ptr = ds + k_headroom;
        pkt.nx_packet_append_ptr = ds + k_headroom;
    }
    pkt.nx_packet_length = 0;
    pkt.nx_packet_address.nx_packet_interface_ptr = null;
    out.* = pkt;
    return nt.NX_SUCCESS;
}

pub export fn _nxe_packet_allocate(
    pool_opt: ?*nt.NxPacketPool,
    packet_ptr_opt: ?*?*nt.NxPacket,
    packet_type: c_uint,
    wait_option: c_ulong,
) callconv(.c) c_uint {
    return nx_packet_allocate(pool_opt, packet_ptr_opt, packet_type, wait_option);
}

pub export fn nx_packet_release(pkt_opt: ?*nt.NxPacket) callconv(.c) c_uint {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    const pool = pkt.nx_packet_pool_owner orelse return nt.NX_PTR_ERROR;
    if (pool.nx_packet_pool_id != nt.NX_POOL_ID) return nt.NX_PTR_ERROR;
    pkt.nx_packet_next = null;
    pkt.nx_packet_last = null;
    pkt.nx_packet_length = 0;
    pkt.nx_packet_queue_next = pool.nx_packet_pool_available_list;
    pool.nx_packet_pool_available_list = pkt;
    pool.nx_packet_pool_available += 1;
    return nt.NX_SUCCESS;
}

pub export fn _nxe_packet_release(pkt_ptr_opt: ?*?*nt.NxPacket) callconv(.c) c_uint {
    const ptr = pkt_ptr_opt orelse return nt.NX_PTR_ERROR;
    const pkt = ptr.* orelse return nt.NX_PTR_ERROR;
    ptr.* = null;
    return nx_packet_release(pkt);
}

pub export fn nx_packet_transmit_release(pkt_opt: ?*nt.NxPacket) callconv(.c) c_uint {
    return nx_packet_release(pkt_opt);
}

pub export fn _nxe_packet_transmit_release(pkt_ptr_opt: ?*?*nt.NxPacket) callconv(.c) c_uint {
    return _nxe_packet_release(pkt_ptr_opt);
}

pub export fn nx_packet_data_append(
    pkt_opt: ?*nt.NxPacket,
    data_opt: ?*const anyopaque,
    data_size: c_ulong,
    _: ?*nt.NxPacketPool,
    _: c_ulong,
) callconv(.c) c_uint {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    if (data_size == 0) return nt.NX_SUCCESS;
    const src: [*]const u8 = @ptrCast(data_opt orelse return nt.NX_PTR_ERROR);
    const app = pkt.nx_packet_append_ptr orelse return nt.NX_PTR_ERROR;
    const end = pkt.nx_packet_data_end orelse return nt.NX_PTR_ERROR;
    const sz: usize = @intCast(data_size);
    if (@intFromPtr(app) + sz > @intFromPtr(end)) return nt.NX_SIZE_ERROR;
    @memcpy(app[0..sz], src[0..sz]);
    pkt.nx_packet_append_ptr = app + sz;
    pkt.nx_packet_length += data_size;
    return nt.NX_SUCCESS;
}

pub export fn _nxe_packet_data_append(
    pkt_opt: ?*nt.NxPacket,
    data_opt: ?*const anyopaque,
    data_size: c_ulong,
    pool_opt: ?*nt.NxPacketPool,
    wait_option: c_ulong,
) callconv(.c) c_uint {
    return nx_packet_data_append(pkt_opt, data_opt, data_size, pool_opt, wait_option);
}

pub export fn nx_packet_data_extract_offset(
    pkt_opt: ?*const nt.NxPacket,
    offset: c_ulong,
    buf_opt: ?*anyopaque,
    buf_len: c_ulong,
    copied_opt: ?*c_ulong,
) callconv(.c) c_uint {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    const dst: [*]u8 = @ptrCast(buf_opt orelse return nt.NX_PTR_ERROR);
    const out_copied = copied_opt orelse return nt.NX_PTR_ERROR;
    const prepend = pkt.nx_packet_prepend_ptr orelse {
        out_copied.* = 0;
        return nt.NX_SUCCESS;
    };
    const off: usize = @intCast(offset);
    const total: usize = @intCast(pkt.nx_packet_length);
    if (off >= total) {
        out_copied.* = 0;
        return nt.NX_SUCCESS;
    }
    const take: usize = @min(total - off, @as(usize, @intCast(buf_len)));
    @memcpy(dst[0..take], prepend[off .. off + take]);
    out_copied.* = @intCast(take);
    return nt.NX_SUCCESS;
}

pub export fn nx_packet_data_retrieve(
    pkt_opt: ?*const nt.NxPacket,
    buf_opt: ?*anyopaque,
    copied_opt: ?*c_ulong,
) callconv(.c) c_uint {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    return nx_packet_data_extract_offset(pkt, 0, buf_opt, pkt.nx_packet_length, copied_opt);
}

pub export fn _nxe_packet_data_retrieve(
    pkt_opt: ?*const nt.NxPacket,
    buf_opt: ?*anyopaque,
    copied_opt: ?*c_ulong,
) callconv(.c) c_uint {
    return nx_packet_data_retrieve(pkt_opt, buf_opt, copied_opt);
}

pub export fn nx_packet_length_get(pkt_opt: ?*const nt.NxPacket, length_opt: ?*c_ulong) callconv(.c) c_uint {
    const pkt = pkt_opt orelse return nt.NX_PTR_ERROR;
    const out = length_opt orelse return nt.NX_PTR_ERROR;
    out.* = pkt.nx_packet_length;
    return nt.NX_SUCCESS;
}

// --- tests ---

test "netx_compat_pool create, allocate, append, extract, release" {
    var mem: [8192]u8 align(8) = @splat(0);
    var pool: nt.NxPacketPool = .{};
    try std.testing.expectEqual(nt.NX_SUCCESS, _nxe_packet_pool_create(&pool, null, 1536, &mem, mem.len, @sizeOf(nt.NxPacketPool)));
    try std.testing.expect(pool.nx_packet_pool_total >= 4);

    var pkt_opt: ?*nt.NxPacket = null;
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_allocate(&pool, &pkt_opt, 0, nt.NX_NO_WAIT));
    const pkt = pkt_opt orelse return error.OutOfMemory;

    const msg = "hello-netx";
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_data_append(pkt, msg.ptr, msg.len, &pool, nt.NX_NO_WAIT));
    var len: c_ulong = 0;
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_length_get(pkt, &len));
    try std.testing.expectEqual(@as(c_ulong, msg.len), len);

    var out: [16]u8 = @splat(0);
    var copied: c_ulong = 0;
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_data_retrieve(pkt, &out, &copied));
    try std.testing.expectEqualSlices(u8, msg, out[0..@intCast(copied)]);

    var rel_ptr: ?*nt.NxPacket = pkt;
    try std.testing.expectEqual(nt.NX_SUCCESS, _nxe_packet_release(&rel_ptr));
    try std.testing.expect(rel_ptr == null);
    try std.testing.expectEqual(nt.NX_SUCCESS, nx_packet_pool_delete(&pool));
}
