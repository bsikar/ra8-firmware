//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The dispatch behind `ra8_usb_device_compose` (RA8FW-317): one class entry plus
//! a device identity become the three framework buffers an enumerating stack
//! hands to the host. Every byte still comes out of `descriptor.zig`; this
//! file adds only the choice of encoder and the order the three encodes run
//! in, so a composed framework set is byte-identical to the three calls it
//! replaces.

const std = @import("std");
const descriptor = @import("descriptor.zig");

/// The encoders this dispatch sits on, re-exported so a caller reaches the
/// device shapes and the encoder errors through one import.
pub const desc = descriptor;

/// What a composition may carry. The encoders underneath model exactly one
/// function, so a second entry has nowhere to go.
pub const Limits = struct {
    pub const classes_max: u8 = 1;
};

pub const Error = error{
    /// No class entry, or a kind the encoders do not name.
    InvalidArg,
    /// More entries than `Limits.classes_max`.
    NotSupported,
} || descriptor.Error;

/// The one function a composed device exposes. A tagged union rather than a
/// kind byte beside a bare union, so an unset or unknown kind cannot reach
/// the encoders at all: it is refused on the way in.
pub const Class = union(enum) {
    cdc_acm: descriptor.CdcAcm,
    hid: descriptor.Hid,
    msc: descriptor.Msc,
    dfu: descriptor.Dfu,
};

/// Caller-owned destinations, one slice each. Capacity is the slice length.
pub const Buffers = struct {
    device: []u8,
    strings: []u8,
    langid: []u8,
};

/// Bytes written into each buffer. Fields are published as each encode
/// succeeds, so a later refusal leaves the earlier lengths readable.
pub const Lengths = struct {
    device: usize = 0,
    strings: usize = 0,
    langid: usize = 0,
};

/// Refuse a class count the encoders cannot serve.
pub fn checkCount(count: u8) Error!void {
    if (count == 0) return Error.InvalidArg;
    if (count > Limits.classes_max) return Error.NotSupported;
}

/// Encode the device framework for one class entry.
fn encodeClass(dev: descriptor.Device, class: Class, out: []u8) Error!usize {
    return switch (class) {
        .cdc_acm => |port| descriptor.cdcAcm(dev, port, out),
        .hid => |human| descriptor.hid(dev, human, out),
        .msc => |storage| descriptor.msc(dev, storage, out),
        .dfu => |upgrade| descriptor.dfu(dev, upgrade, out),
    };
}

/// Device framework, string table, LANGID table, in that order. The order is
/// the contract: a caller that refuses partway keeps whatever earlier lengths
/// were already published.
pub fn compose(dev: descriptor.Device, class: Class, out: Buffers, len: *Lengths) Error!void {
    len.device = try encodeClass(dev, class, out.device);
    len.strings = try descriptor.strings(dev, out.strings);
    len.langid = try descriptor.langid(dev.langid, out.langid);
}

// --- tests ---

const test_dev = descriptor.Device{
    .vid = 0x1209,
    .pid = 0x0001,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton",
    .product = "RA8 Board",
    .serial = "0001",
    .langid = 0x0409,
    .max_power_ma = 100,
    .self_powered = false,
    .remote_wakeup = false,
};

const test_port = descriptor.CdcAcm{
    .notify_ep = 0x81,
    .notify_bytes = 16,
    .notify_interval_ms = 16,
    .out_ep = 0x02,
    .in_ep = 0x83,
    .data_bytes = 64,
    .high_speed = false,
};

const test_storage = descriptor.Msc{
    .in_ep = 0x81,
    .out_ep = 0x02,
    .data_bytes = 64,
    .high_speed = false,
};

const test_human = descriptor.Hid{
    .in_ep = 0x81,
    .data_bytes = 8,
    .poll_interval_ms = 10,
    .report_bytes = 63,
    .boot_interface = true,
    .protocol = .keyboard,
};

const test_upgrade = descriptor.Dfu{
    .can_download = true,
    .can_upload = false,
    .manifestation_tolerant = true,
    .will_detach = false,
    .dfu_mode = true,
    .detach_timeout_ms = 1000,
    .transfer_bytes = 256,
    .bcd_dfu = 0x0110,
};

const Buf = struct {
    device: [256]u8 = undefined,
    strings: [256]u8 = undefined,
    langid: [8]u8 = undefined,

    fn buffers(self: *Buf) Buffers {
        return .{
            .device = &self.device,
            .strings = &self.strings,
            .langid = &self.langid,
        };
    }
};

test "zero class entries is an invalid argument" {
    try std.testing.expectError(Error.InvalidArg, checkCount(0));
}

test "one class entry is the one count the encoders serve" {
    try checkCount(1);
}

test "a second class entry is refused as unsupported, not invalid" {
    try std.testing.expectError(Error.NotSupported, checkCount(2));
    try std.testing.expectError(Error.NotSupported, checkCount(255));
}

test "the class ceiling is one function" {
    try std.testing.expectEqual(@as(u8, 1), Limits.classes_max);
}

test "a cdc-acm composition matches the three encodes it replaces" {
    var buf = Buf{};
    var len = Lengths{};
    try compose(test_dev, .{ .cdc_acm = test_port }, buf.buffers(), &len);

    var want_device: [256]u8 = undefined;
    var want_strings: [256]u8 = undefined;
    var want_langid: [8]u8 = undefined;
    const device_len = try descriptor.cdcAcm(test_dev, test_port, &want_device);
    const strings_len = try descriptor.strings(test_dev, &want_strings);
    const langid_len = try descriptor.langid(test_dev.langid, &want_langid);

    try std.testing.expectEqual(device_len, len.device);
    try std.testing.expectEqual(strings_len, len.strings);
    try std.testing.expectEqual(langid_len, len.langid);
    try std.testing.expectEqualSlices(u8, want_device[0..device_len], buf.device[0..len.device]);
    try std.testing.expectEqualSlices(u8, want_strings[0..strings_len], buf.strings[0..len.strings]);
    try std.testing.expectEqualSlices(u8, want_langid[0..langid_len], buf.langid[0..len.langid]);
}

test "the cdc-acm framework is the documented 93 bytes at full speed" {
    var buf = Buf{};
    var len = Lengths{};
    try compose(test_dev, .{ .cdc_acm = test_port }, buf.buffers(), &len);
    try std.testing.expectEqual(@as(usize, 93), len.device);
}

test "each class arm reaches its own encoder" {
    const cases = [_]Class{
        .{ .cdc_acm = test_port },
        .{ .hid = test_human },
        .{ .msc = test_storage },
        .{ .dfu = test_upgrade },
    };
    var seen: [cases.len]usize = undefined;
    for (cases, 0..) |class, i| {
        var buf = Buf{};
        var len = Lengths{};
        try compose(test_dev, class, buf.buffers(), &len);
        try std.testing.expect(len.device > 0);
        // byte 19 is the configuration descriptor's bDescriptorType.
        try std.testing.expectEqual(@as(u8, 0x02), buf.device[19]);
        seen[i] = len.device;
    }
    for (seen[1..]) |other| try std.testing.expect(other != seen[0]);
}

test "every arm writes the same string table and langid" {
    const cases = [_]Class{
        .{ .cdc_acm = test_port },
        .{ .hid = test_human },
        .{ .msc = test_storage },
        .{ .dfu = test_upgrade },
    };
    var first = Buf{};
    var first_len = Lengths{};
    try compose(test_dev, cases[0], first.buffers(), &first_len);
    for (cases[1..]) |class| {
        var buf = Buf{};
        var len = Lengths{};
        try compose(test_dev, class, buf.buffers(), &len);
        try std.testing.expectEqualSlices(
            u8,
            first.strings[0..first_len.strings],
            buf.strings[0..len.strings],
        );
        try std.testing.expectEqualSlices(
            u8,
            first.langid[0..first_len.langid],
            buf.langid[0..len.langid],
        );
    }
}

test "a device buffer too small refuses before anything is written" {
    var small: [8]u8 = undefined;
    var buf = Buf{};
    var len = Lengths{};
    const out = Buffers{
        .device = &small,
        .strings = &buf.strings,
        .langid = &buf.langid,
    };
    try std.testing.expectError(
        descriptor.Error.InvalidSize,
        compose(test_dev, .{ .cdc_acm = test_port }, out, &len),
    );
    try std.testing.expectEqual(@as(usize, 0), len.device);
    try std.testing.expectEqual(@as(usize, 0), len.strings);
}

test "a refusal partway leaves the earlier length published" {
    var small: [2]u8 = undefined;
    var buf = Buf{};
    var len = Lengths{};
    const out = Buffers{
        .device = &buf.device,
        .strings = &small,
        .langid = &buf.langid,
    };
    try std.testing.expectError(
        descriptor.Error.InvalidSize,
        compose(test_dev, .{ .cdc_acm = test_port }, out, &len),
    );
    try std.testing.expectEqual(@as(usize, 93), len.device);
    try std.testing.expectEqual(@as(usize, 0), len.strings);
    try std.testing.expectEqual(@as(usize, 0), len.langid);
}

test "a langid buffer too small still leaves device and strings published" {
    var small: [1]u8 = undefined;
    var buf = Buf{};
    var len = Lengths{};
    const out = Buffers{
        .device = &buf.device,
        .strings = &buf.strings,
        .langid = &small,
    };
    try std.testing.expectError(
        descriptor.Error.InvalidSize,
        compose(test_dev, .{ .msc = test_storage }, out, &len),
    );
    try std.testing.expect(len.device > 0);
    try std.testing.expect(len.strings > 0);
    try std.testing.expectEqual(@as(usize, 0), len.langid);
}

test "lengths start at zero" {
    const len = Lengths{};
    try std.testing.expectEqual(@as(usize, 0), len.device);
    try std.testing.expectEqual(@as(usize, 0), len.strings);
    try std.testing.expectEqual(@as(usize, 0), len.langid);
}

test "the error set carries the encoder's own refusals" {
    const E = Error;
    try std.testing.expectError(E.InvalidArg, checkCount(0));
    var buf = Buf{};
    var len = Lengths{};
    var small: [1]u8 = undefined;
    const out = Buffers{
        .device = &small,
        .strings = &buf.strings,
        .langid = &buf.langid,
    };
    const got = compose(test_dev, .{ .hid = test_human }, out, &len);
    try std.testing.expectError(E.InvalidSize, got);
}

test "a high-speed cdc-acm composition is the longer framework" {
    var fast = test_port;
    fast.high_speed = true;
    var buf = Buf{};
    var len = Lengths{};
    try compose(test_dev, .{ .cdc_acm = fast }, buf.buffers(), &len);
    try std.testing.expectEqual(@as(usize, 103), len.device);
}
