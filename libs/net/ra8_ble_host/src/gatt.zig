//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static zero-heap GATT Attribute Database, ATT/GATT Server engine, and GATT
//! Client request/response helpers (Bluetooth Core v5.3/v5.4 Vol 3 Part G).

const std = @import("std");
const types = @import("types.zig");
const att = @import("att.zig");
const att_pipeline = @import("att_pipeline.zig");
const bond_store = @import("bond_store.zig");

pub const table = @import("gatt_table.zig");
pub const discovery = @import("gatt_client.zig");

const BleError = types.BleError;
const Uuid = types.Uuid;
const SecurityLevel = types.SecurityLevel;
const AddrType = types.AddrType;
const BdAddr = types.BdAddr;

/// Standard GATT Declaration & Profile UUIDs.
pub const Uuid16 = struct {
    pub const primary_service: u16 = 0x2800;
    pub const secondary_service: u16 = 0x2801;
    pub const include_decl: u16 = 0x2802;
    pub const characteristic_decl: u16 = 0x2803;
    pub const char_user_desc: u16 = 0x2901;
    pub const cccd: u16 = 0x2902;
    pub const char_presentation_fmt: u16 = 0x2904;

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
    signed_write: bool = false,
    read_sec: SecurityLevel = .none,
    write_sec: SecurityLevel = .none,
};

pub const max_attributes: usize = 64;
pub const max_attr_value_len: usize = 128;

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
    prepare_queue: att_pipeline.PrepareQueue = .{},
    signed_writes_rejected: u32 = 0,

    // Standard service handles when initialized via `initStandardServices`.
    device_name_handle: u16 = 0,
    appearance_handle: u16 = 0,
    battery_level_handle: u16 = 0,
    battery_cccd_handle: u16 = 0,

    pub fn clear(self: *Database) void {
        self.count = 0;
        self.last_service_idx = null;
        self.cccds = @splat(.{});
        self.prepare_queue.clear();
        self.signed_writes_rejected = 0;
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
        return self.addServiceDecl(Uuid16.primary_service, service_uuid);
    }

    /// Add a Secondary Service declaration (`0x2801`) and return its handle.
    pub fn addSecondaryService(self: *Database, service_uuid: Uuid) BleError!u16 {
        return self.addServiceDecl(Uuid16.secondary_service, service_uuid);
    }

    fn addServiceDecl(self: *Database, decl_uuid16: u16, service_uuid: Uuid) BleError!u16 {
        var val = types.StaticBuf(max_attr_value_len){};
        val.len = try service_uuid.encode(&val.data);
        const idx = self.count;
        self.last_service_idx = null;
        const h = try self.appendAttr(.{
            .uuid = Uuid.from16(decl_uuid16),
            .perms = .{ .read = true },
            .group_end_handle = @intCast(idx + 1),
            .value = val,
        });
        self.last_service_idx = idx;
        self.attrs[idx].group_end_handle = h;
        return h;
    }

    /// Add an Included Service declaration (`0x2802`) inside the active service.
    pub fn addIncludedService(
        self: *Database,
        inc_start_handle: u16,
        inc_end_handle: u16,
        inc_uuid16: ?u16,
    ) BleError!u16 {
        if (inc_start_handle == 0 or inc_start_handle > inc_end_handle) return error.InvalidHandle;
        var val = types.StaticBuf(max_attr_value_len){};
        types.writeU16Le(val.data[0..2], inc_start_handle);
        types.writeU16Le(val.data[2..4], inc_end_handle);
        if (inc_uuid16) |u16_val| {
            types.writeU16Le(val.data[4..6], u16_val);
            val.len = 6;
        } else {
            val.len = 4;
        }
        return self.appendAttr(.{
            .uuid = Uuid.from16(Uuid16.include_decl),
            .perms = .{ .read = true },
            .value = val,
        });
    }

    /// Add a custom Descriptor attribute (e.g. `0x2901` User Description) to the active characteristic.
    pub fn addDescriptor(
        self: *Database,
        desc_uuid: Uuid,
        perms: Permissions,
        initial_value: []const u8,
    ) BleError!u16 {
        var val = types.StaticBuf(max_attr_value_len){};
        try val.set(initial_value);
        return self.appendAttr(.{
            .uuid = desc_uuid,
            .perms = perms,
            .value = val,
        });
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
        self.prepare_queue.clearConnection(conn_handle);
    }

    pub fn activeCccdCount(self: *const Database) usize {
        var n: usize = 0;
        for (self.cccds) |slot| {
            if (slot.in_use) n += 1;
        }
        return n;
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
        return self.handlePduWithPeer(conn_handle, conn_mtu, sec_level, .public, BdAddr.zero, null, raw_pdu, rsp_buf);
    }

    /// Process an inbound ATT PDU with peer identity & BondStore context
    /// (enables authenticated `ATT_SIGNED_WRITE_CMD` verification).
    pub fn handlePduWithPeer(
        self: *Server,
        conn_handle: u12,
        conn_mtu: *u16,
        sec_level: SecurityLevel,
        peer_addr_type: AddrType,
        peer_addr: BdAddr,
        bonds: ?*bond_store.BondStore,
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
                var pos: usize = 0;
                var entry_len: usize = 0;
                const max_data = @min(@as(usize, mtu) -| 2, types.max_att_mtu);

                for (self.db.slice()) |attr| {
                    if (attr.handle < req.start_handle or attr.handle > req.end_handle) continue;
                    if (!attr.uuid.eql(req.group_type)) continue;
                    const cur_len = 4 + attr.value.len;
                    if (entry_len == 0) {
                        entry_len = cur_len;
                    } else if (entry_len != cur_len) {
                        break;
                    }
                    if (pos + cur_len > max_data) break;
                    if (2 + pos + cur_len > rsp_buf.len) return error.BufferTooSmall;
                    types.writeU16Le(rsp_buf[2 + pos .. 4 + pos], attr.handle);
                    types.writeU16Le(rsp_buf[4 + pos .. 6 + pos], attr.group_end_handle);
                    @memcpy(rsp_buf[6 + pos .. 2 + pos + cur_len], attr.value.slice());
                    pos += cur_len;
                }
                if (pos == 0) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_group_type_req, req.start_handle, .attribute_not_found) };
                }
                rsp_buf[0] = att.Opcode.read_by_group_type_rsp;
                rsp_buf[1] = @intCast(entry_len);
                return .{ .response = rsp_buf[0 .. 2 + pos] };
            },

            .read_by_type_req => |req| {
                if (req.start_handle == 0 or req.start_handle > req.end_handle) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_type_req, req.start_handle, .invalid_handle) };
                }
                var pos: usize = 0;
                var entry_len: usize = 0;
                const max_data = @min(@as(usize, mtu) -| 2, types.max_att_mtu);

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
                    if (pos + cur_len > max_data) break;
                    if (2 + pos + cur_len > rsp_buf.len) return error.BufferTooSmall;
                    types.writeU16Le(rsp_buf[2 + pos .. 4 + pos], attr.handle);
                    @memcpy(rsp_buf[4 + pos .. 2 + pos + cur_len], attr.value.slice()[0..val_len]);
                    pos += cur_len;
                }
                if (pos == 0) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.read_by_type_req, req.start_handle, .attribute_not_found) };
                }
                rsp_buf[0] = att.Opcode.read_by_type_rsp;
                rsp_buf[1] = @intCast(entry_len);
                return .{ .response = rsp_buf[0 .. 2 + pos] };
            },

            .find_info_req => |req| {
                if (req.start_handle == 0 or req.start_handle > req.end_handle) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.find_info_req, req.start_handle, .invalid_handle) };
                }
                var pos: usize = 0;
                var fmt: u8 = 0;
                const max_data = @min(@as(usize, mtu) -| 2, types.max_att_mtu);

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
                    if (pos + item_len > max_data) break;
                    if (2 + pos + item_len > rsp_buf.len) return error.BufferTooSmall;
                    types.writeU16Le(rsp_buf[2 + pos .. 4 + pos], attr.handle);
                    _ = try attr.uuid.encode(rsp_buf[4 + pos .. 2 + pos + item_len]);
                    pos += item_len;
                }
                if (pos == 0) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.find_info_req, req.start_handle, .attribute_not_found) };
                }
                rsp_buf[0] = att.Opcode.find_info_rsp;
                rsp_buf[1] = fmt;
                return .{ .response = rsp_buf[0 .. 2 + pos] };
            },

            .find_by_type_value_req => |req| {
                if (req.start_handle == 0 or req.start_handle > req.end_handle) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.find_by_type_value_req, req.start_handle, .invalid_handle) };
                }
                var pos: usize = 0;
                const max_data = @min(@as(usize, mtu) -| 1, types.max_att_mtu);
                const target_uuid = Uuid.from16(req.attr_type);

                for (self.db.slice()) |attr| {
                    if (attr.handle < req.start_handle or attr.handle > req.end_handle) continue;
                    if (!attr.uuid.eql(target_uuid)) continue;
                    if (!attr.perms.read) continue;
                    if (checkSecurity(attr.perms.read_sec, sec_level) != null) continue;
                    if (!std.mem.eql(u8, attr.value.slice(), req.attr_value)) continue;
                    if (pos + 4 > max_data) break;
                    if (1 + pos + 4 > rsp_buf.len) return error.BufferTooSmall;
                    types.writeU16Le(rsp_buf[1 + pos .. 3 + pos], attr.handle);
                    const end_h = if (attr.group_end_handle != 0) attr.group_end_handle else attr.handle;
                    types.writeU16Le(rsp_buf[3 + pos .. 5 + pos], end_h);
                    pos += 4;
                }
                if (pos == 0) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.find_by_type_value_req, req.start_handle, .attribute_not_found) };
                }
                rsp_buf[0] = att.Opcode.find_by_type_value_rsp;
                return .{ .response = rsp_buf[0 .. 1 + pos] };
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

            .signed_write_cmd => |w| {
                const attr = self.db.findByHandle(w.handle) orelse {
                    self.db.signed_writes_rejected +|= 1;
                    return .{};
                };
                if (!attr.perms.signed_write or attr.is_cccd) {
                    self.db.signed_writes_rejected +|= 1;
                    return .{};
                }
                if (w.value.len > max_attr_value_len) {
                    self.db.signed_writes_rejected +|= 1;
                    return .{};
                }
                const store = bonds orelse {
                    self.db.signed_writes_rejected +|= 1;
                    return .{};
                };
                const entry = store.findMut(peer_addr_type, peer_addr) orelse {
                    self.db.signed_writes_rejected +|= 1;
                    return .{};
                };
                if (!entry.has_csrk) {
                    self.db.signed_writes_rejected +|= 1;
                    return .{};
                }
                // Enforce attribute `write_sec` against the bonded CSRK's security level.
                if (entry.security == .none or !entry.security.meets(attr.perms.write_sec)) {
                    self.db.signed_writes_rejected +|= 1;
                    return .{};
                }
                const mac_ok = att.verifySignedWriteRaw(raw_pdu, entry.csrk_le) catch false;
                if (!mac_ok) {
                    self.db.signed_writes_rejected +|= 1;
                    return .{};
                }
                if (!entry.checkAndAdvancePeerSignCounter(w.sign_counter)) {
                    self.db.signed_writes_rejected +|= 1;
                    return .{};
                }
                if (attr.on_write) |cb| {
                    if (@backingInt(cb(attr.on_write_ctx, conn_handle, w.handle, w.value)) != 0) {
                        self.db.signed_writes_rejected +|= 1;
                        return .{};
                    }
                }
                try attr.value.set(w.value);
                return .{
                    .response = null,
                    .event = .{ .attr_written = .{ .conn_handle = conn_handle, .attr_handle = w.handle, .len = w.value.len } },
                };
            },

            .prepare_write_req => |w| {
                const attr = self.db.findByHandleConst(w.handle) orelse {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.prepare_write_req, w.handle, .invalid_handle) };
                };
                if (!attr.perms.write or attr.is_cccd) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.prepare_write_req, w.handle, .write_not_permitted) };
                }
                if (checkSecurity(attr.perms.write_sec, sec_level)) |sec_err| {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.prepare_write_req, w.handle, sec_err) };
                }
                if (5 + w.part_value.len > mtu) {
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.prepare_write_req, w.handle, .invalid_attr_value_len) };
                }
                self.db.prepare_queue.enqueue(conn_handle, w.handle, w.offset, w.part_value) catch |err| {
                    const code: att.ErrorCode = if (err == error.QueueFull) .prepare_queue_full else .invalid_attr_value_len;
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.prepare_write_req, w.handle, code) };
                };
                return .{ .response = try att.encode(rsp_buf, .{ .prepare_write_rsp = .{
                    .handle = w.handle,
                    .offset = w.offset,
                    .part_value = w.part_value,
                } }, mtu) };
            },

            .execute_write_req => |w| {
                if (w.flags == 0x00) {
                    self.db.prepare_queue.clearConnection(conn_handle);
                    return .{ .response = try att.encode(rsp_buf, .execute_write_rsp, mtu) };
                }
                return self.commitPreparedWrites(conn_handle, sec_level, mtu, rsp_buf);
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

    fn assemblePreparedValue(
        queue: *const att_pipeline.PrepareQueue,
        conn_handle: u12,
        attr_handle: u16,
        out: *types.StaticBuf(max_attr_value_len),
    ) void {
        out.len = 0;
        for (&queue.entries) |*entry| {
            if (!entry.in_use or entry.conn_handle != conn_handle or entry.attr_handle != attr_handle) continue;
            const end_off: usize = @as(usize, entry.offset) + entry.part.len;
            @memcpy(out.data[entry.offset..end_off], entry.part.slice());
            if (end_off > out.len) out.len = end_off;
        }
    }

    fn commitPreparedWrites(
        self: *Server,
        conn_handle: u12,
        sec_level: SecurityLevel,
        mtu: u16,
        rsp_buf: []u8,
    ) BleError!ServerResult {
        var handles: [att_pipeline.max_prepare_entries]u16 = @splat(0);
        var handle_lens: [att_pipeline.max_prepare_entries]u16 = @splat(0);
        var handle_n: usize = 0;

        for (&self.db.prepare_queue.entries) |*entry| {
            if (!entry.in_use or entry.conn_handle != conn_handle) continue;
            const attr = self.db.findByHandleConst(entry.attr_handle) orelse {
                self.db.prepare_queue.clearConnection(conn_handle);
                return .{ .response = try att.encodeError(rsp_buf, att.Opcode.execute_write_req, entry.attr_handle, .invalid_handle) };
            };
            if (!attr.perms.write or attr.is_cccd) {
                self.db.prepare_queue.clearConnection(conn_handle);
                return .{ .response = try att.encodeError(rsp_buf, att.Opcode.execute_write_req, entry.attr_handle, .write_not_permitted) };
            }
            if (checkSecurity(attr.perms.write_sec, sec_level)) |sec_err| {
                self.db.prepare_queue.clearConnection(conn_handle);
                return .{ .response = try att.encodeError(rsp_buf, att.Opcode.execute_write_req, entry.attr_handle, sec_err) };
            }

            var slot_idx: ?usize = null;
            for (0..handle_n) |i| {
                if (handles[i] == entry.attr_handle) {
                    slot_idx = i;
                    break;
                }
            }
            if (slot_idx == null) {
                slot_idx = handle_n;
                handles[handle_n] = entry.attr_handle;
                handle_lens[handle_n] = 0;
                handle_n += 1;
            }
            const idx = slot_idx.?;
            if (entry.offset > handle_lens[idx]) {
                self.db.prepare_queue.clearConnection(conn_handle);
                return .{ .response = try att.encodeError(rsp_buf, att.Opcode.execute_write_req, entry.attr_handle, .invalid_offset) };
            }
            const end_off: usize = @as(usize, entry.offset) + entry.part.len;
            if (end_off > max_attr_value_len) {
                self.db.prepare_queue.clearConnection(conn_handle);
                return .{ .response = try att.encodeError(rsp_buf, att.Opcode.execute_write_req, entry.attr_handle, .invalid_attr_value_len) };
            }
            if (end_off > handle_lens[idx]) handle_lens[idx] = @intCast(end_off);
        }

        // Assemble one attribute at a time into a single scratch buffer to avoid ~2.2 KiB stack staging.
        var stage_buf: types.StaticBuf(max_attr_value_len) = .{};

        // Validate all on_write callbacks before committing any attribute (atomic).
        for (0..handle_n) |i| {
            const attr = self.db.findByHandleConst(handles[i]).?;
            if (attr.on_write) |cb| {
                assemblePreparedValue(&self.db.prepare_queue, conn_handle, handles[i], &stage_buf);
                const status = cb(attr.on_write_ctx, conn_handle, handles[i], stage_buf.slice());
                if (@backingInt(status) != 0) {
                    self.db.prepare_queue.clearConnection(conn_handle);
                    return .{ .response = try att.encodeError(rsp_buf, att.Opcode.execute_write_req, handles[i], status) };
                }
            }
        }

        // Commit atomically and clear prepare queue.
        var last_handle: u16 = 0;
        var last_len: usize = 0;
        for (0..handle_n) |i| {
            const attr = self.db.findByHandle(handles[i]).?;
            assemblePreparedValue(&self.db.prepare_queue, conn_handle, handles[i], &stage_buf);
            try attr.value.set(stage_buf.slice());
            last_handle = handles[i];
            last_len = stage_buf.len;
        }
        self.db.prepare_queue.clearConnection(conn_handle);
        return .{
            .response = try att.encode(rsp_buf, .execute_write_rsp, mtu),
            .event = if (handle_n > 0) .{ .attr_written = .{
                .conn_handle = conn_handle,
                .attr_handle = last_handle,
                .len = last_len,
            } } else null,
        };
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

pub const DiscoveredService = discovery.DiscoveredService;
pub const DiscoveredChar = discovery.DiscoveredChar;
pub const DiscoveredDescriptor = discovery.DiscoveredDescriptor;
pub const HandleRange = discovery.HandleRange;
pub const Client = discovery.Client;
pub const DiscoveryClient = discovery.DiscoveryClient;
pub const DiscoveryPhase = discovery.DiscoveryPhase;

test {
    std.testing.refAllDecls(att_gatt_tests);
}

const att_gatt_tests = struct {
    const ble = @import("root.zig");

    const testing = std.testing;
    const t_att = ble.att;
    const gatt = ble.gatt;
    const t_types = ble.types;

    test "ATT PDU encode/decode round-trip" {
        var buf: [64]u8 = undefined;
        const req = try t_att.encode(&buf, .{ .exchange_mtu_req = .{ .client_rx_mtu = 247 } }, 23);
        try testing.expectEqualSlices(u8, &.{ 0x02, 0xF7, 0x00 }, req);
        const dec = try t_att.decode(req);
        try testing.expectEqual(@as(u16, 247), dec.exchange_mtu_req.client_rx_mtu);

        const w = try t_att.encode(&buf, .{ .write_req = .{ .handle = 0x0012, .value = "hello" } }, 23);
        const wd = try t_att.decode(w);
        try testing.expectEqual(@as(u16, 0x0012), wd.write_req.handle);
        try testing.expectEqualSlices(u8, "hello", wd.write_req.value);
    }

    test "Static GATT DB discovery, read/blob/write, CCCD notify/indicate, and security checks" {
        var db = gatt.Database{};
        try db.initStandardServices("EK-RA8D2", 87);

        // Add a custom 128-bit service with an encrypted-read/authenticated-write char.
        const custom_svc_uuid = t_types.Uuid.from128(.{
            0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80,
            0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0, 0x01,
        });
        const custom_chr_uuid = t_types.Uuid.from128(.{
            0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80,
            0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0, 0x02,
        });
        _ = try db.addPrimaryService(custom_svc_uuid);
        const sec_char = try db.addCharacteristic(
            custom_chr_uuid,
            gatt.CharProp.read | gatt.CharProp.write | gatt.CharProp.write_without_rsp | gatt.CharProp.indicate,
            .{
                .read = true,
                .write = true,
                .write_no_rsp = true,
                .read_sec = .encrypted,
                .write_sec = .lesc_authenticated,
            },
            "ABCDEFGHIJKLMNOPQRSTUVWXYZ012345",
        );

        var srv = gatt.Server{ .db = &db };
        var conn_mtu: u16 = 23;
        var req_buf: [64]u8 = undefined;
        var rsp_buf: [t_types.max_att_mtu]u8 = undefined;

        // 1. Exchange MTU
        const mtu_req = try gatt.Client.buildExchangeMtu(&req_buf, 128);
        const mtu_res = try srv.handlePdu(1, &conn_mtu, .none, mtu_req, &rsp_buf);
        try testing.expectEqual(@as(u16, 128), conn_mtu);
        try testing.expectEqual(@as(u16, t_types.max_att_mtu), (try t_att.decode(mtu_res.response.?)).exchange_mtu_rsp.server_rx_mtu);
        try testing.expectEqual(@as(u16, 128), mtu_res.event.?.mtu_changed.mtu);

        // 2. Discover Primary Services (16-bit group first: GAP, GATT, BAS)
        const dsvc_req = try gatt.Client.buildDiscoverPrimaryServices(&req_buf, 1, 0xFFFF, conn_mtu);
        const dsvc_res = try srv.handlePdu(1, &conn_mtu, .none, dsvc_req, &rsp_buf);
        const dsvc_pdu = (try t_att.decode(dsvc_res.response.?)).read_by_group_type_rsp;
        var svcs: [8]gatt.DiscoveredService = undefined;
        const n_svcs = try gatt.Client.parsePrimaryServices(dsvc_pdu.entry_len, dsvc_pdu.data, &svcs);
        try testing.expectEqual(@as(usize, 3), n_svcs);
        try testing.expect(svcs[0].uuid.eql(t_types.Uuid.from16(gatt.Uuid16.gap_service)));
        try testing.expect(svcs[1].uuid.eql(t_types.Uuid.from16(gatt.Uuid16.gatt_service)));
        try testing.expect(svcs[2].uuid.eql(t_types.Uuid.from16(gatt.Uuid16.battery_service)));

        // Discover 128-bit custom service starting after BAS end_handle.
        const dsvc2_req = try gatt.Client.buildDiscoverPrimaryServices(&req_buf, svcs[2].end_handle + 1, 0xFFFF, conn_mtu);
        const dsvc2_res = try srv.handlePdu(1, &conn_mtu, .none, dsvc2_req, &rsp_buf);
        const dsvc2_pdu = (try t_att.decode(dsvc2_res.response.?)).read_by_group_type_rsp;
        const n_svcs2 = try gatt.Client.parsePrimaryServices(dsvc2_pdu.entry_len, dsvc2_pdu.data, &svcs);
        try testing.expectEqual(@as(usize, 1), n_svcs2);
        try testing.expect(svcs[0].uuid.eql(custom_svc_uuid));

        // 3. Read GAP Device Name & Battery Level
        const rd_name = try gatt.Client.buildRead(&req_buf, db.device_name_handle, conn_mtu);
        const rd_name_rsp = (try t_att.decode((try srv.handlePdu(1, &conn_mtu, .none, rd_name, &rsp_buf)).response.?)).read_rsp;
        try testing.expectEqualSlices(u8, "EK-RA8D2", rd_name_rsp.value);

        const rd_bas = try gatt.Client.buildRead(&req_buf, db.battery_level_handle, conn_mtu);
        const rd_bas_rsp = (try t_att.decode((try srv.handlePdu(1, &conn_mtu, .none, rd_bas, &rsp_buf)).response.?)).read_rsp;
        try testing.expectEqualSlices(u8, &.{87}, rd_bas_rsp.value);

        // 4. Notification denied before CCCD subscribe, allowed after CCCD write.
        try testing.expectError(error.PermissionDenied, srv.buildNotification(1, db.battery_level_handle, &.{80}, conn_mtu, &rsp_buf));
        const sub_req = try gatt.Client.buildWrite(&req_buf, db.battery_cccd_handle, &.{ 0x01, 0x00 }, conn_mtu);
        const sub_res = try srv.handlePdu(1, &conn_mtu, .none, sub_req, &rsp_buf);
        try testing.expectEqual(t_att.Pdu.write_rsp, try t_att.decode(sub_res.response.?));
        try testing.expectEqual(@as(u16, gatt.CccdBits.notify), sub_res.event.?.subscribe.cccd_bits);
        const ntf = try srv.buildNotification(1, db.battery_level_handle, &.{80}, conn_mtu, &rsp_buf);
        try testing.expectEqualSlices(u8, &.{80}, (try t_att.decode(ntf)).handle_value_ntf.value);

        // 5. Security enforcement on encrypted/authenticated custom characteristic.
        const rd_sec = try gatt.Client.buildRead(&req_buf, sec_char.value_handle, conn_mtu);
        const denied_rd = (try t_att.decode((try srv.handlePdu(1, &conn_mtu, .none, rd_sec, &rsp_buf)).response.?)).error_rsp;
        try testing.expectEqual(t_att.ErrorCode.insufficient_encryption, denied_rd.err_code);

        // Read Blob works once encrypted.
        const rd_blob = try gatt.Client.buildReadBlob(&req_buf, sec_char.value_handle, 26, conn_mtu);
        const blob_rsp = (try t_att.decode((try srv.handlePdu(1, &conn_mtu, .encrypted, rd_blob, &rsp_buf)).response.?)).read_blob_rsp;
        try testing.expectEqualSlices(u8, "012345", blob_rsp.part_value);

        // Write requires LESC authenticated -> denied with mere .encrypted, allowed with .lesc_authenticated.
        const wr_sec = try gatt.Client.buildWrite(&req_buf, sec_char.value_handle, "secret!", conn_mtu);
        const denied_wr = (try t_att.decode((try srv.handlePdu(1, &conn_mtu, .encrypted, wr_sec, &rsp_buf)).response.?)).error_rsp;
        try testing.expectEqual(t_att.ErrorCode.insufficient_authentication, denied_wr.err_code);

        const ok_wr = try srv.handlePdu(1, &conn_mtu, .lesc_authenticated, wr_sec, &rsp_buf);
        try testing.expectEqual(t_att.Pdu.write_rsp, try t_att.decode(ok_wr.response.?));
        try testing.expectEqualSlices(u8, "secret!", try db.getValue(sec_char.value_handle));
    }

    test "adversarial GATT: find_by_type_value enforces read/security, prepare_write rejects MTU overflow, DiscoveryClient rejects regressing handles" {
        var db = gatt.Database{};
        const svc_uuid = t_types.Uuid.from16(0xFFE0);
        const secret_uuid = t_types.Uuid.from16(0xFFE1);
        const write_uuid = t_types.Uuid.from16(0xFFE2);
        _ = try db.addPrimaryService(svc_uuid);
        const sec_ch = try db.addCharacteristic(secret_uuid, gatt.CharProp.read, .{
            .read = true,
            .read_sec = .lesc_authenticated,
        }, "SECRET");
        const wr_only = try db.addCharacteristic(write_uuid, gatt.CharProp.write, .{
            .read = false,
            .write = true,
        }, "HIDDEN");

        var srv = gatt.Server{ .db = &db };
        var req_buf: [64]u8 = undefined;
        var rsp_buf: [64]u8 = undefined;
        var mtu: u16 = 23;

        // Unauthenticated find_by_type_value must NOT reveal secret value.
        const probe1 = try t_att.encode(&req_buf, .{ .find_by_type_value_req = .{
            .start_handle = 0x0001,
            .end_handle = 0xFFFF,
            .attr_type = 0xFFE1,
            .attr_value = "SECRET",
        } }, mtu);
        const rsp1 = (try t_att.decode((try srv.handlePdu(1, &mtu, .none, probe1, &rsp_buf)).response.?)).error_rsp;
        try testing.expectEqual(t_att.ErrorCode.attribute_not_found, rsp1.err_code);

        // Authenticated find_by_type_value succeeds on readable secret attribute.
        const rsp1_ok = (try t_att.decode((try srv.handlePdu(1, &mtu, .lesc_authenticated, probe1, &rsp_buf)).response.?)).find_by_type_value_rsp;
        try testing.expectEqual(@as(usize, 4), rsp1_ok.handles_info.len);
        try testing.expectEqual(sec_ch.value_handle, t_types.readU16Le(rsp1_ok.handles_info[0..2]));

        // Unreadable attribute (read=false) must NEVER match find_by_type_value even at LESC level.
        const probe2 = try t_att.encode(&req_buf, .{ .find_by_type_value_req = .{
            .start_handle = 0x0001,
            .end_handle = 0xFFFF,
            .attr_type = 0xFFE2,
            .attr_value = "HIDDEN",
        } }, mtu);
        const rsp2 = (try t_att.decode((try srv.handlePdu(1, &mtu, .lesc_authenticated, probe2, &rsp_buf)).response.?)).error_rsp;
        try testing.expectEqual(t_att.ErrorCode.attribute_not_found, rsp2.err_code);

        // prepare_write_req exceeding MTU (5 + part_value.len > 23) must fail WITHOUT enqueuing.
        const big_part: [20]u8 = @splat(0xAA);
        const prep_req = try t_att.encode(&req_buf, .{ .prepare_write_req = .{
            .handle = wr_only.value_handle,
            .offset = 0,
            .part_value = &big_part,
        } }, 64);
        const prep_rsp = (try t_att.decode((try srv.handlePdu(1, &mtu, .none, prep_req, &rsp_buf)).response.?)).error_rsp;
        try testing.expectEqual(t_att.ErrorCode.invalid_attr_value_len, prep_rsp.err_code);
        try testing.expectEqual(@as(usize, 0), db.prepare_queue.countForConnection(1));

        // DiscoveryClient must fail instead of looping forever when server returns regressing/invalid service handles.
        var disc = ble.gatt_client.DiscoveryClient{};
        var out_pdu: [64]u8 = undefined;
        _ = try disc.start(1, 23, &out_pdu);
        // Valid first page: 0x0001..0x0005
        const page1 = [_]u8{ 0x01, 0x00, 0x05, 0x00, 0x00, 0x18 };
        const next_req = try disc.onAttPdu(.{ .read_by_group_type_rsp = .{ .entry_len = 6, .data = &page1 } }, 23, &out_pdu);
        try testing.expect(next_req != null);
        // Malicious second page regresses back to 0x0001..0x0005 -> must fail!
        const bad_next = try disc.onAttPdu(.{ .read_by_group_type_rsp = .{ .entry_len = 6, .data = &page1 } }, 23, &out_pdu);
        try testing.expect(bad_next == null);
        try testing.expectEqual(ble.gatt_client.DiscoveryPhase.failed, disc.phase);
    }

    test "commitPreparedWrites handles multi-chunk multi-handle atomic commit and rollback" {
        var db = gatt.Database{};
        _ = try db.addPrimaryService(t_types.Uuid.from16(0xFFE0));
        const c1 = try db.addCharacteristic(
            t_types.Uuid.from16(0xFFE1),
            gatt.CharProp.read | gatt.CharProp.write,
            .{ .read = true, .write = true },
            "OLD1",
        );
        const c2 = try db.addCharacteristic(
            t_types.Uuid.from16(0xFFE2),
            gatt.CharProp.read | gatt.CharProp.write,
            .{ .read = true, .write = true },
            "OLD2",
        );

        const Hooks = struct {
            fn rejectBad(_: ?*anyopaque, _: u12, _: u16, value: []const u8) t_att.ErrorCode {
                return if (std.mem.eql(u8, value, "REJECT")) .invalid_attr_value_len else @fromBackingInt(0);
            }
        };
        db.findByHandle(c2.value_handle).?.on_write = Hooks.rejectBad;

        var srv = gatt.Server{ .db = &db };
        var mtu: u16 = 64;
        var req_buf: [64]u8 = undefined;
        var rsp_buf: [64]u8 = undefined;

        // Multi-chunk write to c1 + single-chunk rejected write to c2 -> atomic rollback!
        const p1 = try gatt.Client.buildPrepareWrite(&req_buf, c1.value_handle, 0, "NEW_", mtu);
        _ = try srv.handlePdu(1, &mtu, .none, p1, &rsp_buf);
        const p2 = try gatt.Client.buildPrepareWrite(&req_buf, c1.value_handle, 4, "VAL1", mtu);
        _ = try srv.handlePdu(1, &mtu, .none, p2, &rsp_buf);
        const p3 = try gatt.Client.buildPrepareWrite(&req_buf, c2.value_handle, 0, "REJECT", mtu);
        _ = try srv.handlePdu(1, &mtu, .none, p3, &rsp_buf);

        const exec_req = try gatt.Client.buildExecuteWrite(&req_buf, true, mtu);
        const exec_res = try srv.handlePdu(1, &mtu, .none, exec_req, &rsp_buf);
        const err_pdu = (try t_att.decode(exec_res.response.?)).error_rsp;
        try testing.expectEqual(t_att.ErrorCode.invalid_attr_value_len, err_pdu.err_code);
        try testing.expectEqual(c2.value_handle, err_pdu.handle);
        try testing.expectEqualStrings("OLD1", try db.getValue(c1.value_handle));
        try testing.expectEqualStrings("OLD2", try db.getValue(c2.value_handle));

        // Now commit valid multi-chunk writes across both handles atomically.
        const q1 = try gatt.Client.buildPrepareWrite(&req_buf, c1.value_handle, 0, "HELLO_", mtu);
        _ = try srv.handlePdu(1, &mtu, .none, q1, &rsp_buf);
        const q2 = try gatt.Client.buildPrepareWrite(&req_buf, c2.value_handle, 0, "OK", mtu);
        _ = try srv.handlePdu(1, &mtu, .none, q2, &rsp_buf);
        const q3 = try gatt.Client.buildPrepareWrite(&req_buf, c1.value_handle, 6, "WORLD", mtu);
        _ = try srv.handlePdu(1, &mtu, .none, q3, &rsp_buf);

        const exec_req2 = try gatt.Client.buildExecuteWrite(&req_buf, true, mtu);
        const ok_res = try srv.handlePdu(1, &mtu, .none, exec_req2, &rsp_buf);
        try testing.expect((try t_att.decode(ok_res.response.?)) == .execute_write_rsp);
        try testing.expectEqualStrings("HELLO_WORLD", try db.getValue(c1.value_handle));
        try testing.expectEqualStrings("OK", try db.getValue(c2.value_handle));
        try testing.expectEqual(@as(usize, 0), db.prepare_queue.countForConnection(1));
    }
};

test "GATT signed_write_cmd enforces attr.perms.write_sec against bond security level" {
    var db = Database{};
    _ = try db.addPrimaryService(Uuid.from16(0xFFE0));
    const ch = try db.addCharacteristic(
        Uuid.from16(0xFFE1),
        CharProp.read | CharProp.auth_signed_writes,
        .{ .read = true, .signed_write = true, .write_sec = .authenticated },
        "init",
    );
    const val_h = ch.value_handle;
    var srv = Server{ .db = &db };
    var bonds = bond_store.BondStore{};
    const peer = BdAddr{ .bytes = .{ 1, 2, 3, 4, 5, 6 } };
    const csrk: [16]u8 = @splat(0x5A);

    // 1. Unauthenticated (.encrypted) bond must be rejected when write_sec == .authenticated.
    bonds.put(.public, peer, @splat(0x11), .encrypted);
    try std.testing.expect(bonds.setPeerCsrk(.public, peer, csrk));

    var pdu_buf: [64]u8 = undefined;
    const raw_pdu = try att.encodeSignedWriteCmd(&pdu_buf, val_h, "hack", csrk, 0, 64);
    var mtu: u16 = 64;
    var rsp_buf: [64]u8 = undefined;
    const res1 = try srv.handlePduWithPeer(1, &mtu, .none, .public, peer, &bonds, raw_pdu, &rsp_buf);
    try std.testing.expect(res1.event == null);
    try std.testing.expectEqual(@as(u32, 1), db.signed_writes_rejected);
    try std.testing.expectEqualStrings("init", db.findByHandleConst(val_h).?.value.slice());

    // 2. Authenticated (.lesc_authenticated) bond succeeds.
    try std.testing.expect(bonds.upsert(.public, peer, @splat(0x22), .lesc_authenticated));
    try std.testing.expect(bonds.setPeerCsrk(.public, peer, csrk));
    const res2 = try srv.handlePduWithPeer(1, &mtu, .none, .public, peer, &bonds, raw_pdu, &rsp_buf);
    try std.testing.expect(res2.event != null and res2.event.? == .attr_written);
    try std.testing.expectEqualStrings("hack", db.findByHandleConst(val_h).?.value.slice());
}
