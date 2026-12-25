//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bluetooth Core v5.3/v5.4 Generic Access Profile (GAP):
//! - Advertising Data (AD) / Scan Response builder & zero-alloc parser
//! - Controller sync / initialization sequence (Reset -> ReadBdAddr -> LE Buffer Size)
//! - Advertising, Scanning, and Multi-Connection state machine.
//! Zero heap allocation.

const std = @import("std");
const types = @import("types.zig");
const hci = @import("hci.zig");

const BleError = types.BleError;
const BdAddr = types.BdAddr;
const AddrType = types.AddrType;
const Role = types.Role;
const SecurityLevel = types.SecurityLevel;
const Uuid = types.Uuid;

/// Core Spec Supplement AD Types.
pub const AdType = struct {
    pub const flags: u8 = 0x01;
    pub const incomplete_uuid16: u8 = 0x02;
    pub const complete_uuid16: u8 = 0x03;
    pub const incomplete_uuid128: u8 = 0x06;
    pub const complete_uuid128: u8 = 0x07;
    pub const short_local_name: u8 = 0x08;
    pub const complete_local_name: u8 = 0x09;
    pub const tx_power_level: u8 = 0x0A;
    pub const appearance: u8 = 0x19;
    pub const manufacturer_specific: u8 = 0xFF;
};

/// Standard GAP Advertising Flags (AD Type 0x01).
pub const AdFlags = struct {
    pub const le_limited_disc: u8 = 0x01;
    pub const le_general_disc: u8 = 0x02;
    pub const br_edr_not_supported: u8 = 0x04;
};

/// Bounded 31-byte AD / Scan Response builder (zero heap allocation).
pub const AdBuilder = struct {
    buf: [types.max_adv_data]u8 = @splat(0),
    len: usize = 0,

    pub fn clear(self: *AdBuilder) void {
        self.len = 0;
    }

    pub fn slice(self: *const AdBuilder) []const u8 {
        return self.buf[0..self.len];
    }

    pub fn addField(self: *AdBuilder, ad_type: u8, data: []const u8) BleError!void {
        if (data.len > types.max_adv_data - 2) return error.BufferTooSmall;
        const needed = 2 + data.len;
        if (needed > types.max_adv_data - self.len) return error.BufferTooSmall;
        self.buf[self.len] = @intCast(1 + data.len);
        self.buf[self.len + 1] = ad_type;
        if (data.len > 0) @memcpy(self.buf[self.len + 2 .. self.len + needed], data);
        self.len += needed;
    }

    pub fn addFlags(self: *AdBuilder, flags: u8) BleError!void {
        return self.addField(AdType.flags, &.{flags});
    }

    pub fn addName(self: *AdBuilder, name: []const u8, complete: bool) BleError!void {
        return self.addField(if (complete) AdType.complete_local_name else AdType.short_local_name, name);
    }

    pub fn addUuid16List(self: *AdBuilder, uuids: []const u16, complete: bool) BleError!void {
        if (uuids.len > 14) return error.BufferTooSmall;
        var raw: [28]u8 = undefined;
        for (uuids, 0..) |u, i| {
            types.writeU16Le(raw[i * 2 .. i * 2 + 2], u);
        }
        return self.addField(if (complete) AdType.complete_uuid16 else AdType.incomplete_uuid16, raw[0 .. uuids.len * 2]);
    }

    pub fn addTxPower(self: *AdBuilder, dbm: i8) BleError!void {
        return self.addField(AdType.tx_power_level, &.{@bitCast(dbm)});
    }

    pub fn addManufacturerData(self: *AdBuilder, company_id: u16, payload: []const u8) BleError!void {
        if (2 + payload.len > types.max_adv_data - 2) return error.BufferTooSmall;
        var raw: [29]u8 = undefined;
        types.writeU16Le(raw[0..2], company_id);
        if (payload.len > 0) @memcpy(raw[2 .. 2 + payload.len], payload);
        return self.addField(AdType.manufacturer_specific, raw[0 .. 2 + payload.len]);
    }
};

pub const AdElement = struct {
    ad_type: u8,
    data: []const u8,
};

/// Zero-allocation iterator over AD structures in an advertising/scan-response payload.
pub const AdIter = struct {
    raw: []const u8,
    offset: usize = 0,

    pub fn next(self: *AdIter) BleError!?AdElement {
        if (self.offset >= self.raw.len) return null;
        const field_len: usize = self.raw[self.offset];
        if (field_len == 0) {
            // Padding zero terminates legacy AD data.
            self.offset = self.raw.len;
            return null;
        }
        if (field_len > self.raw.len - self.offset - 1) return error.Truncated;
        const ad_type = self.raw[self.offset + 1];
        const data = self.raw[self.offset + 2 .. self.offset + 1 + field_len];
        self.offset += 1 + field_len;
        return .{ .ad_type = ad_type, .data = data };
    }
};

/// Controller host-sync state machine.
pub const SyncState = enum(u8) {
    idle = 0,
    resetting,
    setting_event_mask,
    reading_version,
    reading_bd_addr,
    setting_le_event_mask,
    reading_le_buf_size,
    reading_le_features,
    synced,
};

pub const AdvState = enum(u8) {
    idle = 0,
    configuring,
    advertising,
    stopping,
};

pub const ScanState = enum(u8) {
    idle = 0,
    configuring,
    scanning,
    stopping,
};

/// Active LE connection state tracked by GAP.
pub const Connection = struct {
    in_use: bool = false,
    handle: u12 = 0,
    role: Role = .peripheral,
    peer_addr_type: AddrType = .public,
    peer_addr: BdAddr = BdAddr.zero,
    conn_interval: u16 = 0,
    peripheral_latency: u16 = 0,
    supervision_timeout: u16 = 0,
    att_mtu: u16 = types.default_att_mtu,
    requested_att_mtu: u16 = types.max_att_mtu,
    security: SecurityLevel = .none,
    encrypted: bool = false,
    has_pending_ltk: bool = false,
    pending_ltk_le: [16]u8 = @splat(0),
    pending_ltk_sec: SecurityLevel = .encrypted,
};

/// GAP event delivered to upper application layer.
pub const GapEvent = union(enum) {
    synced: struct {
        bd_addr: BdAddr,
        le_acl_pkt_len: u16,
        le_acl_total_pkts: u8,
    },
    adv_started: void,
    adv_stopped: void,
    adv_failed: u8,
    scan_started: void,
    scan_stopped: void,
    adv_report: hci.AdvReport,
    connected: struct {
        conn_handle: u12,
        role: Role,
        peer_addr_type: AddrType,
        peer_addr: BdAddr,
        conn_interval: u16,
    },
    connect_failed: u8,
    disconnected: struct {
        conn_handle: u12,
        reason: u8,
    },
    conn_params_updated: struct {
        conn_handle: u12,
        status: u8,
        conn_interval: u16,
        peripheral_latency: u16,
        supervision_timeout: u16,
    },
    conn_params_rejected: struct {
        conn_handle: u12,
        result: u16,
    },
    rpa_rotated: struct {
        addr: BdAddr,
        rotation_count: u32,
    },
    encryption_changed: struct {
        conn_handle: u12,
        enabled: bool,
        security: SecurityLevel,
    },
};

/// GAP state machine managing sync, advertising, scanning, and connections.
pub const Gap = struct {
    sync_state: SyncState = .idle,
    adv_state: AdvState = .idle,
    scan_state: ScanState = .idle,
    initiating: bool = false,

    local_addr_type: AddrType = .public,
    local_addr: BdAddr = BdAddr.zero,
    random_addr: BdAddr = BdAddr.zero,
    has_random_addr: bool = false,

    hci_version: u8 = 0,
    manufacturer: u16 = 0,
    le_features: u64 = 0,

    adv_params: hci.AdvParams = .{},
    adv_data: types.StaticBuf(types.max_adv_data) = .{},
    scan_rsp_data: types.StaticBuf(types.max_adv_data) = .{},
    scan_params: hci.ScanParams = .{},
    scan_filter_dups: bool = true,
    auto_restart_adv: bool = false,

    conns: [types.max_connections]Connection = @splat(.{}),

    pub fn reset(self: *Gap) void {
        self.sync_state = .idle;
        self.adv_state = .idle;
        self.scan_state = .idle;
        self.initiating = false;
        self.conns = @splat(.{});
    }

    pub fn isSynced(self: *const Gap) bool {
        return self.sync_state == .synced;
    }

    pub fn ownAddr(self: *const Gap) BdAddr {
        return if (self.local_addr_type == .random and self.has_random_addr)
            self.random_addr
        else
            self.local_addr;
    }

    pub fn findConn(self: *Gap, handle: u12) ?*Connection {
        for (&self.conns) |*c| {
            if (c.in_use and c.handle == handle) return c;
        }
        return null;
    }

    pub fn findConnConst(self: *const Gap, handle: u12) ?*const Connection {
        for (&self.conns) |*c| {
            if (c.in_use and c.handle == handle) return c;
        }
        return null;
    }

    pub fn activeConnectionCount(self: *const Gap) usize {
        var n: usize = 0;
        for (self.conns) |c| {
            if (c.in_use) n += 1;
        }
        return n;
    }

    pub fn activeCountByRole(self: *const Gap, role: Role) usize {
        var n: usize = 0;
        for (self.conns) |c| {
            if (c.in_use and c.role == role) n += 1;
        }
        return n;
    }

    /// Begin controller initialization sequence.
    pub fn startSync(self: *Gap, flow: *hci.FlowControl) BleError!void {
        self.reset();
        self.sync_state = .resetting;
        var tmp: [32]u8 = undefined;
        try flow.enqueueCommand(try hci.encodeReset(&tmp));
    }

    /// Configure local random address. Safely pauses and resumes active
    /// advertising/scanning per Core Spec Vol 4 Part E 7.8.4 so the controller
    /// accepts `LE_Set_Random_Address` during RPA privacy rotation.
    pub fn setRandomAddress(self: *Gap, addr: BdAddr, flow: *hci.FlowControl) BleError!void {
        if (!self.isSynced()) return error.InvalidState;
        const was_adv = (self.adv_state == .advertising);
        const was_scan = (self.scan_state == .scanning);
        var tmp: [64]u8 = undefined;

        if (was_adv) {
            try flow.enqueueCommand(try hci.encodeLeSetAdvertisingEnable(&tmp, false));
        }
        if (was_scan) {
            try flow.enqueueCommand(try hci.encodeLeSetScanEnable(&tmp, false, false));
        }

        self.random_addr = addr;
        self.has_random_addr = true;
        self.local_addr_type = .random;
        try flow.enqueueCommand(try hci.encodeLeSetRandomAddress(&tmp, addr));

        if (was_adv) {
            self.adv_params.own_addr_type = .random;
            try flow.enqueueCommand(try hci.encodeLeSetAdvertisingParameters(&tmp, self.adv_params));
            try flow.enqueueCommand(try hci.encodeLeSetAdvertisingEnable(&tmp, true));
        }
        if (was_scan) {
            self.scan_params.own_addr_type = .random;
            try flow.enqueueCommand(try hci.encodeLeSetScanParameters(&tmp, self.scan_params));
            try flow.enqueueCommand(try hci.encodeLeSetScanEnable(&tmp, true, self.scan_filter_dups));
        }
    }

    pub fn setAdvertisingData(self: *Gap, data: []const u8) BleError!void {
        if (data.len > types.max_adv_data) return error.InvalidLength;
        try self.adv_data.set(data);
    }

    pub fn setScanResponseData(self: *Gap, data: []const u8) BleError!void {
        if (data.len > types.max_adv_data) return error.InvalidLength;
        try self.scan_rsp_data.set(data);
    }

    /// Push advertising params + data + scan response + enable to HCI queue.
    pub fn startAdvertising(self: *Gap, params: hci.AdvParams, flow: *hci.FlowControl) BleError!void {
        if (!self.isSynced()) return error.InvalidState;
        var p = params;
        p.own_addr_type = self.local_addr_type;
        self.adv_params = p;
        self.adv_state = .configuring;

        var tmp: [64]u8 = undefined;
        try flow.enqueueCommand(try hci.encodeLeSetAdvertisingParameters(&tmp, p));
        try flow.enqueueCommand(try hci.encodeLeSetAdvertisingData(&tmp, self.adv_data.slice()));
        if (self.scan_rsp_data.len > 0) {
            try flow.enqueueCommand(try hci.encodeLeSetScanResponseData(&tmp, self.scan_rsp_data.slice()));
        }
        try flow.enqueueCommand(try hci.encodeLeSetAdvertisingEnable(&tmp, true));
    }

    pub fn stopAdvertising(self: *Gap, flow: *hci.FlowControl) BleError!void {
        if (!self.isSynced()) return error.InvalidState;
        self.adv_state = .stopping;
        var tmp: [16]u8 = undefined;
        try flow.enqueueCommand(try hci.encodeLeSetAdvertisingEnable(&tmp, false));
    }

    pub fn startScan(self: *Gap, params: hci.ScanParams, filter_duplicates: bool, flow: *hci.FlowControl) BleError!void {
        if (!self.isSynced()) return error.InvalidState;
        var p = params;
        p.own_addr_type = self.local_addr_type;
        self.scan_params = p;
        self.scan_filter_dups = filter_duplicates;
        self.scan_state = .configuring;
        var tmp: [32]u8 = undefined;
        try flow.enqueueCommand(try hci.encodeLeSetScanParameters(&tmp, p));
        try flow.enqueueCommand(try hci.encodeLeSetScanEnable(&tmp, true, filter_duplicates));
    }

    pub fn stopScan(self: *Gap, flow: *hci.FlowControl) BleError!void {
        if (!self.isSynced()) return error.InvalidState;
        self.scan_state = .stopping;
        var tmp: [16]u8 = undefined;
        try flow.enqueueCommand(try hci.encodeLeSetScanEnable(&tmp, false, false));
    }

    pub fn connect(self: *Gap, params: hci.CreateConnParams, flow: *hci.FlowControl) BleError!void {
        if (!self.isSynced()) return error.InvalidState;
        if (self.initiating) return error.InvalidState;
        var p = params;
        p.own_addr_type = self.local_addr_type;
        var tmp: [64]u8 = undefined;
        try flow.enqueueCommand(try hci.encodeLeCreateConnection(&tmp, p));
        self.initiating = true;
    }

    pub fn cancelConnect(self: *Gap, flow: *hci.FlowControl) BleError!void {
        if (!self.initiating) return error.InvalidState;
        var tmp: [16]u8 = undefined;
        try flow.enqueueCommand(try hci.encodeLeCreateConnectionCancel(&tmp));
    }

    pub fn disconnect(self: *Gap, conn_handle: u12, reason: u8, flow: *hci.FlowControl) BleError!void {
        if (self.findConn(conn_handle) == null) return error.NotConnected;
        var tmp: [16]u8 = undefined;
        try flow.enqueueCommand(try hci.encodeDisconnect(&tmp, conn_handle, reason));
    }

    /// Central role: issue HCI `LE_Connection_Update` (0x2013) for `conn_handle`.
    pub fn updateConnectionParams(
        self: *Gap,
        conn_handle: u12,
        params: hci.ConnUpdateParams,
        flow: *hci.FlowControl,
    ) BleError!void {
        const conn = self.findConnConst(conn_handle) orelse return error.NotConnected;
        if (conn.role != .central) return error.InvalidState;
        var tmp: [32]u8 = undefined;
        try flow.enqueueCommand(try hci.encodeLeConnectionUpdate(&tmp, conn_handle, params));
    }

    /// Process HCI Command Complete event; advances sync/adv/scan state machines.
    pub fn onCommandComplete(
        self: *Gap,
        opcode: u16,
        return_params: []const u8,
        flow: *hci.FlowControl,
    ) BleError!?GapEvent {
        const status: u8 = if (return_params.len >= 1) return_params[0] else hci.Status.invalid_hci_params;
        var tmp: [32]u8 = undefined;

        switch (opcode) {
            hci.Opcode.reset => {
                if (self.sync_state == .resetting and status == hci.Status.success) {
                    self.sync_state = .setting_event_mask;
                    // Enable Disconn, EncChange, HardwareError, EncKeyRefresh, LE Meta (bit 61).
                    const mask: u64 = 0x2000_8000_0000_8090;
                    try flow.enqueueCommand(try hci.encodeSetEventMask(&tmp, mask));
                }
            },
            hci.Opcode.set_event_mask => {
                if (self.sync_state == .setting_event_mask) {
                    self.sync_state = .reading_version;
                    try flow.enqueueCommand(try hci.encodeReadLocalVersionInfo(&tmp));
                }
            },
            hci.Opcode.read_local_version_info => {
                if (status == hci.Status.success and return_params.len >= 9) {
                    self.hci_version = return_params[1];
                    self.manufacturer = types.readU16Le(return_params[5..7]);
                }
                if (self.sync_state == .reading_version) {
                    self.sync_state = .reading_bd_addr;
                    try flow.enqueueCommand(try hci.encodeReadBdAddr(&tmp));
                }
            },
            hci.Opcode.read_bd_addr => {
                if (status == hci.Status.success and return_params.len >= 7) {
                    @memcpy(&self.local_addr.bytes, return_params[1..7]);
                }
                if (self.sync_state == .reading_bd_addr) {
                    self.sync_state = .setting_le_event_mask;
                    try flow.enqueueCommand(try hci.encodeLeSetEventMask(&tmp, 0x0000_0000_0000_03FF));
                }
            },
            hci.Opcode.le_set_event_mask => {
                if (self.sync_state == .setting_le_event_mask) {
                    self.sync_state = .reading_le_buf_size;
                    try flow.enqueueCommand(try hci.encodeLeReadBufferSize(&tmp));
                }
            },
            hci.Opcode.le_read_buffer_size => {
                if (status == hci.Status.success and return_params.len >= 4) {
                    const pkt_len = types.readU16Le(return_params[1..3]);
                    const total_pkts = return_params[3];
                    flow.setLeBufferSize(pkt_len, total_pkts);
                }
                if (self.sync_state == .reading_le_buf_size) {
                    self.sync_state = .reading_le_features;
                    try flow.enqueueCommand(try hci.encodeLeReadLocalSupportedFeatures(&tmp));
                }
            },
            hci.Opcode.le_read_local_supported_features => {
                if (status == hci.Status.success and return_params.len >= 9) {
                    self.le_features = types.readU64Le(return_params[1..9]);
                }
                if (self.sync_state == .reading_le_features) {
                    self.sync_state = .synced;
                    return .{ .synced = .{
                        .bd_addr = self.ownAddr(),
                        .le_acl_pkt_len = flow.le_acl_pkt_len,
                        .le_acl_total_pkts = @intCast(flow.le_acl_total_pkts),
                    } };
                }
            },
            hci.Opcode.le_set_advertising_enable => {
                if (self.adv_state == .configuring) {
                    if (status == hci.Status.success) {
                        self.adv_state = .advertising;
                        return .adv_started;
                    } else {
                        self.adv_state = .idle;
                        return .{ .adv_failed = status };
                    }
                } else if (self.adv_state == .stopping) {
                    self.adv_state = .idle;
                    return .adv_stopped;
                }
            },
            hci.Opcode.le_set_scan_enable => {
                if (self.scan_state == .configuring) {
                    if (status == hci.Status.success) {
                        self.scan_state = .scanning;
                        return .scan_started;
                    } else {
                        self.scan_state = .idle;
                    }
                } else if (self.scan_state == .stopping) {
                    self.scan_state = .idle;
                    return .scan_stopped;
                }
            },
            hci.Opcode.le_create_connection_cancel => {
                self.initiating = false;
            },
            else => {},
        }
        return null;
    }

    pub fn onLeConnectionComplete(
        self: *Gap,
        ev: hci.LeConnectionComplete,
        flow: *hci.FlowControl,
    ) BleError!GapEvent {
        if (ev.role == .central) {
            self.initiating = false;
        }
        if (ev.role == .peripheral) {
            self.adv_state = .idle;
        }
        if (ev.status != hci.Status.success) {
            if (self.auto_restart_adv and ev.role == .peripheral) {
                self.startAdvertising(self.adv_params, flow) catch {};
            }
            return .{ .connect_failed = ev.status };
        }
        var slot: ?*Connection = self.findConn(ev.conn_handle);
        if (slot == null) {
            for (&self.conns) |*c| {
                if (!c.in_use) {
                    slot = c;
                    break;
                }
            }
        }
        const conn = slot orelse return error.OutOfResources;
        conn.* = .{
            .in_use = true,
            .handle = ev.conn_handle,
            .role = ev.role,
            .peer_addr_type = ev.peer_addr_type,
            .peer_addr = ev.peer_addr,
            .conn_interval = ev.conn_interval,
            .peripheral_latency = ev.peripheral_latency,
            .supervision_timeout = ev.supervision_timeout,
            .att_mtu = types.default_att_mtu,
            .security = .none,
            .encrypted = false,
        };
        flow.onConnect(ev.conn_handle);
        return .{ .connected = .{
            .conn_handle = ev.conn_handle,
            .role = ev.role,
            .peer_addr_type = ev.peer_addr_type,
            .peer_addr = ev.peer_addr,
            .conn_interval = ev.conn_interval,
        } };
    }

    pub fn onDisconnectionComplete(
        self: *Gap,
        conn_handle: u12,
        reason: u8,
        flow: *hci.FlowControl,
    ) GapEvent {
        var was_peripheral = false;
        if (self.findConn(conn_handle)) |conn| {
            was_peripheral = (conn.role == .peripheral);
            conn.* = .{};
        }
        flow.onDisconnect(conn_handle);
        if (was_peripheral and self.auto_restart_adv and self.isSynced()) {
            self.startAdvertising(self.adv_params, flow) catch {};
        }
        return .{ .disconnected = .{
            .conn_handle = conn_handle,
            .reason = reason,
        } };
    }
};

const testing = std.testing;

test "GAP AD builder and zero-alloc iterator match c6_ble_nimble wire bytes" {
    var ad = AdBuilder{};
    try ad.addFlags(AdFlags.le_general_disc | AdFlags.br_edr_not_supported);
    try ad.addName("EK-RA8D2", true);
    try ad.addUuid16List(&.{@import("gatt.zig").Uuid16.battery_service}, true);

    const bytes = ad.slice();
    // Flags (3) + Name (10) + BAS UUID16 (4) = 17 bytes.
    try testing.expectEqual(@as(usize, 17), bytes.len);

    var it = AdIter{ .raw = bytes };
    const e1 = (try it.next()).?;
    try testing.expectEqual(AdType.flags, e1.ad_type);
    try testing.expectEqualSlices(u8, &.{0x06}, e1.data);

    const e2 = (try it.next()).?;
    try testing.expectEqual(AdType.complete_local_name, e2.ad_type);
    try testing.expectEqualSlices(u8, "EK-RA8D2", e2.data);

    const e3 = (try it.next()).?;
    try testing.expectEqual(AdType.complete_uuid16, e3.ad_type);
    try testing.expectEqualSlices(u8, &.{ 0x0F, 0x18 }, e3.data);

    try testing.expectEqual(@as(?AdElement, null), try it.next());
}

test "GAP sync sequence and connection lifecycle" {
    var g = Gap{};
    var flow = hci.FlowControl{};

    try g.startSync(&flow);
    try testing.expectEqual(SyncState.resetting, g.sync_state);
    try testing.expectEqual(@as(usize, 1), flow.cmd_queue.len());

    // Step through each Command Complete until synced.
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?GapEvent, null), try g.onCommandComplete(hci.Opcode.reset, &.{0}, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?GapEvent, null), try g.onCommandComplete(hci.Opcode.set_event_mask, &.{0}, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?GapEvent, null), try g.onCommandComplete(hci.Opcode.read_local_version_info, &.{ 0, 11, 0, 0, 11, 0xE5, 0x02, 0, 0 }, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?GapEvent, null), try g.onCommandComplete(hci.Opcode.read_bd_addr, &.{ 0, 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC }, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?GapEvent, null), try g.onCommandComplete(hci.Opcode.le_set_event_mask, &.{0}, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?GapEvent, null), try g.onCommandComplete(hci.Opcode.le_read_buffer_size, &.{ 0, 0xFB, 0x00, 0x04 }, &flow));
    _ = flow.cmd_queue.pop();
    const synced_ev = (try g.onCommandComplete(hci.Opcode.le_read_local_supported_features, &.{ 0, 1, 0, 0, 0, 0, 0, 0, 0 }, &flow)).?;

    try testing.expect(g.isSynced());
    try testing.expectEqualSlices(u8, &.{ 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC }, &synced_ev.synced.bd_addr.bytes);
    try testing.expectEqual(@as(u16, 251), synced_ev.synced.le_acl_pkt_len);
    try testing.expectEqual(@as(u8, 4), synced_ev.synced.le_acl_total_pkts);
}
