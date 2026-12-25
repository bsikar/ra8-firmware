//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded ACL -> L2CAP reassembler and LE credit-based HCI flow control
//! (command credits, LE ACL buffer pool, fragmentation, disconnect reclamation).
//! Zero heap allocation.

const types = @import("types.zig");
const hci = @import("hci.zig");

const BleError = types.BleError;
const Transport = types.Transport;
const PacketType = hci.PacketType;
const AclHeader = hci.AclHeader;
const DecodedAcl = hci.DecodedAcl;
const encodeAclH4 = hci.encodeAclH4;

/// Maximum reassembled L2CAP frame (4-byte L2CAP header + max ATT MTU).
pub const max_l2cap_frame: usize = 4 + types.max_att_mtu;

pub const ReassemblySlot = struct {
    active: bool = false,
    conn_handle: u12 = 0,
    expected_total: u16 = 0,
    buf: types.StaticBuf(max_l2cap_frame) = .{},

    pub fn reset(self: *ReassemblySlot) void {
        self.active = false;
        self.expected_total = 0;
        self.buf.clear();
    }
};

/// Reassembles fragmented inbound HCI ACL packets into complete L2CAP frames.
pub const AclReassembler = struct {
    slots: [types.max_connections]ReassemblySlot = @splat(.{}),

    pub fn clearConnection(self: *AclReassembler, handle: u12) void {
        for (&self.slots) |*s| {
            if (s.active and s.conn_handle == handle) {
                s.reset();
            }
        }
    }

    pub fn resetAll(self: *AclReassembler) void {
        for (&self.slots) |*s| s.reset();
    }

    fn findOrAlloc(self: *AclReassembler, handle: u12) BleError!*ReassemblySlot {
        for (&self.slots) |*s| {
            if (s.active and s.conn_handle == handle) return s;
        }
        for (&self.slots) |*s| {
            if (!s.active) {
                s.active = true;
                s.conn_handle = handle;
                s.expected_total = 0;
                s.buf.clear();
                return s;
            }
        }
        return error.OutOfResources;
    }

    /// Feed an inbound ACL packet. Returns a complete L2CAP frame slice once
    /// all fragments arrive, or `null` if more continuing fragments are needed.
    pub fn push(
        self: *AclReassembler,
        acl: DecodedAcl,
        out_frame: *[max_l2cap_frame]u8,
    ) BleError!?[]const u8 {
        const hdr = acl.header;
        if (hdr.pb == .reserved) return error.InvalidPdu;

        const is_first = (hdr.pb == .first_auto_flush or hdr.pb == .first_non_flush);
        if (is_first) {
            if (acl.payload.len < 4) {
                self.clearConnection(hdr.handle);
                return error.Truncated;
            }
            const l2cap_len = types.readU16Le(acl.payload[0..2]);
            const total: usize = 4 + @as(usize, l2cap_len);
            if (total > max_l2cap_frame) {
                self.clearConnection(hdr.handle);
                return error.InvalidLength;
            }
            if (acl.payload.len > total) {
                self.clearConnection(hdr.handle);
                return error.InvalidLength;
            }
            if (acl.payload.len == total) {
                self.clearConnection(hdr.handle);
                @memcpy(out_frame[0..total], acl.payload);
                return out_frame[0..total];
            }
            const slot = try self.findOrAlloc(hdr.handle);
            slot.buf.clear();
            try slot.buf.set(acl.payload);
            slot.expected_total = @intCast(total);
            return null;
        } else {
            var found: ?*ReassemblySlot = null;
            for (&self.slots) |*s| {
                if (s.active and s.conn_handle == hdr.handle and s.expected_total > 0) {
                    found = s;
                    break;
                }
            }
            const slot = found orelse return error.InvalidState;
            if (slot.buf.len + acl.payload.len > slot.expected_total) {
                slot.reset();
                return error.InvalidLength;
            }
            try slot.buf.append(acl.payload);
            if (slot.buf.len == slot.expected_total) {
                const total = slot.buf.len;
                @memcpy(out_frame[0..total], slot.buf.slice());
                slot.reset();
                return out_frame[0..total];
            }
            return null;
        }
    }
};

pub const QueuedH4 = struct {
    buf: types.StaticBuf(types.max_h4_packet) = .{},
    conn_handle: u12 = 0,
};

pub const ConnCredits = struct {
    in_use: bool = false,
    conn_handle: u12 = 0,
    outstanding: u16 = 0,
};

/// Manages HCI command credits, LE ACL buffer credits, ACL fragmentation,
/// backpressure queuing, and credit reclamation on disconnect.
pub const FlowControl = struct {
    cmd_credits: u8 = 1,
    le_acl_pkt_len: u16 = 27,
    le_acl_total_pkts: u16 = 4,
    le_acl_free_pkts: u16 = 4,

    cmd_queue: types.FixedQueue(QueuedH4, 16) = .{},
    acl_queue: types.FixedQueue(QueuedH4, 32) = .{},
    conns: [types.max_connections]ConnCredits = @splat(.{}),

    pub fn reset(self: *FlowControl) void {
        self.cmd_credits = 1;
        self.le_acl_pkt_len = 27;
        self.le_acl_total_pkts = 4;
        self.le_acl_free_pkts = 4;
        self.cmd_queue.clear();
        self.acl_queue.clear();
        self.conns = @splat(.{});
    }

    pub fn setLeBufferSize(self: *FlowControl, pkt_len: u16, total_pkts: u8) void {
        const clamped_len: u16 = if (pkt_len == 0)
            27
        else
            @min(pkt_len, @as(u16, types.max_hci_acl_payload));
        const clamped_pkts: u16 = if (total_pkts == 0) 4 else total_pkts;
        self.le_acl_pkt_len = clamped_len;
        self.le_acl_total_pkts = clamped_pkts;
        var total_out: u16 = 0;
        for (self.conns) |c| {
            if (c.in_use) total_out +|= c.outstanding;
        }
        self.le_acl_free_pkts = if (total_out >= clamped_pkts) 0 else clamped_pkts - total_out;
    }

    pub fn onCommandCredits(self: *FlowControl, num_pkts: u8) void {
        self.cmd_credits = num_pkts;
    }

    pub fn onConnect(self: *FlowControl, handle: u12) void {
        for (&self.conns) |*c| {
            if (c.in_use and c.conn_handle == handle) {
                c.outstanding = 0;
                return;
            }
        }
        for (&self.conns) |*c| {
            if (!c.in_use) {
                c.* = .{ .in_use = true, .conn_handle = handle, .outstanding = 0 };
                return;
            }
        }
    }

    pub fn onNumCompletedPackets(self: *FlowControl, handle: u12, completed: u16) void {
        for (&self.conns) |*c| {
            if (c.in_use and c.conn_handle == handle) {
                const reclaimed = @min(c.outstanding, completed);
                c.outstanding -= reclaimed;
                self.le_acl_free_pkts = @min(self.le_acl_total_pkts, self.le_acl_free_pkts +| reclaimed);
                return;
            }
        }
    }

    pub fn onDisconnect(self: *FlowControl, handle: u12) void {
        for (&self.conns) |*c| {
            if (c.in_use and c.conn_handle == handle) {
                self.le_acl_free_pkts = @min(self.le_acl_total_pkts, self.le_acl_free_pkts +| c.outstanding);
                c.* = .{};
                break;
            }
        }
        const n = self.acl_queue.len();
        var i: usize = 0;
        while (i < n) : (i += 1) {
            if (self.acl_queue.pop()) |item| {
                if (item.conn_handle != handle) {
                    self.acl_queue.push(item) catch {};
                }
            }
        }
    }

    pub fn enqueueCommand(self: *FlowControl, h4_cmd: []const u8) BleError!void {
        if (h4_cmd.len < 4 or h4_cmd[0] != @backingInt(PacketType.command)) {
            return error.InvalidPacketType;
        }
        var item = QueuedH4{};
        try item.buf.set(h4_cmd);
        try self.cmd_queue.push(item);
    }

    pub fn enqueueL2capFrame(self: *FlowControl, conn_handle: u12, l2cap_frame: []const u8) BleError!void {
        if (l2cap_frame.len < 4) return error.InvalidLength;
        const max_frag: usize = @max(@as(usize, 1), @as(usize, self.le_acl_pkt_len));
        const needed_frags = (l2cap_frame.len + max_frag - 1) / max_frag;
        if (self.acl_queue.len() + needed_frags > 32) return error.QueueFull;

        var offset: usize = 0;
        var first = true;
        while (offset < l2cap_frame.len) {
            const chunk_len = @min(max_frag, l2cap_frame.len - offset);
            const hdr = AclHeader{
                .handle = conn_handle,
                .pb = if (first) .first_non_flush else .continuing,
                .bc = .point_to_point,
                .data_len = @intCast(chunk_len),
            };
            var item = QueuedH4{ .conn_handle = conn_handle };
            const encoded = try encodeAclH4(&item.buf.data, hdr, l2cap_frame[offset .. offset + chunk_len]);
            item.buf.len = encoded.len;
            try self.acl_queue.push(item);
            offset += chunk_len;
            first = false;
        }
    }

    pub fn pump(self: *FlowControl, transport: Transport) BleError!usize {
        var sent: usize = 0;

        while (self.cmd_credits > 0 and !self.cmd_queue.isEmpty()) {
            const front = self.cmd_queue.peek().?;
            try transport.send(front.buf.slice());
            _ = self.cmd_queue.pop();
            self.cmd_credits -= 1;
            sent += 1;
        }

        while (self.le_acl_free_pkts > 0 and !self.acl_queue.isEmpty()) {
            const front = self.acl_queue.peek().?;
            try transport.send(front.buf.slice());
            const handle = front.conn_handle;
            _ = self.acl_queue.pop();
            self.le_acl_free_pkts -= 1;
            self.recordOutstanding(handle);
            sent += 1;
        }

        return sent;
    }

    fn recordOutstanding(self: *FlowControl, handle: u12) void {
        for (&self.conns) |*c| {
            if (c.in_use and c.conn_handle == handle) {
                c.outstanding +|= 1;
                return;
            }
        }
        self.onConnect(handle);
        for (&self.conns) |*c| {
            if (c.in_use and c.conn_handle == handle) {
                c.outstanding +|= 1;
                return;
            }
        }
    }
};
