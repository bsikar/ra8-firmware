//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bluetooth Core v5.3/v5.4 Attribute Protocol (ATT) PDU encoder and decoder
//! (Vol 3 Part F). Zero heap allocation; zero-copy decoded views.

const std = @import("std");
const types = @import("types.zig");
const smp_crypto = @import("smp_crypto.zig");

const BleError = types.BleError;
const Uuid = types.Uuid;

/// ATT PDU Opcodes (Vol 3 Part F Section 3.4.8).
pub const Opcode = struct {
    pub const error_rsp: u8 = 0x01;
    pub const exchange_mtu_req: u8 = 0x02;
    pub const exchange_mtu_rsp: u8 = 0x03;
    pub const find_info_req: u8 = 0x04;
    pub const find_info_rsp: u8 = 0x05;
    pub const find_by_type_value_req: u8 = 0x06;
    pub const find_by_type_value_rsp: u8 = 0x07;
    pub const read_by_type_req: u8 = 0x08;
    pub const read_by_type_rsp: u8 = 0x09;
    pub const read_req: u8 = 0x0A;
    pub const read_rsp: u8 = 0x0B;
    pub const read_blob_req: u8 = 0x0C;
    pub const read_blob_rsp: u8 = 0x0D;
    pub const read_by_group_type_req: u8 = 0x10;
    pub const read_by_group_type_rsp: u8 = 0x11;
    pub const write_req: u8 = 0x12;
    pub const write_rsp: u8 = 0x13;
    pub const prepare_write_req: u8 = 0x16;
    pub const prepare_write_rsp: u8 = 0x17;
    pub const execute_write_req: u8 = 0x18;
    pub const execute_write_rsp: u8 = 0x19;
    pub const handle_value_ntf: u8 = 0x1B;
    pub const handle_value_ind: u8 = 0x1D;
    pub const handle_value_cfm: u8 = 0x1E;
    pub const write_cmd: u8 = 0x52;
    pub const signed_write_cmd: u8 = 0xD2;
};

/// ATT Error Codes (Vol 3 Part F Section 3.4.1.1).
pub const ErrorCode = enum(u8) {
    invalid_handle = 0x01,
    read_not_permitted = 0x02,
    write_not_permitted = 0x03,
    invalid_pdu = 0x04,
    insufficient_authentication = 0x05,
    request_not_supported = 0x06,
    invalid_offset = 0x07,
    insufficient_authorization = 0x08,
    prepare_queue_full = 0x09,
    attribute_not_found = 0x0A,
    attribute_not_long = 0x0B,
    insufficient_enc_key_size = 0x0C,
    invalid_attr_value_len = 0x0D,
    unlikely_error = 0x0E,
    insufficient_encryption = 0x0F,
    unsupported_group_type = 0x10,
    insufficient_resources = 0x11,
    _,
};

/// Decoded ATT PDU (zero-copy slices referencing input buffer).
pub const Pdu = union(enum) {
    error_rsp: struct {
        req_opcode: u8,
        handle: u16,
        err_code: ErrorCode,
    },
    exchange_mtu_req: struct {
        client_rx_mtu: u16,
    },
    exchange_mtu_rsp: struct {
        server_rx_mtu: u16,
    },
    find_info_req: struct {
        start_handle: u16,
        end_handle: u16,
    },
    find_info_rsp: struct {
        format: u8, // 1 = 16-bit UUIDs, 2 = 128-bit UUIDs
        data: []const u8,
    },
    find_by_type_value_req: struct {
        start_handle: u16,
        end_handle: u16,
        attr_type: u16,
        attr_value: []const u8,
    },
    find_by_type_value_rsp: struct {
        handles_info: []const u8, // repeated [found_handle: u16][group_end_handle: u16]
    },
    read_by_type_req: struct {
        start_handle: u16,
        end_handle: u16,
        attr_type: Uuid,
    },
    read_by_type_rsp: struct {
        entry_len: u8,
        data: []const u8,
    },
    read_req: struct {
        handle: u16,
    },
    read_rsp: struct {
        value: []const u8,
    },
    read_blob_req: struct {
        handle: u16,
        offset: u16,
    },
    read_blob_rsp: struct {
        part_value: []const u8,
    },
    read_by_group_type_req: struct {
        start_handle: u16,
        end_handle: u16,
        group_type: Uuid,
    },
    read_by_group_type_rsp: struct {
        entry_len: u8,
        data: []const u8,
    },
    write_req: struct {
        handle: u16,
        value: []const u8,
    },
    write_rsp: void,
    write_cmd: struct {
        handle: u16,
        value: []const u8,
    },
    signed_write_cmd: struct {
        handle: u16,
        value: []const u8,
        sign_counter: u32,
        mac: [8]u8,
    },
    prepare_write_req: struct {
        handle: u16,
        offset: u16,
        part_value: []const u8,
    },
    prepare_write_rsp: struct {
        handle: u16,
        offset: u16,
        part_value: []const u8,
    },
    execute_write_req: struct {
        flags: u8, // 0x00 cancel, 0x01 write
    },
    execute_write_rsp: void,
    handle_value_ntf: struct {
        handle: u16,
        value: []const u8,
    },
    handle_value_ind: struct {
        handle: u16,
        value: []const u8,
    },
    handle_value_cfm: void,
    unknown: struct {
        opcode: u8,
        payload: []const u8,
    },
};

/// Decode a raw ATT PDU (from L2CAP CID 0x0004 payload).
pub fn decode(raw: []const u8) BleError!Pdu {
    if (raw.len == 0) return error.Truncated;
    const op = raw[0];
    const p = raw[1..];
    return switch (op) {
        Opcode.error_rsp => blk: {
            if (p.len != 4) return error.InvalidLength;
            break :blk .{ .error_rsp = .{
                .req_opcode = p[0],
                .handle = types.readU16Le(p[1..3]),
                .err_code = @fromBackingInt(@intCast(p[3])),
            } };
        },
        Opcode.exchange_mtu_req => blk: {
            if (p.len != 2) return error.InvalidLength;
            break :blk .{ .exchange_mtu_req = .{ .client_rx_mtu = types.readU16Le(p[0..2]) } };
        },
        Opcode.exchange_mtu_rsp => blk: {
            if (p.len != 2) return error.InvalidLength;
            break :blk .{ .exchange_mtu_rsp = .{ .server_rx_mtu = types.readU16Le(p[0..2]) } };
        },
        Opcode.find_info_req => blk: {
            if (p.len != 4) return error.InvalidLength;
            break :blk .{ .find_info_req = .{
                .start_handle = types.readU16Le(p[0..2]),
                .end_handle = types.readU16Le(p[2..4]),
            } };
        },
        Opcode.find_info_rsp => blk: {
            if (p.len < 2) return error.InvalidLength;
            const fmt = p[0];
            const item_sz: usize = switch (fmt) {
                1 => 4, // handle(2) + uuid16(2)
                2 => 18, // handle(2) + uuid128(16)
                else => return error.InvalidPdu,
            };
            const data = p[1..];
            if (data.len == 0 or (data.len % item_sz) != 0) return error.InvalidLength;
            break :blk .{ .find_info_rsp = .{ .format = fmt, .data = data } };
        },
        Opcode.find_by_type_value_req => blk: {
            if (p.len < 6) return error.InvalidLength;
            break :blk .{ .find_by_type_value_req = .{
                .start_handle = types.readU16Le(p[0..2]),
                .end_handle = types.readU16Le(p[2..4]),
                .attr_type = types.readU16Le(p[4..6]),
                .attr_value = p[6..],
            } };
        },
        Opcode.find_by_type_value_rsp => blk: {
            if (p.len < 4 or (p.len % 4) != 0) return error.InvalidLength;
            break :blk .{ .find_by_type_value_rsp = .{ .handles_info = p } };
        },
        Opcode.read_by_type_req => blk: {
            if (p.len != 6 and p.len != 20) return error.InvalidLength;
            break :blk .{ .read_by_type_req = .{
                .start_handle = types.readU16Le(p[0..2]),
                .end_handle = types.readU16Le(p[2..4]),
                .attr_type = try Uuid.decode(p[4..]),
            } };
        },
        Opcode.read_by_type_rsp => blk: {
            if (p.len < 3) return error.InvalidLength;
            const elen: usize = p[0];
            const data = p[1..];
            if (elen < 2 or data.len == 0 or (data.len % elen) != 0) return error.InvalidLength;
            break :blk .{ .read_by_type_rsp = .{ .entry_len = p[0], .data = data } };
        },
        Opcode.read_req => blk: {
            if (p.len != 2) return error.InvalidLength;
            break :blk .{ .read_req = .{ .handle = types.readU16Le(p[0..2]) } };
        },
        Opcode.read_rsp => .{ .read_rsp = .{ .value = p } },
        Opcode.read_blob_req => blk: {
            if (p.len != 4) return error.InvalidLength;
            break :blk .{ .read_blob_req = .{
                .handle = types.readU16Le(p[0..2]),
                .offset = types.readU16Le(p[2..4]),
            } };
        },
        Opcode.read_blob_rsp => .{ .read_blob_rsp = .{ .part_value = p } },
        Opcode.read_by_group_type_req => blk: {
            if (p.len != 6 and p.len != 20) return error.InvalidLength;
            break :blk .{ .read_by_group_type_req = .{
                .start_handle = types.readU16Le(p[0..2]),
                .end_handle = types.readU16Le(p[2..4]),
                .group_type = try Uuid.decode(p[4..]),
            } };
        },
        Opcode.read_by_group_type_rsp => blk: {
            if (p.len < 5) return error.InvalidLength;
            const elen: usize = p[0];
            const data = p[1..];
            if (elen < 4 or data.len == 0 or (data.len % elen) != 0) return error.InvalidLength;
            break :blk .{ .read_by_group_type_rsp = .{ .entry_len = p[0], .data = data } };
        },
        Opcode.write_req => blk: {
            if (p.len < 2) return error.InvalidLength;
            break :blk .{ .write_req = .{
                .handle = types.readU16Le(p[0..2]),
                .value = p[2..],
            } };
        },
        Opcode.write_rsp => blk: {
            if (p.len != 0) return error.InvalidLength;
            break :blk .write_rsp;
        },
        Opcode.write_cmd => blk: {
            if (p.len < 2) return error.InvalidLength;
            break :blk .{ .write_cmd = .{
                .handle = types.readU16Le(p[0..2]),
                .value = p[2..],
            } };
        },
        Opcode.signed_write_cmd => blk: {
            // handle(2) + value(0..) + sign_counter(4) + mac(8)
            if (p.len < 14) return error.InvalidLength;
            const val_end = p.len - 12;
            break :blk .{ .signed_write_cmd = .{
                .handle = types.readU16Le(p[0..2]),
                .value = p[2..val_end],
                .sign_counter = types.readU32Le(p[val_end .. val_end + 4]),
                .mac = p[val_end + 4 ..][0..8].*,
            } };
        },
        Opcode.prepare_write_req => blk: {
            if (p.len < 4) return error.InvalidLength;
            break :blk .{ .prepare_write_req = .{
                .handle = types.readU16Le(p[0..2]),
                .offset = types.readU16Le(p[2..4]),
                .part_value = p[4..],
            } };
        },
        Opcode.prepare_write_rsp => blk: {
            if (p.len < 4) return error.InvalidLength;
            break :blk .{ .prepare_write_rsp = .{
                .handle = types.readU16Le(p[0..2]),
                .offset = types.readU16Le(p[2..4]),
                .part_value = p[4..],
            } };
        },
        Opcode.execute_write_req => blk: {
            if (p.len != 1 or p[0] > 1) return error.InvalidPdu;
            break :blk .{ .execute_write_req = .{ .flags = p[0] } };
        },
        Opcode.execute_write_rsp => blk: {
            if (p.len != 0) return error.InvalidLength;
            break :blk .execute_write_rsp;
        },
        Opcode.handle_value_ntf => blk: {
            if (p.len < 2) return error.InvalidLength;
            break :blk .{ .handle_value_ntf = .{
                .handle = types.readU16Le(p[0..2]),
                .value = p[2..],
            } };
        },
        Opcode.handle_value_ind => blk: {
            if (p.len < 2) return error.InvalidLength;
            break :blk .{ .handle_value_ind = .{
                .handle = types.readU16Le(p[0..2]),
                .value = p[2..],
            } };
        },
        Opcode.handle_value_cfm => blk: {
            if (p.len != 0) return error.InvalidLength;
            break :blk .handle_value_cfm;
        },
        else => .{ .unknown = .{ .opcode = op, .payload = p } },
    };
}

/// Encode an ATT PDU into `out`, respecting `mtu`.
pub fn encode(out: []u8, pdu: Pdu, mtu: u16) BleError![]const u8 {
    const cap = @min(out.len, @as(usize, mtu));
    switch (pdu) {
        .error_rsp => |e| {
            if (cap < 5) return error.BufferTooSmall;
            out[0] = Opcode.error_rsp;
            out[1] = e.req_opcode;
            types.writeU16Le(out[2..4], e.handle);
            out[4] = @backingInt(e.err_code);
            return out[0..5];
        },
        .exchange_mtu_req => |m| {
            if (cap < 3) return error.BufferTooSmall;
            out[0] = Opcode.exchange_mtu_req;
            types.writeU16Le(out[1..3], m.client_rx_mtu);
            return out[0..3];
        },
        .exchange_mtu_rsp => |m| {
            if (cap < 3) return error.BufferTooSmall;
            out[0] = Opcode.exchange_mtu_rsp;
            types.writeU16Le(out[1..3], m.server_rx_mtu);
            return out[0..3];
        },
        .find_info_req => |r| {
            if (cap < 5) return error.BufferTooSmall;
            out[0] = Opcode.find_info_req;
            types.writeU16Le(out[1..3], r.start_handle);
            types.writeU16Le(out[3..5], r.end_handle);
            return out[0..5];
        },
        .find_info_rsp => |r| {
            if (cap < 2 or r.data.len > cap - 2) return error.BufferTooSmall;
            const total = 2 + r.data.len;
            out[0] = Opcode.find_info_rsp;
            out[1] = r.format;
            @memcpy(out[2..total], r.data);
            return out[0..total];
        },
        .find_by_type_value_req => |r| {
            if (cap < 7 or r.attr_value.len > cap - 7) return error.BufferTooSmall;
            const total = 7 + r.attr_value.len;
            out[0] = Opcode.find_by_type_value_req;
            types.writeU16Le(out[1..3], r.start_handle);
            types.writeU16Le(out[3..5], r.end_handle);
            types.writeU16Le(out[5..7], r.attr_type);
            @memcpy(out[7..total], r.attr_value);
            return out[0..total];
        },
        .find_by_type_value_rsp => |r| {
            if (cap < 1 or r.handles_info.len > cap - 1) return error.BufferTooSmall;
            const total = 1 + r.handles_info.len;
            out[0] = Opcode.find_by_type_value_rsp;
            @memcpy(out[1..total], r.handles_info);
            return out[0..total];
        },
        .read_by_type_req => |r| {
            const ulen = r.attr_type.wireLen();
            const total = 5 + ulen;
            if (cap < total) return error.BufferTooSmall;
            out[0] = Opcode.read_by_type_req;
            types.writeU16Le(out[1..3], r.start_handle);
            types.writeU16Le(out[3..5], r.end_handle);
            _ = try r.attr_type.encode(out[5..total]);
            return out[0..total];
        },
        .read_by_type_rsp => |r| {
            if (cap < 2 or r.data.len > cap - 2) return error.BufferTooSmall;
            const total = 2 + r.data.len;
            out[0] = Opcode.read_by_type_rsp;
            out[1] = r.entry_len;
            @memcpy(out[2..total], r.data);
            return out[0..total];
        },
        .read_req => |r| {
            if (cap < 3) return error.BufferTooSmall;
            out[0] = Opcode.read_req;
            types.writeU16Le(out[1..3], r.handle);
            return out[0..3];
        },
        .read_rsp => |r| {
            if (cap < 1 or r.value.len > cap - 1) return error.BufferTooSmall;
            const total = 1 + r.value.len;
            out[0] = Opcode.read_rsp;
            @memcpy(out[1..total], r.value);
            return out[0..total];
        },
        .read_blob_req => |r| {
            if (cap < 5) return error.BufferTooSmall;
            out[0] = Opcode.read_blob_req;
            types.writeU16Le(out[1..3], r.handle);
            types.writeU16Le(out[3..5], r.offset);
            return out[0..5];
        },
        .read_blob_rsp => |r| {
            if (cap < 1 or r.part_value.len > cap - 1) return error.BufferTooSmall;
            const total = 1 + r.part_value.len;
            out[0] = Opcode.read_blob_rsp;
            @memcpy(out[1..total], r.part_value);
            return out[0..total];
        },
        .read_by_group_type_req => |r| {
            const ulen = r.group_type.wireLen();
            const total = 5 + ulen;
            if (cap < total) return error.BufferTooSmall;
            out[0] = Opcode.read_by_group_type_req;
            types.writeU16Le(out[1..3], r.start_handle);
            types.writeU16Le(out[3..5], r.end_handle);
            _ = try r.group_type.encode(out[5..total]);
            return out[0..total];
        },
        .read_by_group_type_rsp => |r| {
            if (cap < 2 or r.data.len > cap - 2) return error.BufferTooSmall;
            const total = 2 + r.data.len;
            out[0] = Opcode.read_by_group_type_rsp;
            out[1] = r.entry_len;
            @memcpy(out[2..total], r.data);
            return out[0..total];
        },
        .write_req => |w| {
            if (cap < 3 or w.value.len > cap - 3) return error.BufferTooSmall;
            const total = 3 + w.value.len;
            out[0] = Opcode.write_req;
            types.writeU16Le(out[1..3], w.handle);
            @memcpy(out[3..total], w.value);
            return out[0..total];
        },
        .write_rsp => {
            if (cap < 1) return error.BufferTooSmall;
            out[0] = Opcode.write_rsp;
            return out[0..1];
        },
        .write_cmd => |w| {
            if (cap < 3 or w.value.len > cap - 3) return error.BufferTooSmall;
            const total = 3 + w.value.len;
            out[0] = Opcode.write_cmd;
            types.writeU16Le(out[1..3], w.handle);
            @memcpy(out[3..total], w.value);
            return out[0..total];
        },
        .signed_write_cmd => |w| {
            if (cap < 15 or w.value.len > cap - 15) return error.BufferTooSmall;
            const total = 15 + w.value.len;
            out[0] = Opcode.signed_write_cmd;
            types.writeU16Le(out[1..3], w.handle);
            const val_end = 3 + w.value.len;
            if (w.value.len > 0) @memcpy(out[3..val_end], w.value);
            types.writeU32Le(out[val_end .. val_end + 4], w.sign_counter);
            @memcpy(out[val_end + 4 .. total], &w.mac);
            return out[0..total];
        },
        .prepare_write_req => |w| {
            if (cap < 5 or w.part_value.len > cap - 5) return error.BufferTooSmall;
            const total = 5 + w.part_value.len;
            out[0] = Opcode.prepare_write_req;
            types.writeU16Le(out[1..3], w.handle);
            types.writeU16Le(out[3..5], w.offset);
            @memcpy(out[5..total], w.part_value);
            return out[0..total];
        },
        .prepare_write_rsp => |w| {
            if (cap < 5 or w.part_value.len > cap - 5) return error.BufferTooSmall;
            const total = 5 + w.part_value.len;
            out[0] = Opcode.prepare_write_rsp;
            types.writeU16Le(out[1..3], w.handle);
            types.writeU16Le(out[3..5], w.offset);
            @memcpy(out[5..total], w.part_value);
            return out[0..total];
        },
        .execute_write_req => |w| {
            if (cap < 2) return error.BufferTooSmall;
            out[0] = Opcode.execute_write_req;
            out[1] = w.flags;
            return out[0..2];
        },
        .execute_write_rsp => {
            if (cap < 1) return error.BufferTooSmall;
            out[0] = Opcode.execute_write_rsp;
            return out[0..1];
        },
        .handle_value_ntf => |n| {
            if (cap < 3 or n.value.len > cap - 3) return error.BufferTooSmall;
            const total = 3 + n.value.len;
            out[0] = Opcode.handle_value_ntf;
            types.writeU16Le(out[1..3], n.handle);
            @memcpy(out[3..total], n.value);
            return out[0..total];
        },
        .handle_value_ind => |n| {
            if (cap < 3 or n.value.len > cap - 3) return error.BufferTooSmall;
            const total = 3 + n.value.len;
            out[0] = Opcode.handle_value_ind;
            types.writeU16Le(out[1..3], n.handle);
            @memcpy(out[3..total], n.value);
            return out[0..total];
        },
        .handle_value_cfm => {
            if (cap < 1) return error.BufferTooSmall;
            out[0] = Opcode.handle_value_cfm;
            return out[0..1];
        },
        .unknown => return error.InvalidOpcode,
    }
}

pub fn encodeError(out: []u8, req_opcode: u8, handle: u16, code: ErrorCode) BleError![]const u8 {
    return encode(out, .{ .error_rsp = .{
        .req_opcode = req_opcode,
        .handle = handle,
        .err_code = code,
    } }, types.default_att_mtu);
}

/// Encode and authenticate an `ATT_SIGNED_WRITE_CMD` (0xD2) using `csrk_le`
/// and `sign_counter` per Core v5.4 Vol 3 Part F 3.4.5.4 & Part H 2.4.5.
pub fn encodeSignedWriteCmd(
    out: []u8,
    handle: u16,
    value: []const u8,
    csrk_le: [16]u8,
    sign_counter: u32,
    mtu: u16,
) BleError![]const u8 {
    const cap = @min(out.len, @as(usize, mtu));
    if (cap < 15 or value.len > cap - 15) return error.BufferTooSmall;
    const total = 15 + value.len;
    out[0] = Opcode.signed_write_cmd;
    types.writeU16Le(out[1..3], handle);
    const val_end = 3 + value.len;
    if (value.len > 0) @memcpy(out[3..val_end], value);
    const mac = try smp_crypto.computeAttSignatureMac(csrk_le, out[0..val_end], sign_counter);
    types.writeU32Le(out[val_end .. val_end + 4], sign_counter);
    @memcpy(out[val_end + 4 .. total], &mac);
    return out[0..total];
}

/// Verify the 8-byte authentication signature on a raw `ATT_SIGNED_WRITE_CMD`.
pub fn verifySignedWriteRaw(raw_pdu: []const u8, csrk_le: [16]u8) BleError!bool {
    if (raw_pdu.len < 15 or raw_pdu[0] != Opcode.signed_write_cmd) return error.InvalidPdu;
    const prefix_end = raw_pdu.len - 12;
    const sign_counter = types.readU32Le(raw_pdu[prefix_end .. prefix_end + 4]);
    const mac = raw_pdu[prefix_end + 4 ..][0..8].*;
    return smp_crypto.verifyAttSignatureMac(csrk_le, raw_pdu[0..prefix_end], sign_counter, mac);
}

const testing = std.testing;

test "ATT signed_write_cmd encode/decode/verify round-trip and tamper rejection" {
    const csrk = [16]u8{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0, 0x01 };
    var buf: [64]u8 = undefined;
    const raw = try encodeSignedWriteCmd(&buf, 0x0015, "hello", csrk, 7, 64);
    try testing.expectEqual(@as(usize, 20), raw.len);
    const dec = (try decode(raw)).signed_write_cmd;
    try testing.expectEqual(@as(u16, 0x0015), dec.handle);
    try testing.expectEqualSlices(u8, "hello", dec.value);
    try testing.expectEqual(@as(u32, 7), dec.sign_counter);
    try testing.expect(try verifySignedWriteRaw(raw, csrk));

    // Mutate payload byte -> verification fails.
    buf[4] ^= 0x01;
    try testing.expect(!(try verifySignedWriteRaw(buf[0..raw.len], csrk)));

    // Short MTU / buffer rejected cleanly before arithmetic.
    try testing.expectError(error.BufferTooSmall, encodeSignedWriteCmd(buf[0..10], 1, &.{}, csrk, 0, 10));
    try testing.expectError(error.BufferTooSmall, encode(buf[0..2], .{ .write_req = .{ .handle = 1, .value = &.{1} } }, 2));
}
