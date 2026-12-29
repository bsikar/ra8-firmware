//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Stateless GATT Client PDU builders/parsers plus full zero-heap multi-step
//! GATT Client Discovery state machine (Primary Services -> Characteristics ->
//! Descriptors / CCCDs across 16-bit & 128-bit UUIDs and MTU pagination).

const std = @import("std");
const types = @import("types.zig");
const att = @import("att.zig");
const gatt = @import("gatt.zig");

const BleError = types.BleError;
const Uuid = types.Uuid;

/// Discovered GATT Primary Service entry (parsed from `Read By Group Type Rsp`).
pub const DiscoveredService = struct {
    start_handle: u16 = 0,
    end_handle: u16 = 0,
    uuid: Uuid = Uuid.from16(0),
};

/// Discovered GATT Characteristic entry (parsed from `Read By Type Rsp`).
pub const DiscoveredChar = struct {
    decl_handle: u16 = 0,
    properties: u8 = 0,
    value_handle: u16 = 0,
    uuid: Uuid = Uuid.from16(0),
};

/// Discovered GATT Descriptor entry (parsed from `Find Information Rsp`).
pub const DiscoveredDescriptor = struct {
    handle: u16 = 0,
    uuid: Uuid = Uuid.from16(0),
};

/// Discovered service-by-UUID handle range (`Find By Type Value Rsp`).
pub const HandleRange = struct {
    start_handle: u16,
    end_handle: u16,
};

/// Stateless zero-heap GATT Client PDU builders & response parsers.
pub const Client = struct {
    pub fn buildExchangeMtu(out: []u8, rx_mtu: u16) BleError![]const u8 {
        if (rx_mtu < types.default_att_mtu) return error.InvalidMtu;
        return att.encode(out, .{ .exchange_mtu_req = .{ .client_rx_mtu = rx_mtu } }, types.default_att_mtu);
    }

    pub fn buildDiscoverPrimaryServices(out: []u8, start_handle: u16, end_handle: u16, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .read_by_group_type_req = .{
            .start_handle = start_handle,
            .end_handle = end_handle,
            .group_type = Uuid.from16(gatt.Uuid16.primary_service),
        } }, mtu);
    }

    pub fn buildFindServiceByUuid(out: []u8, start_handle: u16, end_handle: u16, service_uuid: Uuid, mtu: u16) BleError![]const u8 {
        var ubuf: [16]u8 = undefined;
        const ulen = try service_uuid.encode(&ubuf);
        return att.encode(out, .{ .find_by_type_value_req = .{
            .start_handle = start_handle,
            .end_handle = end_handle,
            .attr_type = gatt.Uuid16.primary_service,
            .attr_value = ubuf[0..ulen],
        } }, mtu);
    }

    pub fn buildDiscoverCharacteristics(out: []u8, start_handle: u16, end_handle: u16, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .read_by_type_req = .{
            .start_handle = start_handle,
            .end_handle = end_handle,
            .attr_type = Uuid.from16(gatt.Uuid16.characteristic_decl),
        } }, mtu);
    }

    pub fn buildDiscoverDescriptors(out: []u8, start_handle: u16, end_handle: u16, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .find_info_req = .{
            .start_handle = start_handle,
            .end_handle = end_handle,
        } }, mtu);
    }

    pub fn buildRead(out: []u8, handle: u16, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .read_req = .{ .handle = handle } }, mtu);
    }

    pub fn buildReadBlob(out: []u8, handle: u16, offset: u16, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .read_blob_req = .{ .handle = handle, .offset = offset } }, mtu);
    }

    pub fn buildWrite(out: []u8, handle: u16, value: []const u8, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .write_req = .{ .handle = handle, .value = value } }, mtu);
    }

    pub fn buildWriteCmd(out: []u8, handle: u16, value: []const u8, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .write_cmd = .{ .handle = handle, .value = value } }, mtu);
    }

    pub fn buildSignedWriteCmd(
        out: []u8,
        handle: u16,
        value: []const u8,
        csrk_le: [16]u8,
        sign_counter: u32,
        mtu: u16,
    ) BleError![]const u8 {
        return att.encodeSignedWriteCmd(out, handle, value, csrk_le, sign_counter, mtu);
    }

    pub fn buildPrepareWrite(out: []u8, handle: u16, offset: u16, part_value: []const u8, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .prepare_write_req = .{
            .handle = handle,
            .offset = offset,
            .part_value = part_value,
        } }, mtu);
    }

    pub fn buildExecuteWrite(out: []u8, commit: bool, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .execute_write_req = .{ .flags = if (commit) 0x01 else 0x00 } }, mtu);
    }

    pub fn buildConfirmation(out: []u8) BleError![]const u8 {
        return att.encode(out, .handle_value_cfm, types.default_att_mtu);
    }

    /// Parse entries from `Read By Group Type Response` into `out_services`.
    pub fn parsePrimaryServices(entry_len: u8, data: []const u8, out_services: []DiscoveredService) BleError!usize {
        if (entry_len != 6 and entry_len != 20) return error.InvalidLength;
        if ((data.len % entry_len) != 0) return error.InvalidLength;
        var n: usize = 0;
        var pos: usize = 0;
        while (pos + entry_len <= data.len and n < out_services.len) : (pos += entry_len) {
            out_services[n] = .{
                .start_handle = types.readU16Le(data[pos .. pos + 2]),
                .end_handle = types.readU16Le(data[pos + 2 .. pos + 4]),
                .uuid = try Uuid.decode(data[pos + 4 .. pos + entry_len]),
            };
            n += 1;
        }
        return n;
    }

    /// Parse handle ranges from `Find By Type Value Response`.
    pub fn parseHandleRanges(handles_info: []const u8, out_ranges: []HandleRange) BleError!usize {
        if ((handles_info.len % 4) != 0) return error.InvalidLength;
        var n: usize = 0;
        var pos: usize = 0;
        while (pos + 4 <= handles_info.len and n < out_ranges.len) : (pos += 4) {
            out_ranges[n] = .{
                .start_handle = types.readU16Le(handles_info[pos .. pos + 2]),
                .end_handle = types.readU16Le(handles_info[pos + 2 .. pos + 4]),
            };
            n += 1;
        }
        return n;
    }

    /// Parse entries from `Read By Type Response` (0x2803) into `out_chars`.
    pub fn parseCharacteristics(entry_len: u8, data: []const u8, out_chars: []DiscoveredChar) BleError!usize {
        if (entry_len != 7 and entry_len != 21) return error.InvalidLength;
        if ((data.len % entry_len) != 0) return error.InvalidLength;
        var n: usize = 0;
        var pos: usize = 0;
        while (pos + entry_len <= data.len and n < out_chars.len) : (pos += entry_len) {
            out_chars[n] = .{
                .decl_handle = types.readU16Le(data[pos .. pos + 2]),
                .properties = data[pos + 2],
                .value_handle = types.readU16Le(data[pos + 3 .. pos + 5]),
                .uuid = try Uuid.decode(data[pos + 5 .. pos + entry_len]),
            };
            n += 1;
        }
        return n;
    }

    /// Parse entries from `Find Information Response` into `out_descs`.
    pub fn parseDescriptors(format: u8, data: []const u8, out_descs: []DiscoveredDescriptor) BleError!usize {
        const item_len: usize = switch (format) {
            1 => 4,
            2 => 18,
            else => return error.InvalidPdu,
        };
        if ((data.len % item_len) != 0) return error.InvalidLength;
        var n: usize = 0;
        var pos: usize = 0;
        while (pos + item_len <= data.len and n < out_descs.len) : (pos += item_len) {
            out_descs[n] = .{
                .handle = types.readU16Le(data[pos .. pos + 2]),
                .uuid = try Uuid.decode(data[pos + 2 .. pos + item_len]),
            };
            n += 1;
        }
        return n;
    }
};

pub const max_discovered_services: usize = 12;
pub const max_discovered_chars: usize = 32;
pub const max_discovered_descs: usize = 32;

pub const DiscoveredCharEntry = struct {
    service_idx: u8 = 0,
    decl_handle: u16 = 0,
    properties: u8 = 0,
    value_handle: u16 = 0,
    end_handle: u16 = 0,
    cccd_handle: ?u16 = null,
    uuid: Uuid = Uuid.from16(0),
};

pub const DiscoveredDescEntry = struct {
    char_idx: u8 = 0,
    handle: u16 = 0,
    uuid: Uuid = Uuid.from16(0),
};

pub const DiscoveryPhase = enum(u8) {
    idle = 0,
    discovering_services,
    discovering_characteristics,
    discovering_descriptors,
    complete,
    failed,
};

/// Full zero-heap GATT Client Discovery state machine automating:
///   1. Primary Service Discovery (`0x2800`) across 16-bit & 128-bit UUIDs
///   2. Characteristic Discovery (`0x2803`) per discovered service
///   3. Descriptor Discovery (`Find Information`) per characteristic, linking CCCDs (`0x2902`).
pub const DiscoveryClient = struct {
    phase: DiscoveryPhase = .idle,
    conn_handle: u12 = 0,

    services: [max_discovered_services]DiscoveredService = @splat(.{}),
    service_count: usize = 0,

    chars: [max_discovered_chars]DiscoveredCharEntry = @splat(.{}),
    char_count: usize = 0,

    descs: [max_discovered_descs]DiscoveredDescEntry = @splat(.{}),
    desc_count: usize = 0,

    cur_svc_idx: usize = 0,
    cur_char_idx: usize = 0,
    next_start_handle: u16 = 0x0001,

    pub fn reset(self: *DiscoveryClient) void {
        self.* = .{};
    }

    pub fn isComplete(self: *const DiscoveryClient) bool {
        return self.phase == .complete;
    }

    pub fn serviceSlice(self: *const DiscoveryClient) []const DiscoveredService {
        return self.services[0..self.service_count];
    }

    pub fn charSlice(self: *const DiscoveryClient) []const DiscoveredCharEntry {
        return self.chars[0..self.char_count];
    }

    pub fn descSlice(self: *const DiscoveryClient) []const DiscoveredDescEntry {
        return self.descs[0..self.desc_count];
    }

    /// Begin full GATT discovery on `conn_handle`; returns the initial ATT request PDU.
    pub fn start(self: *DiscoveryClient, conn_handle: u12, mtu: u16, out_buf: []u8) BleError![]const u8 {
        self.reset();
        self.conn_handle = conn_handle;
        self.phase = .discovering_services;
        self.next_start_handle = 0x0001;
        return Client.buildDiscoverPrimaryServices(out_buf, 0x0001, 0xFFFF, mtu);
    }

    /// Feed an inbound ATT response PDU; returns the next ATT request PDU to
    /// transmit, or `null` when discovery reaches `.complete` or `.failed`.
    pub fn onAttPdu(self: *DiscoveryClient, pdu: att.Pdu, mtu: u16, out_buf: []u8) BleError!?[]const u8 {
        switch (self.phase) {
            .discovering_services => switch (pdu) {
                .read_by_group_type_rsp => |r| {
                    if (r.entry_len != 6 and r.entry_len != 20) return error.InvalidLength;
                    if ((r.data.len % r.entry_len) != 0) return error.InvalidLength;
                    var n: usize = 0;
                    var last_end: u16 = 0;
                    var pos: usize = 0;
                    while (pos + r.entry_len <= r.data.len) : (pos += r.entry_len) {
                        const s = DiscoveredService{
                            .start_handle = types.readU16Le(r.data[pos .. pos + 2]),
                            .end_handle = types.readU16Le(r.data[pos + 2 .. pos + 4]),
                            .uuid = try Uuid.decode(r.data[pos + 4 .. pos + r.entry_len]),
                        };
                        if (s.start_handle == 0 or s.end_handle < s.start_handle or s.start_handle < self.next_start_handle or (last_end != 0 and s.start_handle <= last_end)) {
                            self.phase = .failed;
                            return null;
                        }
                        if (self.service_count < max_discovered_services) {
                            self.services[self.service_count] = s;
                            self.service_count += 1;
                        }
                        last_end = s.end_handle;
                        n += 1;
                    }
                    if (n == 0 or last_end == 0xFFFF) {
                        return self.beginCharDiscovery(mtu, out_buf);
                    }
                    self.next_start_handle = last_end + 1;
                    return try Client.buildDiscoverPrimaryServices(out_buf, self.next_start_handle, 0xFFFF, mtu);
                },
                .error_rsp => |e| {
                    if (e.req_opcode == att.Opcode.read_by_group_type_req and e.err_code == .attribute_not_found) {
                        return self.beginCharDiscovery(mtu, out_buf);
                    }
                    self.phase = .failed;
                    return null;
                },
                else => return null,
            },

            .discovering_characteristics => switch (pdu) {
                .read_by_type_rsp => |r| {
                    if (r.entry_len != 7 and r.entry_len != 21) return error.InvalidLength;
                    if ((r.data.len % r.entry_len) != 0) return error.InvalidLength;
                    const svc = self.services[self.cur_svc_idx];
                    var n: usize = 0;
                    var last_h: u16 = 0;
                    var pos: usize = 0;
                    while (pos + r.entry_len <= r.data.len) : (pos += r.entry_len) {
                        const decl_handle = types.readU16Le(r.data[pos .. pos + 2]);
                        const properties = r.data[pos + 2];
                        const value_handle = types.readU16Le(r.data[pos + 3 .. pos + 5]);
                        const uuid = try Uuid.decode(r.data[pos + 5 .. pos + r.entry_len]);
                        if (decl_handle == 0 or decl_handle < self.next_start_handle or decl_handle > svc.end_handle or
                            value_handle <= decl_handle or value_handle > svc.end_handle or
                            (last_h != 0 and decl_handle <= last_h))
                        {
                            self.phase = .failed;
                            return null;
                        }
                        if (self.char_count < max_discovered_chars) {
                            self.chars[self.char_count] = .{
                                .service_idx = @intCast(self.cur_svc_idx),
                                .decl_handle = decl_handle,
                                .properties = properties,
                                .value_handle = value_handle,
                                .end_handle = svc.end_handle,
                                .uuid = uuid,
                            };
                            self.char_count += 1;
                        }
                        last_h = @max(decl_handle, value_handle);
                        n += 1;
                    }
                    if (n == 0 or last_h >= svc.end_handle) {
                        self.finalizeServiceCharEnds(self.cur_svc_idx);
                        self.cur_svc_idx += 1;
                        return self.nextCharDiscovery(mtu, out_buf);
                    }
                    self.next_start_handle = last_h + 1;
                    return try Client.buildDiscoverCharacteristics(out_buf, self.next_start_handle, svc.end_handle, mtu);
                },
                .error_rsp => |e| {
                    if (e.req_opcode == att.Opcode.read_by_type_req and e.err_code == .attribute_not_found) {
                        self.finalizeServiceCharEnds(self.cur_svc_idx);
                        self.cur_svc_idx += 1;
                        return self.nextCharDiscovery(mtu, out_buf);
                    }
                    self.phase = .failed;
                    return null;
                },
                else => return null,
            },

            .discovering_descriptors => switch (pdu) {
                .find_info_rsp => |r| {
                    const item_len: usize = switch (r.format) {
                        1 => 4,
                        2 => 18,
                        else => return error.InvalidPdu,
                    };
                    if ((r.data.len % item_len) != 0) return error.InvalidLength;
                    const ch = &self.chars[self.cur_char_idx];
                    var n: usize = 0;
                    var last_h: u16 = 0;
                    var pos: usize = 0;
                    while (pos + item_len <= r.data.len) : (pos += item_len) {
                        const handle = types.readU16Le(r.data[pos .. pos + 2]);
                        const uuid = try Uuid.decode(r.data[pos + 2 .. pos + item_len]);
                        if (handle == 0 or handle < self.next_start_handle or handle > ch.end_handle or (last_h != 0 and handle <= last_h)) {
                            self.phase = .failed;
                            return null;
                        }
                        if (uuid.eql(Uuid.from16(gatt.Uuid16.cccd))) {
                            ch.cccd_handle = handle;
                        }
                        if (self.desc_count < max_discovered_descs) {
                            self.descs[self.desc_count] = .{
                                .char_idx = @intCast(self.cur_char_idx),
                                .handle = handle,
                                .uuid = uuid,
                            };
                            self.desc_count += 1;
                        }
                        last_h = handle;
                        n += 1;
                    }
                    if (n == 0 or last_h >= ch.end_handle) {
                        self.cur_char_idx += 1;
                        return self.nextDescDiscovery(mtu, out_buf);
                    }
                    self.next_start_handle = last_h + 1;
                    return try Client.buildDiscoverDescriptors(out_buf, self.next_start_handle, ch.end_handle, mtu);
                },
                .error_rsp => |e| {
                    if (e.req_opcode == att.Opcode.find_info_req and e.err_code == .attribute_not_found) {
                        self.cur_char_idx += 1;
                        return self.nextDescDiscovery(mtu, out_buf);
                    }
                    self.phase = .failed;
                    return null;
                },
                else => return null,
            },

            .idle, .complete, .failed => return null,
        }
    }

    fn beginCharDiscovery(self: *DiscoveryClient, mtu: u16, out_buf: []u8) BleError!?[]const u8 {
        self.phase = .discovering_characteristics;
        self.cur_svc_idx = 0;
        return self.nextCharDiscovery(mtu, out_buf);
    }

    fn nextCharDiscovery(self: *DiscoveryClient, mtu: u16, out_buf: []u8) BleError!?[]const u8 {
        while (self.cur_svc_idx < self.service_count) {
            const svc = self.services[self.cur_svc_idx];
            if (svc.start_handle < svc.end_handle) {
                self.next_start_handle = svc.start_handle;
                return try Client.buildDiscoverCharacteristics(out_buf, svc.start_handle, svc.end_handle, mtu);
            }
            self.cur_svc_idx += 1;
        }
        self.phase = .discovering_descriptors;
        self.cur_char_idx = 0;
        return self.nextDescDiscovery(mtu, out_buf);
    }

    fn finalizeServiceCharEnds(self: *DiscoveryClient, svc_idx: usize) void {
        const svc_end = self.services[svc_idx].end_handle;
        var prev_idx: ?usize = null;
        for (0..self.char_count) |i| {
            if (self.chars[i].service_idx != svc_idx) continue;
            if (prev_idx) |p| {
                self.chars[p].end_handle = self.chars[i].decl_handle -| 1;
            }
            prev_idx = i;
        }
        if (prev_idx) |p| {
            self.chars[p].end_handle = svc_end;
        }
    }

    fn nextDescDiscovery(self: *DiscoveryClient, mtu: u16, out_buf: []u8) BleError!?[]const u8 {
        while (self.cur_char_idx < self.char_count) {
            const ch = self.chars[self.cur_char_idx];
            if (ch.value_handle < ch.end_handle) {
                self.next_start_handle = ch.value_handle + 1;
                return try Client.buildDiscoverDescriptors(out_buf, self.next_start_handle, ch.end_handle, mtu);
            }
            self.cur_char_idx += 1;
        }
        self.phase = .complete;
        return null;
    }

    pub fn findService(self: *const DiscoveryClient, uuid: Uuid) ?DiscoveredService {
        for (self.serviceSlice()) |s| {
            if (s.uuid.eql(uuid)) return s;
        }
        return null;
    }

    pub fn findCharacteristic(self: *const DiscoveryClient, svc_uuid: Uuid, char_uuid: Uuid) ?DiscoveredCharEntry {
        for (self.charSlice()) |ch| {
            if (ch.uuid.eql(char_uuid) and self.services[ch.service_idx].uuid.eql(svc_uuid)) {
                return ch;
            }
        }
        return null;
    }

    pub fn findCccd(self: *const DiscoveryClient, value_handle: u16) ?u16 {
        for (self.charSlice()) |ch| {
            if (ch.value_handle == value_handle) return ch.cccd_handle;
        }
        return null;
    }
};

const testing = std.testing;

test "DiscoveryClient discovers 16-bit & 128-bit services, chars, CCCDs, and descriptors at MTU=23" {
    var db = gatt.Database{};
    try db.initStandardServices("RA8-BLE", 95);
    const custom_svc = Uuid.from128(.{ 0xAA, 0xBB, 0xCC, 0xDD, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 });
    const custom_ch = Uuid.from128(.{ 0xAA, 0xBB, 0xCC, 0xDD, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13 });
    _ = try db.addPrimaryService(custom_svc);
    const ch_h = try db.addCharacteristic(custom_ch, gatt.CharProp.read | gatt.CharProp.notify, .{ .read = true }, "ok");
    const desc_h = try db.addDescriptor(Uuid.from16(gatt.Uuid16.char_user_desc), .{ .read = true }, "Desc");

    var srv = gatt.Server{ .db = &db };
    var client = DiscoveryClient{};
    var mtu: u16 = types.default_att_mtu; // Force multi-page pagination at 23-byte MTU!
    var req_buf: [types.max_att_mtu]u8 = undefined;
    var rsp_buf: [types.max_att_mtu]u8 = undefined;

    var next_req: ?[]const u8 = try client.start(1, mtu, &req_buf);
    var steps: usize = 0;
    while (next_req) |req| : (steps += 1) {
        try testing.expect(steps < 64);
        const res = try srv.handlePdu(1, &mtu, .none, req, &rsp_buf);
        const rsp_pdu = try att.decode(res.response.?);
        next_req = try client.onAttPdu(rsp_pdu, mtu, &req_buf);
    }

    try testing.expect(client.isComplete());
    try testing.expectEqual(@as(usize, 4), client.service_count);
    try testing.expect(client.findService(Uuid.from16(gatt.Uuid16.battery_service)) != null);
    try testing.expect(client.findService(custom_svc) != null);

    const found_bas = client.findCharacteristic(Uuid.from16(gatt.Uuid16.battery_service), Uuid.from16(gatt.Uuid16.battery_level)).?;
    try testing.expectEqual(db.battery_level_handle, found_bas.value_handle);
    try testing.expectEqual(@as(?u16, db.battery_cccd_handle), found_bas.cccd_handle);

    const found_custom = client.findCharacteristic(custom_svc, custom_ch).?;
    try testing.expectEqual(ch_h.value_handle, found_custom.value_handle);
    try testing.expectEqual(ch_h.cccd_handle, found_custom.cccd_handle);
    try testing.expectEqual(ch_h.cccd_handle, client.findCccd(ch_h.value_handle));

    var saw_user_desc = false;
    for (client.descSlice()) |d| {
        if (d.handle == desc_h and d.uuid.eql(Uuid.from16(gatt.Uuid16.char_user_desc))) {
            saw_user_desc = true;
        }
    }
    try testing.expect(saw_user_desc);
}
