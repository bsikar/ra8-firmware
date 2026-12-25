//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bluetooth Core v5.3/v5.4 HCI/H4 packet codecs (Command, Event, ACL),
//! ACL fragmentation/reassembly, and LE credit-based flow control.
//! Zero heap allocation; all queues and reassembly buffers are statically sized.

const std = @import("std");
const types = @import("types.zig");

const BleError = types.BleError;
const BdAddr = types.BdAddr;
const AddrType = types.AddrType;
const Role = types.Role;
const Transport = types.Transport;

/// H4 UART Transport Packet Indicators (Vol 4 Part A Section 2).
pub const PacketType = enum(u8) {
    command = 0x01,
    acl = 0x02,
    sync = 0x03,
    event = 0x04,
    iso = 0x05,

    pub fn fromByte(b: u8) BleError!PacketType {
        return switch (b) {
            0x01 => .command,
            0x02 => .acl,
            0x03 => .sync,
            0x04 => .event,
            0x05 => .iso,
            else => error.InvalidPacketType,
        };
    }
};

/// Build a 16-bit HCI opcode from 6-bit OGF and 10-bit OCF.
pub inline fn makeOpcode(ogf: u6, ocf: u10) u16 {
    return (@as(u16, ogf) << 10) | @as(u16, ocf);
}

pub inline fn opcodeOgf(op: u16) u6 {
    return @truncate(op >> 10);
}

pub inline fn opcodeOcf(op: u16) u10 {
    return @truncate(op & 0x03FF);
}

/// Standard HCI Command Opcodes (Vol 4 Part E Section 7).
pub const Opcode = struct {
    // Link Control (OGF 0x01)
    pub const disconnect: u16 = 0x0406;

    // Controller & Baseband (OGF 0x03)
    pub const set_event_mask: u16 = 0x0C01;
    pub const reset: u16 = 0x0C03;

    // Informational Parameters (OGF 0x04)
    pub const read_local_version_info: u16 = 0x1001;
    pub const read_local_supported_commands: u16 = 0x1002;
    pub const read_local_supported_features: u16 = 0x1003;
    pub const read_bd_addr: u16 = 0x1009;

    // LE Controller Commands (OGF 0x08)
    pub const le_set_event_mask: u16 = 0x2001;
    pub const le_read_buffer_size: u16 = 0x2002;
    pub const le_read_local_supported_features: u16 = 0x2003;
    pub const le_set_random_address: u16 = 0x2005;
    pub const le_set_advertising_parameters: u16 = 0x2006;
    pub const le_set_advertising_data: u16 = 0x2008;
    pub const le_set_scan_response_data: u16 = 0x2009;
    pub const le_set_advertising_enable: u16 = 0x200A;
    pub const le_set_scan_parameters: u16 = 0x200B;
    pub const le_set_scan_enable: u16 = 0x200C;
    pub const le_create_connection: u16 = 0x200D;
    pub const le_create_connection_cancel: u16 = 0x200E;
    pub const le_connection_update: u16 = 0x2013;
    pub const le_encrypt: u16 = 0x2017;
    pub const le_rand: u16 = 0x2018;
    pub const le_start_encryption: u16 = 0x2019;
    pub const le_ltk_request_reply: u16 = 0x201A;
    pub const le_ltk_request_negative_reply: u16 = 0x201B;
};

/// Standard HCI Event Codes (Vol 4 Part E Section 7.7).
pub const EventCode = struct {
    pub const disconnection_complete: u8 = 0x05;
    pub const encryption_change: u8 = 0x08;
    pub const command_complete: u8 = 0x0E;
    pub const command_status: u8 = 0x0F;
    pub const hardware_error: u8 = 0x10;
    pub const num_completed_packets: u8 = 0x13;
    pub const encryption_key_refresh_complete: u8 = 0x30;
    pub const le_meta: u8 = 0x3E;
};

/// LE Meta Subevent Codes (Vol 4 Part E Section 7.7.65).
pub const LeSubevent = struct {
    pub const connection_complete: u8 = 0x01;
    pub const advertising_report: u8 = 0x02;
    pub const connection_update_complete: u8 = 0x03;
    pub const ltk_request: u8 = 0x05;
    pub const enhanced_connection_complete: u8 = 0x0A;
};

/// Common HCI Error Codes (Vol 1 Part F Section 2).
pub const Status = struct {
    pub const success: u8 = 0x00;
    pub const unknown_command: u8 = 0x01;
    pub const unknown_connection_id: u8 = 0x02;
    pub const pin_or_key_missing: u8 = 0x06;
    pub const memory_capacity_exceeded: u8 = 0x07;
    pub const connection_timeout: u8 = 0x08;
    pub const command_disallowed: u8 = 0x0C;
    pub const invalid_hci_params: u8 = 0x12;
    pub const remote_user_terminated: u8 = 0x13;
    pub const local_host_terminated: u8 = 0x16;
    pub const unsupported_remote_feature: u8 = 0x1A;
};

/// ACL Packet Boundary flags (Vol 4 Part E 5.4.2).
pub const PbFlag = enum(u2) {
    first_non_flush = 0b00,
    continuing = 0b01,
    first_auto_flush = 0b10,
    reserved = 0b11,
};

/// ACL Broadcast flags.
pub const BcFlag = enum(u2) {
    point_to_point = 0b00,
    active_broadcast = 0b01,
    reserved_10 = 0b10,
    reserved_11 = 0b11,
};

/// Decoded HCI ACL header (4 wire bytes after H4 indicator).
pub const AclHeader = struct {
    handle: u12,
    pb: PbFlag,
    bc: BcFlag,
    data_len: u16,

    pub fn packHandleWord(self: AclHeader) u16 {
        return @as(u16, self.handle) |
            (@as(u16, @backingInt(self.pb)) << 12) |
            (@as(u16, @backingInt(self.bc)) << 14);
    }

    pub fn unpack(hdr: []const u8) BleError!AclHeader {
        if (hdr.len < 4) return error.Truncated;
        const word = types.readU16Le(hdr[0..2]);
        return .{
            .handle = @truncate(word & 0x0FFF),
            .pb = @fromBackingInt(@intCast(@as(u2, @truncate((word >> 12) & 0x03)))),
            .bc = @fromBackingInt(@intCast(@as(u2, @truncate((word >> 14) & 0x03)))),
            .data_len = types.readU16Le(hdr[2..4]),
        };
    }
};

/// HCI Advertising parameters (Vol 4 Part E 7.8.5).
pub const AdvType = enum(u8) {
    adv_ind = 0x00,
    adv_direct_ind_high = 0x01,
    adv_scan_ind = 0x02,
    adv_nonconn_ind = 0x03,
    adv_direct_ind_low = 0x04,
};

pub const AdvParams = struct {
    interval_min: u16 = 0x00A0, // 100 ms (units of 0.625 ms)
    interval_max: u16 = 0x00F0, // 150 ms
    adv_type: AdvType = .adv_ind,
    own_addr_type: AddrType = .public,
    peer_addr_type: AddrType = .public,
    peer_addr: BdAddr = BdAddr.zero,
    channel_map: u8 = 0x07, // channels 37, 38, 39
    filter_policy: u8 = 0x00,
};

/// HCI Scan parameters (Vol 4 Part E 7.8.10).
pub const ScanParams = struct {
    active: bool = true,
    interval: u16 = 0x0060, // 60 ms
    window: u16 = 0x0030, // 30 ms
    own_addr_type: AddrType = .public,
    filter_policy: u8 = 0x00,
};

/// HCI LE Create Connection parameters (Vol 4 Part E 7.8.12).
pub const CreateConnParams = struct {
    scan_interval: u16 = 0x0060,
    scan_window: u16 = 0x0030,
    filter_policy: u8 = 0x00,
    peer_addr_type: AddrType = .public,
    peer_addr: BdAddr = BdAddr.zero,
    own_addr_type: AddrType = .public,
    conn_interval_min: u16 = 0x0018, // 30 ms (units of 1.25 ms)
    conn_interval_max: u16 = 0x0028, // 50 ms
    max_latency: u16 = 0x0000,
    supervision_timeout: u16 = 0x00C8, // 2000 ms (units of 10 ms)
    min_ce_len: u16 = 0x0000,
    max_ce_len: u16 = 0x0000,
};

/// HCI LE Connection Update parameters (Vol 4 Part E 7.8.18).
pub const ConnUpdateParams = struct {
    conn_interval_min: u16 = 0x0018, // 30 ms (units of 1.25 ms)
    conn_interval_max: u16 = 0x0028, // 50 ms
    max_latency: u16 = 0x0000,
    supervision_timeout: u16 = 0x00C8, // 2000 ms (units of 10 ms)
    min_ce_len: u16 = 0x0000,
    max_ce_len: u16 = 0x0000,
};

/// Encode an H4 HCI command packet: `[0x01][op_lo][op_hi][param_len][params...]`.
pub fn encodeCommand(out: []u8, opcode: u16, params: []const u8) BleError![]const u8 {
    if (params.len > types.max_hci_cmd_params) return error.InvalidLength;
    const total = 4 + params.len;
    if (out.len < total) return error.BufferTooSmall;
    out[0] = @backingInt(PacketType.command);
    types.writeU16Le(out[1..3], opcode);
    out[3] = @intCast(params.len);
    if (params.len > 0) {
        @memcpy(out[4..total], params);
    }
    return out[0..total];
}

pub fn encodeReset(out: []u8) BleError![]const u8 {
    return encodeCommand(out, Opcode.reset, &.{});
}

pub fn encodeSetEventMask(out: []u8, mask: u64) BleError![]const u8 {
    var p: [8]u8 = undefined;
    types.writeU64Le(&p, mask);
    return encodeCommand(out, Opcode.set_event_mask, &p);
}

pub fn encodeReadLocalVersionInfo(out: []u8) BleError![]const u8 {
    return encodeCommand(out, Opcode.read_local_version_info, &.{});
}

pub fn encodeReadBdAddr(out: []u8) BleError![]const u8 {
    return encodeCommand(out, Opcode.read_bd_addr, &.{});
}

pub fn encodeDisconnect(out: []u8, conn_handle: u12, reason: u8) BleError![]const u8 {
    var p: [3]u8 = undefined;
    types.writeU16Le(p[0..2], conn_handle);
    p[2] = reason;
    return encodeCommand(out, Opcode.disconnect, &p);
}

pub fn encodeLeSetEventMask(out: []u8, mask: u64) BleError![]const u8 {
    var p: [8]u8 = undefined;
    types.writeU64Le(&p, mask);
    return encodeCommand(out, Opcode.le_set_event_mask, &p);
}

pub fn encodeLeReadBufferSize(out: []u8) BleError![]const u8 {
    return encodeCommand(out, Opcode.le_read_buffer_size, &.{});
}

pub fn encodeLeReadLocalSupportedFeatures(out: []u8) BleError![]const u8 {
    return encodeCommand(out, Opcode.le_read_local_supported_features, &.{});
}

pub fn encodeLeSetRandomAddress(out: []u8, addr: BdAddr) BleError![]const u8 {
    return encodeCommand(out, Opcode.le_set_random_address, &addr.bytes);
}

pub fn encodeLeSetAdvertisingParameters(out: []u8, cfg: AdvParams) BleError![]const u8 {
    if (cfg.interval_min < 0x0020 or cfg.interval_max > 0x4000 or cfg.interval_min > cfg.interval_max) {
        return error.InvalidParameter;
    }
    if (cfg.channel_map == 0 or (cfg.channel_map & ~@as(u8, 0x07)) != 0) {
        return error.InvalidParameter;
    }
    var p: [15]u8 = undefined;
    types.writeU16Le(p[0..2], cfg.interval_min);
    types.writeU16Le(p[2..4], cfg.interval_max);
    p[4] = @backingInt(cfg.adv_type);
    p[5] = @backingInt(cfg.own_addr_type);
    p[6] = @backingInt(cfg.peer_addr_type);
    @memcpy(p[7..13], &cfg.peer_addr.bytes);
    p[13] = cfg.channel_map;
    p[14] = cfg.filter_policy;
    return encodeCommand(out, Opcode.le_set_advertising_parameters, &p);
}

pub fn encodeLeSetAdvertisingData(out: []u8, data: []const u8) BleError![]const u8 {
    if (data.len > types.max_adv_data) return error.InvalidLength;
    var p: [32]u8 = @splat(0);
    p[0] = @intCast(data.len);
    if (data.len > 0) @memcpy(p[1 .. 1 + data.len], data);
    return encodeCommand(out, Opcode.le_set_advertising_data, &p);
}

pub fn encodeLeSetScanResponseData(out: []u8, data: []const u8) BleError![]const u8 {
    if (data.len > types.max_adv_data) return error.InvalidLength;
    var p: [32]u8 = @splat(0);
    p[0] = @intCast(data.len);
    if (data.len > 0) @memcpy(p[1 .. 1 + data.len], data);
    return encodeCommand(out, Opcode.le_set_scan_response_data, &p);
}

pub fn encodeLeSetAdvertisingEnable(out: []u8, enable: bool) BleError![]const u8 {
    const p = [1]u8{@intFromBool(enable)};
    return encodeCommand(out, Opcode.le_set_advertising_enable, &p);
}

pub fn encodeLeSetScanParameters(out: []u8, cfg: ScanParams) BleError![]const u8 {
    if (cfg.interval < 0x0004 or cfg.interval > 0x4000) return error.InvalidParameter;
    if (cfg.window < 0x0004 or cfg.window > 0x4000 or cfg.window > cfg.interval) {
        return error.InvalidParameter;
    }
    var p: [7]u8 = undefined;
    p[0] = @intFromBool(cfg.active);
    types.writeU16Le(p[1..3], cfg.interval);
    types.writeU16Le(p[3..5], cfg.window);
    p[5] = @backingInt(cfg.own_addr_type);
    p[6] = cfg.filter_policy;
    return encodeCommand(out, Opcode.le_set_scan_parameters, &p);
}

pub fn encodeLeSetScanEnable(out: []u8, enable: bool, filter_duplicates: bool) BleError![]const u8 {
    const p = [2]u8{ @intFromBool(enable), @intFromBool(filter_duplicates) };
    return encodeCommand(out, Opcode.le_set_scan_enable, &p);
}

pub fn encodeLeCreateConnection(out: []u8, cfg: CreateConnParams) BleError![]const u8 {
    if (cfg.scan_interval < 0x0004 or cfg.scan_interval > 0x4000) return error.InvalidParameter;
    if (cfg.scan_window < 0x0004 or cfg.scan_window > cfg.scan_interval) return error.InvalidParameter;
    if (cfg.conn_interval_min < 0x0006 or cfg.conn_interval_max > 0x0C80 or
        cfg.conn_interval_min > cfg.conn_interval_max)
    {
        return error.InvalidParameter;
    }
    if (cfg.supervision_timeout < 0x000A or cfg.supervision_timeout > 0x0C80) {
        return error.InvalidParameter;
    }
    var p: [25]u8 = undefined;
    types.writeU16Le(p[0..2], cfg.scan_interval);
    types.writeU16Le(p[2..4], cfg.scan_window);
    p[4] = cfg.filter_policy;
    p[5] = @backingInt(cfg.peer_addr_type);
    @memcpy(p[6..12], &cfg.peer_addr.bytes);
    p[12] = @backingInt(cfg.own_addr_type);
    types.writeU16Le(p[13..15], cfg.conn_interval_min);
    types.writeU16Le(p[15..17], cfg.conn_interval_max);
    types.writeU16Le(p[17..19], cfg.max_latency);
    types.writeU16Le(p[19..21], cfg.supervision_timeout);
    types.writeU16Le(p[21..23], cfg.min_ce_len);
    types.writeU16Le(p[23..25], cfg.max_ce_len);
    return encodeCommand(out, Opcode.le_create_connection, &p);
}

pub fn encodeLeCreateConnectionCancel(out: []u8) BleError![]const u8 {
    return encodeCommand(out, Opcode.le_create_connection_cancel, &.{});
}

pub fn encodeLeConnectionUpdate(out: []u8, conn_handle: u12, cfg: ConnUpdateParams) BleError![]const u8 {
    if (cfg.conn_interval_min < 0x0006 or cfg.conn_interval_max > 0x0C80 or
        cfg.conn_interval_min > cfg.conn_interval_max)
    {
        return error.InvalidParameter;
    }
    if (cfg.max_latency > 0x01F3) return error.InvalidParameter;
    if (cfg.supervision_timeout < 0x000A or cfg.supervision_timeout > 0x0C80) {
        return error.InvalidParameter;
    }
    const lhs: u32 = @as(u32, cfg.supervision_timeout) * 4;
    const rhs: u32 = (@as(u32, 1) + cfg.max_latency) * @as(u32, cfg.conn_interval_max);
    if (lhs <= rhs) return error.InvalidParameter;

    var p: [14]u8 = undefined;
    types.writeU16Le(p[0..2], conn_handle);
    types.writeU16Le(p[2..4], cfg.conn_interval_min);
    types.writeU16Le(p[4..6], cfg.conn_interval_max);
    types.writeU16Le(p[6..8], cfg.max_latency);
    types.writeU16Le(p[8..10], cfg.supervision_timeout);
    types.writeU16Le(p[10..12], cfg.min_ce_len);
    types.writeU16Le(p[12..14], cfg.max_ce_len);
    return encodeCommand(out, Opcode.le_connection_update, &p);
}

pub fn encodeLeStartEncryption(
    out: []u8,
    conn_handle: u12,
    random_number: [8]u8,
    ediv: u16,
    ltk: [16]u8,
) BleError![]const u8 {
    var p: [28]u8 = undefined;
    types.writeU16Le(p[0..2], conn_handle);
    @memcpy(p[2..10], &random_number);
    types.writeU16Le(p[10..12], ediv);
    @memcpy(p[12..28], &ltk);
    return encodeCommand(out, Opcode.le_start_encryption, &p);
}

pub fn encodeLeLtkRequestReply(out: []u8, conn_handle: u12, ltk: [16]u8) BleError![]const u8 {
    var p: [18]u8 = undefined;
    types.writeU16Le(p[0..2], conn_handle);
    @memcpy(p[2..18], &ltk);
    return encodeCommand(out, Opcode.le_ltk_request_reply, &p);
}

pub fn encodeLeLtkRequestNegativeReply(out: []u8, conn_handle: u12) BleError![]const u8 {
    var p: [2]u8 = undefined;
    types.writeU16Le(p[0..2], conn_handle);
    return encodeCommand(out, Opcode.le_ltk_request_negative_reply, &p);
}

/// Encode an H4 ACL packet: `[0x02][handle_lo][handle_hi][len_lo][len_hi][payload...]`.
pub fn encodeAclH4(out: []u8, hdr: AclHeader, payload: []const u8) BleError![]const u8 {
    if (payload.len > types.max_hci_acl_payload or payload.len != hdr.data_len) {
        return error.InvalidLength;
    }
    const total = 5 + payload.len;
    if (out.len < total) return error.BufferTooSmall;
    out[0] = @backingInt(PacketType.acl);
    types.writeU16Le(out[1..3], hdr.packHandleWord());
    types.writeU16Le(out[3..5], hdr.data_len);
    if (payload.len > 0) {
        @memcpy(out[5..total], payload);
    }
    return out[0..total];
}

pub const DecodedAcl = struct {
    header: AclHeader,
    payload: []const u8,
};

pub const CompletedPacketsEntry = struct {
    handle: u12,
    count: u16,
};

pub const CompletedPacketsIter = struct {
    remaining: u8,
    raw: []const u8,
    offset: usize = 0,

    pub fn next(self: *CompletedPacketsIter) ?CompletedPacketsEntry {
        if (self.remaining == 0 or self.raw.len - self.offset < 4) return null;
        const h = types.readU16Le(self.raw[self.offset .. self.offset + 2]);
        const c = types.readU16Le(self.raw[self.offset + 2 .. self.offset + 4]);
        self.offset += 4;
        self.remaining -= 1;
        return .{ .handle = @truncate(h & 0x0FFF), .count = c };
    }
};

pub const AdvReport = struct {
    event_type: u8,
    addr_type: AddrType,
    addr: BdAddr,
    data: []const u8,
    rssi: i8,
};

/// Zero-allocation iterator over reports inside an LE Advertising Report event.
pub const AdvReportIter = struct {
    remaining: u8,
    raw: []const u8,
    offset: usize = 0,

    pub fn next(self: *AdvReportIter) BleError!?AdvReport {
        if (self.remaining == 0) return null;
        if (self.raw.len - self.offset < 9) return error.Truncated;
        const evt_type = self.raw[self.offset];
        const addr_type = try AddrType.fromByte(self.raw[self.offset + 1]);
        var addr = BdAddr{};
        @memcpy(&addr.bytes, self.raw[self.offset + 2 .. self.offset + 8]);
        const data_len: usize = self.raw[self.offset + 8];
        if (data_len > types.max_adv_data) return error.InvalidLength;
        if (data_len + 1 > self.raw.len - (self.offset + 9)) return error.Truncated;
        const rssi_idx = self.offset + 9 + data_len;
        const data = self.raw[self.offset + 9 .. rssi_idx];
        const rssi: i8 = @bitCast(self.raw[rssi_idx]);
        self.offset = rssi_idx + 1;
        self.remaining -= 1;
        return .{
            .event_type = evt_type,
            .addr_type = addr_type,
            .addr = addr,
            .data = data,
            .rssi = rssi,
        };
    }
};

pub const LeConnectionComplete = struct {
    status: u8,
    conn_handle: u12,
    role: Role,
    peer_addr_type: AddrType,
    peer_addr: BdAddr,
    conn_interval: u16,
    peripheral_latency: u16,
    supervision_timeout: u16,
    central_clock_accuracy: u8,
};

pub const Event = union(enum) {
    disconnection_complete: struct {
        status: u8,
        conn_handle: u12,
        reason: u8,
    },
    encryption_change: struct {
        status: u8,
        conn_handle: u12,
        enabled: u8,
    },
    command_complete: struct {
        num_hci_command_packets: u8,
        opcode: u16,
        return_params: []const u8,

        pub fn status(self: @This()) u8 {
            return if (self.return_params.len >= 1) self.return_params[0] else Status.invalid_hci_params;
        }
    },
    command_status: struct {
        status: u8,
        num_hci_command_packets: u8,
        opcode: u16,
    },
    hardware_error: struct {
        code: u8,
    },
    num_completed_packets: CompletedPacketsIter,
    encryption_key_refresh_complete: struct {
        status: u8,
        conn_handle: u12,
    },
    le_connection_complete: LeConnectionComplete,
    le_advertising_report: AdvReportIter,
    le_connection_update_complete: struct {
        status: u8,
        conn_handle: u12,
        conn_interval: u16,
        peripheral_latency: u16,
        supervision_timeout: u16,
    },
    le_ltk_request: struct {
        conn_handle: u12,
        random_number: [8]u8,
        ediv: u16,
    },
    unknown: struct {
        code: u8,
        params: []const u8,
    },
};

pub const H4Packet = union(enum) {
    command: struct {
        opcode: u16,
        params: []const u8,
    },
    acl: DecodedAcl,
    event: Event,
};

/// Decode a complete H4 packet (`[type][header][payload]`).
pub fn decodeH4(raw: []const u8) BleError!H4Packet {
    if (raw.len == 0) return error.Truncated;
    const pkt_type = try PacketType.fromByte(raw[0]);
    return switch (pkt_type) {
        .command => blk: {
            if (raw.len < 4) return error.Truncated;
            const plen: usize = raw[3];
            if (raw.len != 4 + plen) return error.InvalidLength;
            break :blk .{ .command = .{
                .opcode = types.readU16Le(raw[1..3]),
                .params = raw[4 .. 4 + plen],
            } };
        },
        .acl => .{ .acl = try decodeAclBody(raw[1..]) },
        .event => .{ .event = try decodeEventBody(raw[1..]) },
        .sync, .iso => error.NotSupported,
    };
}

/// Decode an HCI ACL packet body (without leading H4 indicator).
pub fn decodeAclBody(body: []const u8) BleError!DecodedAcl {
    const hdr = try AclHeader.unpack(body);
    if (body.len != 4 + @as(usize, hdr.data_len)) return error.InvalidLength;
    return .{
        .header = hdr,
        .payload = body[4..],
    };
}

/// Decode an HCI Event packet body (`[evt_code][param_len][params...]`, without H4 indicator).
pub fn decodeEventBody(body: []const u8) BleError!Event {
    if (body.len < 2) return error.Truncated;
    const code = body[0];
    const plen: usize = body[1];
    if (body.len != 2 + plen) return error.InvalidLength;
    const p = body[2 .. 2 + plen];

    return switch (code) {
        EventCode.disconnection_complete => blk: {
            if (p.len != 4) return error.InvalidLength;
            break :blk .{ .disconnection_complete = .{
                .status = p[0],
                .conn_handle = @truncate(types.readU16Le(p[1..3]) & 0x0FFF),
                .reason = p[3],
            } };
        },
        EventCode.encryption_change => blk: {
            if (p.len != 4) return error.InvalidLength;
            break :blk .{ .encryption_change = .{
                .status = p[0],
                .conn_handle = @truncate(types.readU16Le(p[1..3]) & 0x0FFF),
                .enabled = p[3],
            } };
        },
        EventCode.command_complete => blk: {
            if (p.len < 3) return error.InvalidLength;
            break :blk .{ .command_complete = .{
                .num_hci_command_packets = p[0],
                .opcode = types.readU16Le(p[1..3]),
                .return_params = p[3..],
            } };
        },
        EventCode.command_status => blk: {
            if (p.len != 4) return error.InvalidLength;
            break :blk .{ .command_status = .{
                .status = p[0],
                .num_hci_command_packets = p[1],
                .opcode = types.readU16Le(p[2..4]),
            } };
        },
        EventCode.hardware_error => blk: {
            if (p.len != 1) return error.InvalidLength;
            break :blk .{ .hardware_error = .{ .code = p[0] } };
        },
        EventCode.num_completed_packets => blk: {
            if (p.len < 1) return error.InvalidLength;
            const n: usize = p[0];
            if (p.len != 1 + n * 4) return error.InvalidLength;
            break :blk .{ .num_completed_packets = .{
                .remaining = p[0],
                .raw = p[1..],
            } };
        },
        EventCode.encryption_key_refresh_complete => blk: {
            if (p.len != 3) return error.InvalidLength;
            break :blk .{ .encryption_key_refresh_complete = .{
                .status = p[0],
                .conn_handle = @truncate(types.readU16Le(p[1..3]) & 0x0FFF),
            } };
        },
        EventCode.le_meta => decodeLeMetaEvent(p),
        else => .{ .unknown = .{ .code = code, .params = p } },
    };
}

fn decodeLeMetaEvent(p: []const u8) BleError!Event {
    if (p.len < 1) return error.Truncated;
    const sub = p[0];
    const sp = p[1..];
    return switch (sub) {
        LeSubevent.connection_complete => blk: {
            if (sp.len != 18) return error.InvalidLength;
            var addr = BdAddr{};
            @memcpy(&addr.bytes, sp[5..11]);
            break :blk .{ .le_connection_complete = .{
                .status = sp[0],
                .conn_handle = @truncate(types.readU16Le(sp[1..3]) & 0x0FFF),
                .role = try Role.fromByte(sp[3]),
                .peer_addr_type = try AddrType.fromByte(sp[4]),
                .peer_addr = addr,
                .conn_interval = types.readU16Le(sp[11..13]),
                .peripheral_latency = types.readU16Le(sp[13..15]),
                .supervision_timeout = types.readU16Le(sp[15..17]),
                .central_clock_accuracy = sp[17],
            } };
        },
        LeSubevent.enhanced_connection_complete => blk: {
            if (sp.len != 30) return error.InvalidLength;
            var addr = BdAddr{};
            @memcpy(&addr.bytes, sp[5..11]);
            break :blk .{ .le_connection_complete = .{
                .status = sp[0],
                .conn_handle = @truncate(types.readU16Le(sp[1..3]) & 0x0FFF),
                .role = try Role.fromByte(sp[3]),
                .peer_addr_type = try AddrType.fromByte(sp[4]),
                .peer_addr = addr,
                .conn_interval = types.readU16Le(sp[23..25]),
                .peripheral_latency = types.readU16Le(sp[25..27]),
                .supervision_timeout = types.readU16Le(sp[27..29]),
                .central_clock_accuracy = sp[29],
            } };
        },
        LeSubevent.advertising_report => blk: {
            if (sp.len < 1) return error.InvalidLength;
            var check = AdvReportIter{ .remaining = sp[0], .raw = sp[1..] };
            var count: u8 = 0;
            while (try check.next()) |_| {
                count += 1;
            }
            if (count != sp[0] or check.offset != sp[1..].len) return error.InvalidLength;
            break :blk .{ .le_advertising_report = .{
                .remaining = sp[0],
                .raw = sp[1..],
            } };
        },
        LeSubevent.connection_update_complete => blk: {
            if (sp.len != 9) return error.InvalidLength;
            break :blk .{ .le_connection_update_complete = .{
                .status = sp[0],
                .conn_handle = @truncate(types.readU16Le(sp[1..3]) & 0x0FFF),
                .conn_interval = types.readU16Le(sp[3..5]),
                .peripheral_latency = types.readU16Le(sp[5..7]),
                .supervision_timeout = types.readU16Le(sp[7..9]),
            } };
        },
        LeSubevent.ltk_request => blk: {
            if (sp.len != 12) return error.InvalidLength;
            var rand_num: [8]u8 = undefined;
            @memcpy(&rand_num, sp[2..10]);
            break :blk .{ .le_ltk_request = .{
                .conn_handle = @truncate(types.readU16Le(sp[0..2]) & 0x0FFF),
                .random_number = rand_num,
                .ediv = types.readU16Le(sp[10..12]),
            } };
        },
        else => .{ .unknown = .{ .code = EventCode.le_meta, .params = p } },
    };
}

const hci_flow = @import("hci_flow.zig");
pub const max_l2cap_frame = hci_flow.max_l2cap_frame;
pub const ReassemblySlot = hci_flow.ReassemblySlot;
pub const AclReassembler = hci_flow.AclReassembler;
pub const QueuedH4 = hci_flow.QueuedH4;
pub const ConnCredits = hci_flow.ConnCredits;
pub const FlowControl = hci_flow.FlowControl;

const testing = std.testing;

test "H4 command encode/decode round-trip" {
    var buf: [64]u8 = undefined;

    const reset_pkt = try encodeReset(&buf);
    try testing.expectEqualSlices(u8, &.{ 0x01, 0x03, 0x0C, 0x00 }, reset_pkt);
    const dec = try decodeH4(reset_pkt);
    try testing.expectEqual(Opcode.reset, dec.command.opcode);
    try testing.expectEqual(@as(usize, 0), dec.command.params.len);

    // LE_Set_Advertising_Data pads to 32-octet command payload per Core v5.4 Vol 4 Part E 7.8.7.
    const adv_pkt = try encodeLeSetAdvertisingData(&buf, &.{ 0x02, 0x01, 0x06 });
    try testing.expectEqual(@as(usize, 4 + 32), adv_pkt.len);
    const adv_dec = try decodeH4(adv_pkt);
    try testing.expectEqual(Opcode.le_set_advertising_data, adv_dec.command.opcode);
    try testing.expectEqual(@as(u8, 3), adv_dec.command.params[0]);
    try testing.expectEqualSlices(u8, &.{ 0x02, 0x01, 0x06 }, adv_dec.command.params[1..4]);
    try testing.expectEqual(@as(u8, 0), adv_dec.command.params[4]);

    // Invalid scan parameters (window > interval) rejected.
    try testing.expectError(error.InvalidParameter, encodeLeSetScanParameters(&buf, .{
        .interval = 0x0020,
        .window = 0x0040,
    }));
    // Oversized advertising data rejected.
    const too_long: [32]u8 = @splat(0xAA);
    try testing.expectError(error.InvalidLength, encodeLeSetAdvertisingData(&buf, &too_long));
}

test "HCI event decoding: Command Complete, LE Connection Complete, Adv Report, Num Completed" {
    // Command Complete for Read BD_ADDR (0x1009)
    const cc_raw = [_]u8{ 0x04, 0x0E, 0x0A, 0x01, 0x09, 0x10, 0x00, 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC };
    const cc_pkt = try decodeH4(&cc_raw);
    try testing.expectEqual(@as(u8, 1), cc_pkt.event.command_complete.num_hci_command_packets);
    try testing.expectEqual(Opcode.read_bd_addr, cc_pkt.event.command_complete.opcode);
    try testing.expectEqual(@as(u8, 0), cc_pkt.event.command_complete.status());
    try testing.expectEqualSlices(u8, &.{ 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC }, cc_pkt.event.command_complete.return_params[1..7]);

    // LE Connection Complete (exact bytes from test_app_c6_ble_nimble.c)
    const conn_evt = [_]u8{
        0x04, 0x3E, 19,   0x01, 0x00, 0x01, 0x00, 0x01, 0x00,
        0x8C, 0x04, 0x4D, 0x67, 0xCF, 0x2C, 0x18, 0x00, 0x00,
        0x00, 0xC8, 0x00, 0x00,
    };
    const conn_pkt = try decodeH4(&conn_evt);
    const lc = conn_pkt.event.le_connection_complete;
    try testing.expectEqual(@as(u8, 0), lc.status);
    try testing.expectEqual(@as(u12, 0x0001), lc.conn_handle);
    try testing.expectEqual(types.Role.peripheral, lc.role);
    try testing.expectEqualSlices(u8, &.{ 0x8C, 0x04, 0x4D, 0x67, 0xCF, 0x2C }, &lc.peer_addr.bytes);

    // LE Advertising Report with 2 reports
    const adv_evt = [_]u8{
        0x04, 0x3E, 25,   0x02, 0x02,
        // Report 1: 3 bytes AD, RSSI -50 (0xCE)
        0x00, 0x00, 1,    2,    3,
        4,    5,    6,    3,    0x02,
        0x01, 0x06, 0xCE,
        // Report 2: 0 bytes AD, RSSI -70 (0xBA)
        0x03, 0x01,
        9,    8,    7,    6,    5,
        4,    0,    0xBA,
    };
    const adv_pkt = try decodeH4(&adv_evt);
    var it = adv_pkt.event.le_advertising_report;
    const r1 = (try it.next()).?;
    try testing.expectEqual(@as(i8, -50), r1.rssi);
    try testing.expectEqualSlices(u8, &.{ 0x02, 0x01, 0x06 }, r1.data);
    const r2 = (try it.next()).?;
    try testing.expectEqual(@as(i8, -70), r2.rssi);
    try testing.expectEqual(types.AddrType.random, r2.addr_type);
    try testing.expectEqual(@as(?AdvReport, null), try it.next());

    // Number of Completed Packets
    const ncp_evt = [_]u8{ 0x04, 0x13, 0x05, 0x01, 0x01, 0x00, 0x03, 0x00 };
    const ncp_pkt = try decodeH4(&ncp_evt);
    var nit = ncp_pkt.event.num_completed_packets;
    const e1 = nit.next().?;
    try testing.expectEqual(@as(u12, 1), e1.handle);
    try testing.expectEqual(@as(u16, 3), e1.count);
    try testing.expectEqual(@as(?CompletedPacketsEntry, null), nit.next());
}

test "ACL fragmentation and bounded reassembly" {
    var flow = FlowControl{};
    flow.setLeBufferSize(10, 2); // tiny 10-byte ACL packets, 2 credits

    // Build a 28-byte L2CAP frame (4-byte header + 24-byte payload) -> 3 ACL fragments (10 + 10 + 8).
    var l2_frame: [28]u8 = undefined;
    types.writeU16Le(l2_frame[0..2], 24);
    types.writeU16Le(l2_frame[2..4], @import("l2cap.zig").Cid.att);
    for (4..28) |i| l2_frame[i] = @intCast(i);

    try flow.enqueueL2capFrame(0x0042, &l2_frame);
    try testing.expectEqual(@as(usize, 3), flow.acl_queue.len());

    const Capture = struct {
        pkts: [4]types.StaticBuf(64) = @splat(.{}),
        n: usize = 0,
        fn send(ctx: ?*anyopaque, raw: []const u8) types.BleError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            try self.pkts[self.n].set(raw);
            self.n += 1;
        }
    };
    var cap = Capture{};
    const tr = types.Transport{ .ctx = &cap, .send_h4 = Capture.send };

    // Only 2 credits available -> sends 2 fragments, 1 remains queued (backpressure).
    const s1 = try flow.pump(tr);
    try testing.expectEqual(@as(usize, 2), s1);
    try testing.expectEqual(@as(u16, 0), flow.le_acl_free_pkts);
    try testing.expectEqual(@as(usize, 1), flow.acl_queue.len());

    // Return 1 credit -> 3rd fragment flushes.
    flow.onNumCompletedPackets(0x0042, 1);
    try testing.expectEqual(@as(u16, 1), flow.le_acl_free_pkts);
    const s2 = try flow.pump(tr);
    try testing.expectEqual(@as(usize, 1), s2);
    try testing.expectEqual(@as(usize, 0), flow.acl_queue.len());

    // Reassemble all 3 fragments on the receiving side.
    var reasm = AclReassembler{};
    var out_frame: [max_l2cap_frame]u8 = undefined;

    const p0 = (try decodeH4(cap.pkts[0].slice())).acl;
    try testing.expectEqual(PbFlag.first_non_flush, p0.header.pb);
    try testing.expectEqual(@as(?[]const u8, null), try reasm.push(p0, &out_frame));

    const p1 = (try decodeH4(cap.pkts[1].slice())).acl;
    try testing.expectEqual(PbFlag.continuing, p1.header.pb);
    try testing.expectEqual(@as(?[]const u8, null), try reasm.push(p1, &out_frame));

    const p2 = (try decodeH4(cap.pkts[2].slice())).acl;
    try testing.expectEqual(PbFlag.continuing, p2.header.pb);
    const assembled = (try reasm.push(p2, &out_frame)).?;
    try testing.expectEqualSlices(u8, &l2_frame, assembled);

    // Disconnect reclaims outstanding credits cleanly.
    flow.onDisconnect(0x0042);
    try testing.expectEqual(@as(u16, 2), flow.le_acl_free_pkts);
}
