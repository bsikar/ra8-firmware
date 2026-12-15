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

pub const BleError = types.BleError;
pub const BdAddr = types.BdAddr;
pub const AddrType = types.AddrType;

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
    adv_enabled: bool = false,
    adv_data: types.StaticBuf(types.max_adv_data) = .{},
    scan_enabled: bool = false,
    le_acl_pkt_len: u16 = 251,
    le_acl_total_pkts: u8 = 4,
    /// Outbound H4 events/ACL queued from controller -> host.
    to_host: types.FixedQueue(H4Msg, 48) = .{},
    cmd_count: u32 = 0,
    acl_tx_count: u32 = 0,

    fn pushToHost(self: *PeerController, raw: []const u8) BleError!void {
        var msg = H4Msg{};
        try msg.buf.set(raw);
        try self.to_host.push(msg);
    }

    fn emitCmdComplete(self: *PeerController, opcode: u16, status: u8, extra: []const u8) BleError!void {
        var evt: [96]u8 = undefined;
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
};

/// Dual-peer simulated Link Layer + HCI controllers.
pub const Loopback = struct {
    central: PeerController,
    peripheral: PeerController,
    connected: bool = false,
    conn_handle: u12 = 0x0001,
    central_ltk: ?[16]u8 = null,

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
        const self: *Loopback = @ptrCast(@alignCast(ctx.?));
        return self.onHostTx(.central, h4_pkt);
    }

    fn sendFromPeripheral(ctx: ?*anyopaque, h4_pkt: []const u8) BleError!void {
        const self: *Loopback = @ptrCast(@alignCast(ctx.?));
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
                        if (cmd.params.len == 6) @memcpy(&me.random_addr.bytes, cmd.params[0..6]);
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
                            self.connected = true;
                            self.peripheral.adv_enabled = false;
                            try self.central.emitLeConnComplete(self.conn_handle, .central, .public, self.peripheral.bd_addr);
                            try self.peripheral.emitLeConnComplete(self.conn_handle, .peripheral, .public, self.central.bd_addr);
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
                if (self.connected and acl.header.handle == self.conn_handle) {
                    // Forward ACL packet to peer controller's RX queue (controller->host uses first_auto_flush).
                    var fwd_hdr = acl.header;
                    if (fwd_hdr.pb == .first_non_flush) fwd_hdr.pb = .first_auto_flush;
                    var fwd_buf: [types.max_h4_packet]u8 = undefined;
                    const fwd = try hci.encodeAclH4(&fwd_buf, fwd_hdr, acl.payload);
                    try other.pushToHost(fwd);
                }
                // Return 1 ACL credit via Number_Of_Completed_Packets.
                try me.emitNumCompleted(acl.header.handle, 1);
            },
            .event => return error.InvalidPacketType,
        }
    }

    fn emitAdvReport(self: *Loopback, advertiser: PeerId, scanner: PeerId) BleError!void {
        const adv = self.ctrl(advertiser);
        const scn = self.ctrl(scanner);
        const d = adv.adv_data.slice();
        var evt: [64]u8 = undefined;
        evt[0] = @backingInt(hci.PacketType.event);
        evt[1] = hci.EventCode.le_meta;
        evt[2] = @intCast(2 + 10 + d.len);
        evt[3] = hci.LeSubevent.advertising_report;
        evt[4] = 1; // num_reports
        evt[5] = 0x00; // ADV_IND
        evt[6] = @backingInt(AddrType.public);
        @memcpy(evt[7..13], &adv.bd_addr.bytes);
        evt[13] = @intCast(d.len);
        if (d.len > 0) @memcpy(evt[14 .. 14 + d.len], d);
        evt[14 + d.len] = @bitCast(@as(i8, -48));
        try scn.pushToHost(evt[0 .. 15 + d.len]);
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
        const self: *DeterministicRng = @ptrCast(@alignCast(ctx.?));
        self.prng.random().bytes(out);
    }
};
