//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static zero-heap GATT Attribute Database, ATT/GATT Server engine, and GATT
//! Client request/response helpers (Bluetooth Core v5.3/v5.4 Vol 3 Part G).

const std = @import("std");
const types = @import("types.zig");
const att = @import("att.zig");

pub const BleError = types.BleError;
pub const Uuid = types.Uuid;
pub const SecurityLevel = types.SecurityLevel;

/// Standard GATT Declaration & Profile UUIDs.
pub const Uuid16 = struct {
    pub const primary_service: u16 = 0x2800;
    pub const secondary_service: u16 = 0x2801;
    pub const include_decl: u16 = 0x2802;
    pub const characteristic_decl: u16 = 0x2803;
    pub const cccd: u16 = 0x2902;

    // Standard services
    pub const gap_service: u16 = 0x1800;
    pub const gatt_service: u16 = 0x1801;
    pub const battery_service: u16 = 0x180F;

    // Standard characteristics
    pub const device_name: u16 = 0x2A00;
    pub const appearance: u16 = 0x2A01;
    pub const service_changed: u16 = 0x2A05;
    pub const battery_level: u16 = 0x2A19;
};

/// Characteristic Properties bitfield (Vol 3 Part G 3.3.1.1).
pub const CharProp = struct {
    pub const broadcast: u8 = 0x01;
    pub const read: u8 = 0x02;
    pub const write_without_rsp: u8 = 0x04;
    pub const write: u8 = 0x08;
    pub const notify: u8 = 0x10;
    pub const indicate: u8 = 0x20;
    pub const auth_signed_writes: u8 = 0x40;
    pub const extended_props: u8 = 0x80;
};

/// CCCD bits (Vol 3 Part G 3.3.3.3).
pub const CccdBits = struct {
    pub const none: u16 = 0x0000;
    pub const notify: u16 = 0x0001;
    pub const indicate: u16 = 0x0002;
};

/// Attribute access permissions and required security level.
pub const Permissions = struct {
    read: bool = true,
    write: bool = false,
    write_no_rsp: bool = false,
    read_sec: SecurityLevel = .none,
    write_sec: SecurityLevel = .none,
};

pub const max_attributes: usize = 64;
pub const max_attr_value_len: usize = 64;

/// Optional dynamic write hook invoked when a client writes a characteristic value.
pub const WriteCallback = *const fn (
    ctx: ?*anyopaque,
    conn_handle: u12,
    attr_handle: u16,
    value: []const u8,
) att.ErrorCode;

/// Single attribute row inside the static GATT database.
pub const Attribute = struct {
    handle: u16 = 0,
    uuid: Uuid = Uuid.from16(0),
    perms: Permissions = .{},
    is_cccd: bool = false,
    /// For CCCD attributes, points back to the owning characteristic value handle.
    cccd_value_handle: u16 = 0,
    /// For Primary/Secondary Service declarations, stores the group end handle.
    group_end_handle: u16 = 0,
    value: types.StaticBuf(max_attr_value_len) = .{},
    on_write: ?WriteCallback = null,
    on_write_ctx: ?*anyopaque = null,
};

pub const CccdSlot = struct {
    in_use: bool = false,
    conn_handle: u12 = 0,
    cccd_handle: u16 = 0,
    value_handle: u16 = 0,
    bits: u16 = 0,
};

pub const max_cccd_slots: usize = 32;

/// Handles returned when adding a characteristic to `Database`.
pub const CharHandles = struct {
    decl_handle: u16,
    value_handle: u16,
    cccd_handle: ?u16,
};

/// Static zero-heap GATT Attribute Database.
pub const Database = struct {
    attrs: [max_attributes]Attribute = @splat(.{}),
    count: usize = 0,
    last_service_idx: ?usize = null,
    cccds: [max_cccd_slots]CccdSlot = @splat(.{}),

    // Standard service handles when initialized via `initStandardServices`.
    device_name_handle: u16 = 0,
    appearance_handle: u16 = 0,
    battery_level_handle: u16 = 0,
    battery_cccd_handle: u16 = 0,

    pub fn clear(self: *Database) void {
        self.count = 0;
        self.last_service_idx = null;
        self.cccds = @splat(.{});
        self.device_name_handle = 0;
        self.appearance_handle = 0;
        self.battery_level_handle = 0;
        self.battery_cccd_handle = 0;
    }

    pub fn slice(self: *const Database) []const Attribute {
        return self.attrs[0..self.count];
    }

    pub fn findByHandle(self: *Database, handle: u16) ?*Attribute {
        if (handle == 0 or handle > self.count) return null;
        return &self.attrs[handle - 1];
    }

    pub fn findByHandleConst(self: *const Database, handle: u16) ?*const Attribute {
        if (handle == 0 or handle > self.count) return null;
        return &self.attrs[handle - 1];
    }

    fn appendAttr(self: *Database, attr: Attribute) BleError!u16 {
        if (self.count >= max_attributes) return error.OutOfResources;
        const handle: u16 = @intCast(self.count + 1);
        self.attrs[self.count] = attr;
        self.attrs[self.count].handle = handle;
        self.count += 1;
        if (self.last_service_idx) |svc_idx| {
            self.attrs[svc_idx].group_end_handle = handle;
        }
        return handle;
    }

    /// Add a Primary Service declaration (`0x2800`) and return its handle.
    pub fn addPrimaryService(self: *Database, service_uuid: Uuid) BleError!u16 {
        var val = types.StaticBuf(max_attr_value_len){};
        val.len = try service_uuid.encode(&val.data);
        const idx = self.count;
        self.last_service_idx = null;
        const h = try self.appendAttr(.{
            .uuid = Uuid.from16(Uuid16.primary_service),
            .perms = .{ .read = true },
            .group_end_handle = @intCast(idx + 1),
            .value = val,
        });
        self.last_service_idx = idx;
        self.attrs[idx].group_end_handle = h;
        return h;
    }

    /// Add a Characteristic (Declaration `0x2803` + Value + optional CCCD `0x2902`).
    pub fn addCharacteristic(
        self: *Database,
        char_uuid: Uuid,
        props: u8,
        perms: Permissions,
        initial_value: []const u8,
    ) BleError!CharHandles {
        const need_cccd = (props & (CharProp.notify | CharProp.indicate)) != 0;
        const needed: usize = if (need_cccd) 3 else 2;
        if (self.count + needed > max_attributes) return error.OutOfResources;

        const value_handle: u16 = @intCast(self.count + 2);
        var decl_val = types.StaticBuf(max_attr_value_len){};
        decl_val.data[0] = props;
        types.writeU16Le(decl_val.data[1..3], value_handle);
        const ulen = try char_uuid.encode(decl_val.data[3..]);
        decl_val.len = 3 + ulen;

        const decl_h = try self.appendAttr(.{
            .uuid = Uuid.from16(Uuid16.characteristic_decl),
            .perms = .{ .read = true },
            .value = decl_val,
        });

        var val_buf = types.StaticBuf(max_attr_value_len){};
        try val_buf.set(initial_value);
        const val_h = try self.appendAttr(.{
            .uuid = char_uuid,
            .perms = perms,
            .value = val_buf,
        });

        var cccd_h: ?u16 = null;
        if (need_cccd) {
            var cccd_buf = types.StaticBuf(max_attr_value_len){};
            try cccd_buf.set(&.{ 0x00, 0x00 });
            cccd_h = try self.appendAttr(.{
                .uuid = Uuid.from16(Uuid16.cccd),
                .perms = .{
                    .read = true,
                    .write = true,
                    .read_sec = .none,
                    .write_sec = perms.read_sec,
                },
                .is_cccd = true,
                .cccd_value_handle = val_h,
                .value = cccd_buf,
            });
        }
        return .{ .decl_handle = decl_h, .value_handle = val_h, .cccd_handle = cccd_h };
    }

    /// Populate standard GAP (`0x1800`), GATT (`0x1801`), and Battery (`0x180F`)
    /// services matching `c6_ble_nimble` peripheral profile.
    pub fn initStandardServices(self: *Database, device_name: []const u8, initial_battery_pct: u8) BleError!void {
        // GAP Service (0x1800)
        _ = try self.addPrimaryService(Uuid.from16(Uuid16.gap_service));
        const name_h = try self.addCharacteristic(
            Uuid.from16(Uuid16.device_name),
            CharProp.read,
            .{ .read = true },
            device_name,
        );
        self.device_name_handle = name_h.value_handle;
        const app_h = try self.addCharacteristic(
            Uuid.from16(Uuid16.appearance),
            CharProp.read,
            .{ .read = true },
            &.{ 0x00, 0x00 },
        );
        self.appearance_handle = app_h.value_handle;

        // GATT Service (0x1801)
        _ = try self.addPrimaryService(Uuid.from16(Uuid16.gatt_service));
        _ = try self.addCharacteristic(
            Uuid.from16(Uuid16.service_changed),
            CharProp.indicate,
            .{ .read = false },
            &.{ 0x01, 0x00, 0xFF, 0xFF },
        );

        // Battery Service (0x180F)
        _ = try self.addPrimaryService(Uuid.from16(Uuid16.battery_service));
        const bas_h = try self.addCharacteristic(
            Uuid.from16(Uuid16.battery_level),
            CharProp.read | CharProp.notify,
            .{ .read = true },
            &.{initial_battery_pct},
        );
        self.battery_level_handle = bas_h.value_handle;
        self.battery_cccd_handle = bas_h.cccd_handle orelse 0;
    }

    pub fn setValue(self: *Database, handle: u16, value: []const u8) BleError!void {
        const attr = self.findByHandle(handle) orelse return error.InvalidHandle;
        try attr.value.set(value);
    }

    pub fn getValue(self: *const Database, handle: u16) BleError![]const u8 {
        const attr = self.findByHandleConst(handle) orelse return error.InvalidHandle;
        return attr.value.slice();
    }

    pub fn setBatteryLevel(self: *Database, pct: u8) BleError!void {
        if (self.battery_level_handle == 0) return error.NotFound;
        try self.setValue(self.battery_level_handle, &.{pct});
    }

    pub fn getCccd(self: *const Database, conn_handle: u12, cccd_handle: u16) u16 {
        for (self.cccds) |slot| {
            if (slot.in_use and slot.conn_handle == conn_handle and slot.cccd_handle == cccd_handle) {
                return slot.bits;
            }
        }
        return 0;
    }

    pub fn isSubscribed(self: *const Database, conn_handle: u12, value_handle: u16) u16 {
        for (self.cccds) |slot| {
            if (slot.in_use and slot.conn_handle == conn_handle and slot.value_handle == value_handle) {
                return slot.bits;
            }
        }
        return 0;
    }

    pub fn setCccd(self: *Database, conn_handle: u12, cccd_handle: u16, value_handle: u16, bits: u16) BleError!void {
        for (&self.cccds) |*slot| {
            if (slot.in_use and slot.conn_handle == conn_handle and slot.cccd_handle == cccd_handle) {
                slot.bits = bits;
                return;
            }
        }
        for (&self.cccds) |*slot| {
            if (!slot.in_use) {
                slot.* = .{
                    .in_use = true,
                    .conn_handle = conn_handle,
                    .cccd_handle = cccd_handle,
                    .value_handle = value_handle,
                    .bits = bits,
                };
                return;
            }
        }
        return error.OutOfResources;
    }

    pub fn clearConnectionCccds(self: *Database, conn_handle: u12) void {
        for (&self.cccds) |*slot| {
            if (slot.in_use and slot.conn_handle == conn_handle) {
                slot.* = .{};
            }
        }
    }
};

/// Server event emitted when a client changes MTU, subscribes, writes, or confirms.
pub const ServerEvent = union(enum) {
    mtu_changed: struct { conn_handle: u12, mtu: u16 },
    subscribe: struct { conn_handle: u12, value_handle: u16, cccd_bits: u16 },
    attr_written: struct { conn_handle: u12, attr_handle: u16, len: usize },
    indication_confirmed: struct { conn_handle: u12 },
};

pub const ServerResult = struct {
    response: ?[]const u8 = null,
    event: ?ServerEvent = null,
};

/// ATT/GATT Server operating on a static `Database`.
pub const Server = struct {
    db: *Database,
    local_rx_mtu: u16 = types.max_att_mtu,

    fn checkSecurity(required: SecurityLevel, current: SecurityLevel) ?att.ErrorCode {
        if (current.meets(required)) return null;
        return switch (required) {
            .none => null,
            .encrypted => .insufficient_encryption,
            .authenticated, .lesc_authenticated => .insufficient_authentication,
        };
    }

    /// Process an inbound ATT request/command/confirmation and encode the
    /// response PDU (if any) into `rsp_buf`.
    pub fn handlePdu(
        self: *Server,
        conn_handle: u12,
        conn_mtu: *u16,
        sec_level: SecurityLevel,
        raw_pdu: []const u8,
        rsp_buf: []u8,
    ) BleError!ServerResult {
        const pdu = att.decode(raw_pdu) catch {
            if (raw_pdu.len > 0) {
                const op = raw_pdu[0];
                // Commands (bit 6 set, e.g., Write Command 0x52) never receive Error Response.
                if ((op & 0x40) != 0) return .{};
                const err_pdu = try att.encodeError(rsp_buf, op, 0, .invalid_pdu);
                return .{ .response = err_pdu };
            }
            return error.Truncated;
        };

        const mtu = @max(types.default_att_mtu, @min(conn_mtu.*, self.local_rx_mtu));
        switch (pdu) {
            .exchange_mtu_req => |req| {
                if (req.client_rx_mtu < types.default_att_mtu) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.exchange_mtu_req, 0, .invalid_pdu) };
                }
                const negotiated = @max(types.default_att_mtu, @min(req.client_rx_mtu, self.local_rx_mtu));
                conn_mtu.* = negotiated;
                const rsp = try att.encode(rsp_buf, .{ .exchange_mtu_rsp = .{
                    .server_rx_mtu = self.local_rx_mtu,
                } }, types.default_att_mtu);
                return .{
                    .response = rsp,
                    .event = .{ .mtu_changed = .{ .conn_handle = conn_handle, .mtu = negotiated } },
                };
            },

            .read_by_group_type_req => |req| {
                if (req.start_handle == 0 or req.start_handle > req.end_handle) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_group_type_req, req.start_handle, .invalid_handle) };
                }
                const is_primary = req.group_type.eql(Uuid.from16(Uuid16.primary_service));
                const is_secondary = req.group_type.eql(Uuid.from16(Uuid16.secondary_service));
                if (!is_primary and !is_secondary) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_group_type_req, req.start_handle, .unsupported_group_type) };
                }
                var data_buf: [types.max_att_mtu]u8 = undefined;
                var pos: usize = 0;
                var entry_len: usize = 0;
                const max_data = @as(usize, mtu) - 2;

                for (self.db.slice()) |attr| {
                    if (attr.handle < req.start_handle or attr.handle > req.end_handle) continue;
                    if (!attr.uuid.eql(req.group_type)) continue;
                    const cur_len = 4 + attr.value.len;
                    if (entry_len == 0) {
                        entry_len = cur_len;
                    } else if (entry_len != cur_len) {
                        break;
                    }
                    if (pos + cur_len > max_data or pos + cur_len > data_buf.len) break;
                    types.writeU16Le(data_buf[pos .. pos + 2], attr.handle);
                    types.writeU16Le(data_buf[pos + 2 .. pos + 4], attr.group_end_handle);
                    @memcpy(data_buf[pos + 4 .. pos + cur_len], attr.value.slice());
                    pos += cur_len;
                }
                if (pos == 0) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_group_type_req, req.start_handle, .attribute_not_found) };
                }
                const rsp = try att.encode(rsp_buf, .{ .read_by_group_type_rsp = .{
                    .entry_len = @intCast(entry_len),
                    .data = data_buf[0..pos],
                } }, mtu);
                return .{ .response = rsp };
            },

            .read_by_type_req => |req| {
                if (req.start_handle == 0 or req.start_handle > req.end_handle) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_type_req, req.start_handle, .invalid_handle) };
                }
                var data_buf: [types.max_att_mtu]u8 = undefined;
                var pos: usize = 0;
                var entry_len: usize = 0;
                const max_data = @as(usize, mtu) - 2;

                for (self.db.slice()) |attr| {
                    if (attr.handle < req.start_handle or attr.handle > req.end_handle) continue;
                    if (!attr.uuid.eql(req.attr_type)) continue;
                    if (!attr.perms.read) {
                        if (pos == 0) {
                            return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_type_req, attr.handle, .read_not_permitted) };
                        }
                        break;
                    }
                    if (checkSecurity(attr.perms.read_sec, sec_level)) |sec_err| {
                        if (pos == 0) {
                            return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_type_req, attr.handle, sec_err) };
                        }
                        break;
                    }
                    const val_len = @min(attr.value.len, max_data -| 2);
                    const cur_len = 2 + val_len;
                    if (entry_len == 0) {
                        entry_len = cur_len;
                    } else if (entry_len != cur_len) {
                        break;
                    }
                    if (pos + cur_len > max_data or pos + cur_len > data_buf.len) break;
                    types.writeU16Le(data_buf[pos .. pos + 2], attr.handle);
                    @memcpy(data_buf[pos + 2 .. pos + cur_len], attr.value.slice()[0..val_len]);
                    pos += cur_len;
                }
                if (pos == 0) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_type_req, req.start_handle, .attribute_not_found) };
                }
                const rsp = try att.encode(rsp_buf, .{ .read_by_type_rsp = .{
                    .entry_len = @intCast(entry_len),
                    .data = data_buf[0..pos],
                } }, mtu);
                return .{ .response = rsp };
            },

            .find_info_req => |req| {
                if (req.start_handle == 0 or req.start_handle > req.end_handle) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.find_info_req, req.start_handle, .invalid_handle) };
                }
                var data_buf: [types.max_att_mtu]u8 = undefined;
                var pos: usize = 0;
                var fmt: u8 = 0;
                const max_data = @as(usize, mtu) - 2;

                for (self.db.slice()) |attr| {
                    if (attr.handle < req.start_handle or attr.handle > req.end_handle) continue;
                    const cur_fmt: u8 = switch (attr.uuid) {
                        .uuid16 => 1,
                        .uuid128 => 2,
                    };
                    if (fmt == 0) {
                        fmt = cur_fmt;
                    } else if (fmt != cur_fmt) {
                        break;
                    }
                    const item_len: usize = if (cur_fmt == 1) 4 else 18;
                    if (pos + item_len > max_data or pos + item_len > data_buf.len) break;
                    types.writeU16Le(data_buf[pos .. pos + 2], attr.handle);
                    _ = try attr.uuid.encode(data_buf[pos + 2 .. pos + item_len]);
                    pos += item_len;
                }
                if (pos == 0) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.find_info_req, req.start_handle, .attribute_not_found) };
                }
                const rsp = try att.encode(rsp_buf, .{ .find_info_rsp = .{
                    .format = fmt,
                    .data = data_buf[0..pos],
                } }, mtu);
                return .{ .response = rsp };
            },

            .find_by_type_value_req => |req| {
                if (req.start_handle == 0 or req.start_handle > req.end_handle) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.find_by_type_value_req, req.start_handle, .invalid_handle) };
                }
                var data_buf: [types.max_att_mtu]u8 = undefined;
                var pos: usize = 0;
                const max_data = @as(usize, mtu) - 1;
                const target_uuid = Uuid.from16(req.attr_type);

                for (self.db.slice()) |attr| {
                    if (attr.handle < req.start_handle or attr.handle > req.end_handle) continue;
                    if (!attr.uuid.eql(target_uuid)) continue;
                    if (!std.mem.eql(u8, attr.value.slice(), req.attr_value)) continue;
                    if (pos + 4 > max_data or pos + 4 > data_buf.len) break;
                    types.writeU16Le(data_buf[pos .. pos + 2], attr.handle);
                    const end_h = if (attr.group_end_handle != 0) attr.group_end_handle else attr.handle;
                    types.writeU16Le(data_buf[pos + 2 .. pos + 4], end_h);
                    pos += 4;
                }
                if (pos == 0) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.find_by_type_value_req, req.start_handle, .attribute_not_found) };
                }
                return .{ .response = try att.encode(rsp_buf, .{ .find_by_type_value_rsp = .{
                    .handles_info = data_buf[0..pos],
                } }, mtu) };
            },

            .read_req => |req| {
                const attr = self.db.findByHandleConst(req.handle) orelse {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_req, req.handle, .invalid_handle) };
                };
                if (!attr.perms.read) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_req, req.handle, .read_not_permitted) };
                }
                if (checkSecurity(attr.perms.read_sec, sec_level)) |sec_err| {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_req, req.handle, sec_err) };
                }
                if (attr.is_cccd) {
                    var cccd_bytes: [2]u8 = undefined;
                    types.writeU16Le(&cccd_bytes, self.db.getCccd(conn_handle, attr.handle));
                    return .{ .response = try att.encode(rsp_buf, .{ .read_rsp = .{ .value = &cccd_bytes } }, mtu) };
                }
                const max_v = @min(attr.value.len, @as(usize, mtu) - 1);
                return .{ .response = try att.encode(rsp_buf, .{ .read_rsp = .{
                    .value = attr.value.slice()[0..max_v],
                } }, mtu) };
            },

            .read_blob_req => |req| {
                const attr = self.db.findByHandleConst(req.handle) orelse {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_blob_req, req.handle, .invalid_handle) };
                };
                if (!attr.perms.read) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_blob_req, req.handle, .read_not_permitted) };
                }
                if (checkSecurity(attr.perms.read_sec, sec_level)) |sec_err| {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_blob_req, req.handle, sec_err) };
                }
                if (req.offset > attr.value.len) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_blob_req, req.handle, .invalid_offset) };
                }
                const rem = attr.value.slice()[req.offset..];
                const chunk = rem[0..@min(rem.len, @as(usize, mtu) - 1)];
                return .{ .response = try att.encode(rsp_buf, .{ .read_blob_rsp = .{ .part_value = chunk } }, mtu) };
            },

            .write_req => |w| {
                const attr = self.db.findByHandle(w.handle) orelse {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.write_req, w.handle, .invalid_handle) };
                };
                if (!attr.perms.write) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.write_req, w.handle, .write_not_permitted) };
                }
                if (checkSecurity(attr.perms.write_sec, sec_level)) |sec_err| {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.write_req, w.handle, sec_err) };
                }
                if (attr.is_cccd) {
                    if (w.value.len != 2) {
                        return .{ .response = try att.encodeError(rsp_buf, att.Opcode.write_req, w.handle, .invalid_attr_value_len) };
                    }
                    const bits = types.readU16Le(w.value[0..2]);
                    if ((bits & ~@as(u16, CccdBits.notify | CccdBits.indicate)) != 0) {
                        return .{ .response = try att.encodeError(rsp_buf, att.Opcode.write_req, w.handle, .invalid_pdu) };
                    }
                    self.db.setCccd(conn_handle, attr.handle, attr.cccd_value_handle, bits) catch {
                        return .{ .response = try att.encodeError(rsp_buf, att.Opcode.write_req, w.handle, .insufficient_resources) };
                    };
                    return .{
                        .response = try att.encode(rsp_buf, .write_rsp, mtu),
                        .event = .{ .subscribe = .{
                            .conn_handle = conn_handle,
                            .value_handle = attr.cccd_value_handle,
                            .cccd_bits = bits,
                        } },
                    };
                }
                if (w.value.len > max_attr_value_len) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.write_req, w.handle, .invalid_attr_value_len) };
                }
                if (attr.on_write) |cb| {
                    const status = cb(attr.on_write_ctx, conn_handle, w.handle, w.value);
                    if (@backingInt(status) != 0) {
                        return .{ .response = try att.encodeError(rsp_buf, att.Opcode.write_req, w.handle, status) };
                    }
                }
                try attr.value.set(w.value);
                return .{
                    .response = try att.encode(rsp_buf, .write_rsp, mtu),
                    .event = .{ .attr_written = .{ .conn_handle = conn_handle, .attr_handle = w.handle, .len = w.value.len } },
                };
            },

            .write_cmd => |w| {
                const attr = self.db.findByHandle(w.handle) orelse return .{};
                if (!attr.perms.write_no_rsp) return .{};
                if (checkSecurity(attr.perms.write_sec, sec_level) != null) return .{};
                if (w.value.len > max_attr_value_len) return .{};
                if (attr.on_write) |cb| {
                    if (@backingInt(cb(attr.on_write_ctx, conn_handle, w.handle, w.value)) != 0) return .{};
                }
                try attr.value.set(w.value);
                return .{
                    .response = null,
                    .event = .{ .attr_written = .{ .conn_handle = conn_handle, .attr_handle = w.handle, .len = w.value.len } },
                };
            },

            .handle_value_cfm => {
                return .{ .event = .{ .indication_confirmed = .{ .conn_handle = conn_handle } } };
            },

            else => {
                const op = raw_pdu[0];
                if ((op & 0x40) != 0) return .{};
                return .{ .response = try att.encodeError(rsp_buf, op, 0, .request_not_supported) };
            },
        }
    }

    /// Encode a Handle Value Notification if the connection subscribed with notify bit.
    pub fn buildNotification(
        self: *const Server,
        conn_handle: u12,
        value_handle: u16,
        value: []const u8,
        mtu: u16,
        out: []u8,
    ) BleError![]const u8 {
        if ((self.db.isSubscribed(conn_handle, value_handle) & CccdBits.notify) == 0) {
            return error.PermissionDenied;
        }
        const max_v = @min(value.len, @as(usize, mtu) -| 3);
        return att.encode(out, .{ .handle_value_ntf = .{
            .handle = value_handle,
            .value = value[0..max_v],
        } }, mtu);
    }

    /// Encode a Handle Value Indication if the connection subscribed with indicate bit.
    pub fn buildIndication(
        self: *const Server,
        conn_handle: u12,
        value_handle: u16,
        value: []const u8,
        mtu: u16,
        out: []u8,
    ) BleError![]const u8 {
        if ((self.db.isSubscribed(conn_handle, value_handle) & CccdBits.indicate) == 0) {
            return error.PermissionDenied;
        }
        const max_v = @min(value.len, @as(usize, mtu) -| 3);
        return att.encode(out, .{ .handle_value_ind = .{
            .handle = value_handle,
            .value = value[0..max_v],
        } }, mtu);
    }
};

/// Discovered GATT Primary Service entry (parsed from `Read By Group Type Rsp`).
pub const DiscoveredService = struct {
    start_handle: u16,
    end_handle: u16,
    uuid: Uuid,
};

/// Discovered GATT Characteristic entry (parsed from `Read By Type Rsp`).
pub const DiscoveredChar = struct {
    decl_handle: u16,
    properties: u8,
    value_handle: u16,
    uuid: Uuid,
};

/// Discovered GATT Descriptor entry (parsed from `Find Information Rsp`).
pub const DiscoveredDescriptor = struct {
    handle: u16,
    uuid: Uuid,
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
            .group_type = Uuid.from16(Uuid16.primary_service),
        } }, mtu);
    }

    pub fn buildDiscoverCharacteristics(out: []u8, start_handle: u16, end_handle: u16, mtu: u16) BleError![]const u8 {
        return att.encode(out, .{ .read_by_type_req = .{
            .start_handle = start_handle,
            .end_handle = end_handle,
            .attr_type = Uuid.from16(Uuid16.characteristic_decl),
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
