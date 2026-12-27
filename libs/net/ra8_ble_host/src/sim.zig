//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic dual-peer simulated HCI Controller & Link-Layer loopback
//! connecting two `Host` instances (Central <-> Peripheral) over H4 HCI.
//! Models controller init responses, LE ACL buffer credits, advertising ->
//! scan reports, connection establishment, ACL forwarding, and LE encryption.
//! Zero heap allocation.

const std = @import("std");
const types = @import("types.zig");
const hci = @import("hci.zig");
const host_mod = @import("host.zig");

const BleError = types.BleError;
const BdAddr = types.BdAddr;
const AddrType = types.AddrType;

pub const PeerId = enum(u1) {
    central = 0,
    peripheral = 1,

    pub fn other(self: PeerId) PeerId {
        return if (self == .central) .peripheral else .central;
    }
};

pub const H4Msg = struct {
    buf: types.StaticBuf(types.max_h4_packet) = .{},
};

pub const PeerController = struct {
    bd_addr: BdAddr,
    random_addr: BdAddr = BdAddr.zero,
    has_random_addr: bool = false,
    adv_own_addr_type: AddrType = .public,
    adv_enabled: bool = false,
    adv_data: types.StaticBuf(types.max_adv_data) = .{},
    scan_enabled: bool = false,
    le_acl_pkt_len: u16 = 251,
    le_acl_total_pkts: u8 = 4,
    pending_credits: u16 = 0,
    /// Outbound H4 events/ACL queued from controller -> host.
    to_host: types.FixedQueue(H4Msg, 64) = .{},
    cmd_count: u32 = 0,
    acl_tx_count: u32 = 0,

    pub fn activeAddrType(self: *const PeerController, own_type: AddrType) AddrType {
        return if (own_type == .random and self.has_random_addr) .random else .public;
    }

    pub fn activeAddr(self: *const PeerController, own_type: AddrType) BdAddr {
        return if (own_type == .random and self.has_random_addr) self.random_addr else self.bd_addr;
    }

    fn pushToHost(self: *PeerController, raw: []const u8) BleError!void {
        var msg = H4Msg{};
        try msg.buf.set(raw);
        try self.to_host.push(msg);
    }

    fn emitCmdComplete(self: *PeerController, opcode: u16, status: u8, extra: []const u8) BleError!void {
        var evt: [96]u8 = undefined;
        if (extra.len > evt.len - 7) return error.BufferTooSmall;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.command_complete;
        evt[2] = @intCast(4 + extra.len);
        evt[3] = 1; // num_hci_command_packets
        types.writeU16Le(evt[4..6], opcode);
        evt[6] = status;
        if (extra.len > 0) @memcpy(evt[7 .. 7 + extra.len], extra);
        try self.pushToHost(evt[0 .. 7 + extra.len]);
    }

    fn emitCmdStatus(self: *PeerController, opcode: u16, status: u8) BleError!void {
        var evt: [7]u8 = undefined;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.command_status;
        evt[2] = 4;
        evt[3] = status;
        evt[4] = 1;
        types.writeU16Le(evt[5..7], opcode);
        try self.pushToHost(&evt);
    }

    fn emitNumCompleted(self: *PeerController, handle: u12, count: u16) BleError!void {
        var evt: [8]u8 = undefined;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.num_completed_packets;
        evt[2] = 5;
        evt[3] = 1;
        types.writeU16Le(evt[4..6], handle);
        types.writeU16Le(evt[6..8], count);
        try self.pushToHost(&evt);
    }

    fn emitLeConnComplete(
        self: *PeerController,
        handle: u12,
        role: types.Role,
        peer_addr_type: AddrType,
        peer_addr: BdAddr,
    ) BleError!void {
        var evt: [22]u8 = @splat(0);
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.le_meta;
        evt[2] = 19;
        evt[3] = hci.LeSubevent.connection_complete;
        evt[4] = hci.Status.success;
        types.writeU16Le(evt[5..7], handle);
        evt[7] = @backingInt(role);
        evt[8] = @backingInt(peer_addr_type);
        @memcpy(evt[9..15], &peer_addr.bytes);
        types.writeU16Le(evt[15..17], 0x0018); // 30 ms
        types.writeU16Le(evt[17..19], 0x0000);
        types.writeU16Le(evt[19..21], 0x00C8); // 2000 ms
        evt[21] = 0;
        try self.pushToHost(&evt);
    }

    fn emitDisconnComplete(self: *PeerController, handle: u12, reason: u8) BleError!void {
        var evt: [7]u8 = undefined;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.disconnection_complete;
        evt[2] = 4;
        evt[3] = hci.Status.success;
        types.writeU16Le(evt[4..6], handle);
        evt[6] = reason;
        try self.pushToHost(&evt);
    }

    fn emitEncChange(self: *PeerController, handle: u12, status: u8, enabled: u8) BleError!void {
        var evt: [7]u8 = undefined;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.encryption_change;
        evt[2] = 4;
        evt[3] = status;
        types.writeU16Le(evt[4..6], handle);
        evt[6] = enabled;
        try self.pushToHost(&evt);
    }

    fn emitConnUpdateComplete(
        self: *PeerController,
        handle: u12,
        status: u8,
        interval: u16,
        latency: u16,
        timeout: u16,
    ) BleError!void {
        var evt: [13]u8 = undefined;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.le_meta;
        evt[2] = 10;
        evt[3] = hci.LeSubevent.connection_update_complete;
        evt[4] = status;
        types.writeU16Le(evt[5..7], handle);
        types.writeU16Le(evt[7..9], interval);
        types.writeU16Le(evt[9..11], latency);
        types.writeU16Le(evt[11..13], timeout);
        try self.pushToHost(&evt);
    }

    fn emitLtkRequest(self: *PeerController, handle: u12, rand: []const u8, ediv: []const u8) BleError!void {
        var evt: [16]u8 = undefined;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.le_meta;
        evt[2] = 13;
        evt[3] = hci.LeSubevent.ltk_request;
        types.writeU16Le(evt[4..6], handle);
        @memcpy(evt[6..14], rand[0..8]);
        @memcpy(evt[14..16], ediv[0..2]);
        try self.pushToHost(&evt);
    }
};

/// Deterministic fault-injection controls for virtual-HCI torture testing.
pub const FaultConfig = struct {
    drop_next_central_acl: u32 = 0,
    drop_next_periph_acl: u32 = 0,
    drop_acl_every_n: u32 = 0,
    delay_credits: bool = false,
    acl_seen: u32 = 0,
    dropped_acl_count: u32 = 0,
};

/// Dual-peer simulated Link Layer + HCI controllers.
pub const Loopback = struct {
    central: PeerController,
    peripheral: PeerController,
    connected: bool = false,
    conn_handle: u12 = 0x0001,
    central_ltk: ?[16]u8 = null,
    faults: FaultConfig = .{},

    pub fn init(central_addr: BdAddr, peripheral_addr: BdAddr) Loopback {
        return .{
            .central = .{ .bd_addr = central_addr },
            .peripheral = .{ .bd_addr = peripheral_addr },
        };
    }

    pub fn setAclLimits(self: *Loopback, pkt_len: u16, total_pkts: u8) void {
        self.central.le_acl_pkt_len = pkt_len;
        self.central.le_acl_total_pkts = total_pkts;
        self.peripheral.le_acl_pkt_len = pkt_len;
        self.peripheral.le_acl_total_pkts = total_pkts;
    }

    pub fn transportFor(self: *Loopback, peer: PeerId) types.Transport {
        return .{
            .ctx = self,
            .send_h4 = switch (peer) {
                .central => sendFromCentral,
                .peripheral => sendFromPeripheral,
            },
        };
    }

    fn sendFromCentral(ctx: ?*anyopaque, h4_pkt: []const u8) BleError!void {
        const raw = ctx orelse return error.InvalidState;
        const self: *Loopback = @ptrCast(@alignCast(raw));
        return self.onHostTx(.central, h4_pkt);
    }

    fn sendFromPeripheral(ctx: ?*anyopaque, h4_pkt: []const u8) BleError!void {
        const raw = ctx orelse return error.InvalidState;
        const self: *Loopback = @ptrCast(@alignCast(raw));
        return self.onHostTx(.peripheral, h4_pkt);
    }

    fn ctrl(self: *Loopback, peer: PeerId) *PeerController {
        return if (peer == .central) &self.central else &self.peripheral;
    }

    fn onHostTx(self: *Loopback, peer: PeerId, raw: []const u8) BleError!void {
        const pkt = try hci.decodeH4(raw);
        const me = self.ctrl(peer);
        const other = self.ctrl(peer.other());

        switch (pkt) {
            .command => |cmd| {
                me.cmd_count += 1;
                switch (cmd.opcode) {
                    hci.Opcode.reset => {
                        me.adv_enabled = false;
                        me.scan_enabled = false;
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                    },
                    hci.Opcode.read_local_version_info => {
                        const ver = [8]u8{ 11, 0, 0, 11, 0xE5, 0x02, 0, 0 };
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &ver);
                    },
                    hci.Opcode.read_bd_addr => {
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &me.bd_addr.bytes);
                    },
                    hci.Opcode.le_read_buffer_size => {
                        var b: [3]u8 = undefined;
                        types.writeU16Le(b[0..2], me.le_acl_pkt_len);
                        b[2] = me.le_acl_total_pkts;
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &b);
                    },
                    hci.Opcode.le_read_local_supported_features => {
                        const feat = [8]u8{ 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &feat);
                    },
                    hci.Opcode.le_set_random_address => {
                        if (cmd.params.len == 6) {
                            @memcpy(&me.random_addr.bytes, cmd.params[0..6]);
                            me.has_random_addr = true;
                        }
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                    },
                    hci.Opcode.le_set_advertising_parameters => {
                        if (cmd.params.len >= 6) {
                            me.adv_own_addr_type = AddrType.fromByte(cmd.params[5]) catch .public;
                        }
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                    },
                    hci.Opcode.le_set_advertising_data => {
                        if (cmd.params.len >= 1) {
                            const dlen: usize = @min(@as(usize, cmd.params[0]), types.max_adv_data);
                            if (1 + dlen <= cmd.params.len) {
                                try me.adv_data.set(cmd.params[1 .. 1 + dlen]);
                            }
                        }
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                    },
                    hci.Opcode.le_set_advertising_enable => {
                        me.adv_enabled = (cmd.params.len >= 1 and cmd.params[0] != 0);
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                        if (me.adv_enabled and other.scan_enabled) {
                            try self.emitAdvReport(peer, peer.other());
                        }
                    },
                    hci.Opcode.le_set_scan_enable => {
                        me.scan_enabled = (cmd.params.len >= 1 and cmd.params[0] != 0);
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                        if (me.scan_enabled and other.adv_enabled) {
                            try self.emitAdvReport(peer.other(), peer);
                        }
                    },
                    hci.Opcode.le_create_connection => {
                        try me.emitCmdStatus(cmd.opcode, hci.Status.success);
                        if (peer == .central and self.peripheral.adv_enabled and !self.connected) {
                            const own_c: AddrType = if (cmd.params.len >= 13)
                                (AddrType.fromByte(cmd.params[12]) catch .public)
                            else
                                .public;
                            self.connected = true;
                            self.peripheral.adv_enabled = false;
                            try self.central.emitLeConnComplete(
                                self.conn_handle,
                                .central,
                                self.peripheral.activeAddrType(self.peripheral.adv_own_addr_type),
                                self.peripheral.activeAddr(self.peripheral.adv_own_addr_type),
                            );
                            try self.peripheral.emitLeConnComplete(
                                self.conn_handle,
                                .peripheral,
                                self.central.activeAddrType(own_c),
                                self.central.activeAddr(own_c),
                            );
                        }
                    },
                    hci.Opcode.le_connection_update => {
                        try me.emitCmdStatus(cmd.opcode, hci.Status.success);
                        if (peer == .central and cmd.params.len == 14 and self.connected) {
                            const h: u12 = @truncate(types.readU16Le(cmd.params[0..2]) & 0x0FFF);
                            if (h == self.conn_handle) {
                                const int_max = types.readU16Le(cmd.params[4..6]);
                                const latency = types.readU16Le(cmd.params[6..8]);
                                const timeout = types.readU16Le(cmd.params[8..10]);
                                try self.central.emitConnUpdateComplete(h, hci.Status.success, int_max, latency, timeout);
                                try self.peripheral.emitConnUpdateComplete(h, hci.Status.success, int_max, latency, timeout);
                            }
                        }
                    },
                    hci.Opcode.disconnect => {
                        try me.emitCmdStatus(cmd.opcode, hci.Status.success);
                        if (self.connected) {
                            const reason: u8 = if (cmd.params.len >= 3) cmd.params[2] else hci.Status.remote_user_terminated;
                            self.connected = false;
                            self.central_ltk = null;
                            try self.central.emitDisconnComplete(self.conn_handle, if (peer == .central) hci.Status.local_host_terminated else reason);
                            try self.peripheral.emitDisconnComplete(self.conn_handle, if (peer == .peripheral) hci.Status.local_host_terminated else reason);
                        }
                    },
                    hci.Opcode.le_start_encryption => {
                        try me.emitCmdStatus(cmd.opcode, hci.Status.success);
                        if (peer == .central and cmd.params.len == 28 and self.connected) {
                            self.central_ltk = cmd.params[12..28].*;
                            // Trigger LE LTK Request on peripheral controller.
                            var evt: [16]u8 = undefined;
                            evt[0] = @backingInt(hci.PacketType.event);
                            evt[1] = hci.EventCode.le_meta;
                            evt[2] = 13;
                            evt[3] = hci.LeSubevent.ltk_request;
                            types.writeU16Le(evt[4..6], self.conn_handle);
                            @memcpy(evt[6..14], cmd.params[2..10]); // rand
                            @memcpy(evt[14..16], cmd.params[10..12]); // ediv
                            try self.peripheral.pushToHost(&evt);
                        }
                    },
                    hci.Opcode.le_ltk_request_reply => {
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                        if (peer == .peripheral and cmd.params.len == 18 and self.connected) {
                            const peer_ltk = cmd.params[2..18].*;
                            const match = if (self.central_ltk) |cltk|
                                std.mem.eql(u8, &cltk, &peer_ltk)
                            else
                                false;
                            if (match) {
                                try self.central.emitEncChange(self.conn_handle, hci.Status.success, 0x01);
                                try self.peripheral.emitEncChange(self.conn_handle, hci.Status.success, 0x01);
                            } else {
                                try self.central.emitEncChange(self.conn_handle, hci.Status.pin_or_key_missing, 0x00);
                                try self.peripheral.emitEncChange(self.conn_handle, hci.Status.pin_or_key_missing, 0x00);
                            }
                        }
                    },
                    hci.Opcode.le_ltk_request_negative_reply => {
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                        if (self.connected) {
                            try self.central.emitEncChange(self.conn_handle, hci.Status.pin_or_key_missing, 0x00);
                            try self.peripheral.emitEncChange(self.conn_handle, hci.Status.pin_or_key_missing, 0x00);
                        }
                    },
                    else => {
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                    },
                }
            },
            .acl => |acl| {
                me.acl_tx_count += 1;
                self.faults.acl_seen +|= 1;
                var should_drop = false;
                if (peer == .central and self.faults.drop_next_central_acl > 0) {
                    self.faults.drop_next_central_acl -= 1;
                    should_drop = true;
                } else if (peer == .peripheral and self.faults.drop_next_periph_acl > 0) {
                    self.faults.drop_next_periph_acl -= 1;
                    should_drop = true;
                } else if (self.faults.drop_acl_every_n > 0 and (self.faults.acl_seen % self.faults.drop_acl_every_n) == 0) {
                    should_drop = true;
                }

                if (should_drop) {
                    self.faults.dropped_acl_count +|= 1;
                } else if (self.connected and acl.header.handle == self.conn_handle) {
                    var fwd_hdr = acl.header;
                    if (fwd_hdr.pb == .first_non_flush) fwd_hdr.pb = .first_auto_flush;
                    var fwd_buf: [types.max_h4_packet]u8 = undefined;
                    const fwd = try hci.encodeAclH4(&fwd_buf, fwd_hdr, acl.payload);
                    try other.pushToHost(fwd);
                }

                if (self.faults.delay_credits) {
                    me.pending_credits +|= 1;
                } else {
                    try me.emitNumCompleted(acl.header.handle, 1);
                }
            },
            .event => return error.InvalidPacketType,
        }
    }

    fn emitAdvReport(self: *Loopback, advertiser: PeerId, scanner: PeerId) BleError!void {
        const adv = self.ctrl(advertiser);
        const scn = self.ctrl(scanner);
        const d = adv.adv_data.slice();
        var evt: [64]u8 = undefined;
        if (d.len > evt.len - 15) return error.BufferTooSmall;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.le_meta;
        evt[2] = @intCast(2 + 10 + d.len);
        evt[3] = hci.LeSubevent.advertising_report;
        evt[4] = 1; // num_reports
        evt[5] = 0x00; // ADV_IND
        const adv_type = adv.activeAddrType(adv.adv_own_addr_type);
        const adv_addr = adv.activeAddr(adv.adv_own_addr_type);
        evt[6] = @backingInt(adv_type);
        @memcpy(evt[7..13], &adv_addr.bytes);
        evt[13] = @intCast(d.len);
        if (d.len > 0) @memcpy(evt[14 .. 14 + d.len], d);
        evt[14 + d.len] = @bitCast(@as(i8, -48));
        try scn.pushToHost(evt[0 .. 15 + d.len]);
    }

    /// Inject an abrupt link-layer disconnect to both hosts mid-operation.
    pub fn forceDisconnect(self: *Loopback, reason: u8) BleError!void {
        if (!self.connected) return;
        self.connected = false;
        self.central_ltk = null;
        try self.central.emitDisconnComplete(self.conn_handle, reason);
        try self.peripheral.emitDisconnComplete(self.conn_handle, reason);
    }

    /// Release any deferred ACL flow-control credits when `faults.delay_credits` was set.
    pub fn releasePendingCredits(self: *Loopback) BleError!void {
        if (self.central.pending_credits > 0) {
            try self.central.emitNumCompleted(self.conn_handle, self.central.pending_credits);
            self.central.pending_credits = 0;
        }
        if (self.peripheral.pending_credits > 0) {
            try self.peripheral.emitNumCompleted(self.conn_handle, self.peripheral.pending_credits);
            self.peripheral.pending_credits = 0;
        }
    }

    /// Inject an arbitrary raw H4 frame directly into a peer's controller->host queue.
    pub fn injectRawH4(self: *Loopback, peer: PeerId, raw: []const u8) BleError!void {
        try self.ctrl(peer).pushToHost(raw);
    }

    /// Pump all queued H4 traffic in both directions until quiescent (bounded).
    pub fn drain(self: *Loopback, central_host: *host_mod.Host, peripheral_host: *host_mod.Host, max_steps: usize) BleError!usize {
        var steps: usize = 0;
        while (steps < max_steps) {
            var progressed = false;
            if (self.central.to_host.pop()) |msg| {
                try central_host.onH4Rx(msg.buf.slice());
                progressed = true;
                steps += 1;
            }
            if (self.peripheral.to_host.pop()) |msg| {
                try peripheral_host.onH4Rx(msg.buf.slice());
                progressed = true;
                steps += 1;
            }
            if ((try central_host.pumpTx()) > 0) progressed = true;
            if ((try peripheral_host.pumpTx()) > 0) progressed = true;
            if (!progressed) break;
        }
        return steps;
    }

    /// Drain while tolerating expected malformed-frame errors (for fault-injection torture tests).
    pub fn drainTolerant(self: *Loopback, central_host: *host_mod.Host, peripheral_host: *host_mod.Host, max_steps: usize) BleError!usize {
        var steps: usize = 0;
        while (steps < max_steps) {
            var progressed = false;
            if (self.central.to_host.pop()) |msg| {
                central_host.onH4Rx(msg.buf.slice()) catch {};
                progressed = true;
                steps += 1;
            }
            if (self.peripheral.to_host.pop()) |msg| {
                peripheral_host.onH4Rx(msg.buf.slice()) catch {};
                progressed = true;
                steps += 1;
            }
            if ((try central_host.pumpTx()) > 0) progressed = true;
            if ((try peripheral_host.pumpTx()) > 0) progressed = true;
            if (!progressed) break;
        }
        return steps;
    }
};

/// 3-node virtual HCI hub for concurrent dual-role testing (`RA8FW-1747`):
///   Node A (Central) <--Link AB (0x0001)--> Node B (Dual-Role: Peripheral + Central) <--Link BC (0x0002)--> Node C (Peripheral)
pub const DualRoleHub = struct {
    pub const NodeId = enum(u2) { a = 0, b = 1, c = 2 };
    pub const handle_ab: u12 = 0x0001;
    pub const handle_bc: u12 = 0x0002;

    nodes: [3]PeerController,
    link_ab_up: bool = false,
    link_bc_up: bool = false,
    ltk_ab: ?[16]u8 = null,
    ltk_bc: ?[16]u8 = null,

    pub fn init(addr_a: BdAddr, addr_b: BdAddr, addr_c: BdAddr) DualRoleHub {
        return .{
            .nodes = .{
                .{ .bd_addr = addr_a },
                .{ .bd_addr = addr_b },
                .{ .bd_addr = addr_c },
            },
        };
    }

    pub fn transportFor(self: *DualRoleHub, node: NodeId) types.Transport {
        return .{
            .ctx = self,
            .send_h4 = switch (node) {
                .a => sendA,
                .b => sendB,
                .c => sendC,
            },
        };
    }

    fn sendA(ctx: ?*anyopaque, pkt: []const u8) BleError!void {
        const raw = ctx orelse return error.InvalidState;
        const self: *DualRoleHub = @ptrCast(@alignCast(raw));
        return self.onHostTx(.a, pkt);
    }

    fn sendB(ctx: ?*anyopaque, pkt: []const u8) BleError!void {
        const raw = ctx orelse return error.InvalidState;
        const self: *DualRoleHub = @ptrCast(@alignCast(raw));
        return self.onHostTx(.b, pkt);
    }

    fn sendC(ctx: ?*anyopaque, pkt: []const u8) BleError!void {
        const raw = ctx orelse return error.InvalidState;
        const self: *DualRoleHub = @ptrCast(@alignCast(raw));
        return self.onHostTx(.c, pkt);
    }

    fn ctrl(self: *DualRoleHub, id: NodeId) *PeerController {
        return &self.nodes[@backingInt(id)];
    }

    fn emitAdv(self: *DualRoleHub, adv_id: NodeId, scn_id: NodeId) BleError!void {
        const adv = self.ctrl(adv_id);
        const scn = self.ctrl(scn_id);
        const d = adv.adv_data.slice();
        var evt: [64]u8 = undefined;
        if (d.len > evt.len - 15) return error.BufferTooSmall;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.le_meta;
        evt[2] = @intCast(2 + 10 + d.len);
        evt[3] = hci.LeSubevent.advertising_report;
        evt[4] = 1;
        evt[5] = 0x00;
        const at = adv.activeAddrType(adv.adv_own_addr_type);
        const aa = adv.activeAddr(adv.adv_own_addr_type);
        evt[6] = @backingInt(at);
        @memcpy(evt[7..13], &aa.bytes);
        evt[13] = @intCast(d.len);
        if (d.len > 0) @memcpy(evt[14 .. 14 + d.len], d);
        evt[14 + d.len] = @bitCast(@as(i8, -50));
        try scn.pushToHost(evt[0 .. 15 + d.len]);
    }

    fn onHostTx(self: *DualRoleHub, id: NodeId, raw: []const u8) BleError!void {
        const pkt = try hci.decodeH4(raw);
        const me = self.ctrl(id);
        switch (pkt) {
            .command => |cmd| {
                me.cmd_count += 1;
                switch (cmd.opcode) {
                    hci.Opcode.reset => {
                        me.adv_enabled = false;
                        me.scan_enabled = false;
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                    },
                    hci.Opcode.read_local_version_info => {
                        const ver = [8]u8{ 11, 0, 0, 11, 0xE5, 0x02, 0, 0 };
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &ver);
                    },
                    hci.Opcode.read_bd_addr => try me.emitCmdComplete(cmd.opcode, hci.Status.success, &me.bd_addr.bytes),
                    hci.Opcode.le_read_buffer_size => {
                        var b: [3]u8 = undefined;
                        types.writeU16Le(b[0..2], me.le_acl_pkt_len);
                        b[2] = me.le_acl_total_pkts;
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &b);
                    },
                    hci.Opcode.le_read_local_supported_features => {
                        const feat = [8]u8{ 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &feat);
                    },
                    hci.Opcode.le_set_random_address => {
                        if (cmd.params.len == 6) {
                            @memcpy(&me.random_addr.bytes, cmd.params[0..6]);
                            me.has_random_addr = true;
                        }
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                    },
                    hci.Opcode.le_set_advertising_parameters => {
                        if (cmd.params.len >= 6) me.adv_own_addr_type = AddrType.fromByte(cmd.params[5]) catch .public;
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                    },
                    hci.Opcode.le_set_advertising_data => {
                        if (cmd.params.len >= 1) {
                            const dlen: usize = @min(@as(usize, cmd.params[0]), types.max_adv_data);
                            if (1 + dlen <= cmd.params.len) try me.adv_data.set(cmd.params[1 .. 1 + dlen]);
                        }
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                    },
                    hci.Opcode.le_set_advertising_enable => {
                        me.adv_enabled = (cmd.params.len >= 1 and cmd.params[0] != 0);
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                        if (me.adv_enabled) {
                            if (id == .b and self.ctrl(.a).scan_enabled) try self.emitAdv(.b, .a);
                            if (id == .c and self.ctrl(.b).scan_enabled) try self.emitAdv(.c, .b);
                        }
                    },
                    hci.Opcode.le_set_scan_enable => {
                        me.scan_enabled = (cmd.params.len >= 1 and cmd.params[0] != 0);
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                        if (me.scan_enabled) {
                            if (id == .a and self.ctrl(.b).adv_enabled) try self.emitAdv(.b, .a);
                            if (id == .b and self.ctrl(.c).adv_enabled) try self.emitAdv(.c, .b);
                        }
                    },
                    hci.Opcode.le_create_connection => {
                        try me.emitCmdStatus(cmd.opcode, hci.Status.success);
                        const own_addr_type: AddrType = if (cmd.params.len >= 13) (AddrType.fromByte(cmd.params[12]) catch .public) else .public;
                        if (id == .a and self.ctrl(.b).adv_enabled and !self.link_ab_up) {
                            self.link_ab_up = true;
                            self.ctrl(.b).adv_enabled = false;
                            const b_c = self.ctrl(.b);
                            try self.ctrl(.a).emitLeConnComplete(handle_ab, .central, b_c.activeAddrType(b_c.adv_own_addr_type), b_c.activeAddr(b_c.adv_own_addr_type));
                            try self.ctrl(.b).emitLeConnComplete(handle_ab, .peripheral, me.activeAddrType(own_addr_type), me.activeAddr(own_addr_type));
                        } else if (id == .b and self.ctrl(.c).adv_enabled and !self.link_bc_up) {
                            self.link_bc_up = true;
                            self.ctrl(.c).adv_enabled = false;
                            const c_c = self.ctrl(.c);
                            try self.ctrl(.b).emitLeConnComplete(handle_bc, .central, c_c.activeAddrType(c_c.adv_own_addr_type), c_c.activeAddr(c_c.adv_own_addr_type));
                            try self.ctrl(.c).emitLeConnComplete(handle_bc, .peripheral, me.activeAddrType(own_addr_type), me.activeAddr(own_addr_type));
                        }
                    },
                    hci.Opcode.le_connection_update => {
                        try me.emitCmdStatus(cmd.opcode, hci.Status.success);
                        if (cmd.params.len == 14) {
                            const h: u12 = @truncate(types.readU16Le(cmd.params[0..2]) & 0x0FFF);
                            const int_max = types.readU16Le(cmd.params[4..6]);
                            const lat = types.readU16Le(cmd.params[6..8]);
                            const to = types.readU16Le(cmd.params[8..10]);
                            if (h == handle_ab and self.link_ab_up) {
                                try self.ctrl(.a).emitConnUpdateComplete(h, hci.Status.success, int_max, lat, to);
                                try self.ctrl(.b).emitConnUpdateComplete(h, hci.Status.success, int_max, lat, to);
                            } else if (h == handle_bc and self.link_bc_up) {
                                try self.ctrl(.b).emitConnUpdateComplete(h, hci.Status.success, int_max, lat, to);
                                try self.ctrl(.c).emitConnUpdateComplete(h, hci.Status.success, int_max, lat, to);
                            }
                        }
                    },
                    hci.Opcode.disconnect => {
                        try me.emitCmdStatus(cmd.opcode, hci.Status.success);
                        if (cmd.params.len >= 3) {
                            const h: u12 = @truncate(types.readU16Le(cmd.params[0..2]) & 0x0FFF);
                            const reason = cmd.params[2];
                            if (h == handle_ab and self.link_ab_up) {
                                self.link_ab_up = false;
                                self.ltk_ab = null;
                                try self.ctrl(.a).emitDisconnComplete(h, if (id == .a) hci.Status.local_host_terminated else reason);
                                try self.ctrl(.b).emitDisconnComplete(h, if (id == .b) hci.Status.local_host_terminated else reason);
                            } else if (h == handle_bc and self.link_bc_up) {
                                self.link_bc_up = false;
                                self.ltk_bc = null;
                                try self.ctrl(.b).emitDisconnComplete(h, if (id == .b) hci.Status.local_host_terminated else reason);
                                try self.ctrl(.c).emitDisconnComplete(h, if (id == .c) hci.Status.local_host_terminated else reason);
                            }
                        }
                    },
                    hci.Opcode.le_start_encryption => {
                        try me.emitCmdStatus(cmd.opcode, hci.Status.success);
                        if (cmd.params.len == 28) {
                            const h: u12 = @truncate(types.readU16Le(cmd.params[0..2]) & 0x0FFF);
                            if (h == handle_ab and id == .a and self.link_ab_up) {
                                self.ltk_ab = cmd.params[12..28].*;
                                try self.ctrl(.b).emitLtkRequest(h, cmd.params[2..10], cmd.params[10..12]);
                            } else if (h == handle_bc and id == .b and self.link_bc_up) {
                                self.ltk_bc = cmd.params[12..28].*;
                                try self.ctrl(.c).emitLtkRequest(h, cmd.params[2..10], cmd.params[10..12]);
                            }
                        }
                    },
                    hci.Opcode.le_ltk_request_reply => {
                        try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{});
                        if (cmd.params.len == 18) {
                            const h: u12 = @truncate(types.readU16Le(cmd.params[0..2]) & 0x0FFF);
                            const pltk = cmd.params[2..18].*;
                            if (h == handle_ab and id == .b and self.link_ab_up) {
                                const ok = if (self.ltk_ab) |c| std.mem.eql(u8, &c, &pltk) else false;
                                const st: u8 = if (ok) hci.Status.success else hci.Status.pin_or_key_missing;
                                const en: u8 = if (ok) 1 else 0;
                                try self.ctrl(.a).emitEncChange(h, st, en);
                                try self.ctrl(.b).emitEncChange(h, st, en);
                            } else if (h == handle_bc and id == .c and self.link_bc_up) {
                                const ok = if (self.ltk_bc) |c| std.mem.eql(u8, &c, &pltk) else false;
                                const st: u8 = if (ok) hci.Status.success else hci.Status.pin_or_key_missing;
                                const en: u8 = if (ok) 1 else 0;
                                try self.ctrl(.b).emitEncChange(h, st, en);
                                try self.ctrl(.c).emitEncChange(h, st, en);
                            }
                        }
                    },
                    else => try me.emitCmdComplete(cmd.opcode, hci.Status.success, &.{}),
                }
            },
            .acl => |acl| {
                me.acl_tx_count += 1;
                const dst_opt: ?NodeId = switch (acl.header.handle) {
                    handle_ab => if (self.link_ab_up) (if (id == .a) .b else if (id == .b) .a else null) else null,
                    handle_bc => if (self.link_bc_up) (if (id == .b) .c else if (id == .c) .b else null) else null,
                    else => null,
                };
                if (dst_opt) |dst| {
                    var fwd_hdr = acl.header;
                    if (fwd_hdr.pb == .first_non_flush) fwd_hdr.pb = .first_auto_flush;
                    var fwd_buf: [types.max_h4_packet]u8 = undefined;
                    const fwd = try hci.encodeAclH4(&fwd_buf, fwd_hdr, acl.payload);
                    try self.ctrl(dst).pushToHost(fwd);
                }
                try me.emitNumCompleted(acl.header.handle, 1);
            },
            .event => return error.InvalidPacketType,
        }
    }

    pub fn drain(
        self: *DualRoleHub,
        host_a: *host_mod.Host,
        host_b: *host_mod.Host,
        host_c: *host_mod.Host,
        max_steps: usize,
    ) BleError!usize {
        var steps: usize = 0;
        while (steps < max_steps) {
            var progressed = false;
            if (self.ctrl(.a).to_host.pop()) |msg| {
                try host_a.onH4Rx(msg.buf.slice());
                progressed = true;
                steps += 1;
            }
            if (self.ctrl(.b).to_host.pop()) |msg| {
                try host_b.onH4Rx(msg.buf.slice());
                progressed = true;
                steps += 1;
            }
            if (self.ctrl(.c).to_host.pop()) |msg| {
                try host_c.onH4Rx(msg.buf.slice());
                progressed = true;
                steps += 1;
            }
            if ((try host_a.pumpTx()) > 0) progressed = true;
            if ((try host_b.pumpTx()) > 0) progressed = true;
            if ((try host_c.pumpTx()) > 0) progressed = true;
            if (!progressed) break;
        }
        return steps;
    }
};

/// Deterministic PRNG implementing `types.Rng` for reproducible host tests.
pub const DeterministicRng = struct {
    prng: std.Random.DefaultPrng,

    pub fn init(seed: u64) DeterministicRng {
        return .{ .prng = std.Random.DefaultPrng.init(seed) };
    }

    pub fn rng(self: *DeterministicRng) types.Rng {
        return .{
            .ctx = self,
            .fill_bytes = fillThunk,
        };
    }

    fn fillThunk(ctx: ?*anyopaque, out: []u8) void {
        const raw = ctx orelse return;
        const self: *DeterministicRng = @ptrCast(@alignCast(raw));
        self.prng.random().bytes(out);
    }
};

test "sim transport and RNG thunks handle null ctx without optional unwrap panic" {
    const pkt = [_]u8{0x01};
    try std.testing.expectError(error.InvalidState, Loopback.sendFromCentral(null, &pkt));
    try std.testing.expectError(error.InvalidState, Loopback.sendFromPeripheral(null, &pkt));
    try std.testing.expectError(error.InvalidState, DualRoleHub.sendA(null, &pkt));
    try std.testing.expectError(error.InvalidState, DualRoleHub.sendB(null, &pkt));
    try std.testing.expectError(error.InvalidState, DualRoleHub.sendC(null, &pkt));
    var out: [4]u8 = @splat(0xAB);
    DeterministicRng.fillThunk(null, &out);
    try std.testing.expectEqual(@as(u8, 0xAB), out[0]);
}
