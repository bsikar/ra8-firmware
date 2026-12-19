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
                const local_role = if (self.gap_sm.findConnConst(conn_handle)) |c| c.role else types.Role.central;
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
        const step = try self.smp_session.handlePdu(
            conn_handle,
            conn.role,
            self.gap_sm.local_addr_type,
            self.gap_sm.ownAddr(),
            conn.peer_addr_type,
            conn.peer_addr,
            payload,
            self.rng,
            &self.bonds,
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

    // -------------------------------------------------------------------------
    // High-level GAP / GATT / SMP Convenience Methods
    // -------------------------------------------------------------------------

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
/// (`fn (ctx: ?*anyopaque, h4_pkt: [*]const u8, len: u16) callconv(.c) u16`)
/// to `ra8_ble_host.types.Transport`.
pub const Ra8H4Transport = struct {
    pub const SendFn = *const fn (ctx: ?*anyopaque, h4_pkt: [*]const u8, len: u16) callconv(.c) u16;
    pub const k_ra8_ok: u16 = 0;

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
        if (rc != k_ra8_ok) return error.TransportFailed;
    }
};
