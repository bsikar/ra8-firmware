//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported `ra8_usb_device_compose` entry point for
//! the USB compose ABI. The kind byte beside a bare union becomes a
//! tagged union, the caller's pointer and capacity pairs become slices, and
//! the core's errors become `ra8_err_t` values. Every refusal the C made on
//! this surface is made here, with the same code.

const std = @import("std");
const compose = @import("internal/compose.zig");
const descriptor = @import("internal/descriptor.zig");
const desc_mod = @import("usb_desc.zig");

/// The descriptor membrane, re-exported so a caller of this surface reaches
/// the same C structure mirrors through one import.
pub const desc = desc_mod;

// ra8_err_t values used on this surface

const err_ok: u16 = 0;
const err_invalid_arg: u16 = 0x103;
const err_invalid_size: u16 = 0x105;
const err_not_supported: u16 = 0x107;
const err_range_check_failed: u16 = 0x503;

fn code(err: compose.Error) u16 {
    return switch (err) {
        compose.Error.InvalidArg => err_invalid_arg,
        compose.Error.NotSupported => err_not_supported,
        compose.Error.InvalidSize => err_invalid_size,
        compose.Error.RangeCheck => err_range_check_failed,
    };
}

// Extern layout structs for USB device composition

/// `ra8_usb_class_kind_t`. Zero is the unset value the C refuses.
pub const CKind = enum(u8) {
    none = 0,
    cdc_acm = 1,
    hid = 2,
    msc = 3,
    dfu = 4,
};

/// The payload half of `ra8_usb_class_t`: C's bare union, read through the
/// arm the kind byte names.
pub const CClassBody = extern union {
    cdc_acm: desc_mod.CCdcAcm,
    hid: desc_mod.CHid,
    msc: desc_mod.CMsc,
    dfu: desc_mod.CDfu,
};

/// `ra8_usb_class_t`.
pub const CClass = extern struct {
    kind: u8,
    body: CClassBody,
};

/// `ra8_usb_device_cfg_t`.
pub const CConfig = extern struct {
    desc: ?*const desc_mod.CDevice,
    classes: ?[*]const CClass,
    class_count: u8,
};

/// `ra8_usb_device_frameworks_t`.
pub const CFrameworks = extern struct {
    device: ?[*]u8,
    device_cap: u32,
    device_len: u32,
    strings: ?[*]u8,
    strings_cap: u32,
    strings_len: u32,
    langid: ?[*]u8,
    langid_cap: u32,
    langid_len: u32,
};

comptime {
    const pointer_bytes = @sizeOf(usize);
    std.debug.assert(@offsetOf(CClass, "body") == 2);
    std.debug.assert(@sizeOf(CClass) == 14);
    std.debug.assert(@sizeOf(CClassBody) == 12);
    std.debug.assert(@offsetOf(CConfig, "classes") == pointer_bytes);
    std.debug.assert(@offsetOf(CConfig, "class_count") == 2 * pointer_bytes);
    std.debug.assert(@offsetOf(CFrameworks, "device_cap") == pointer_bytes);
    std.debug.assert(@offsetOf(CFrameworks, "strings") == pointer_bytes + 8);
    std.debug.assert(compose.Limits.classes_max == 1);
}

// C shapes to Zig shapes

/// One class entry as a tagged union. An unset or unknown kind has no arm,
/// which is the C's `default:` refusal.
fn class(entry: *const CClass) compose.Error!compose.Class {
    const kind = std.enums.fromInt(CKind, entry.kind) orelse return compose.Error.InvalidArg;
    return switch (kind) {
        .cdc_acm => .{ .cdc_acm = desc_mod.cdcAcmOf(&entry.body.cdc_acm) },
        .hid => .{ .hid = try desc_mod.hidOf(&entry.body.hid) },
        .msc => .{ .msc = desc_mod.mscOf(&entry.body.msc) },
        .dfu => .{ .dfu = desc_mod.dfuOf(&entry.body.dfu) },
        .none => compose.Error.InvalidArg,
    };
}

/// Every pointer the C checked for NULL, in the C's own order. A missing one
/// is `k_ra8_err_invalid_arg`, not the null-pointer code.
fn buffers(fw: *const CFrameworks) compose.Error!compose.Buffers {
    const device = fw.device orelse return compose.Error.InvalidArg;
    const strings = fw.strings orelse return compose.Error.InvalidArg;
    const langid = fw.langid orelse return compose.Error.InvalidArg;
    return .{
        .device = device[0..fw.device_cap],
        .strings = strings[0..fw.strings_cap],
        .langid = langid[0..fw.langid_cap],
    };
}

/// Publish whatever the core wrote, truncating to the C's `uint32_t` fields.
fn publish(len: compose.Lengths, fw: *CFrameworks) void {
    fw.device_len = @intCast(@min(len.device, std.math.maxInt(u32)));
    fw.strings_len = @intCast(@min(len.strings, std.math.maxInt(u32)));
    fw.langid_len = @intCast(@min(len.langid, std.math.maxInt(u32)));
}

fn run(cfg: *const CConfig, fw: *CFrameworks, len: *compose.Lengths) compose.Error!void {
    const c_dev = cfg.desc orelse return compose.Error.InvalidArg;
    const entries = cfg.classes orelse return compose.Error.InvalidArg;
    try compose.checkCount(cfg.class_count);
    const out = try buffers(fw);
    const model = try desc_mod.deviceOf(c_dev);
    try compose.compose(model, try class(&entries[0]), out, len);
}

pub fn composeNullable(cfg: ?*const CConfig, fw: ?*CFrameworks) u16 {
    const c_cfg = cfg orelse return err_invalid_arg;
    const c_fw = fw orelse return err_invalid_arg;
    var len = compose.Lengths{};
    run(c_cfg, c_fw, &len) catch |err| {
        publish(len, c_fw);
        return code(err);
    };
    publish(len, c_fw);
    return err_ok;
}

// C ABI export

pub fn ra8_usb_device_compose(cfg: ?*const CConfig, fw: ?*CFrameworks) u16 {
    return composeNullable(cfg, fw);
}

test {
    _ = compose_abi_tests;
}

const compose_abi_tests = struct {
    const abi = @import("usb_compose.zig");

    const ra8_usb_desc_build_cdc_acm = abi.desc.ra8_usb_desc_build_cdc_acm;

    var device_buf: [256]u8 = undefined;
    var strings_buf: [256]u8 = undefined;
    var langid_buf: [8]u8 = undefined;

    const dev = abi.desc.CDevice{
        .vid = 0x1209,
        .pid = 0x0001,
        .bcd_device = 0x0100,
        .manufacturer = "Brighton",
        .product = "RA8 Board",
        .serial = "0001",
        .langid = 0x0409,
        .max_power_ma = 100,
        .self_powered = 0,
        .remote_wakeup = 0,
    };

    const cdc = abi.desc.CCdcAcm{
        .notify_ep = 0x81,
        .notify_bytes = 16,
        .notify_interval_ms = 16,
        .out_ep = 0x02,
        .in_ep = 0x83,
        .data_bytes = 64,
        .high_speed = 0,
    };

    fn frameworks() abi.CFrameworks {
        return .{
            .device = &device_buf,
            .device_cap = device_buf.len,
            .device_len = 0,
            .strings = &strings_buf,
            .strings_cap = strings_buf.len,
            .strings_len = 0,
            .langid = &langid_buf,
            .langid_cap = langid_buf.len,
            .langid_len = 0,
        };
    }

    fn oneClass(kind: u8) abi.CClass {
        return .{ .kind = kind, .body = .{ .cdc_acm = cdc } };
    }

    const hid = abi.desc.CHid{
        .in_ep = 0x81,
        .data_bytes = 8,
        .poll_interval_ms = 10,
        .report_bytes = 63,
        .boot_interface = 1,
        .protocol = 1,
    };

    const msc = abi.desc.CMsc{ .in_ep = 0x81, .out_ep = 0x02, .data_bytes = 64, .high_speed = 0 };

    const dfu = abi.desc.CDfu{
        .can_download = 1,
        .can_upload = 0,
        .manifestation_tolerant = 1,
        .will_detach = 0,
        .dfu_mode = 1,
        .detach_timeout_ms = 1000,
        .transfer_bytes = 256,
        .bcd_dfu = 0x0110,
    };

    /// One entry per kind, each carrying the payload its arm actually reads.
    const every_kind = [_]abi.CClass{
        .{ .kind = 1, .body = .{ .cdc_acm = cdc } },
        .{ .kind = 2, .body = .{ .hid = hid } },
        .{ .kind = 3, .body = .{ .msc = msc } },
        .{ .kind = 4, .body = .{ .dfu = dfu } },
    };

    test "a cdc-acm composition succeeds and fills all three lengths" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        try std.testing.expectEqual(err_ok, ra8_usb_device_compose(&cfg, &fw));
        try std.testing.expectEqual(@as(u32, 93), fw.device_len);
        try std.testing.expect(fw.strings_len > 0);
        try std.testing.expectEqual(@as(u32, 2), fw.langid_len);
    }

    test "the composed device framework is the encoder's own bytes" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        try std.testing.expectEqual(err_ok, ra8_usb_device_compose(&cfg, &fw));
        const composed = device_buf[0..fw.device_len];

        var want: [256]u8 = undefined;
        var want_len: u32 = 0;
        try std.testing.expectEqual(
            err_ok,
            ra8_usb_desc_build_cdc_acm(&dev, &cdc, &want, want.len, &want_len),
        );
        try std.testing.expectEqualSlices(u8, want[0..want_len], composed);
    }

    test "a NULL config is an invalid argument, not a null-pointer code" {
        var fw = frameworks();
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(null, &fw));
    }

    test "a NULL frameworks pointer is an invalid argument" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, null));
    }

    test "a NULL device descriptor is refused" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = null, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, &fw));
    }

    test "a NULL class array is refused" {
        const cfg = abi.CConfig{ .desc = &dev, .classes = null, .class_count = 1 };
        var fw = frameworks();
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, &fw));
    }

    test "a zero class count is refused" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 0 };
        var fw = frameworks();
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, &fw));
    }

    test "two class entries are unsupported" {
        const entries = [_]abi.CClass{ oneClass(1), oneClass(1) };
        const cfg = abi.CConfig{ .desc = &dev, .classes = &entries, .class_count = 2 };
        var fw = frameworks();
        try std.testing.expectEqual(err_not_supported, ra8_usb_device_compose(&cfg, &fw));
    }

    test "an unset class kind is refused" {
        const entry = oneClass(0);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, &fw));
    }

    test "a kind above the four the encoders name is refused" {
        const entry = oneClass(5);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, &fw));
        const wild = oneClass(255);
        const wild_cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&wild), .class_count = 1 };
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&wild_cfg, &fw));
    }

    test "each of the four kinds composes" {
        for (every_kind) |entry| {
            const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
            var fw = frameworks();
            try std.testing.expectEqual(err_ok, ra8_usb_device_compose(&cfg, &fw));
            try std.testing.expect(fw.device_len > 0);
            try std.testing.expectEqual(@as(u32, 2), fw.langid_len);
        }
    }

    test "a hid protocol byte outside the published three is refused" {
        var wild = hid;
        wild.protocol = 7;
        const entry = abi.CClass{ .kind = 2, .body = .{ .hid = wild } };
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, &fw));
    }

    test "a NULL device buffer is refused" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        fw.device = null;
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, &fw));
    }

    test "a NULL strings buffer is refused before anything is encoded" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        fw.strings = null;
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, &fw));
        try std.testing.expectEqual(@as(u32, 0), fw.device_len);
    }

    test "a NULL langid buffer is refused" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        fw.langid = null;
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_compose(&cfg, &fw));
    }

    test "a device buffer too small reports the size refusal" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        fw.device_cap = 8;
        try std.testing.expectEqual(err_invalid_size, ra8_usb_device_compose(&cfg, &fw));
        try std.testing.expectEqual(@as(u32, 0), fw.device_len);
    }

    test "a refusal partway still publishes the device length" {
        const entry = oneClass(1);
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        fw.strings_cap = 2;
        try std.testing.expectEqual(err_invalid_size, ra8_usb_device_compose(&cfg, &fw));
        try std.testing.expectEqual(@as(u32, 93), fw.device_len);
        try std.testing.expectEqual(@as(u32, 0), fw.strings_len);
    }

    test "a high-speed entry composes the longer framework" {
        var fast = cdc;
        fast.high_speed = 1;
        const entry = abi.CClass{ .kind = 1, .body = .{ .cdc_acm = fast } };
        const cfg = abi.CConfig{ .desc = &dev, .classes = @ptrCast(&entry), .class_count = 1 };
        var fw = frameworks();
        try std.testing.expectEqual(err_ok, ra8_usb_device_compose(&cfg, &fw));
        try std.testing.expectEqual(@as(u32, 103), fw.device_len);
    }

    test "the class structure keeps the C layout" {
        try std.testing.expectEqual(@as(usize, 14), @sizeOf(abi.CClass));
        try std.testing.expectEqual(@as(usize, 2), @offsetOf(abi.CClass, "body"));
        try std.testing.expectEqual(@as(usize, 12), @sizeOf(abi.CClassBody));
    }

    test "the frameworks structure keeps the C layout" {
        const pointer_bytes = @sizeOf(usize);
        try std.testing.expectEqual(pointer_bytes, @offsetOf(abi.CFrameworks, "device_cap"));
        try std.testing.expectEqual(pointer_bytes + 8, @offsetOf(abi.CFrameworks, "strings"));
        try std.testing.expectEqual(@as(usize, 2 * pointer_bytes), @offsetOf(abi.CConfig, "class_count"));
    }

    test "the kind enumeration matches the header's values" {
        try std.testing.expectEqual(@as(u8, 0), @backingInt(abi.CKind.none));
        try std.testing.expectEqual(@as(u8, 1), @backingInt(abi.CKind.cdc_acm));
        try std.testing.expectEqual(@as(u8, 2), @backingInt(abi.CKind.hid));
        try std.testing.expectEqual(@as(u8, 3), @backingInt(abi.CKind.msc));
        try std.testing.expectEqual(@as(u8, 4), @backingInt(abi.CKind.dfu));
    }
};
