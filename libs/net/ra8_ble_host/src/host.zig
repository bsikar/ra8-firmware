//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified zero-heap BLE Host orchestrator wiring HCI FlowControl + Reassembler,
//! GAP, L2CAP, ATT/GATT Server & Client, and SMP LE Secure Connections over an
//! abstract H4 transport (including `ra8_ble` / `fw_c6link` adapter hooks).

const std = @import("std");
const types = @import("types.zig");
const hci = @import("hci.zig");
const l2cap = @import("l2cap.zig");
const att = @import("att.zig");
const att_pipeline = @import("att_pipeline.zig");
const gatt = @import("gatt.zig");
const gap = @import("gap.zig");
const smp = @import("smp.zig");
const privacy = @import("privacy.zig");

const BleError = types.BleError;
const Transport = types.Transport;
const Rng = types.Rng;
const SecurityLevel = types.SecurityLevel;

/// High-level host event emitted to application callback.
pub const Event = union(enum) {
    gap: gap.GapEvent,
    gatt_server: gatt.ServerEvent,
    att_client_pdu: struct {
        conn_handle: u12,
        pdu: att.Pdu,
    },
    smp: smp.Event,
    hardware_error: u8,
};

pub const EventCallback = *const fn (ctx: ?*anyopaque, event: Event) void;

/// Complete freestanding BLE Host instance (zero heap allocation).
pub const Host = struct {
    transport: Transport,
    rng: Rng,
    event_cb: ?EventCallback = null,
    event_ctx: ?*anyopaque = null,

    flow: hci.FlowControl = .{},
    reassembler: hci.AclReassembler = .{},
    gap_sm: gap.Gap = .{},
    l2cap_sm: l2cap.L2cap = .{},
    db: gatt.Database = .{},
    att_pipe: att_pipeline.TxPipeline = .{},
    smp_session: smp.Session = .{},
    bonds: smp.BondStore = .{},
    rpa_mgr: privacy.RpaManager = .{},

    /// Pending LTK for an active LESC pairing before encryption completes.
    pending_ltk_handle: ?u12 = null,
    pending_ltk_le: [16]u8 = @splat(0),
    pending_ltk_sec: SecurityLevel = .encrypted,

    /// Statistics counters for diagnostics & fuzz resilience verification.
    rx_events: u32 = 0,
    rx_acl_packets: u32 = 0,
    rx_malformed: u32 = 0,

    pub fn init(transport: Transport, rng: Rng) Host {
        return .{
            .transport = transport,
            .rng = rng,
        };
    }

    pub fn setEventCallback(self: *Host, cb: ?EventCallback, ctx: ?*anyopaque) void {
        self.event_cb = cb;
        self.event_ctx = ctx;
    }

    fn emit(self: *const Host, ev: Event) void {
        if (self.event_cb) |cb| cb(self.event_ctx, ev);
    }

    /// Start controller reset & host sync handshake.
    pub fn startSync(self: *Host) BleError!void {
        self.flow.reset();
        self.reassembler.resetAll();
        self.l2cap_sm.reset();
        self.att_pipe.reset();
        self.smp_session.reset();
        self.pending_ltk_handle = null;
        try self.gap_sm.startSync(&self.flow);
        _ = try self.pumpTx();
    }

    /// Flush queued ATT notifications/indications, HCI commands, and ACL
    /// fragments allowed by flow-control credits.
    pub fn pumpTx(self: *Host) BleError!usize {
        for (self.gap_sm.conns) |c| {
            if (c.in_use) {
                _ = try self.att_pipe.drainConnection(c.handle, c.att_mtu, &self.flow);
            }
        }
        return self.flow.pump(self.transport);
    }

    /// Feed one inbound H4 packet (`[type][header][payload]`) from the controller.
    /// Malformed packets are rejected safely without corrupting host state.
    pub fn onH4Rx(self: *Host, raw_h4: []const u8) BleError!void {
        const pkt = hci.decodeH4(raw_h4) catch |err| {
            self.rx_malformed +|= 1;
            return err;
        };
        switch (pkt) {
            .event => |ev| {
                self.rx_events +|= 1;
                try self.handleHciEvent(ev);
            },
            .acl => |acl| {
                self.rx_acl_packets +|= 1;
                try self.handleHciAcl(acl);
            },
            .command => {
                self.rx_malformed +|= 1;
                return error.InvalidPacketType;
            },
        }
        _ = try self.pumpTx();
    }

    fn handleHciEvent(self: *Host, ev: hci.Event) BleError!void {
        switch (ev) {
            .command_complete => |cc| {
                self.flow.onCommandCredits(cc.num_hci_command_packets);
                if (try self.gap_sm.onCommandComplete(cc.opcode, cc.return_params, &self.flow)) |gev| {
                    self.emit(.{ .gap = gev });
                }
            },
            .command_status => |cs| {
                self.flow.onCommandCredits(cs.num_hci_command_packets);
                if (cs.opcode == hci.Opcode.le_create_connection and cs.status != hci.Status.success) {
                    self.gap_sm.initiating = false;
                    self.emit(.{ .gap = .{ .connect_failed = cs.status } });
                }
            },
            .num_completed_packets => |iter_init| {
                var it = iter_init;
                while (it.next()) |entry| {
                    self.flow.onNumCompletedPackets(entry.handle, entry.count);
                }
            },
            .hardware_error => |hw| {
                self.emit(.{ .hardware_error = hw.code });
            },
            .le_connection_complete => |cc| {
                const gev = try self.gap_sm.onLeConnectionComplete(cc, &self.flow);
                self.emit(.{ .gap = gev });
            },
            .disconnection_complete => |dc| {
                self.reassembler.clearConnection(dc.conn_handle);
                self.l2cap_sm.clearConnection(dc.conn_handle);
                self.db.clearConnectionCccds(dc.conn_handle);
                self.db.prepare_queue.clearConnection(dc.conn_handle);
                self.att_pipe.clearConnection(dc.conn_handle);
                if (self.smp_session.conn_handle == dc.conn_handle) {
                    self.smp_session.reset();
                }
                if (self.pending_ltk_handle == dc.conn_handle) {
                    self.pending_ltk_handle = null;
                }
                const gev = self.gap_sm.onDisconnectionComplete(dc.conn_handle, dc.reason, &self.flow);
                self.emit(.{ .gap = gev });
            },
            .le_advertising_report => |iter_init| {
                var it = iter_init;
                while (try it.next()) |rep| {
                    self.emit(.{ .gap = .{ .adv_report = rep } });
                }
            },
            .le_connection_update_complete => |cu| {
                if (cu.status == hci.Status.success) {
                    if (self.gap_sm.findConn(cu.conn_handle)) |conn| {
                        conn.conn_interval = cu.conn_interval;
                        conn.peripheral_latency = cu.peripheral_latency;
                        conn.supervision_timeout = cu.supervision_timeout;
                    }
                }
                self.emit(.{ .gap = .{ .conn_params_updated = .{
                    .conn_handle = cu.conn_handle,
                    .status = cu.status,
                    .conn_interval = cu.conn_interval,
                    .peripheral_latency = cu.peripheral_latency,
                    .supervision_timeout = cu.supervision_timeout,
                } } });
            },
            .le_ltk_request => |req| {
                try self.handleLtkRequest(req.conn_handle);
            },
            .encryption_change => |ec| {
                if (self.gap_sm.findConn(ec.conn_handle)) |conn| {
                    if (ec.status == hci.Status.success and ec.enabled != 0) {
                        conn.encrypted = true;
                        if (conn.has_pending_ltk) {
                            conn.security = conn.pending_ltk_sec;
                            conn.has_pending_ltk = false;
                            if (self.pending_ltk_handle == ec.conn_handle) self.pending_ltk_handle = null;
                        } else if (self.pending_ltk_handle == ec.conn_handle) {
                            conn.security = self.pending_ltk_sec;
                            self.pending_ltk_handle = null;
                        } else if (self.bonds.find(conn.peer_addr_type, conn.peer_addr)) |bond| {
                            conn.security = bond.security;
                        } else if (conn.security == .none) {
                            conn.security = .encrypted;
                        }
                    } else if (ec.enabled == 0) {
                        conn.encrypted = false;
                        conn.security = .none;
                    }
                    self.emit(.{ .gap = .{ .encryption_changed = .{
                        .conn_handle = ec.conn_handle,
                        .enabled = conn.encrypted,
                        .security = conn.security,
                    } } });
                }
            },
            .encryption_key_refresh_complete, .unknown => {},
        }
    }

    fn handleLtkRequest(self: *Host, conn_handle: u12) BleError!void {
        var tmp: [32]u8 = undefined;
        if (self.gap_sm.findConnConst(conn_handle)) |conn| {
            if (conn.has_pending_ltk) {
                try self.flow.enqueueCommand(try hci.encodeLeLtkRequestReply(&tmp, conn_handle, conn.pending_ltk_le));
                return;
            }
        }
        if (self.pending_ltk_handle == conn_handle) {
            try self.flow.enqueueCommand(try hci.encodeLeLtkRequestReply(&tmp, conn_handle, self.pending_ltk_le));
            return;
        }
        if (self.gap_sm.findConnConst(conn_handle)) |conn| {
            if (self.bonds.find(conn.peer_addr_type, conn.peer_addr)) |bond| {
                try self.flow.enqueueCommand(try hci.encodeLeLtkRequestReply(&tmp, conn_handle, bond.ltk_le));
                return;
            }
        }
        try self.flow.enqueueCommand(try hci.encodeLeLtkRequestNegativeReply(&tmp, conn_handle));
    }

    fn handleHciAcl(self: *Host, acl: hci.DecodedAcl) BleError!void {
        var reassembled: [hci.max_l2cap_frame]u8 = undefined;
        const maybe_frame = self.reassembler.push(acl, &reassembled) catch |err| {
            self.rx_malformed +|= 1;
            return err;
        };
        const raw_l2cap = maybe_frame orelse return;
        const frame = l2cap.decodeFrame(raw_l2cap) catch |err| {
            self.rx_malformed +|= 1;
            return err;
        };
        const conn_handle = acl.header.handle;

        switch (frame.cid) {
            l2cap.Cid.le_signaling => {
                const conn = self.gap_sm.findConnConst(conn_handle) orelse return error.NotConnected;
                const local_role = conn.role;
                var rsp_buf: [64]u8 = undefined;
                if (self.l2cap_sm.handleSignalingWithRole(conn_handle, local_role, frame.payload, &rsp_buf) catch null) |out| {
                    if (out.response) |rsp| {
                        try self.flow.enqueueL2capFrame(conn_handle, rsp);
                    }
                    if (out.accepted_conn_update) |upd| {
                        self.gap_sm.updateConnectionParams(conn_handle, .{
                            .conn_interval_min = upd.interval_min,
                            .conn_interval_max = upd.interval_max,
                            .max_latency = upd.latency,
                            .supervision_timeout = upd.timeout,
                        }, &self.flow) catch {};
                    }
                    if (out.conn_update_rsp_result) |res| {
                        if (res != 0) {
                            self.emit(.{ .gap = .{ .conn_params_rejected = .{
                                .conn_handle = conn_handle,
                                .result = res,
                            } } });
                        }
                    }
                }
            },
            l2cap.Cid.att => {
                try self.handleAttFrame(conn_handle, frame.payload);
            },
            l2cap.Cid.smp => {
                try self.handleSmpFrame(conn_handle, frame.payload);
            },
            else => {
                // Unknown or CoC CID: ignored unless registered.
            },
        }
    }

    fn isAttServerRequest(opcode: u8) bool {
        return switch (opcode) {
            att.Opcode.exchange_mtu_req,
            att.Opcode.find_info_req,
            att.Opcode.find_by_type_value_req,
            att.Opcode.read_by_type_req,
            att.Opcode.read_req,
            att.Opcode.read_blob_req,
            att.Opcode.read_by_group_type_req,
            att.Opcode.write_req,
            att.Opcode.write_cmd,
            att.Opcode.signed_write_cmd,
            att.Opcode.prepare_write_req,
            att.Opcode.execute_write_req,
            att.Opcode.handle_value_cfm,
            => true,
            else => false,
        };
    }

    fn handleAttFrame(self: *Host, conn_handle: u12, payload: []const u8) BleError!void {
        if (payload.len == 0) {
            self.rx_malformed +|= 1;
            return error.Truncated;
        }
        const conn = self.gap_sm.findConn(conn_handle) orelse return error.NotConnected;
        const opcode = payload[0];

        if (isAttServerRequest(opcode)) {
            var srv = gatt.Server{ .db = &self.db };
            var rsp_att: [types.max_att_mtu]u8 = undefined;
            const res = try srv.handlePduWithPeer(
                conn_handle,
                &conn.att_mtu,
                conn.security,
                conn.peer_addr_type,
                conn.peer_addr,
                &self.bonds,
                payload,
                &rsp_att,
            );
            if (res.response) |rsp_pdu| {
                var l2_buf: [hci.max_l2cap_frame]u8 = undefined;
                const l2 = try l2cap.encodeFrame(&l2_buf, l2cap.Cid.att, rsp_pdu);
                try self.flow.enqueueL2capFrame(conn_handle, l2);
            }
            if (res.event) |sev| {
                if (sev == .indication_confirmed) {
                    self.att_pipe.onIndicationConfirmed(conn_handle);
                    _ = try self.att_pipe.drainConnection(conn_handle, conn.att_mtu, &self.flow);
                }
                self.emit(.{ .gatt_server = sev });
            }
        } else {
            // Client-side ATT response, notification, or indication.
            const pdu = att.decode(payload) catch |err| {
                self.rx_malformed +|= 1;
                return err;
            };
            switch (pdu) {
                .exchange_mtu_rsp => |m| {
                    if (m.server_rx_mtu >= types.default_att_mtu) {
                        const eff = @min(conn.requested_att_mtu, @min(m.server_rx_mtu, types.max_att_mtu));
                        conn.att_mtu = @max(types.default_att_mtu, eff);
                    }
                },
                .handle_value_ind => {
                    // Automatically send Handle Value Confirmation per Core spec.
                    var cfm_att: [4]u8 = undefined;
                    const cfm = try gatt.Client.buildConfirmation(&cfm_att);
                    var l2_buf: [16]u8 = undefined;
                    const l2 = try l2cap.encodeFrame(&l2_buf, l2cap.Cid.att, cfm);
                    try self.flow.enqueueL2capFrame(conn_handle, l2);
                },
                else => {},
            }
            self.emit(.{ .att_client_pdu = .{ .conn_handle = conn_handle, .pdu = pdu } });
        }
    }

    fn handleSmpFrame(self: *Host, conn_handle: u12, payload: []const u8) BleError!void {
        const conn = self.gap_sm.findConnConst(conn_handle) orelse return error.NotConnected;
        const step = try self.smp_session.handlePduWithEnc(
            conn_handle,
            conn.role,
            self.gap_sm.local_addr_type,
            self.gap_sm.ownAddr(),
            conn.peer_addr_type,
            conn.peer_addr,
            payload,
            self.rng,
            &self.bonds,
            conn.encrypted,
        );
        try self.applySmpStep(conn_handle, step);
    }

    fn applySmpStep(self: *Host, conn_handle: u12, step: smp.StepOutput) BleError!void {
        var l2_buf: [80]u8 = undefined;
        if (step.pdu1.len > 0) {
            const f1 = try l2cap.encodeFrame(&l2_buf, l2cap.Cid.smp, step.pdu1.slice());
            try self.flow.enqueueL2capFrame(conn_handle, f1);
        }
        if (step.pdu2.len > 0) {
            const f2 = try l2cap.encodeFrame(&l2_buf, l2cap.Cid.smp, step.pdu2.slice());
            try self.flow.enqueueL2capFrame(conn_handle, f2);
        }
        switch (step.event) {
            .none => {},
            .pairing_complete => |pc| {
                self.pending_ltk_handle = pc.conn_handle;
                self.pending_ltk_le = pc.ltk_le;
                self.pending_ltk_sec = pc.security;
                if (self.gap_sm.findConn(pc.conn_handle)) |conn| {
                    conn.has_pending_ltk = true;
                    conn.pending_ltk_le = pc.ltk_le;
                    conn.pending_ltk_sec = pc.security;
                }
                if (pc.start_encryption) {
                    var cmd_buf: [40]u8 = undefined;
                    // For LE Secure Connections, Rand = 0 and EDIV = 0 (Vol 3 Part H 2.4.4).
                    const cmd = try hci.encodeLeStartEncryption(
                        &cmd_buf,
                        pc.conn_handle,
                        @splat(0),
                        0,
                        pc.ltk_le,
                    );
                    try self.flow.enqueueCommand(cmd);
                }
                self.emit(.{ .smp = step.event });
            },
            .numeric_comparison_request, .security_request, .keys_distributed, .pairing_failed => {
                self.emit(.{ .smp = step.event });
            },
        }
    }

    // High-level GAP / GATT / SMP Convenience Methods

    pub fn setAdvertisingData(self: *Host, data: []const u8) BleError!void {
        return self.gap_sm.setAdvertisingData(data);
    }

    pub fn setScanResponseData(self: *Host, data: []const u8) BleError!void {
        return self.gap_sm.setScanResponseData(data);
    }

    pub fn startAdvertising(self: *Host, params: hci.AdvParams) BleError!void {
        try self.gap_sm.startAdvertising(params, &self.flow);
        _ = try self.pumpTx();
    }

    pub fn stopAdvertising(self: *Host) BleError!void {
        try self.gap_sm.stopAdvertising(&self.flow);
        _ = try self.pumpTx();
    }

    pub fn startScan(self: *Host, params: hci.ScanParams, filter_duplicates: bool) BleError!void {
        try self.gap_sm.startScan(params, filter_duplicates, &self.flow);
        _ = try self.pumpTx();
    }

    pub fn stopScan(self: *Host) BleError!void {
        try self.gap_sm.stopScan(&self.flow);
        _ = try self.pumpTx();
    }

    pub fn connect(self: *Host, params: hci.CreateConnParams) BleError!void {
        try self.gap_sm.connect(params, &self.flow);
        _ = try self.pumpTx();
    }

    pub fn disconnect(self: *Host, conn_handle: u12, reason: u8) BleError!void {
        try self.gap_sm.disconnect(conn_handle, reason, &self.flow);
        _ = try self.pumpTx();
    }

    pub fn sendAttPdu(self: *Host, conn_handle: u12, att_pdu: []const u8) BleError!void {
        if (self.gap_sm.findConnConst(conn_handle) == null) return error.NotConnected;
        var l2_buf: [hci.max_l2cap_frame]u8 = undefined;
        const l2 = try l2cap.encodeFrame(&l2_buf, l2cap.Cid.att, att_pdu);
        try self.flow.enqueueL2capFrame(conn_handle, l2);
        _ = try self.pumpTx();
    }

    pub fn exchangeMtu(self: *Host, conn_handle: u12, rx_mtu: u16) BleError!void {
        const conn = self.gap_sm.findConn(conn_handle) orelse return error.NotConnected;
        const clamped = @min(rx_mtu, types.max_att_mtu);
        var att_buf: [8]u8 = undefined;
        const req = try gatt.Client.buildExchangeMtu(&att_buf, clamped);
        conn.requested_att_mtu = clamped;
        try self.sendAttPdu(conn_handle, req);
    }

    pub fn notify(self: *Host, conn_handle: u12, value_handle: u16, value: []const u8) BleError!void {
        if (self.gap_sm.findConnConst(conn_handle) == null) return error.NotConnected;
        if ((self.db.isSubscribed(conn_handle, value_handle) & gatt.CccdBits.notify) == 0) {
            return error.PermissionDenied;
        }
        try self.att_pipe.enqueueNotification(conn_handle, value_handle, value);
        _ = try self.pumpTx();
    }

    pub fn indicate(self: *Host, conn_handle: u12, value_handle: u16, value: []const u8) BleError!void {
        if (self.gap_sm.findConnConst(conn_handle) == null) return error.NotConnected;
        if ((self.db.isSubscribed(conn_handle, value_handle) & gatt.CccdBits.indicate) == 0) {
            return error.PermissionDenied;
        }
        try self.att_pipe.enqueueIndication(conn_handle, value_handle, value);
        _ = try self.pumpTx();
    }

    /// Transmit an authenticated `ATT_SIGNED_WRITE_CMD` (0xD2) using `local_csrk_le`
    /// and a monotonic per-bond signing counter.
    pub fn signedWrite(
        self: *Host,
        conn_handle: u12,
        attr_handle: u16,
        value: []const u8,
        local_csrk_le: [16]u8,
    ) BleError!void {
        const conn = self.gap_sm.findConnConst(conn_handle) orelse return error.NotConnected;
        const counter: u32 = if (self.bonds.findMut(conn.peer_addr_type, conn.peer_addr)) |b|
            b.nextLocalSignCounter()
        else
            0;
        var att_buf: [types.max_att_mtu]u8 = undefined;
        const pdu = try gatt.Client.buildSignedWriteCmd(&att_buf, attr_handle, value, local_csrk_le, counter, conn.att_mtu);
        try self.sendAttPdu(conn_handle, pdu);
    }

    /// Dual-role connection parameter update:
    /// - Central issues HCI `LE_Connection_Update` (0x2013) directly.
    /// - Peripheral transmits L2CAP `Connection Parameter Update Request` on CID 0x0005.
    pub fn requestConnParamUpdate(self: *Host, conn_handle: u12, params: hci.ConnUpdateParams) BleError!void {
        const conn = self.gap_sm.findConnConst(conn_handle) orelse return error.NotConnected;
        if (conn.role == .central) {
            try self.gap_sm.updateConnectionParams(conn_handle, params, &self.flow);
        } else {
            var l2_buf: [32]u8 = undefined;
            const frame = try self.l2cap_sm.buildConnParamUpdateReq(
                &l2_buf,
                params.conn_interval_min,
                params.conn_interval_max,
                params.max_latency,
                params.supervision_timeout,
            );
            try self.flow.enqueueL2capFrame(conn_handle, frame);
        }
        _ = try self.pumpTx();
    }

    /// Enable BLE Privacy with periodic RPA rotation (updates controller random address).
    pub fn enablePrivacy(self: *Host, local_irk_le: [16]u8, rotation_interval_ms: u32) BleError!types.BdAddr {
        if (!self.gap_sm.isSynced()) return error.InvalidState;
        const rpa = try self.rpa_mgr.enable(local_irk_le, rotation_interval_ms, self.rng);
        try self.gap_sm.setRandomAddress(rpa, &self.flow);
        _ = try self.pumpTx();
        self.emit(.{ .gap = .{ .rpa_rotated = .{ .addr = rpa, .rotation_count = self.rpa_mgr.rotation_count } } });
        return rpa;
    }

    /// Force an immediate RPA rotation and push the fresh address to the controller.
    pub fn rotateRpaNow(self: *Host) BleError!types.BdAddr {
        const rpa = try self.rpa_mgr.rotateNow(self.rng);
        try self.gap_sm.setRandomAddress(rpa, &self.flow);
        _ = try self.pumpTx();
        self.emit(.{ .gap = .{ .rpa_rotated = .{ .addr = rpa, .rotation_count = self.rpa_mgr.rotation_count } } });
        return rpa;
    }

    /// Advance host timers by `delta_ms` (drives periodic RPA privacy rotation).
    pub fn tick(self: *Host, delta_ms: u32) BleError!void {
        if (try self.rpa_mgr.tick(delta_ms, self.rng)) |new_rpa| {
            if (self.gap_sm.isSynced()) {
                try self.gap_sm.setRandomAddress(new_rpa, &self.flow);
                _ = try self.pumpTx();
            }
            self.emit(.{ .gap = .{ .rpa_rotated = .{
                .addr = new_rpa,
                .rotation_count = self.rpa_mgr.rotation_count,
            } } });
        }
    }

    /// Resolve a peer Resolvable Private Address against stored bond IRKs.
    pub fn resolvePeerRpa(self: *const Host, addr: types.BdAddr) ?smp.BondEntry {
        const ref = self.bonds.findByRpa(addr) orelse return null;
        return ref.*;
    }

    pub fn setPasskey(self: *Host, passkey: u32) BleError!void {
        return self.smp_session.setPasskey(passkey);
    }

    /// Peripheral role: emit SMP `Security Request` (0x0B) asking Central to pair/encrypt.
    pub fn requestSecurity(self: *Host, conn_handle: u12) BleError!void {
        const conn = self.gap_sm.findConnConst(conn_handle) orelse return error.NotConnected;
        if (conn.role != .peripheral) return error.InvalidState;
        var smp_buf: [8]u8 = undefined;
        const req = try self.smp_session.buildSecurityRequest(&smp_buf);
        var l2_buf: [16]u8 = undefined;
        const f = try l2cap.encodeFrame(&l2_buf, l2cap.Cid.smp, req);
        try self.flow.enqueueL2capFrame(conn_handle, f);
        _ = try self.pumpTx();
    }

    /// Distribute local IRK, identity address, and/or CSRK over an encrypted link.
    pub fn distributeKeys(
        self: *Host,
        conn_handle: u12,
        local_irk_le: ?[16]u8,
        local_csrk_le: ?[16]u8,
    ) BleError!void {
        const conn = self.gap_sm.findConnConst(conn_handle) orelse return error.NotConnected;
        if (!conn.encrypted) return error.InsufficientEncryption;
        var smp_buf: [24]u8 = undefined;
        var l2_buf: [32]u8 = undefined;
        if (local_irk_le) |irk| {
            const p1 = try smp.encode(&smp_buf, .{ .identity_info = irk });
            try self.flow.enqueueL2capFrame(conn_handle, try l2cap.encodeFrame(&l2_buf, l2cap.Cid.smp, p1));
            const p2 = try smp.encode(&smp_buf, .{ .identity_addr_info = .{
                .addr_type = .public,
                .addr = self.gap_sm.local_addr,
            } });
            try self.flow.enqueueL2capFrame(conn_handle, try l2cap.encodeFrame(&l2_buf, l2cap.Cid.smp, p2));
        }
        if (local_csrk_le) |csrk| {
            const p3 = try smp.encode(&smp_buf, .{ .signing_info = csrk });
            try self.flow.enqueueL2capFrame(conn_handle, try l2cap.encodeFrame(&l2_buf, l2cap.Cid.smp, p3));
        }
        _ = try self.pumpTx();
    }

    pub fn initiatePairing(self: *Host, conn_handle: u12) BleError!void {
        const conn = self.gap_sm.findConnConst(conn_handle) orelse return error.NotConnected;
        if (conn.role != .central) return error.InvalidState;
        const step = try self.smp_session.startInitiator(
            conn_handle,
            self.gap_sm.local_addr_type,
            self.gap_sm.ownAddr(),
            conn.peer_addr_type,
            conn.peer_addr,
        );
        try self.applySmpStep(conn_handle, step);
        _ = try self.pumpTx();
    }

    pub fn confirmNumericComparison(self: *Host, accepted: bool) BleError!void {
        const handle = self.smp_session.conn_handle;
        const step = try self.smp_session.confirmNumericComparison(accepted, &self.bonds);
        try self.applySmpStep(handle, step);
        _ = try self.pumpTx();
    }

    /// Re-encrypt a bonded connection (Central role) using stored LTK from `BondStore`.
    pub fn encryptWithBond(self: *Host, conn_handle: u12) BleError!void {
        const conn = self.gap_sm.findConnConst(conn_handle) orelse return error.NotConnected;
        if (conn.role != .central) return error.InvalidState;
        const bond = self.bonds.find(conn.peer_addr_type, conn.peer_addr) orelse return error.NotFound;
        self.pending_ltk_handle = conn_handle;
        self.pending_ltk_le = bond.ltk_le;
        self.pending_ltk_sec = bond.security;
        if (self.gap_sm.findConn(conn_handle)) |c_mut| {
            c_mut.has_pending_ltk = true;
            c_mut.pending_ltk_le = bond.ltk_le;
            c_mut.pending_ltk_sec = bond.security;
        }
        var cmd_buf: [40]u8 = undefined;
        const cmd = try hci.encodeLeStartEncryption(
            &cmd_buf,
            conn_handle,
            @splat(0),
            0,
            bond.ltk_le,
        );
        try self.flow.enqueueCommand(cmd);
        _ = try self.pumpTx();
    }
};

/// Adapter binding `ra8_ble` / `fw_c6link` C-style H4 send function
/// (`fn (ctx: ?*anyopaque, h4_pkt: [*]const u8, len: u16) u16`)
/// to `ra8_ble_host.types.Transport`.
pub const Ra8H4Transport = struct {
    pub const SendFn = *const fn (ctx: ?*anyopaque, h4_pkt: [*]const u8, len: u16) u16;
    pub const ok: u16 = 0;

    c_send: SendFn,
    c_ctx: ?*anyopaque = null,

    pub fn transport(self: *Ra8H4Transport) Transport {
        return .{
            .ctx = self,
            .send_h4 = sendThunk,
        };
    }

    fn sendThunk(ctx: ?*anyopaque, h4_pkt: []const u8) BleError!void {
        const self: *Ra8H4Transport = @ptrCast(@alignCast(ctx.?));
        if (h4_pkt.len > std.math.maxInt(u16)) return error.InvalidLength;
        const rc = self.c_send(self.c_ctx, h4_pkt.ptr, @intCast(h4_pkt.len));
        if (rc != ok) return error.TransportFailed;
    }
};

test {
    std.testing.refAllDecls(conformance_torture_tests);
}

const conformance_torture_tests = struct {
    const ble = @import("root.zig");

    const testing = std.testing;
    const t_hci = ble.hci;
    const t_gap = ble.gap;
    const t_gatt = ble.gatt;
    const gatt_table = ble.gatt_table;
    const gatt_client = ble.gatt_client;
    const t_att = ble.att;
    const t_smp = ble.smp;
    const bond_store = ble.bond_store;
    const t_privacy = ble.privacy;
    const sim = ble.sim;
    const t_types = ble.types;

    const Tracker = struct {
        synced: bool = false,
        connected_handles: [4]u12 = @splat(0),
        connect_count: u32 = 0,
        disconnect_count: u32 = 0,
        encrypted: bool = false,
        security: t_types.SecurityLevel = .none,
        sec_req_count: u32 = 0,
        keys_dist_count: u32 = 0,
        pairing_failed_reason: ?t_smp.Reason = null,
        conn_updates: u32 = 0,
        last_interval: u16 = 0,
        last_latency: u16 = 0,
        last_timeout: u16 = 0,
        rpa_rotations: u32 = 0,
        last_rpa: t_types.BdAddr = t_types.BdAddr.zero,
        last_adv_addr_type: t_types.AddrType = .public,
        last_adv_addr: t_types.BdAddr = t_types.BdAddr.zero,
        ntf_count: u32 = 0,
        ind_count: u32 = 0,
        ind_cfm_count: u32 = 0,
        attr_written_count: u32 = 0,
        last_written_len: usize = 0,
        prepare_rsps: u32 = 0,
        execute_rsps: u32 = 0,
        last_err: ?t_att.ErrorCode = null,
        last_read: t_types.StaticBuf(128) = .{},

        fn cb(ctx: ?*anyopaque, ev: ble.host.Event) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            switch (ev) {
                .gap => |g| switch (g) {
                    .synced => self.synced = true,
                    .connected => |c| {
                        if (self.connect_count < 4) self.connected_handles[self.connect_count] = c.conn_handle;
                        self.connect_count += 1;
                    },
                    .disconnected => {
                        self.disconnect_count += 1;
                        self.encrypted = false;
                        self.security = .none;
                    },
                    .encryption_changed => |ec| {
                        self.encrypted = ec.enabled;
                        self.security = ec.security;
                    },
                    .conn_params_updated => |cu| {
                        self.conn_updates += 1;
                        self.last_interval = cu.conn_interval;
                        self.last_latency = cu.peripheral_latency;
                        self.last_timeout = cu.supervision_timeout;
                    },
                    .rpa_rotated => |rr| {
                        self.rpa_rotations = rr.rotation_count;
                        self.last_rpa = rr.addr;
                    },
                    .adv_report => |rep| {
                        self.last_adv_addr_type = rep.addr_type;
                        self.last_adv_addr = rep.addr;
                    },
                    else => {},
                },
                .gatt_server => |gs| switch (gs) {
                    .attr_written => |aw| {
                        self.attr_written_count += 1;
                        self.last_written_len = aw.len;
                    },
                    .indication_confirmed => self.ind_cfm_count += 1,
                    else => {},
                },
                .att_client_pdu => |cp| switch (cp.pdu) {
                    .handle_value_ntf => self.ntf_count += 1,
                    .handle_value_ind => self.ind_count += 1,
                    .prepare_write_rsp => self.prepare_rsps += 1,
                    .execute_write_rsp => self.execute_rsps += 1,
                    .error_rsp => |e| self.last_err = e.err_code,
                    .read_rsp => |r| self.last_read.set(r.value) catch {},
                    else => {},
                },
                .smp => |se| switch (se) {
                    .security_request => self.sec_req_count += 1,
                    .keys_distributed => self.keys_dist_count += 1,
                    .pairing_failed => |pf| self.pairing_failed_reason = pf.reason,
                    else => {},
                },
                .hardware_error => {},
            }
        }
    };

    fn syncAndConnect(
        bus: *sim.Loopback,
        central: *ble.host.Host,
        periph: *ble.host.Host,
    ) !void {
        try central.startSync();
        try periph.startSync();
        _ = try bus.drain(central, periph, 128);
        try testing.expect(central.gap_sm.isSynced());
        try testing.expect(periph.gap_sm.isSynced());

        try periph.startAdvertising(.{});
        _ = try bus.drain(central, periph, 64);
        try central.connect(.{ .peer_addr = periph.gap_sm.ownAddr(), .peer_addr_type = periph.gap_sm.local_addr_type });
        _ = try bus.drain(central, periph, 64);
        try testing.expect(bus.connected);
    }

    test "RA8FW-1744: LESC Passkey Entry, Security Request, key distribution & BondStore flash round-trip" {
        const addr_c = t_types.BdAddr{ .bytes = .{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60 } };
        const addr_p = t_types.BdAddr{ .bytes = .{ 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0 } };
        var bus = sim.Loopback.init(addr_c, addr_p);
        var rng_c = sim.DeterministicRng.init(0x1744_0001);
        var rng_p = sim.DeterministicRng.init(0x1744_0002);

        var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
        var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());
        var ct = Tracker{};
        var pt = Tracker{};
        central.setEventCallback(Tracker.cb, &ct);
        periph.setEventCallback(Tracker.cb, &pt);

        central.smp_session.local_features = .{
            .io_cap = .keyboard_only,
            .auth_req = t_smp.AuthReq.bonding | t_smp.AuthReq.sc | t_smp.AuthReq.mitm,
        };
        periph.smp_session.local_features = .{
            .io_cap = .display_only,
            .auth_req = t_smp.AuthReq.bonding | t_smp.AuthReq.sc | t_smp.AuthReq.mitm,
        };
        try central.setPasskey(739104);
        try periph.setPasskey(739104);

        try syncAndConnect(&bus, &central, &periph);

        // Peripheral sends SMP Security Request -> Central observes it and initiates LESC Passkey Entry.
        try periph.requestSecurity(bus.conn_handle);
        _ = try bus.drain(&central, &periph, 64);
        try testing.expectEqual(@as(u32, 1), ct.sec_req_count);

        try central.initiatePairing(bus.conn_handle);
        _ = try bus.drain(&central, &periph, 512);
        try testing.expect(ct.encrypted);
        try testing.expect(pt.encrypted);
        try testing.expectEqual(t_types.SecurityLevel.lesc_authenticated, ct.security);
        try testing.expectEqual(t_types.SecurityLevel.lesc_authenticated, pt.security);

        // Distribute IRK + CSRK over the encrypted link in both directions.
        const irk_c = [16]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
        const csrk_c = [16]u8{ 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xCB, 0xCC, 0xCD, 0xCE, 0xCF, 0xD0 };
        const irk_p = [16]u8{ 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F, 0x30 };
        const csrk_p = [16]u8{ 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xEB, 0xEC, 0xED, 0xEE, 0xEF, 0xF0 };

        try central.distributeKeys(bus.conn_handle, irk_c, csrk_c);
        try periph.distributeKeys(bus.conn_handle, irk_p, csrk_p);
        _ = try bus.drain(&central, &periph, 128);
        try testing.expect(ct.keys_dist_count >= 2);
        try testing.expect(pt.keys_dist_count >= 2);

        // Persist both BondStores to flat byte buffers, wipe RAM, restore, disconnect & re-encrypt!
        var flash_c: [bond_store.max_serialized_len]u8 = undefined;
        var flash_p: [bond_store.max_serialized_len]u8 = undefined;
        const blob_c = try central.bonds.serialize(&flash_c);
        const blob_p = try periph.bonds.serialize(&flash_p);

        try central.disconnect(bus.conn_handle, t_hci.Status.remote_user_terminated);
        _ = try bus.drain(&central, &periph, 64);

        central.bonds.clear();
        periph.bonds.clear();
        try testing.expectEqual(@as(usize, 1), try central.bonds.deserialize(blob_c));
        try testing.expectEqual(@as(usize, 1), try periph.bonds.deserialize(blob_p));

        // Reconnect and re-encrypt directly from restored BondStore (no re-pairing).
        try periph.startAdvertising(.{});
        _ = try bus.drain(&central, &periph, 64);
        try central.connect(.{ .peer_addr = addr_p });
        _ = try bus.drain(&central, &periph, 64);

        try central.encryptWithBond(bus.conn_handle);
        _ = try bus.drain(&central, &periph, 128);
        try testing.expect(ct.encrypted);
        try testing.expect(pt.encrypted);
        try testing.expectEqual(t_types.SecurityLevel.lesc_authenticated, pt.security);
    }

    test "RA8FW-1744: LESC rejects non-SC legacy pairing and passkey mismatch over HCI" {
        const addr_c = t_types.BdAddr{ .bytes = .{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x06 } };
        const addr_p = t_types.BdAddr{ .bytes = .{ 0x06, 0x05, 0x04, 0x03, 0x02, 0x01 } };
        var bus = sim.Loopback.init(addr_c, addr_p);
        var rng_c = sim.DeterministicRng.init(0x1744_BAD1);
        var rng_p = sim.DeterministicRng.init(0x1744_BAD2);

        var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
        var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());
        var ct = Tracker{};
        var pt = Tracker{};
        central.setEventCallback(Tracker.cb, &ct);
        periph.setEventCallback(Tracker.cb, &pt);

        central.smp_session.local_features = .{ .io_cap = .keyboard_only, .auth_req = t_smp.AuthReq.sc | t_smp.AuthReq.mitm };
        periph.smp_session.local_features = .{ .io_cap = .display_only, .auth_req = t_smp.AuthReq.sc | t_smp.AuthReq.mitm };
        try central.setPasskey(111111);
        try periph.setPasskey(222222);

        try syncAndConnect(&bus, &central, &periph);
        try central.initiatePairing(bus.conn_handle);
        _ = try bus.drain(&central, &periph, 256);
        try testing.expect(!ct.encrypted);
        try testing.expect(!pt.encrypted);
        try testing.expectEqual(@as(?t_smp.Reason, .confirm_value_failed), pt.pairing_failed_reason);

        // Non-SC legacy Pairing Request sent directly over L2CAP SMP CID is rejected with authentication_requirements.
        var raw_req: [7]u8 = undefined;
        const legacy = try t_smp.encode(&raw_req, .{
            .pairing_req = .{
                .io_cap = .no_input_no_output,
                .auth_req = t_smp.AuthReq.bonding, // SC bit cleared!
            },
        });
        var l2_buf: [16]u8 = undefined;
        const l2 = try ble.l2cap.encodeFrame(&l2_buf, ble.l2cap.Cid.smp, legacy);
        try central.flow.enqueueL2capFrame(bus.conn_handle, l2);
        _ = try bus.drain(&central, &periph, 64);
        try testing.expectEqual(@as(?t_smp.Reason, .authentication_requirements), ct.pairing_failed_reason);
    }

    test "RA8FW-1745: ATT asymmetric MTU, signed writes + anti-replay, prepare/execute long writes, and pipelined NTF/IND" {
        const addr_c = t_types.BdAddr{ .bytes = .{ 0x22, 0x33, 0x44, 0x55, 0x66, 0x77 } };
        const addr_p = t_types.BdAddr{ .bytes = .{ 0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD } };
        var bus = sim.Loopback.init(addr_c, addr_p);
        bus.setAclLimits(27, 2); // Tight BLE 4.2 link layer credits to exercise backpressure & fragmentation!

        var rng_c = sim.DeterministicRng.init(0x1745_0001);
        var rng_p = sim.DeterministicRng.init(0x1745_0002);
        var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
        var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());
        var ct = Tracker{};
        var pt = Tracker{};
        central.setEventCallback(Tracker.cb, &ct);
        periph.setEventCallback(Tracker.cb, &pt);

        var signed_h: u16 = 0;
        var long_h: u16 = 0;
        var stream_h: u16 = 0;
        var stream_cccd: u16 = 0;
        const svc_def = [_]gatt_table.ServiceDef{.{
            .uuid = t_types.Uuid.from16(0xFFF0),
            .characteristics = &.{
                .{
                    .uuid = t_types.Uuid.from16(0xFFF1),
                    .props = t_gatt.CharProp.read | t_gatt.CharProp.auth_signed_writes,
                    .perms = .{ .read = true, .signed_write = true },
                    .initial_value = "orig",
                    .value_handle_out = &signed_h,
                },
                .{
                    .uuid = t_types.Uuid.from16(0xFFF2),
                    .props = t_gatt.CharProp.read | t_gatt.CharProp.write,
                    .perms = .{ .read = true, .write = true },
                    .initial_value = "initial",
                    .value_handle_out = &long_h,
                },
                .{
                    .uuid = t_types.Uuid.from16(0xFFF3),
                    .props = t_gatt.CharProp.read | t_gatt.CharProp.notify | t_gatt.CharProp.indicate,
                    .perms = .{ .read = true },
                    .initial_value = "0",
                    .value_handle_out = &stream_h,
                    .cccd_handle_out = &stream_cccd,
                },
            },
        }};
        try gatt_table.register(&periph.db, &svc_def);
        try syncAndConnect(&bus, &central, &periph);

        // 1. Asymmetric MTU Exchange (Client requests 100, Server supports 247 -> both settle at 100).
        try central.exchangeMtu(bus.conn_handle, 100);
        _ = try bus.drain(&central, &periph, 64);
        try testing.expectEqual(@as(u16, 100), central.gap_sm.findConnConst(bus.conn_handle).?.att_mtu);
        try testing.expectEqual(@as(u16, 100), periph.gap_sm.findConnConst(bus.conn_handle).?.att_mtu);

        // 2. Signed Writes (0xD2): configure bonded CSRK, verify valid write, replay rejection, tamper rejection.
        const csrk = [16]u8{ 0xAA, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xAB, 0xCD, 0xEF, 0x01, 0x02, 0x03 };
        central.bonds.put(.public, addr_p, @splat(0x55), .encrypted);
        periph.bonds.put(.public, addr_c, @splat(0x55), .encrypted);
        try testing.expect(periph.bonds.setPeerCsrk(.public, addr_c, csrk));

        try central.signedWrite(bus.conn_handle, signed_h, "signed-0", csrk);
        _ = try bus.drain(&central, &periph, 64);
        try testing.expectEqualSlices(u8, "signed-0", try periph.db.getValue(signed_h));

        // Replay counter 0 -> silently rejected and value unchanged!
        var req_buf: [t_types.max_att_mtu]u8 = undefined;
        const replay_pdu = try t_gatt.Client.buildSignedWriteCmd(&req_buf, signed_h, "replayed", csrk, 0, 100);
        try central.sendAttPdu(bus.conn_handle, replay_pdu);
        _ = try bus.drain(&central, &periph, 64);
        try testing.expectEqualSlices(u8, "signed-0", try periph.db.getValue(signed_h));
        try testing.expectEqual(@as(u32, 1), periph.db.signed_writes_rejected);

        // Next monotonic counter (1) succeeds.
        try central.signedWrite(bus.conn_handle, signed_h, "signed-1", csrk);
        _ = try bus.drain(&central, &periph, 64);
        try testing.expectEqualSlices(u8, "signed-1", try periph.db.getValue(signed_h));

        // 3. Prepare Write + Execute Write Long Write (commit, cancel, invalid offset rollback).
        const payload96 =
            "0123456789ABCDEF0123456789ABCDEF" ++
            "GHIJKLMNOPQRSTUVGHIJKLMNOPQRSTUV" ++
            "0123456789abcdef0123456789abcdef"; // 96 bytes across 3 chunks of 32 bytes
        var off: u16 = 0;
        while (off < payload96.len) : (off += 32) {
            const p = try t_gatt.Client.buildPrepareWrite(&req_buf, long_h, off, payload96[off .. off + 32], 100);
            try central.sendAttPdu(bus.conn_handle, p);
            _ = try bus.drain(&central, &periph, 64);
        }
        try testing.expectEqual(@as(u32, 3), ct.prepare_rsps);
        try testing.expectEqualSlices(u8, "initial", try periph.db.getValue(long_h)); // Not committed yet!
        const exec_ok = try t_gatt.Client.buildExecuteWrite(&req_buf, true, 100);
        try central.sendAttPdu(bus.conn_handle, exec_ok);
        _ = try bus.drain(&central, &periph, 64);
        try testing.expectEqual(@as(u32, 1), ct.execute_rsps);
        try testing.expectEqualSlices(u8, payload96, try periph.db.getValue(long_h));
        try testing.expectEqual(@as(usize, 0), periph.db.prepare_queue.totalCount());

        // Prepare + Cancel (flags = 0x00) discards staged bytes without altering attribute.
        try central.sendAttPdu(bus.conn_handle, try t_gatt.Client.buildPrepareWrite(&req_buf, long_h, 0, "discarded", 100));
        _ = try bus.drain(&central, &periph, 64);
        try central.sendAttPdu(bus.conn_handle, try t_gatt.Client.buildExecuteWrite(&req_buf, false, 100));
        _ = try bus.drain(&central, &periph, 64);
        try testing.expectEqualSlices(u8, payload96, try periph.db.getValue(long_h));

        // Invalid offset (t_gap at offset 50 without 0..50) returns invalid_offset and rolls back atomically.
        try central.sendAttPdu(bus.conn_handle, try t_gatt.Client.buildPrepareWrite(&req_buf, long_h, 50, "bad-t_gap", 100));
        _ = try bus.drain(&central, &periph, 64);
        try central.sendAttPdu(bus.conn_handle, try t_gatt.Client.buildExecuteWrite(&req_buf, true, 100));
        _ = try bus.drain(&central, &periph, 64);
        try testing.expectEqual(@as(?t_att.ErrorCode, .invalid_offset), ct.last_err);
        try testing.expectEqualSlices(u8, payload96, try periph.db.getValue(long_h));

        // 4. Pipelined Notifications + Serialized Indications under delayed credits.
        try central.sendAttPdu(bus.conn_handle, try t_gatt.Client.buildWrite(&req_buf, stream_cccd, &.{ 0x03, 0x00 }, 100));
        _ = try bus.drain(&central, &periph, 64);

        bus.faults.delay_credits = true;
        for (0..6) |i| {
            var msg: [8]u8 = .{ 'n', 't', 'f', '-', @intCast('0' + i), 0, 0, 0 };
            try periph.notify(bus.conn_handle, stream_h, msg[0..5]);
        }
        try periph.indicate(bus.conn_handle, stream_h, "ind-A");
        try periph.indicate(bus.conn_handle, stream_h, "ind-B");
        try periph.indicate(bus.conn_handle, stream_h, "ind-C");

        // Release delayed credits in waves and drain until all 6 pipelined notifications + 3 serialized indications complete.
        var wave: usize = 0;
        while (wave < 16) : (wave += 1) {
            try bus.releasePendingCredits();
            _ = try bus.drain(&central, &periph, 64);
        }
        try testing.expectEqual(@as(u32, 6), ct.ntf_count);
        try testing.expectEqual(@as(u32, 3), ct.ind_count);
        try testing.expectEqual(@as(u32, 3), pt.ind_cfm_count);
        try testing.expect(!periph.att_pipe.isIndicationInFlight(bus.conn_handle));
    }

    test "RA8FW-1746: Declarative GATT Table + full GATT Client Discovery over virtual HCI" {
        const addr_c = t_types.BdAddr{ .bytes = .{ 0x31, 0x32, 0x33, 0x34, 0x35, 0x36 } };
        const addr_p = t_types.BdAddr{ .bytes = .{ 0x41, 0x42, 0x43, 0x44, 0x45, 0x46 } };
        var bus = sim.Loopback.init(addr_c, addr_p);
        var rng_c = sim.DeterministicRng.init(0x1746_0001);
        var rng_p = sim.DeterministicRng.init(0x1746_0002);

        var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
        var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());

        try periph.db.initStandardServices("RA8-GATT", 88);
        const uuid_svc = t_types.Uuid.from128(.{ 0xFE, 0xED, 0xFA, 0xCE, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 });
        const uuid_ch1 = t_types.Uuid.from128(.{ 0xFE, 0xED, 0xFA, 0xCE, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13 });
        const uuid_ch2 = t_types.Uuid.from16(0x2A37);
        var ch1_val_h: u16 = 0;
        var ch1_cccd_h: u16 = 0;
        var ch2_val_h: u16 = 0;
        const extra_tbl = [_]gatt_table.ServiceDef{.{
            .uuid = uuid_svc,
            .characteristics = &.{
                .{
                    .uuid = uuid_ch1,
                    .props = t_gatt.CharProp.read | t_gatt.CharProp.notify,
                    .perms = .{ .read = true },
                    .initial_value = "telemetry",
                    .value_handle_out = &ch1_val_h,
                    .cccd_handle_out = &ch1_cccd_h,
                    .descriptors = &.{
                        .{ .uuid = t_types.Uuid.from16(t_gatt.Uuid16.char_user_desc), .initial_value = "Telemetry" },
                    },
                },
                .{
                    .uuid = uuid_ch2,
                    .props = t_gatt.CharProp.read | t_gatt.CharProp.indicate,
                    .perms = .{ .read = true },
                    .initial_value = &.{ 0x00, 72 },
                    .value_handle_out = &ch2_val_h,
                },
            },
        }};
        try gatt_table.register(&periph.db, &extra_tbl);

        const DiscDriver = struct {
            host: *ble.host.Host,
            disc: gatt_client.DiscoveryClient = .{},
            fn onEv(ctx: ?*anyopaque, ev: ble.host.Event) void {
                const self: *@This() = @ptrCast(@alignCast(ctx.?));
                if (ev == .att_client_pdu) {
                    const cp = ev.att_client_pdu;
                    const conn = self.host.gap_sm.findConnConst(cp.conn_handle) orelse return;
                    var next_buf: [t_types.max_att_mtu]u8 = undefined;
                    if (self.disc.onAttPdu(cp.pdu, conn.att_mtu, &next_buf) catch null) |req| {
                        self.host.sendAttPdu(cp.conn_handle, req) catch {};
                    }
                }
            }
        };

        var driver = DiscDriver{ .host = &central };
        central.setEventCallback(DiscDriver.onEv, &driver);

        try syncAndConnect(&bus, &central, &periph);

        var req_buf: [t_types.max_att_mtu]u8 = undefined;
        const init_req = try driver.disc.start(bus.conn_handle, t_types.default_att_mtu, &req_buf);
        try central.sendAttPdu(bus.conn_handle, init_req);
        _ = try bus.drain(&central, &periph, 512);

        try testing.expect(driver.disc.isComplete());
        try testing.expectEqual(@as(usize, 4), driver.disc.service_count);
        const c1 = driver.disc.findCharacteristic(uuid_svc, uuid_ch1).?;
        try testing.expectEqual(ch1_val_h, c1.value_handle);
        try testing.expectEqual(@as(?u16, ch1_cccd_h), c1.cccd_handle);
        const c2 = driver.disc.findCharacteristic(uuid_svc, uuid_ch2).?;
        try testing.expectEqual(ch2_val_h, c2.value_handle);
        try testing.expect(c2.cccd_handle != null);
    }

    test "RA8FW-1747: Dual-role 3-node concurrent links, L2CAP+HCI conn updates, and RPA t_privacy rotation" {
        const addr_a = t_types.BdAddr{ .bytes = .{ 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6 } };
        const addr_b = t_types.BdAddr{ .bytes = .{ 0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6 } };
        const addr_c = t_types.BdAddr{ .bytes = .{ 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6 } };

        var hub = sim.DualRoleHub.init(addr_a, addr_b, addr_c);
        var rng_a = sim.DeterministicRng.init(0x1747_AAA1);
        var rng_b = sim.DeterministicRng.init(0x1747_BBB2);
        var rng_c = sim.DeterministicRng.init(0x1747_CCC3);

        var host_a = ble.host.Host.init(hub.transportFor(.a), rng_a.rng());
        var host_b = ble.host.Host.init(hub.transportFor(.b), rng_b.rng());
        var host_c = ble.host.Host.init(hub.transportFor(.c), rng_c.rng());

        var ta = Tracker{};
        var tb = Tracker{};
        var tc = Tracker{};
        host_a.setEventCallback(Tracker.cb, &ta);
        host_b.setEventCallback(Tracker.cb, &tb);
        host_c.setEventCallback(Tracker.cb, &tc);

        try host_b.db.initStandardServices("DUAL-B", 77);
        try host_c.db.initStandardServices("PERIPH-C", 55);

        try host_a.startSync();
        try host_b.startSync();
        try host_c.startSync();
        _ = try hub.drain(&host_a, &host_b, &host_c, 256);

        // Enable RPA t_privacy on Node B (rotates every 500 ms) and share B's IRK with Node A's BondStore.
        const irk_b = [16]u8{ 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5A, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F, 0x60 };
        host_a.bonds.put(.public, addr_b, @splat(0x77), .encrypted);
        try testing.expect(host_a.bonds.setPeerIrk(.public, addr_b, irk_b));

        const rpa1 = try host_b.enablePrivacy(irk_b, 500);
        try testing.expect(t_privacy.isRpa(rpa1));
        try host_b.startAdvertising(.{});
        try host_a.startScan(.{}, false);
        _ = try hub.drain(&host_a, &host_b, &host_c, 128);
        try testing.expectEqual(t_types.AddrType.random, ta.last_adv_addr_type);
        try testing.expect(ta.last_adv_addr.eql(rpa1));
        try testing.expect(host_a.resolvePeerRpa(ta.last_adv_addr) != null);

        // Tick 500 ms -> Node B rotates RPA seamlessly while advertising; Node A resolves the NEW RPA!
        try host_b.tick(500);
        _ = try hub.drain(&host_a, &host_b, &host_c, 128);
        try testing.expectEqual(@as(u32, 2), tb.rpa_rotations);
        try testing.expect(!tb.last_rpa.eql(rpa1));
        try testing.expect(ta.last_adv_addr.eql(tb.last_rpa));
        try testing.expect(host_a.resolvePeerRpa(ta.last_adv_addr) != null);

        // Connect Link AB (A Central -> B Peripheral) AND Link BC (B Central -> C Peripheral) concurrently!
        try host_a.stopScan();
        try host_c.startAdvertising(.{});
        _ = try hub.drain(&host_a, &host_b, &host_c, 128);

        try host_a.connect(.{ .peer_addr_type = .random, .peer_addr = tb.last_rpa });
        try host_b.connect(.{ .peer_addr_type = .public, .peer_addr = addr_c });
        _ = try hub.drain(&host_a, &host_b, &host_c, 256);

        try testing.expect(hub.link_ab_up and hub.link_bc_up);
        try testing.expectEqual(@as(usize, 2), host_b.gap_sm.activeConnectionCount());
        try testing.expectEqual(@as(usize, 1), host_b.gap_sm.activeCountByRole(.peripheral));
        try testing.expectEqual(@as(usize, 1), host_b.gap_sm.activeCountByRole(.central));

        // Concurrent GATT traffic on BOTH roles of Node B simultaneously:
        // A reads B's Battery Level (77) while B reads C's Battery Level (55)!
        var req_a: [16]u8 = undefined;
        var req_b: [16]u8 = undefined;
        try host_a.sendAttPdu(sim.DualRoleHub.handle_ab, try t_gatt.Client.buildRead(&req_a, host_b.db.battery_level_handle, 23));
        try host_b.sendAttPdu(sim.DualRoleHub.handle_bc, try t_gatt.Client.buildRead(&req_b, host_c.db.battery_level_handle, 23));
        _ = try hub.drain(&host_a, &host_b, &host_c, 128);
        try testing.expectEqualSlices(u8, &.{77}, ta.last_read.slice());
        try testing.expectEqualSlices(u8, &.{55}, tb.last_read.slice());

        // Connection Parameter Update on BOTH links:
        // - Link AB: Peripheral B requests via L2CAP Signaling -> Central A accepts & issues HCI LE_Connection_Update!
        // - Link BC: Central B issues HCI LE_Connection_Update directly to Peripheral C!
        try host_b.requestConnParamUpdate(sim.DualRoleHub.handle_ab, .{
            .conn_interval_min = 0x0020,
            .conn_interval_max = 0x0030,
            .max_latency = 2,
            .supervision_timeout = 0x012C,
        });
        try host_b.requestConnParamUpdate(sim.DualRoleHub.handle_bc, .{
            .conn_interval_min = 0x0010,
            .conn_interval_max = 0x0014,
            .max_latency = 0,
            .supervision_timeout = 0x0064,
        });
        _ = try hub.drain(&host_a, &host_b, &host_c, 256);

        try testing.expectEqual(@as(u16, 0x0030), host_a.gap_sm.findConnConst(sim.DualRoleHub.handle_ab).?.conn_interval);
        try testing.expectEqual(@as(u16, 0x0030), host_b.gap_sm.findConnConst(sim.DualRoleHub.handle_ab).?.conn_interval);
        try testing.expectEqual(@as(u16, 2), host_b.gap_sm.findConnConst(sim.DualRoleHub.handle_ab).?.peripheral_latency);
        try testing.expectEqual(@as(u16, 0x0014), host_b.gap_sm.findConnConst(sim.DualRoleHub.handle_bc).?.conn_interval);
        try testing.expectEqual(@as(u16, 0x0014), host_c.gap_sm.findConnConst(sim.DualRoleHub.handle_bc).?.conn_interval);

        // Disconnecting Link AB must leave Link BC healthy and active!
        try host_a.disconnect(sim.DualRoleHub.handle_ab, t_hci.Status.remote_user_terminated);
        _ = try hub.drain(&host_a, &host_b, &host_c, 128);
        try testing.expectEqual(@as(usize, 1), host_b.gap_sm.activeConnectionCount());
        try testing.expectEqual(@as(usize, 1), host_b.gap_sm.activeCountByRole(.central));
        try testing.expect(host_b.gap_sm.findConnConst(sim.DualRoleHub.handle_bc) != null);
    }

    test "RA8FW-1748: Packet-drop, malformed-H4, and 50-cycle mid-operation disconnect torture (zero leaks)" {
        const addr_c = t_types.BdAddr{ .bytes = .{ 0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6 } };
        const addr_p = t_types.BdAddr{ .bytes = .{ 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6 } };
        var bus = sim.Loopback.init(addr_c, addr_p);
        bus.setAclLimits(27, 2);

        var rng_c = sim.DeterministicRng.init(0x1748_5050);
        var rng_p = sim.DeterministicRng.init(0x1748_6060);
        var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
        var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());
        var ct = Tracker{};
        var pt = Tracker{};
        central.setEventCallback(Tracker.cb, &ct);
        periph.setEventCallback(Tracker.cb, &pt);

        try periph.db.initStandardServices("TORTURE-BLE", 99);
        var wr_h: u16 = 0;
        try gatt_table.register(&periph.db, &.{.{
            .uuid = t_types.Uuid.from16(0xFEE0),
            .characteristics = &.{.{
                .uuid = t_types.Uuid.from16(0xFEE1),
                .props = t_gatt.CharProp.read | t_gatt.CharProp.write | t_gatt.CharProp.indicate,
                .perms = .{ .read = true, .write = true },
                .initial_value = "ok",
                .value_handle_out = &wr_h,
            }},
        }});
        periph.gap_sm.auto_restart_adv = true;

        try central.startSync();
        try periph.startSync();
        _ = try bus.drain(&central, &periph, 128);
        try periph.startAdvertising(.{});
        _ = try bus.drain(&central, &periph, 64);

        var req_buf: [t_types.max_att_mtu]u8 = undefined;
        for (0..50) |cycle| {
            try central.connect(.{ .peer_addr = addr_p });
            _ = try bus.drain(&central, &periph, 64);
            try testing.expect(bus.connected);

            switch (cycle % 5) {
                0 => {
                    // Mid-Prepare-Write abrupt disconnect (must clean prepare_queue with 0 leaks).
                    try central.sendAttPdu(bus.conn_handle, try t_gatt.Client.buildPrepareWrite(&req_buf, wr_h, 0, "half-written-data", 23));
                    _ = try bus.drain(&central, &periph, 16);
                    try bus.forceDisconnect(t_hci.Status.connection_timeout);
                },
                1 => {
                    // Mid-LESC pairing with ACL drop + abrupt disconnect (must reset smp_session).
                    bus.faults.drop_next_periph_acl = 1;
                    try central.initiatePairing(bus.conn_handle);
                    _ = try bus.drain(&central, &periph, 32);
                    try bus.forceDisconnect(t_hci.Status.connection_timeout);
                },
                2 => {
                    // Mid-Indication + CCCD subscribe + abrupt disconnect (must clear CCCD & ind_in_flight).
                    try central.sendAttPdu(bus.conn_handle, try t_gatt.Client.buildWrite(&req_buf, periph.db.battery_cccd_handle, &.{ 0x03, 0x00 }, 23));
                    _ = try bus.drain(&central, &periph, 64);
                    bus.faults.drop_next_central_acl = 1; // Drop confirmation
                    try periph.indicate(bus.conn_handle, periph.db.battery_level_handle, &.{42});
                    _ = try bus.drain(&central, &periph, 16);
                    try bus.forceDisconnect(t_hci.Status.remote_user_terminated);
                },
                3 => {
                    // Inject malformed H4 / truncated ACL / unknown event mid-connection, then disconnect.
                    try bus.injectRawH4(.central, &.{ 0xFF, 0x01, 0x02 });
                    try bus.injectRawH4(.peripheral, &.{ 0x02, 0x01, 0x20, 0x10, 0x00, 0xAA });
                    try bus.injectRawH4(.central, &.{ 0x04, 0xFE, 0x01, 0x55 });
                    _ = try bus.drainTolerant(&central, &periph, 32);
                    try bus.forceDisconnect(t_hci.Status.connection_timeout);
                },
                4 => {
                    // Full healthy MTU + Read + Write + graceful disconnect to prove recovery after faults!
                    try central.exchangeMtu(bus.conn_handle, 128);
                    _ = try bus.drain(&central, &periph, 64);
                    try central.sendAttPdu(bus.conn_handle, try t_gatt.Client.buildWrite(&req_buf, wr_h, "recovered!", 128));
                    _ = try bus.drain(&central, &periph, 64);
                    try testing.expectEqualSlices(u8, "recovered!", try periph.db.getValue(wr_h));
                    try central.disconnect(bus.conn_handle, t_hci.Status.remote_user_terminated);
                },
                else => unreachable,
            }

            _ = try bus.drainTolerant(&central, &periph, 128);
            // Zero-leak invariants after EVERY disconnect cycle!
            try testing.expectEqual(@as(usize, 0), central.gap_sm.activeConnectionCount());
            try testing.expectEqual(@as(usize, 0), periph.gap_sm.activeConnectionCount());
            try testing.expectEqual(@as(usize, 0), periph.db.activeCccdCount());
            try testing.expectEqual(@as(usize, 0), periph.db.prepare_queue.totalCount());
            try testing.expect(!periph.att_pipe.isIndicationInFlight(bus.conn_handle));
            try testing.expect(!central.smp_session.isActive());
            try testing.expect(!periph.smp_session.isActive());
        }

        try testing.expect(bus.faults.dropped_acl_count >= 20);
        try testing.expect(central.rx_malformed >= 10);
        try testing.expect(periph.rx_malformed >= 10);
        try testing.expectEqual(@as(u32, 50), ct.disconnect_count);
        try testing.expectEqual(@as(u32, 50), pt.disconnect_count);
    }

    test "adversarial BLE: L2CAP PSM=0 & bad SCID, SMP pubkey reflection & OOB, ACL truncated first-frag, Host disconnect prepare_queue cleanup" {
        // 1. L2CAP rejects PSM=0 and mismatched SCID on disconnection_req.
        var l2 = ble.l2cap.L2cap{};
        try testing.expect(!l2.hasPsm(0));
        try l2.registerPsm(0x0080);
        var sig_buf: [64]u8 = undefined;
        var rsp_buf: [64]u8 = undefined;
        const bad_psm_sig = try ble.l2cap.encodeSignal(&sig_buf, .{
            .identifier = 1,
            .body = .{ .le_credit_conn_req = .{
                .le_psm = 0,
                .scid = 0x0040,
                .mtu = 64,
                .mps = 64,
                .initial_credits = 4,
            } },
        });
        const psm0_out = (try l2.handleSignaling(1, bad_psm_sig, &rsp_buf)).?;
        const psm0_frame = try ble.l2cap.decodeFrame(psm0_out);
        const psm0_rsp = (try ble.l2cap.decodeSignal(psm0_frame.payload)).body.le_credit_conn_rsp;
        try testing.expectEqual(@backingInt(ble.l2cap.LeCreditResult.psm_not_supported), psm0_rsp.result);

        // Open a legitimate CoC channel on PSM 0x0080, then send disconnection_req with wrong SCID.
        const ok_sig = try ble.l2cap.encodeSignal(&sig_buf, .{
            .identifier = 2,
            .body = .{ .le_credit_conn_req = .{
                .le_psm = 0x0080,
                .scid = 0x0041,
                .mtu = 64,
                .mps = 64,
                .initial_credits = 4,
            } },
        });
        const ok_frame = try ble.l2cap.decodeFrame((try l2.handleSignaling(1, ok_sig, &rsp_buf)).?);
        const ok_rsp = (try ble.l2cap.decodeSignal(ok_frame.payload)).body.le_credit_conn_rsp;
        try testing.expectEqual(@backingInt(ble.l2cap.LeCreditResult.success), ok_rsp.result);

        const bad_disc = try ble.l2cap.encodeSignal(&sig_buf, .{
            .identifier = 3,
            .body = .{ .disconnection_req = .{ .dcid = ok_rsp.dcid, .scid = 0x9999 } },
        });
        const disc_frame = try ble.l2cap.decodeFrame((try l2.handleSignaling(1, bad_disc, &rsp_buf)).?);
        const disc_sig = try ble.l2cap.decodeSignal(disc_frame.payload);
        try testing.expect(disc_sig.body == .command_reject);
        try testing.expect(l2.findByLocalCid(1, ok_rsp.dcid) != null);

        // 2. SMP rejects LESC public-key reflection (CVE-2020-26558) and unsupported OOB flag.
        var rng_src = sim.DeterministicRng.init(0x1337);
        const rng = rng_src.rng();
        var bonds = bond_store.BondStore{};
        var init_smp = t_smp.Session{};
        const addr_a = t_types.BdAddr{ .bytes = .{ 1, 2, 3, 4, 5, 6 } };
        const addr_b = t_types.BdAddr{ .bytes = .{ 6, 5, 4, 3, 2, 1 } };
        _ = try init_smp.startInitiator(1, .public, addr_a, .public, addr_b);
        var pdu_buf: [80]u8 = undefined;
        const oob_rsp = try t_smp.encode(&pdu_buf, .{ .pairing_rsp = .{
            .io_cap = .no_input_no_output,
            .oob_flag = 1,
            .auth_req = t_smp.AuthReq.sc,
            .max_enc_key_size = 16,
            .init_key_dist = 0,
            .resp_key_dist = 0,
        } });
        const oob_out = try init_smp.handlePdu(1, .central, .public, addr_a, .public, addr_b, oob_rsp, rng, &bonds);
        try testing.expectEqual(t_smp.Reason.oob_not_available, oob_out.event.pairing_failed.reason);

        init_smp.reset();
        _ = try init_smp.startInitiator(1, .public, addr_a, .public, addr_b);
        const good_rsp = try t_smp.encode(&pdu_buf, .{ .pairing_rsp = .{
            .io_cap = .no_input_no_output,
            .oob_flag = 0,
            .auth_req = t_smp.AuthReq.sc,
            .max_enc_key_size = 16,
            .init_key_dist = 0,
            .resp_key_dist = 0,
        } });
        const pk_out = try init_smp.handlePdu(1, .central, .public, addr_a, .public, addr_b, good_rsp, rng, &bonds);
        const reflected = try init_smp.handlePdu(1, .central, .public, addr_a, .public, addr_b, pk_out.pdu1.slice(), rng, &bonds);
        try testing.expectEqual(t_smp.Reason.invalid_parameters, reflected.event.pairing_failed.reason);

        // 3. Host clears stale ACL reassembly buffer on truncated first-fragment (< 4 bytes),
        // clears prepare_queue on disconnect, and rejects L2CAP signaling on unknown conn_handle.
        var vbus = sim.Loopback.init(addr_a, addr_b);
        var h = ble.host.Host.init(vbus.transportFor(.central), rng);
        var out_frame: [t_types.max_att_mtu + 4]u8 = undefined;
        const partial_first = [_]u8{ 0x06, 0x00, 0x04, 0x00, 0xAA, 0xBB };
        try testing.expect((try h.reassembler.push(.{
            .header = .{ .handle = 1, .pb = .first_non_flush, .bc = .point_to_point, .data_len = partial_first.len },
            .payload = &partial_first,
        }, &out_frame)) == null);
        const trunc_first = [_]u8{ 0x01, 0x02 };
        try testing.expectError(error.Truncated, h.reassembler.push(.{
            .header = .{ .handle = 1, .pb = .first_non_flush, .bc = .point_to_point, .data_len = trunc_first.len },
            .payload = &trunc_first,
        }, &out_frame));
        const cont = [_]u8{ 0xCC, 0xDD, 0xEE, 0xFF };
        try testing.expectError(error.InvalidState, h.reassembler.push(.{
            .header = .{ .handle = 1, .pb = .continuing, .bc = .point_to_point, .data_len = cont.len },
            .payload = &cont,
        }, &out_frame));

        try h.db.prepare_queue.enqueue(7, 0x0002, 0, "abc");
        try testing.expectEqual(@as(usize, 1), h.db.prepare_queue.countForConnection(7));
        var evt_buf: [16]u8 = undefined;
        evt_buf[0] = @backingInt(t_hci.PacketType.event);
        evt_buf[1] = t_hci.EventCode.disconnection_complete;
        evt_buf[2] = 4;
        evt_buf[3] = t_hci.Status.success;
        t_types.writeU16Le(evt_buf[4..6], 7);
        evt_buf[6] = 0x13;
        try h.onH4Rx(evt_buf[0..7]);
        try testing.expectEqual(@as(usize, 0), h.db.prepare_queue.countForConnection(7));

        var acl_h4: [32]u8 = undefined;
        var l2_frame_buf: [24]u8 = undefined;
        const l2_f = try ble.l2cap.encodeFrame(&l2_frame_buf, ble.l2cap.Cid.le_signaling, bad_psm_sig);
        const acl_pkt = try t_hci.encodeAclH4(&acl_h4, .{
            .handle = 99,
            .pb = .first_non_flush,
            .bc = .point_to_point,
            .data_len = @intCast(l2_f.len),
        }, l2_f);
        try testing.expectError(error.NotConnected, h.onH4Rx(acl_pkt));
    }
};
