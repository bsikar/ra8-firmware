//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap ATT Prepare/Execute Long Write queue and per-connection pipelined
//! Notification / serialized Indication TX queue (Core v5.4 Vol 3 Part F 3.3.2 & 3.4.6).

const std = @import("std");
const types = @import("types.zig");
const att = @import("att.zig");
const hci = @import("hci.zig");
const l2cap = @import("l2cap.zig");

const BleError = types.BleError;

pub const max_prepare_entries: usize = 16;
pub const max_prepare_chunk_len: usize = 128;

pub const PrepareEntry = struct {
    in_use: bool = false,
    conn_handle: u12 = 0,
    attr_handle: u16 = 0,
    offset: u16 = 0,
    part: types.StaticBuf(max_prepare_chunk_len) = .{},
};

/// Static bounded queue holding ATT Prepare Write requests across connections.
pub const PrepareQueue = struct {
    entries: [max_prepare_entries]PrepareEntry = @splat(.{}),

    pub fn clear(self: *PrepareQueue) void {
        self.entries = @splat(.{});
    }

    pub fn clearConnection(self: *PrepareQueue, conn_handle: u12) void {
        for (&self.entries) |*e| {
            if (e.in_use and e.conn_handle == conn_handle) {
                e.* = .{};
            }
        }
    }

    pub fn countForConnection(self: *const PrepareQueue, conn_handle: u12) usize {
        var n: usize = 0;
        for (self.entries) |e| {
            if (e.in_use and e.conn_handle == conn_handle) n += 1;
        }
        return n;
    }

    pub fn totalCount(self: *const PrepareQueue) usize {
        var n: usize = 0;
        for (self.entries) |e| {
            if (e.in_use) n += 1;
        }
        return n;
    }

    pub fn enqueue(
        self: *PrepareQueue,
        conn_handle: u12,
        attr_handle: u16,
        offset: u16,
        part_value: []const u8,
    ) BleError!void {
        if (part_value.len > max_prepare_chunk_len) return error.InvalidLength;
        for (&self.entries) |*e| {
            if (!e.in_use) {
                e.* = .{
                    .in_use = true,
                    .conn_handle = conn_handle,
                    .attr_handle = attr_handle,
                    .offset = offset,
                };
                try e.part.set(part_value);
                return;
            }
        }
        return error.QueueFull;
    }
};

pub const max_tx_value_len: usize = 244;
pub const max_ntf_queue_depth: usize = 16;
pub const max_ind_queue_depth: usize = 8;

pub const TxItem = struct {
    value_handle: u16 = 0,
    value: types.StaticBuf(max_tx_value_len) = .{},
};

const ConnPipe = struct {
    in_use: bool = false,
    conn_handle: u12 = 0,
    ind_in_flight: bool = false,
    ind_in_flight_handle: u16 = 0,
    ntf_queue: types.FixedQueue(TxItem, max_ntf_queue_depth) = .{},
    ind_queue: types.FixedQueue(TxItem, max_ind_queue_depth) = .{},
};

/// Per-connection ATT Server notification/indication TX pipeline.
/// - Notifications are pipelined back-to-back as HCI flow-control credits permit.
/// - Indications are strictly serialized (1 in-flight per connection until
///   `ATT_HANDLE_VALUE_CFM` arrives per Core v5.4 Vol 3 Part F 3.3.2).
pub const TxPipeline = struct {
    conns: [types.max_connections]ConnPipe = @splat(.{}),

    ntf_enqueued: u32 = 0,
    ntf_sent: u32 = 0,
    ind_enqueued: u32 = 0,
    ind_sent: u32 = 0,
    ind_confirmed: u32 = 0,

    pub fn reset(self: *TxPipeline) void {
        self.conns = @splat(.{});
        self.ntf_enqueued = 0;
        self.ntf_sent = 0;
        self.ind_enqueued = 0;
        self.ind_sent = 0;
        self.ind_confirmed = 0;
    }

    pub fn clearConnection(self: *TxPipeline, conn_handle: u12) void {
        for (&self.conns) |*c| {
            if (c.in_use and c.conn_handle == conn_handle) {
                c.* = .{};
                return;
            }
        }
    }

    fn getOrAlloc(self: *TxPipeline, conn_handle: u12) BleError!*ConnPipe {
        for (&self.conns) |*c| {
            if (c.in_use and c.conn_handle == conn_handle) return c;
        }
        for (&self.conns) |*c| {
            if (!c.in_use) {
                c.* = .{ .in_use = true, .conn_handle = conn_handle };
                return c;
            }
        }
        return error.OutOfResources;
    }

    fn findConst(self: *const TxPipeline, conn_handle: u12) ?*const ConnPipe {
        for (&self.conns) |*c| {
            if (c.in_use and c.conn_handle == conn_handle) return c;
        }
        return null;
    }

    fn findMut(self: *TxPipeline, conn_handle: u12) ?*ConnPipe {
        for (&self.conns) |*c| {
            if (c.in_use and c.conn_handle == conn_handle) return c;
        }
        return null;
    }

    pub fn isIndicationInFlight(self: *const TxPipeline, conn_handle: u12) bool {
        const c = self.findConst(conn_handle) orelse return false;
        return c.ind_in_flight;
    }

    pub fn pendingNotifications(self: *const TxPipeline, conn_handle: u12) usize {
        const c = self.findConst(conn_handle) orelse return 0;
        return c.ntf_queue.len();
    }

    pub fn pendingIndications(self: *const TxPipeline, conn_handle: u12) usize {
        const c = self.findConst(conn_handle) orelse return 0;
        return c.ind_queue.len();
    }

    pub fn enqueueNotification(self: *TxPipeline, conn_handle: u12, value_handle: u16, value: []const u8) BleError!void {
        const c = try self.getOrAlloc(conn_handle);
        var item = TxItem{ .value_handle = value_handle };
        const clamped = value[0..@min(value.len, max_tx_value_len)];
        try item.value.set(clamped);
        try c.ntf_queue.push(item);
        self.ntf_enqueued +|= 1;
    }

    pub fn enqueueIndication(self: *TxPipeline, conn_handle: u12, value_handle: u16, value: []const u8) BleError!void {
        const c = try self.getOrAlloc(conn_handle);
        var item = TxItem{ .value_handle = value_handle };
        const clamped = value[0..@min(value.len, max_tx_value_len)];
        try item.value.set(clamped);
        try c.ind_queue.push(item);
        self.ind_enqueued +|= 1;
    }

    pub fn onIndicationConfirmed(self: *TxPipeline, conn_handle: u12) void {
        if (self.findMut(conn_handle)) |c| {
            if (c.ind_in_flight) {
                c.ind_in_flight = false;
                c.ind_in_flight_handle = 0;
                self.ind_confirmed +|= 1;
            }
        }
    }

    /// Drain queued notifications (pipelined) and at most one pending indication
    /// (when idle) for `conn_handle` into HCI `flow`.
    pub fn drainConnection(
        self: *TxPipeline,
        conn_handle: u12,
        conn_mtu: u16,
        flow: *hci.FlowControl,
    ) BleError!usize {
        const c = self.findMut(conn_handle) orelse return 0;
        var pushed: usize = 0;
        const max_v = @as(usize, @max(types.default_att_mtu, conn_mtu)) -| 3;

        // Single shared L2CAP frame buffer; encode ATT directly into l2_buf[4..] (zero copy).
        var l2_buf: [hci.max_l2cap_frame]u8 = undefined;

        // 1. Send at most one indication if none is currently awaiting confirmation.
        if (!c.ind_in_flight) {
            if (c.ind_queue.peek()) |item| {
                const val = item.value.slice()[0..@min(item.value.len, max_v)];
                const ind = try att.encode(l2_buf[4..], .{ .handle_value_ind = .{
                    .handle = item.value_handle,
                    .value = val,
                } }, conn_mtu);
                types.writeU16Le(l2_buf[0..2], @intCast(ind.len));
                types.writeU16Le(l2_buf[2..4], l2cap.Cid.att);
                flow.enqueueL2capFrame(conn_handle, l2_buf[0 .. 4 + ind.len]) catch |err| {
                    if (err == error.QueueFull) return pushed;
                    return err;
                };
                c.ind_in_flight = true;
                c.ind_in_flight_handle = item.value_handle;
                _ = c.ind_queue.pop();
                self.ind_sent +|= 1;
                pushed += 1;
            }
        }

        // 2. Pipeline all queued notifications while HCI ACL queue accepts fragments.
        while (c.ntf_queue.peek()) |item| {
            const val = item.value.slice()[0..@min(item.value.len, max_v)];
            const ntf = try att.encode(l2_buf[4..], .{ .handle_value_ntf = .{
                .handle = item.value_handle,
                .value = val,
            } }, conn_mtu);
            types.writeU16Le(l2_buf[0..2], @intCast(ntf.len));
            types.writeU16Le(l2_buf[2..4], l2cap.Cid.att);
            flow.enqueueL2capFrame(conn_handle, l2_buf[0 .. 4 + ntf.len]) catch |err| {
                if (err == error.QueueFull) break;
                return err;
            };
            _ = c.ntf_queue.pop();
            self.ntf_sent +|= 1;
            pushed += 1;
        }

        return pushed;
    }
};

const testing = std.testing;

test "TxPipeline serializes indications and pipelines notifications" {
    var pipe = TxPipeline{};
    var flow = hci.FlowControl{};
    flow.setLeBufferSize(251, 8);
    flow.onConnect(1);

    try pipe.enqueueIndication(1, 0x0010, "ind-1");
    try pipe.enqueueIndication(1, 0x0010, "ind-2");
    try pipe.enqueueNotification(1, 0x0012, "ntf-1");
    try pipe.enqueueNotification(1, 0x0012, "ntf-2");
    try pipe.enqueueNotification(1, 0x0012, "ntf-3");

    const n1 = try pipe.drainConnection(1, 247, &flow);
    // 1 indication + 3 pipelined notifications sent; 2nd indication stays queued!
    try testing.expectEqual(@as(usize, 4), n1);
    try testing.expect(pipe.isIndicationInFlight(1));
    try testing.expectEqual(@as(usize, 1), pipe.pendingIndications(1));
    try testing.expectEqual(@as(usize, 0), pipe.pendingNotifications(1));
    try testing.expectEqual(@as(u32, 1), pipe.ind_sent);
    try testing.expectEqual(@as(u32, 3), pipe.ntf_sent);

    // Draining again before confirmation must NOT send the 2nd indication.
    try testing.expectEqual(@as(usize, 0), try pipe.drainConnection(1, 247, &flow));

    // Confirmation releases 2nd indication.
    pipe.onIndicationConfirmed(1);
    try testing.expect(!pipe.isIndicationInFlight(1));
    const n2 = try pipe.drainConnection(1, 247, &flow);
    try testing.expectEqual(@as(usize, 1), n2);
    try testing.expect(pipe.isIndicationInFlight(1));
    try testing.expectEqual(@as(u32, 2), pipe.ind_sent);
}
