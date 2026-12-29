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

test {
    std.testing.refAllDecls(loopback_tests);
}

const loopback_tests = struct {
    const ble = @import("root.zig");

    const testing = std.testing;
    const t_hci = ble.hci;
    const gap = ble.gap;
    const gatt = ble.gatt;
    const att = ble.att;
    const smp = ble.smp;
    const sim = ble.sim;
    const t_types = ble.types;

    const EventTracker = struct {
        synced: bool = false,
        adv_starts: u32 = 0,
        connected: bool = false,
        conn_handle: u12 = 0,
        disconnects: u32 = 0,
        adv_reports: u32 = 0,
        last_adv_name: t_types.StaticBuf(31) = .{},
        mtu: u16 = 23,
        subscribes: u32 = 0,
        ind_confirms: u32 = 0,
        encrypted: bool = false,
        security: t_types.SecurityLevel = .none,
        last_ntf_handle: u16 = 0,
        last_ntf_val: t_types.StaticBuf(64) = .{},
        last_ind_handle: u16 = 0,
        last_ind_val: t_types.StaticBuf(64) = .{},
        last_read_val: t_types.StaticBuf(256) = .{},
        last_err_code: ?att.ErrorCode = null,
        write_rsps: u32 = 0,
        discovered_svcs: [8]gatt.DiscoveredService = undefined,
        discovered_svc_n: usize = 0,
        discovered_chars: [8]gatt.DiscoveredChar = undefined,
        discovered_char_n: usize = 0,

        fn cb(ctx: ?*anyopaque, ev: ble.host.Event) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            switch (ev) {
                .gap => |g| switch (g) {
                    .synced => self.synced = true,
                    .adv_started => self.adv_starts += 1,
                    .connected => |c| {
                        self.connected = true;
                        self.conn_handle = c.conn_handle;
                    },
                    .disconnected => {
                        self.connected = false;
                        self.encrypted = false;
                        self.security = .none;
                        self.disconnects += 1;
                    },
                    .adv_report => |r| {
                        self.adv_reports += 1;
                        var it = gap.AdIter{ .raw = r.data };
                        while (it.next() catch null) |elem| {
                            if (elem.ad_type == gap.AdType.complete_local_name) {
                                self.last_adv_name.set(elem.data) catch {};
                            }
                        }
                    },
                    .encryption_changed => |ec| {
                        self.encrypted = ec.enabled;
                        self.security = ec.security;
                    },
                    else => {},
                },
                .gatt_server => |gs| switch (gs) {
                    .mtu_changed => |m| self.mtu = m.mtu,
                    .subscribe => self.subscribes += 1,
                    .indication_confirmed => self.ind_confirms += 1,
                    .attr_written => {},
                },
                .att_client_pdu => |cp| switch (cp.pdu) {
                    .exchange_mtu_rsp => |m| self.mtu = m.server_rx_mtu,
                    .read_by_group_type_rsp => |r| {
                        self.discovered_svc_n = gatt.Client.parsePrimaryServices(
                            r.entry_len,
                            r.data,
                            &self.discovered_svcs,
                        ) catch 0;
                    },
                    .read_by_type_rsp => |r| {
                        self.discovered_char_n = gatt.Client.parseCharacteristics(
                            r.entry_len,
                            r.data,
                            &self.discovered_chars,
                        ) catch 0;
                    },
                    .read_rsp => |r| self.last_read_val.set(r.value) catch {},
                    .read_blob_rsp => |r| self.last_read_val.set(r.part_value) catch {},
                    .write_rsp => self.write_rsps += 1,
                    .error_rsp => |e| self.last_err_code = e.err_code,
                    .handle_value_ntf => |n| {
                        self.last_ntf_handle = n.handle;
                        self.last_ntf_val.set(n.value) catch {};
                    },
                    .handle_value_ind => |ind| {
                        self.last_ind_handle = ind.handle;
                        self.last_ind_val.set(ind.value) catch {};
                    },
                    else => {},
                },
                else => {},
            }
        }
    };

    test "End-to-end c6_ble_nimble peripheral lifecycle over simulated HCI loopback" {
        const central_addr = t_types.BdAddr{ .bytes = .{ 0x8C, 0x04, 0x4D, 0x67, 0xCF, 0x2C } };
        const periph_addr = t_types.BdAddr{ .bytes = .{ 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC } };

        var lb = sim.Loopback.init(central_addr, periph_addr);
        var rng_c = sim.DeterministicRng.init(1001);
        var rng_p = sim.DeterministicRng.init(2002);

        var central = ble.host.Host.init(lb.transportFor(.central), rng_c.rng());
        var periph = ble.host.Host.init(lb.transportFor(.peripheral), rng_p.rng());
        var ct = EventTracker{};
        var pt = EventTracker{};
        central.setEventCallback(EventTracker.cb, &ct);
        periph.setEventCallback(EventTracker.cb, &pt);

        // Populate standard GAP/GATT/BAS services on peripheral (matching c6_ble_nimble).
        try periph.db.initStandardServices("EK-RA8D2", 95);
        periph.gap_sm.auto_restart_adv = true;

        // 1. Sync both hosts with their simulated controllers.
        try central.startSync();
        try periph.startSync();
        _ = try lb.drain(&central, &periph, 64);
        try testing.expect(ct.synced);
        try testing.expect(pt.synced);
        try testing.expect(periph.gap_sm.ownAddr().eql(periph_addr));

        // 2. Peripheral builds AD payload ("EK-RA8D2" + BAS 0x180F) and starts advertising.
        var ad = gap.AdBuilder{};
        try ad.addFlags(gap.AdFlags.le_general_disc | gap.AdFlags.br_edr_not_supported);
        try ad.addName("EK-RA8D2", true);
        try ad.addUuid16List(&.{gatt.Uuid16.battery_service}, true);
        try periph.setAdvertisingData(ad.slice());
        try periph.startAdvertising(.{});
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqual(@as(u32, 1), pt.adv_starts);

        // 3. Central scans and discovers Peripheral's Advertising Report.
        try central.startScan(.{}, true);
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqual(@as(u32, 1), ct.adv_reports);
        try testing.expectEqualSlices(u8, "EK-RA8D2", ct.last_adv_name.slice());
        try central.stopScan();
        _ = try lb.drain(&central, &periph, 32);

        // 4. Central connects to Peripheral.
        try central.connect(.{ .peer_addr = periph_addr });
        _ = try lb.drain(&central, &periph, 64);
        try testing.expect(ct.connected and pt.connected);
        try testing.expectEqual(ct.conn_handle, pt.conn_handle);

        // 5. Central exchanges ATT MTU (247), discovers primary services, reads GAP name & BAS level.
        var pdu_buf: [64]u8 = undefined;
        try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildExchangeMtu(&pdu_buf, 247));
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqual(@as(u16, 247), pt.mtu);
        try testing.expectEqual(@as(u16, 247), ct.mtu);

        try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildDiscoverPrimaryServices(&pdu_buf, 1, 0xFFFF, 247));
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqual(@as(usize, 3), ct.discovered_svc_n);
        try testing.expect(ct.discovered_svcs[2].uuid.eql(t_types.Uuid.from16(gatt.Uuid16.battery_service)));

        try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildRead(&pdu_buf, periph.db.device_name_handle, 247));
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqualSlices(u8, "EK-RA8D2", ct.last_read_val.slice());

        try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildRead(&pdu_buf, periph.db.battery_level_handle, 247));
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqualSlices(u8, &.{95}, ct.last_read_val.slice());

        // 6. Central subscribes to BAS CCCD and receives Battery Level notification.
        try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildWrite(&pdu_buf, periph.db.battery_cccd_handle, &.{ 0x01, 0x00 }, 247));
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqual(@as(u32, 1), pt.subscribes);
        try testing.expectEqual(@as(u32, 1), ct.write_rsps);

        try periph.db.setBatteryLevel(72);
        try periph.notify(pt.conn_handle, periph.db.battery_level_handle, &.{72});
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqual(periph.db.battery_level_handle, ct.last_ntf_handle);
        try testing.expectEqualSlices(u8, &.{72}, ct.last_ntf_val.slice());

        // 7. Disconnect -> Peripheral automatically restarts advertising (adv_starts == 2).
        try central.disconnect(ct.conn_handle, t_hci.Status.remote_user_terminated);
        _ = try lb.drain(&central, &periph, 64);
        try testing.expect(!ct.connected and !pt.connected);
        try testing.expectEqual(@as(u32, 1), pt.disconnects);
        try testing.expectEqual(@as(u32, 2), pt.adv_starts);
    }

    test "End-to-end ACL fragmentation under tight credits + LESC pairing + encrypted GATT access" {
        const central_addr = t_types.BdAddr{ .bytes = .{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x06 } };
        const periph_addr = t_types.BdAddr{ .bytes = .{ 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6 } };

        var lb = sim.Loopback.init(central_addr, periph_addr);
        // Force multi-fragment ACL transfers (27-byte controller packets, only 2 credits).
        lb.setAclLimits(27, 2);

        var rng_c = sim.DeterministicRng.init(0x5555);
        var rng_p = sim.DeterministicRng.init(0x6666);

        var central = ble.host.Host.init(lb.transportFor(.central), rng_c.rng());
        var periph = ble.host.Host.init(lb.transportFor(.peripheral), rng_p.rng());
        var ct = EventTracker{};
        var pt = EventTracker{};
        central.setEventCallback(EventTracker.cb, &ct);
        periph.setEventCallback(EventTracker.cb, &pt);

        // Add a large 56-byte encrypted characteristic with indicate support.
        const long_payload = "RA8-ZIG-BLE-FRAGMENTED-PAYLOAD-0123456789-ABCDEFGHIJKLMN";
        _ = try periph.db.addPrimaryService(t_types.Uuid.from16(0xFF00));
        const sec_chr = try periph.db.addCharacteristic(
            t_types.Uuid.from16(0xFF01),
            gatt.CharProp.read | gatt.CharProp.write | gatt.CharProp.indicate,
            .{ .read = true, .write = true, .read_sec = .encrypted, .write_sec = .encrypted },
            long_payload,
        );

        try central.startSync();
        try periph.startSync();
        _ = try lb.drain(&central, &periph, 64);

        try periph.startAdvertising(.{});
        _ = try lb.drain(&central, &periph, 64);
        try central.connect(.{ .peer_addr = periph_addr });
        _ = try lb.drain(&central, &periph, 64);

        // Negotiate 247-byte ATT MTU over 27-byte ACL fragments.
        var pdu_buf: [128]u8 = undefined;
        try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildExchangeMtu(&pdu_buf, 247));
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqual(@as(u16, 247), ct.mtu);

        // Reading encrypted char BEFORE pairing must return Insufficient Encryption (0x0F).
        try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildRead(&pdu_buf, sec_chr.value_handle, 247));
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqual(@as(?att.ErrorCode, .insufficient_encryption), ct.last_err_code);

        // Perform full LESC Just Works pairing + HCI LE_Start_Encryption + LE_LTK_Request -> Encryption Change!
        // Note: 65-byte Public Key SMP PDUs automatically fragment across 3 x 27-byte ACL packets under 2-credit flow control!
        try central.initiatePairing(ct.conn_handle);
        _ = try lb.drain(&central, &periph, 256);
        try testing.expect(ct.encrypted and pt.encrypted);
        try testing.expectEqual(t_types.SecurityLevel.encrypted, ct.security);
        try testing.expectEqual(t_types.SecurityLevel.encrypted, pt.security);

        // Now reading the 56-byte encrypted characteristic succeeds across 3 ACL fragments!
        ct.last_err_code = null;
        try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildRead(&pdu_buf, sec_chr.value_handle, 247));
        _ = try lb.drain(&central, &periph, 128);
        try testing.expectEqual(@as(?att.ErrorCode, null), ct.last_err_code);
        try testing.expectEqualSlices(u8, long_payload, ct.last_read_val.slice());

        // Subscribe to indications on encrypted char, send indication, verify auto-confirmation arrives!
        try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildWrite(&pdu_buf, sec_chr.cccd_handle.?, &.{ 0x02, 0x00 }, 247));
        _ = try lb.drain(&central, &periph, 128);
        try periph.indicate(pt.conn_handle, sec_chr.value_handle, "IND-OK-FRAGMENTED-CHECK-1234567890");
        _ = try lb.drain(&central, &periph, 128);
        try testing.expectEqualSlices(u8, "IND-OK-FRAGMENTED-CHECK-1234567890", ct.last_ind_val.slice());
        try testing.expectEqual(@as(u32, 1), pt.ind_confirms);
    }

    test "End-to-end LESC Numeric Comparison + Authenticated GATT write + Bonded re-encryption" {
        const central_addr = t_types.BdAddr{ .bytes = .{ 0x21, 0x22, 0x23, 0x24, 0x25, 0x26 } };
        const periph_addr = t_types.BdAddr{ .bytes = .{ 0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6 } };

        var lb = sim.Loopback.init(central_addr, periph_addr);
        var rng_c = sim.DeterministicRng.init(0x7777);
        var rng_p = sim.DeterministicRng.init(0x8888);

        var central = ble.host.Host.init(lb.transportFor(.central), rng_c.rng());
        var periph = ble.host.Host.init(lb.transportFor(.peripheral), rng_p.rng());

        const nc_feat = smp.PairingFeatures{
            .io_cap = .display_yes_no,
            .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc | smp.AuthReq.mitm,
        };
        central.smp_session.local_features = nc_feat;
        periph.smp_session.local_features = nc_feat;
        periph.gap_sm.auto_restart_adv = true;

        const NcTracker = struct {
            base: EventTracker = .{},
            nc_code: ?u32 = null,
            fn cb(ctx: ?*anyopaque, ev: ble.host.Event) void {
                const self: *@This() = @ptrCast(@alignCast(ctx.?));
                EventTracker.cb(&self.base, ev);
                if (ev == .smp and ev.smp == .numeric_comparison_request) {
                    self.nc_code = ev.smp.numeric_comparison_request.passkey_6digit;
                }
            }
        };
        var ct = NcTracker{};
        var pt = NcTracker{};
        central.setEventCallback(NcTracker.cb, &ct);
        periph.setEventCallback(NcTracker.cb, &pt);

        _ = try periph.db.addPrimaryService(t_types.Uuid.from16(0xFEE0));
        const auth_chr = try periph.db.addCharacteristic(
            t_types.Uuid.from16(0xFEE1),
            gatt.CharProp.read | gatt.CharProp.write,
            .{
                .read = true,
                .write = true,
                .read_sec = .lesc_authenticated,
                .write_sec = .lesc_authenticated,
            },
            "init",
        );

        try central.startSync();
        try periph.startSync();
        _ = try lb.drain(&central, &periph, 64);

        try periph.startAdvertising(.{});
        _ = try lb.drain(&central, &periph, 64);
        try central.connect(.{ .peer_addr = periph_addr });
        _ = try lb.drain(&central, &periph, 64);

        // Initiate LESC Numeric Comparison pairing.
        try central.initiatePairing(ct.base.conn_handle);
        _ = try lb.drain(&central, &periph, 128);
        try testing.expect(ct.nc_code != null and pt.nc_code != null);
        try testing.expectEqual(ct.nc_code.?, pt.nc_code.?);

        // Both users confirm matching 6-digit number.
        try central.confirmNumericComparison(true);
        try periph.confirmNumericComparison(true);
        _ = try lb.drain(&central, &periph, 128);

        try testing.expect(ct.base.encrypted and pt.base.encrypted);
        try testing.expectEqual(t_types.SecurityLevel.lesc_authenticated, ct.base.security);
        try testing.expectEqual(t_types.SecurityLevel.lesc_authenticated, pt.base.security);

        // Authenticated GATT write succeeds.
        var pdu_buf: [64]u8 = undefined;
        try central.sendAttPdu(ct.base.conn_handle, try gatt.Client.buildWrite(&pdu_buf, auth_chr.value_handle, "authed!", 23));
        _ = try lb.drain(&central, &periph, 64);
        try testing.expectEqualSlices(u8, "authed!", try periph.db.getValue(auth_chr.value_handle));

        // Disconnect and reconnect -> re-encrypt directly from BondStore without re-pairing!
        try central.disconnect(ct.base.conn_handle, t_hci.Status.remote_user_terminated);
        _ = try lb.drain(&central, &periph, 64);
        try testing.expect(!ct.base.connected and !pt.base.connected);

        try central.connect(.{ .peer_addr = periph_addr });
        _ = try lb.drain(&central, &periph, 64);
        try testing.expect(ct.base.connected and !ct.base.encrypted);

        try central.encryptWithBond(ct.base.conn_handle);
        _ = try lb.drain(&central, &periph, 64);
        try testing.expect(ct.base.encrypted and pt.base.encrypted);
        try testing.expectEqual(t_types.SecurityLevel.lesc_authenticated, pt.base.security);
    }

    test "Ra8H4Transport C-ABI callback adapter forwards H4 frames cleanly" {
        const Ctx = struct {
            last_len: u16 = 0,
            last_type: u8 = 0,
            fail_next: bool = false,
            fn cSend(ctx: ?*anyopaque, pkt: [*]const u8, len: u16) u16 {
                const self: *@This() = @ptrCast(@alignCast(ctx.?));
                if (self.fail_next) return 0x203;
                self.last_len = len;
                self.last_type = pkt[0];
                return 0;
            }
        };
        var c_ctx = Ctx{};
        var adapter = ble.host.Ra8H4Transport{ .c_send = Ctx.cSend, .c_ctx = &c_ctx };
        const tr = adapter.transport();

        try tr.send(&.{ 0x01, 0x03, 0x0C, 0x00 });
        try testing.expectEqual(@as(u16, 4), c_ctx.last_len);
        try testing.expectEqual(@as(u8, 0x01), c_ctx.last_type);

        c_ctx.fail_next = true;
        try testing.expectError(error.TransportFailed, tr.send(&.{ 0x01, 0x03, 0x0C, 0x00 }));
    }
};
