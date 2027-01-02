//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The four device framework builders behind the USB descriptor ABI, plus the
//! string and language-id encoders. Pure: bytes into a caller-owned buffer,
//! no allocation, no middleware-specific types, no global state. Strings arrive as slices;
//! the C membrane in `src/usb_desc.zig` is where `const char*` ends.

const wire = @import("wire.zig");

const Size = wire.Size;
const Limits = wire.Limits;

/// Why a framework could not be encoded.
pub const Error = error{
    /// A field the standard does not allow: a wrong endpoint direction, a
    /// zero packet size, a boot protocol on a non-boot interface.
    InvalidArg,
    /// The buffer is too small for the framework it was asked to hold.
    InvalidSize,
    /// A string is longer than a descriptor can carry, or the power draw is
    /// above what a bus-powered configuration may request.
    RangeCheck,
};

/// Identity and strings shared by every framework.
pub const Device = struct {
    vid: u16 = 0,
    pid: u16 = 0,
    bcd_device: u16 = 0,
    manufacturer: []const u8 = "",
    product: []const u8 = "",
    serial: []const u8 = "",
    langid: u16 = 0,
    max_power_ma: u16 = 0,
    self_powered: bool = false,
    remote_wakeup: bool = false,

    /// The language the strings are published in; zero means US English.
    pub fn effectiveLangid(self: Device) u16 {
        return if (self.langid == 0) wire.Usb.langid_en_us else self.langid;
    }

    /// `bcdDevice`; zero means 1.00.
    pub fn effectiveBcdDevice(self: Device) u16 {
        return if (self.bcd_device == 0) wire.Usb.bcd_device_default else self.bcd_device;
    }

    /// The three string slots in index order.
    pub fn slots(self: Device) [3][]const u8 {
        return .{ self.manufacturer, self.product, self.serial };
    }

    /// `bmAttributes` of this device's one configuration.
    pub fn configAttributes(self: Device) u8 {
        var attributes: u8 = wire.ConfigAttr.base;
        if (self.self_powered) attributes |= wire.ConfigAttr.self_powered;
        if (self.remote_wakeup) attributes |= wire.ConfigAttr.remote_wakeup;
        return attributes;
    }

    /// `bMaxPower`, in the standard's 2 mA units, rounded up.
    pub fn maxPowerUnits(self: Device) u8 {
        return @intCast(@min((@as(u32, self.max_power_ma) + 1) / 2, 255));
    }

    fn check(self: Device) Error!void {
        for (self.slots()) |text| {
            if (text.len > Limits.string_chars_max) return Error.RangeCheck;
        }
        if (self.max_power_ma > wire.Usb.power_ma_max) return Error.RangeCheck;
    }
};

pub const CdcAcm = struct {
    notify_ep: u8,
    notify_bytes: u16,
    notify_interval_ms: u8,
    out_ep: u8,
    in_ep: u8,
    data_bytes: u16,
    high_speed: bool = false,

    fn check(self: CdcAcm) Error!void {
        if (!isIn(self.notify_ep) or !isIn(self.in_ep) or isIn(self.out_ep)) {
            return Error.InvalidArg;
        }
        if (!hasEpNum(self.notify_ep) or !hasEpNum(self.in_ep) or !hasEpNum(self.out_ep)) {
            return Error.InvalidArg;
        }
        if (self.notify_ep == self.in_ep) return Error.InvalidArg;
        if (self.notify_bytes == 0 or self.data_bytes == 0) return Error.InvalidArg;
    }
};

pub const Msc = struct {
    in_ep: u8,
    out_ep: u8,
    data_bytes: u16,
    high_speed: bool = false,

    fn check(self: Msc) Error!void {
        if (!isIn(self.in_ep) or isIn(self.out_ep)) return Error.InvalidArg;
        if (!hasEpNum(self.in_ep) or !hasEpNum(self.out_ep)) return Error.InvalidArg;
        if (self.data_bytes == 0) return Error.InvalidArg;
    }
};

pub const HidProtocol = enum(u8) { none = 0, keyboard = 1, mouse = 2 };

pub const Hid = struct {
    in_ep: u8,
    data_bytes: u16,
    poll_interval_ms: u8,
    report_bytes: u16,
    boot_interface: bool = false,
    protocol: HidProtocol = .none,

    fn check(self: Hid) Error!void {
        if (!isIn(self.in_ep) or !hasEpNum(self.in_ep)) return Error.InvalidArg;
        if (self.data_bytes == 0 or self.report_bytes == 0 or self.poll_interval_ms == 0) {
            return Error.InvalidArg;
        }
        if (!self.boot_interface and self.protocol != .none) return Error.InvalidArg;
    }
};

pub const Dfu = struct {
    can_download: bool = false,
    can_upload: bool = false,
    manifestation_tolerant: bool = false,
    will_detach: bool = false,
    dfu_mode: bool = false,
    detach_timeout_ms: u16 = 0,
    transfer_bytes: u16 = 0,
    bcd_dfu: u16 = 0,

    fn check(self: Dfu) Error!void {
        if (self.transfer_bytes == 0 or self.bcd_dfu == 0) return Error.InvalidArg;
        if (!self.can_download and !self.can_upload) return Error.InvalidArg;
    }

    /// `bmAttributes` of the functional descriptor.
    pub fn attributes(self: Dfu) u8 {
        var bits: u8 = 0;
        if (self.can_download) bits |= wire.DfuAttr.download;
        if (self.can_upload) bits |= wire.DfuAttr.upload;
        if (self.manifestation_tolerant) bits |= wire.DfuAttr.manifestation_tolerant;
        if (self.will_detach) bits |= wire.DfuAttr.will_detach;
        return bits;
    }
};

fn isIn(addr: u8) bool {
    return (addr & wire.Usb.ep_dir_in) != 0;
}

fn hasEpNum(addr: u8) bool {
    return (addr & 0x0F) != 0;
}

/// The language-id framework: one little-endian language code.
pub fn langid(value: u16, out: []u8) Error!usize {
    if (out.len < Limits.langid_bytes) return Error.InvalidSize;
    const id = if (value == 0) wire.Usb.langid_en_us else value;
    out[0] = @truncate(id);
    out[1] = @truncate(id >> 8);
    return Limits.langid_bytes;
}

/// The string framework: one entry per non-empty slot, in index order.
pub fn strings(device: Device, out: []u8) Error!usize {
    for (device.slots()) |text| {
        if (text.len > Limits.string_chars_max) return Error.RangeCheck;
    }
    const indices = [3]u8{
        wire.StringIndex.manufacturer,
        wire.StringIndex.product,
        wire.StringIndex.serial,
    };
    var cursor = wire.Cursor{ .buf = out };
    for (device.slots(), indices) |text, index| {
        if (text.len == 0) continue;
        cursor.stringEntry(device.effectiveLangid(), index, text);
    }
    if (cursor.overflow) return Error.InvalidSize;
    return cursor.len;
}

/// The device descriptor of a composite device, IAD-tagged for CDC-ACM.
fn putCompositeDevice(cursor: *wire.Cursor, device: Device) void {
    cursor.put(Size.device);
    cursor.put(wire.Type.device);
    cursor.put16(wire.Usb.bcd_200);
    cursor.put(wire.Class.misc);
    cursor.put(wire.Class.subclass_common);
    cursor.put(wire.Class.protocol_iad);
    cursor.put(wire.Usb.ep0_max_packet);
    putIdentity(cursor, device);
}

/// The device descriptor of a device whose class lives on its interface.
fn putPerInterfaceDevice(cursor: *wire.Cursor, device: Device) void {
    cursor.put(Size.device);
    cursor.put(wire.Type.device);
    cursor.put16(wire.Usb.bcd_200);
    cursor.put(wire.Class.per_interface);
    cursor.put(0); // bDeviceSubClass
    cursor.put(0); // bDeviceProtocol
    cursor.put(wire.Usb.ep0_max_packet);
    putIdentity(cursor, device);
}

/// The identity tail both device descriptors share: ids, then string slots.
fn putIdentity(cursor: *wire.Cursor, device: Device) void {
    cursor.put16(device.vid);
    cursor.put16(device.pid);
    cursor.put16(device.effectiveBcdDevice());
    const indices = [3]u8{
        wire.StringIndex.manufacturer,
        wire.StringIndex.product,
        wire.StringIndex.serial,
    };
    for (device.slots(), indices) |text, index| {
        cursor.put(if (text.len == 0) 0 else index);
    }
    cursor.put(wire.Usb.num_configs);
}

/// The configuration descriptor's header; `wTotalLength` is backfilled later.
fn putConfigOpen(cursor: *wire.Cursor, device: Device, ifaces: u8) void {
    cursor.put(Size.config);
    cursor.put(wire.Type.config);
    cursor.put16(0); // wTotalLength, patched once the configuration closes
    cursor.put(ifaces);
    cursor.put(wire.Usb.config_value);
    cursor.put(0); // iConfiguration
    cursor.put(device.configAttributes());
    cursor.put(device.maxPowerUnits());
}

/// The four CDC class-specific interface descriptors of an ACM port.
fn putCdcFunctional(cursor: *wire.Cursor) void {
    cursor.put(Size.cdc_header);
    cursor.put(wire.Type.cs_iface);
    cursor.put(wire.CdcSubtype.header);
    cursor.put16(wire.Usb.bcd_cdc_120);

    cursor.put(Size.cdc_call_management);
    cursor.put(wire.Type.cs_iface);
    cursor.put(wire.CdcSubtype.call_management);
    cursor.put(0x01); // bmCapabilities: call management over the data class
    cursor.put(0x01); // bDataInterface

    cursor.put(Size.cdc_acm);
    cursor.put(wire.Type.cs_iface);
    cursor.put(wire.CdcSubtype.acm);
    cursor.put(0x02); // bmCapabilities: line coding and serial state

    cursor.put(Size.cdc_union);
    cursor.put(wire.Type.cs_iface);
    cursor.put(wire.CdcSubtype.functional_union);
    cursor.put(0); // bControlInterface
    cursor.put(1); // bSubordinateInterface0
}

/// The interface-association descriptor tying the two CDC interfaces together.
fn putCdcAssociation(cursor: *wire.Cursor) void {
    cursor.put(Size.iad);
    cursor.put(wire.Type.iad);
    cursor.put(0); // bFirstInterface
    cursor.put(cdc_ifaces);
    cursor.put(wire.Class.cdc);
    cursor.put(wire.Class.subclass_acm);
    cursor.put(wire.Class.protocol_at);
    cursor.put(0); // iFunction
}

const cdc_ifaces: u8 = 2;

/// The HID class descriptor, naming the report descriptor that follows it.
fn putHidClass(cursor: *wire.Cursor, report_bytes: u16) void {
    cursor.put(Size.hid);
    cursor.put(wire.Type.hid);
    cursor.put16(wire.Usb.bcd_hid_111);
    cursor.put(0); // bCountryCode
    cursor.put(1); // bNumDescriptors
    cursor.put(wire.Type.report);
    cursor.put16(report_bytes);
}

/// The DFU functional descriptor.
fn putDfuFunctional(cursor: *wire.Cursor, upgrade: Dfu) void {
    cursor.put(Size.dfu);
    cursor.put(wire.Type.dfu);
    cursor.put(upgrade.attributes());
    cursor.put16(upgrade.detach_timeout_ms);
    cursor.put16(upgrade.transfer_bytes);
    cursor.put16(upgrade.bcd_dfu);
}

fn finish(cursor: *wire.Cursor, config_at: usize) Error!usize {
    if (cursor.overflow) return Error.InvalidSize;
    cursor.patchTotalLength(config_at);
    return cursor.len;
}

/// A CDC-ACM serial port: notify interface plus a bulk data interface.
pub fn cdcAcm(device: Device, cdc: CdcAcm, out: []u8) Error!usize {
    try cdc.check();
    try device.check();

    var cursor = wire.Cursor{ .buf = out };
    putCompositeDevice(&cursor, device);
    if (cdc.high_speed) {
        cursor.qualifier(wire.Class.misc, wire.Class.subclass_common, wire.Class.protocol_iad);
    }

    const config_at = cursor.len;
    putConfigOpen(&cursor, device, cdc_ifaces);
    putCdcAssociation(&cursor);
    cursor.iface(0, 1, wire.Class.cdc, wire.Class.subclass_acm, wire.Class.protocol_at);
    putCdcFunctional(&cursor);
    cursor.endpoint(
        cdc.notify_ep,
        wire.EndpointAttr.interrupt,
        cdc.notify_bytes,
        cdc.notify_interval_ms,
    );
    cursor.iface(1, 2, wire.Class.cdc_data, 0, 0);
    cursor.endpoint(cdc.out_ep, wire.EndpointAttr.bulk, cdc.data_bytes, 0);
    cursor.endpoint(cdc.in_ep, wire.EndpointAttr.bulk, cdc.data_bytes, 0);
    return finish(&cursor, config_at);
}

/// Bulk-only mass storage: one interface, one IN and one OUT endpoint.
pub fn msc(device: Device, storage: Msc, out: []u8) Error!usize {
    try storage.check();
    try device.check();

    var cursor = wire.Cursor{ .buf = out };
    putPerInterfaceDevice(&cursor, device);
    if (storage.high_speed) cursor.qualifier(wire.Class.per_interface, 0, 0);

    const config_at = cursor.len;
    putConfigOpen(&cursor, device, 1);
    cursor.iface(0, 2, wire.Class.msc, wire.Class.subclass_scsi, wire.Class.protocol_bulk_only);
    cursor.endpoint(storage.in_ep, wire.EndpointAttr.bulk, storage.data_bytes, 0);
    cursor.endpoint(storage.out_ep, wire.EndpointAttr.bulk, storage.data_bytes, 0);
    return finish(&cursor, config_at);
}

/// A human-interface device: one interface, one interrupt IN endpoint.
pub fn hid(device: Device, human: Hid, out: []u8) Error!usize {
    try human.check();
    try device.check();

    var cursor = wire.Cursor{ .buf = out };
    putPerInterfaceDevice(&cursor, device);

    const config_at = cursor.len;
    putConfigOpen(&cursor, device, 1);
    cursor.iface(
        0,
        1,
        wire.Class.hid,
        if (human.boot_interface) wire.Class.subclass_boot else 0,
        @backingInt(human.protocol),
    );
    putHidClass(&cursor, human.report_bytes);
    cursor.endpoint(
        human.in_ep,
        wire.EndpointAttr.interrupt,
        human.data_bytes,
        human.poll_interval_ms,
    );
    return finish(&cursor, config_at);
}

/// Device firmware upgrade: one endpoint-less interface plus its functional
/// descriptor, in either the runtime or the DFU-mode protocol.
pub fn dfu(device: Device, upgrade: Dfu, out: []u8) Error!usize {
    try upgrade.check();
    try device.check();

    var cursor = wire.Cursor{ .buf = out };
    putPerInterfaceDevice(&cursor, device);

    const config_at = cursor.len;
    putConfigOpen(&cursor, device, 1);
    cursor.iface(
        0,
        0,
        wire.Class.application,
        wire.Class.subclass_dfu,
        if (upgrade.dfu_mode) wire.Class.protocol_dfu_mode else wire.Class.protocol_dfu_runtime,
    );
    putDfuFunctional(&cursor, upgrade);
    return finish(&cursor, config_at);
}

const std = @import("std");
const testing = std.testing;

const base_device = Device{
    .vid = 0x1234,
    .pid = 0x5678,
    .manufacturer = "Acme",
    .product = "Widget",
    .serial = "0001",
};

const base_cdc = CdcAcm{
    .notify_ep = 0x83,
    .notify_bytes = 8,
    .notify_interval_ms = 255,
    .out_ep = 0x02,
    .in_ep = 0x81,
    .data_bytes = 64,
};

const base_msc = Msc{ .in_ep = 0x81, .out_ep = 0x02, .data_bytes = 64 };

const base_hid = Hid{
    .in_ep = 0x81,
    .data_bytes = 8,
    .poll_interval_ms = 10,
    .report_bytes = 63,
};

const base_dfu = Dfu{
    .can_download = true,
    .detach_timeout_ms = 1000,
    .transfer_bytes = 256,
    .bcd_dfu = 0x0110,
};

fn totalLength(bytes: []const u8, config_at: usize) u16 {
    return @as(u16, bytes[config_at + 2]) | (@as(u16, bytes[config_at + 3]) << 8);
}

test "langid defaults to US English and writes two bytes" {
    var buf: [4]u8 = undefined;
    try testing.expectEqual(@as(usize, 2), try langid(0, &buf));
    try testing.expectEqual(@as(u8, 0x09), buf[0]);
    try testing.expectEqual(@as(u8, 0x04), buf[1]);
}

test "langid keeps a caller's language" {
    var buf: [2]u8 = undefined;
    _ = try langid(0x0407, &buf);
    try testing.expectEqual(@as(u8, 0x07), buf[0]);
    try testing.expectEqual(@as(u8, 0x04), buf[1]);
}

test "langid refuses a buffer under two bytes" {
    var buf: [1]u8 = undefined;
    try testing.expectError(Error.InvalidSize, langid(0, &buf));
}

test "strings encodes one entry per non-empty slot" {
    var buf: [64]u8 = undefined;
    const len = try strings(base_device, &buf);
    try testing.expectEqual(@as(usize, (4 + 4) + (4 + 6) + (4 + 4)), len);
    try testing.expectEqual(@as(u8, 0x09), buf[0]);
    try testing.expectEqual(@as(u8, 0x04), buf[1]);
    try testing.expectEqual(@as(u8, 1), buf[2]);
    try testing.expectEqual(@as(u8, 4), buf[3]);
    try testing.expectEqualStrings("Acme", buf[4..8]);
}

test "strings skips an empty slot and keeps the indices of the rest" {
    var device = base_device;
    device.product = "";
    var buf: [64]u8 = undefined;
    const len = try strings(device, &buf);
    try testing.expectEqual(@as(usize, (4 + 4) + (4 + 4)), len);
    try testing.expectEqual(@as(u8, 3), buf[8 + 2]);
}

test "strings refuses a slot longer than a descriptor can carry" {
    var device = base_device;
    device.product = &@as([65:0]u8, @splat('x'));
    var buf: [256]u8 = undefined;
    try testing.expectError(Error.RangeCheck, strings(device, &buf));
}

test "strings takes a slot of exactly the cap" {
    var device = base_device;
    device.product = &@as([64:0]u8, @splat('x'));
    var buf: [256]u8 = undefined;
    _ = try strings(device, &buf);
}

test "strings refuses a buffer that cannot hold every entry" {
    var buf: [8]u8 = undefined;
    try testing.expectError(Error.InvalidSize, strings(base_device, &buf));
}

test "cdc acm lays down the composite device descriptor" {
    var buf: [128]u8 = undefined;
    const len = try cdcAcm(base_device, base_cdc, &buf);
    try testing.expectEqual(@as(u8, 18), buf[0]);
    try testing.expectEqual(@as(u8, 0x01), buf[1]);
    try testing.expectEqual(@as(u8, 0xEF), buf[4]);
    try testing.expectEqual(@as(u8, 0x02), buf[5]);
    try testing.expectEqual(@as(u8, 0x01), buf[6]);
    try testing.expectEqual(@as(u8, 64), buf[7]);
    try testing.expectEqual(@as(usize, 93), len);
}

test "cdc acm publishes the string indices it was given" {
    var buf: [128]u8 = undefined;
    _ = try cdcAcm(base_device, base_cdc, &buf);
    try testing.expectEqual(@as(u8, 1), buf[14]);
    try testing.expectEqual(@as(u8, 2), buf[15]);
    try testing.expectEqual(@as(u8, 3), buf[16]);
}

test "cdc acm zeroes the index of a slot with no string" {
    var device = base_device;
    device.serial = "";
    var buf: [128]u8 = undefined;
    _ = try cdcAcm(device, base_cdc, &buf);
    try testing.expectEqual(@as(u8, 0), buf[16]);
}

test "cdc acm defaults bcdDevice to 1.00" {
    var buf: [128]u8 = undefined;
    _ = try cdcAcm(base_device, base_cdc, &buf);
    try testing.expectEqual(@as(u8, 0x00), buf[12]);
    try testing.expectEqual(@as(u8, 0x01), buf[13]);
}

test "cdc acm inserts a device qualifier only at high speed" {
    var buf: [128]u8 = undefined;
    const full = try cdcAcm(base_device, base_cdc, &buf);

    var high = base_cdc;
    high.high_speed = true;
    var hs_buf: [128]u8 = undefined;
    const hs = try cdcAcm(base_device, high, &hs_buf);

    try testing.expectEqual(full + 10, hs);
    try testing.expectEqual(@as(u8, 10), hs_buf[18]);
    try testing.expectEqual(@as(u8, 0x06), hs_buf[19]);
}

test "cdc acm patches wTotalLength over the configuration only" {
    var buf: [128]u8 = undefined;
    const len = try cdcAcm(base_device, base_cdc, &buf);
    const config_at: usize = 18;
    try testing.expectEqual(@as(u16, @truncate(len - config_at)), totalLength(&buf, config_at));
}

test "cdc acm rounds bMaxPower up to 2 mA units" {
    var device = base_device;
    device.max_power_ma = 101;
    var buf: [128]u8 = undefined;
    _ = try cdcAcm(device, base_cdc, &buf);
    try testing.expectEqual(@as(u8, 51), buf[18 + 8]);
}

test "cdc acm folds the power flags into bmAttributes" {
    var device = base_device;
    device.self_powered = true;
    device.remote_wakeup = true;
    var buf: [128]u8 = undefined;
    _ = try cdcAcm(device, base_cdc, &buf);
    try testing.expectEqual(@as(u8, 0xE0), buf[18 + 7]);
}

test "cdc acm refuses endpoints pointing the wrong way" {
    var buf: [128]u8 = undefined;
    var wrong = base_cdc;
    wrong.out_ep = 0x82;
    try testing.expectError(
        Error.InvalidArg,
        cdcAcm(base_device, wrong, &buf),
    );

    wrong = base_cdc;
    wrong.notify_ep = 0x03;
    try testing.expectError(
        Error.InvalidArg,
        cdcAcm(base_device, wrong, &buf),
    );
}

test "cdc acm refuses a zero packet size" {
    var buf: [128]u8 = undefined;
    var wrong = base_cdc;
    wrong.data_bytes = 0;
    try testing.expectError(
        Error.InvalidArg,
        cdcAcm(base_device, wrong, &buf),
    );
}

test "cdc acm refuses more power than a configuration may request" {
    var device = base_device;
    device.max_power_ma = 501;
    var buf: [128]u8 = undefined;
    try testing.expectError(
        Error.RangeCheck,
        cdcAcm(device, base_cdc, &buf),
    );
}

test "cdc acm refuses a buffer it would overrun" {
    var buf: [40]u8 = undefined;
    try testing.expectError(
        Error.InvalidSize,
        cdcAcm(base_device, base_cdc, &buf),
    );
}

test "msc publishes a per-interface device and two bulk endpoints" {
    var buf: [128]u8 = undefined;
    const len = try msc(base_device, base_msc, &buf);
    try testing.expectEqual(@as(u8, 0x00), buf[4]);
    try testing.expectEqual(@as(usize, 18 + 9 + 9 + 7 + 7), len);
    try testing.expectEqual(@as(u8, 0x08), buf[18 + 9 + 5]);
    try testing.expectEqual(@as(u8, 0x06), buf[18 + 9 + 6]);
    try testing.expectEqual(@as(u8, 0x50), buf[18 + 9 + 7]);
}

test "msc refuses an IN address on the OUT endpoint" {
    var wrong = base_msc;
    wrong.out_ep = 0x82;
    var buf: [128]u8 = undefined;
    try testing.expectError(Error.InvalidArg, msc(base_device, wrong, &buf));
}

test "msc adds a qualifier at high speed" {
    var high = base_msc;
    high.high_speed = true;
    var buf: [128]u8 = undefined;
    const len = try msc(base_device, high, &buf);
    try testing.expectEqual(@as(usize, 18 + 10 + 9 + 9 + 7 + 7), len);
    try testing.expectEqual(@as(u8, 0x00), buf[18 + 4]);
}

test "hid carries the class descriptor and one interrupt endpoint" {
    var buf: [128]u8 = undefined;
    const len = try hid(base_device, base_hid, &buf);
    try testing.expectEqual(@as(usize, 18 + 9 + 9 + 9 + 7), len);
    const class_at: usize = 18 + 9 + 9;
    try testing.expectEqual(@as(u8, 9), buf[class_at]);
    try testing.expectEqual(@as(u8, 0x21), buf[class_at + 1]);
    try testing.expectEqual(@as(u8, 0x22), buf[class_at + 6]);
    try testing.expectEqual(@as(u8, 63), buf[class_at + 7]);
    try testing.expectEqual(@as(u8, 0x03), buf[class_at + 9 + 3]);
}

test "hid tags a boot interface with its subclass and protocol" {
    var boot = base_hid;
    boot.boot_interface = true;
    boot.protocol = .keyboard;
    var buf: [128]u8 = undefined;
    _ = try hid(base_device, boot, &buf);
    const iface_at: usize = 18 + 9;
    try testing.expectEqual(@as(u8, 0x01), buf[iface_at + 6]);
    try testing.expectEqual(@as(u8, 0x01), buf[iface_at + 7]);
}

test "hid refuses a boot protocol on a non-boot interface" {
    var wrong = base_hid;
    wrong.protocol = .mouse;
    var buf: [128]u8 = undefined;
    try testing.expectError(Error.InvalidArg, hid(base_device, wrong, &buf));
}

test "hid refuses a zero poll interval" {
    var wrong = base_hid;
    wrong.poll_interval_ms = 0;
    var buf: [128]u8 = undefined;
    try testing.expectError(Error.InvalidArg, hid(base_device, wrong, &buf));
}

test "dfu publishes an endpoint-less interface in runtime protocol" {
    var buf: [128]u8 = undefined;
    const len = try dfu(base_device, base_dfu, &buf);
    try testing.expectEqual(@as(usize, 18 + 9 + 9 + 9), len);
    const iface_at: usize = 18 + 9;
    try testing.expectEqual(@as(u8, 0), buf[iface_at + 4]);
    try testing.expectEqual(@as(u8, 0xFE), buf[iface_at + 5]);
    try testing.expectEqual(@as(u8, 0x01), buf[iface_at + 7]);
}

test "dfu switches protocol in dfu mode" {
    var mode = base_dfu;
    mode.dfu_mode = true;
    var buf: [128]u8 = undefined;
    _ = try dfu(base_device, mode, &buf);
    try testing.expectEqual(@as(u8, 0x02), buf[18 + 9 + 7]);
}

test "dfu folds its capabilities into bmAttributes" {
    var all = base_dfu;
    all.can_upload = true;
    all.manifestation_tolerant = true;
    all.will_detach = true;
    try testing.expectEqual(@as(u8, 0x0F), all.attributes());
    var buf: [128]u8 = undefined;
    _ = try dfu(base_device, all, &buf);
    try testing.expectEqual(@as(u8, 0x0F), buf[18 + 9 + 9 + 2]);
}

test "dfu refuses a device that can neither download nor upload" {
    var wrong = base_dfu;
    wrong.can_download = false;
    var buf: [128]u8 = undefined;
    try testing.expectError(Error.InvalidArg, dfu(base_device, wrong, &buf));
}

test "dfu refuses a zero transfer size or version" {
    var buf: [128]u8 = undefined;
    var wrong = base_dfu;
    wrong.transfer_bytes = 0;
    try testing.expectError(Error.InvalidArg, dfu(base_device, wrong, &buf));

    wrong = base_dfu;
    wrong.bcd_dfu = 0;
    try testing.expectError(Error.InvalidArg, dfu(base_device, wrong, &buf));
}

test "every framework fits the published maximum" {
    var buf: [Limits.framework_bytes_max]u8 = undefined;
    _ = try cdcAcm(base_device, base_cdc, &buf);
    _ = try msc(base_device, base_msc, &buf);
    _ = try hid(base_device, base_hid, &buf);
    _ = try dfu(base_device, base_dfu, &buf);
}

test "maxPowerUnits saturates without overflow on u16 max" {
    var d = base_device;
    d.max_power_ma = 65535;
    try testing.expectEqual(@as(u8, 255), d.maxPowerUnits());
    d.max_power_ma = 500;
    try testing.expectEqual(@as(u8, 250), d.maxPowerUnits());
    d.max_power_ma = 0;
    try testing.expectEqual(@as(u8, 0), d.maxPowerUnits());
}

test "classes refuse EP0 addresses and colliding CDC IN endpoints" {
    var buf: [128]u8 = undefined;
    var bad_cdc = base_cdc;
    bad_cdc.notify_ep = 0x80;
    try testing.expectError(Error.InvalidArg, cdcAcm(base_device, bad_cdc, &buf));
    bad_cdc = base_cdc;
    bad_cdc.out_ep = 0x00;
    try testing.expectError(Error.InvalidArg, cdcAcm(base_device, bad_cdc, &buf));
    bad_cdc = base_cdc;
    bad_cdc.notify_ep = bad_cdc.in_ep;
    try testing.expectError(Error.InvalidArg, cdcAcm(base_device, bad_cdc, &buf));

    var bad_msc = base_msc;
    bad_msc.in_ep = 0x80;
    try testing.expectError(Error.InvalidArg, msc(base_device, bad_msc, &buf));
    bad_msc = base_msc;
    bad_msc.out_ep = 0x00;
    try testing.expectError(Error.InvalidArg, msc(base_device, bad_msc, &buf));

    var bad_hid = base_hid;
    bad_hid.in_ep = 0x80;
    try testing.expectError(Error.InvalidArg, hid(base_device, bad_hid, &buf));
}
