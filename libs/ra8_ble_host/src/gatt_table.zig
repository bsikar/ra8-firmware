//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Declarative zero-heap GATT Server table builder (`RA8FW-1746`).
//! Allows services, included services, characteristics, automatic CCCDs,
//! custom descriptors, and write callbacks to be declared as static `const`
//! tables and registered atomically into `gatt.Database`.

const std = @import("std");
const types = @import("types.zig");
const gatt = @import("gatt.zig");

const BleError = types.BleError;
const Uuid = types.Uuid;

pub const ServiceKind = enum(u8) {
    primary,
    secondary,
};

pub const DescriptorDef = struct {
    uuid: Uuid,
    perms: gatt.Permissions = .{ .read = true },
    initial_value: []const u8 = &.{},
    handle_out: ?*u16 = null,
};

pub const CharacteristicDef = struct {
    uuid: Uuid,
    props: u8,
    perms: gatt.Permissions = .{ .read = true },
    initial_value: []const u8 = &.{},
    on_write: ?gatt.WriteCallback = null,
    on_write_ctx: ?*anyopaque = null,
    descriptors: []const DescriptorDef = &.{},
    decl_handle_out: ?*u16 = null,
    value_handle_out: ?*u16 = null,
    cccd_handle_out: ?*u16 = null,
};

pub const IncludedServiceDef = struct {
    start_handle: u16,
    end_handle: u16,
    uuid16: ?u16 = null,
    handle_out: ?*u16 = null,
};

pub const ServiceDef = struct {
    uuid: Uuid,
    kind: ServiceKind = .primary,
    included: []const IncludedServiceDef = &.{},
    characteristics: []const CharacteristicDef = &.{},
    handle_out: ?*u16 = null,
    end_handle_out: ?*u16 = null,
};

/// Atomically register a declarative GATT service table into `db`.
/// Rolls back `db` to its prior attribute count if any validation or capacity
/// check fails (e.g. `OutOfResources` or `BufferTooSmall`).
pub fn register(db: *gatt.Database, services: []const ServiceDef) BleError!void {
    const saved_count = db.count;
    const saved_last_svc = db.last_service_idx;
    errdefer {
        for (saved_count..db.count) |i| {
            db.attrs[i] = .{};
        }
        db.count = saved_count;
        db.last_service_idx = saved_last_svc;
        for (services) |svc| {
            if (svc.handle_out) |ptr| ptr.* = 0;
            if (svc.end_handle_out) |ptr| ptr.* = 0;
            for (svc.included) |inc| {
                if (inc.handle_out) |ptr| ptr.* = 0;
            }
            for (svc.characteristics) |ch| {
                if (ch.decl_handle_out) |ptr| ptr.* = 0;
                if (ch.value_handle_out) |ptr| ptr.* = 0;
                if (ch.cccd_handle_out) |ptr| ptr.* = 0;
                for (ch.descriptors) |desc| {
                    if (desc.handle_out) |ptr| ptr.* = 0;
                }
            }
        }
    }

    for (services) |svc| {
        const svc_handle = switch (svc.kind) {
            .primary => try db.addPrimaryService(svc.uuid),
            .secondary => try db.addSecondaryService(svc.uuid),
        };
        if (svc.handle_out) |ptr| ptr.* = svc_handle;

        for (svc.included) |inc| {
            const ih = try db.addIncludedService(inc.start_handle, inc.end_handle, inc.uuid16);
            if (inc.handle_out) |ptr| ptr.* = ih;
        }

        for (svc.characteristics) |ch| {
            const handles = try db.addCharacteristic(ch.uuid, ch.props, ch.perms, ch.initial_value);
            if (ch.on_write) |cb| {
                const attr = db.findByHandle(handles.value_handle) orelse return error.InvalidHandle;
                attr.on_write = cb;
                attr.on_write_ctx = ch.on_write_ctx;
            }
            if (ch.decl_handle_out) |ptr| ptr.* = handles.decl_handle;
            if (ch.value_handle_out) |ptr| ptr.* = handles.value_handle;
            if (ch.cccd_handle_out) |ptr| ptr.* = handles.cccd_handle orelse 0;

            for (ch.descriptors) |desc| {
                const dh = try db.addDescriptor(desc.uuid, desc.perms, desc.initial_value);
                if (desc.handle_out) |ptr| ptr.* = dh;
            }
        }

        if (svc.end_handle_out) |ptr| {
            const attr = db.findByHandleConst(svc_handle) orelse return error.InvalidHandle;
            ptr.* = attr.group_end_handle;
        }
    }
}

/// Fluent builder wrapper around `gatt.Database` for ergonomic procedural tables.
pub const Builder = struct {
    db: *gatt.Database,

    pub fn init(db: *gatt.Database) Builder {
        return .{ .db = db };
    }

    pub fn primaryService(self: Builder, uuid: Uuid) BleError!u16 {
        return self.db.addPrimaryService(uuid);
    }

    pub fn secondaryService(self: Builder, uuid: Uuid) BleError!u16 {
        return self.db.addSecondaryService(uuid);
    }

    pub fn characteristic(self: Builder, def: CharacteristicDef) BleError!gatt.CharHandles {
        const saved_count = self.db.count;
        const saved_last_svc = self.db.last_service_idx;
        const saved_end_handle: u16 = if (saved_last_svc) |idx| self.db.attrs[idx].group_end_handle else 0;
        errdefer {
            for (saved_count..self.db.count) |i| self.db.attrs[i] = .{};
            self.db.count = saved_count;
            self.db.last_service_idx = saved_last_svc;
            if (saved_last_svc) |idx| self.db.attrs[idx].group_end_handle = saved_end_handle;
            if (def.decl_handle_out) |ptr| ptr.* = 0;
            if (def.value_handle_out) |ptr| ptr.* = 0;
            if (def.cccd_handle_out) |ptr| ptr.* = 0;
            for (def.descriptors) |desc| {
                if (desc.handle_out) |ptr| ptr.* = 0;
            }
        }
        const handles = try self.db.addCharacteristic(def.uuid, def.props, def.perms, def.initial_value);
        if (def.on_write) |cb| {
            const attr = self.db.findByHandle(handles.value_handle) orelse return error.InvalidHandle;
            attr.on_write = cb;
            attr.on_write_ctx = def.on_write_ctx;
        }
        if (def.decl_handle_out) |ptr| ptr.* = handles.decl_handle;
        if (def.value_handle_out) |ptr| ptr.* = handles.value_handle;
        if (def.cccd_handle_out) |ptr| ptr.* = handles.cccd_handle orelse 0;
        for (def.descriptors) |desc| {
            const dh = try self.db.addDescriptor(desc.uuid, desc.perms, desc.initial_value);
            if (desc.handle_out) |ptr| ptr.* = dh;
        }
        return handles;
    }
};

const testing = std.testing;

test "Declarative GATT table builder registers services, descriptors, CCCDs, and rolls back on overflow" {
    var db = gatt.Database{};
    var svc_h: u16 = 0;
    var svc_end: u16 = 0;
    var val_h: u16 = 0;
    var cccd_h: u16 = 0;
    var desc_h: u16 = 0;

    const custom_svc = Uuid.from128(.{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xA0, 0xB0, 0xC0, 0x01, 0x00, 0xE0, 0xF0 });
    const custom_ch = Uuid.from128(.{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xA0, 0xB0, 0xC0, 0x02, 0x00, 0xE0, 0xF0 });

    const tbl = [_]ServiceDef{
        .{
            .uuid = custom_svc,
            .handle_out = &svc_h,
            .end_handle_out = &svc_end,
            .characteristics = &.{
                .{
                    .uuid = custom_ch,
                    .props = gatt.CharProp.read | gatt.CharProp.write | gatt.CharProp.notify | gatt.CharProp.auth_signed_writes,
                    .perms = .{ .read = true, .write = true, .signed_write = true },
                    .initial_value = "init-val",
                    .value_handle_out = &val_h,
                    .cccd_handle_out = &cccd_h,
                    .descriptors = &.{
                        .{
                            .uuid = Uuid.from16(gatt.Uuid16.char_user_desc),
                            .initial_value = "Sensor Data",
                            .handle_out = &desc_h,
                        },
                    },
                },
            },
        },
    };

    try register(&db, &tbl);
    try testing.expectEqual(@as(u16, 1), svc_h);
    try testing.expectEqual(@as(u16, 5), svc_end);
    try testing.expectEqual(@as(u16, 3), val_h);
    try testing.expectEqual(@as(u16, 4), cccd_h);
    try testing.expectEqual(@as(u16, 5), desc_h);
    try testing.expectEqualSlices(u8, "init-val", try db.getValue(val_h));
    try testing.expectEqualSlices(u8, "Sensor Data", try db.getValue(desc_h));

    // Rollback on OutOfResources leaves db.count unchanged.
    const prior_count = db.count;
    var huge_chars: [gatt.max_attributes]CharacteristicDef = undefined;
    for (&huge_chars) |*c| {
        c.* = .{ .uuid = Uuid.from16(0x2A00), .props = gatt.CharProp.read };
    }
    var failed_svc_h: u16 = 0xFFFF;
    const overflow_tbl = [_]ServiceDef{.{
        .uuid = Uuid.from16(0x1800),
        .handle_out = &failed_svc_h,
        .characteristics = &huge_chars,
    }};
    try testing.expectError(error.OutOfResources, register(&db, &overflow_tbl));
    try testing.expectEqual(prior_count, db.count);
    try testing.expectEqual(@as(u16, 0), failed_svc_h);
}
