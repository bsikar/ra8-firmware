//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure validation and step sequencing for `ra8_usb_device_open` (RA8FW-317).
//! Contains no middleware externs or C ABI pointers so every rule can be
//! proved off target against minimal fakes.

const std = @import("std");

/// Maximum NUL-terminated class name length copied for stack registration.
pub const class_name_max_len: usize = 63;

/// `ra8_usb_device_port_t` controller selection values.
pub const Port = enum(u8) {
    fs = 0,
    hs = 1,
};

pub const Error = error{
    InvalidArg,
    InvalidState,
};

/// Plain validation snapshot extracted from `ra8_usb_device_open_cfg_t`.
pub const OpenSpec = struct {
    port: u8,
    configuration: u8,
    interface: u8,
    has_pool: bool,
    pool_bytes: u32,
    has_device_cfg: bool,
    has_frameworks: bool,
    has_fs_device: bool,
    fs_device_len: u32,
    has_strings: bool,
    strings_len: u32,
    has_langid: bool,
    langid_len: u32,
    has_hs_device: bool,
    hs_device_len: u32,
    has_ops: bool,
    has_system_init: bool,
    has_device_stack_init: bool,
    has_class_register: bool,
    has_error_cb_register: bool,
    has_dcd_open: bool,
    has_class_driver: bool,
    has_class_name: bool,
    class_name_len: usize,
    has_class_entry: bool,
    has_class_param: bool,
    has_error_cb: bool,
};

/// Validate configuration presence, port rules, ops callbacks, and pairing.
fn validateStatic(spec: OpenSpec) Error!Port {
    const port = std.enums.fromInt(Port, spec.port) orelse return Error.InvalidArg;
    if (spec.configuration == 0) return Error.InvalidArg;
    if (!spec.has_pool or spec.pool_bytes == 0) return Error.InvalidArg;
    if (!spec.has_frameworks) return Error.InvalidArg;
    if (spec.has_hs_device != (spec.hs_device_len != 0)) return Error.InvalidArg;
    if (port == .fs and (spec.has_hs_device or spec.hs_device_len != 0)) return Error.InvalidArg;
    if (!spec.has_ops or !spec.has_system_init or !spec.has_device_stack_init or !spec.has_class_register) {
        return Error.InvalidArg;
    }
    if (spec.has_error_cb and !spec.has_error_cb_register) return Error.InvalidArg;
    if (!spec.has_class_driver or !spec.has_class_name or !spec.has_class_entry or !spec.has_class_param) {
        return Error.InvalidArg;
    }
    if (spec.class_name_len == 0 or spec.class_name_len > class_name_max_len) {
        return Error.InvalidArg;
    }
    return port;
}

/// Validate framework pointers and lengths right before `deviceStackInit`.
fn validateFrameworks(spec: OpenSpec) Error!void {
    if (!spec.has_fs_device or spec.fs_device_len == 0) return Error.InvalidArg;
    if (!spec.has_strings or spec.strings_len == 0) return Error.InvalidArg;
    if (!spec.has_langid or spec.langid_len == 0) return Error.InvalidArg;
}

/// Drive compose (when requested) and the seam callbacks in stack order.
pub fn execute(spec: OpenSpec, backend: anytype) !void {
    _ = try validateStatic(spec);
    if (spec.has_device_cfg) {
        try backend.compose();
    } else {
        try validateFrameworks(spec);
    }
    if (!backend.systemInit()) return Error.InvalidState;
    if (spec.has_error_cb) {
        if (!backend.registerErrorCb()) return Error.InvalidState;
    }
    if (!backend.deviceStackInit()) return Error.InvalidState;
    if (!backend.classRegister()) return Error.InvalidState;
    if (spec.has_dcd_open) {
        if (!backend.dcdOpen()) return Error.InvalidState;
    }
}

// --- tests ---

fn validSpec() OpenSpec {
    return .{
        .port = @backingInt(Port.fs),
        .configuration = 1,
        .interface = 0,
        .has_pool = true,
        .pool_bytes = 16384,
        .has_device_cfg = false,
        .has_frameworks = true,
        .has_fs_device = true,
        .fs_device_len = 93,
        .has_strings = true,
        .strings_len = 56,
        .has_langid = true,
        .langid_len = 2,
        .has_hs_device = false,
        .hs_device_len = 0,
        .has_ops = true,
        .has_system_init = true,
        .has_device_stack_init = true,
        .has_class_register = true,
        .has_error_cb_register = true,
        .has_dcd_open = true,
        .has_class_driver = true,
        .has_class_name = true,
        .class_name_len = 22,
        .has_class_entry = true,
        .has_class_param = true,
        .has_error_cb = false,
    };
}

const SpyBackend = struct {
    log: [8]u8 = @splat(0),
    len: usize = 0,
    fail_on: u8 = 0,

    fn record(self: *SpyBackend, step: u8) bool {
        if (self.fail_on == step) return false;
        self.log[self.len] = step;
        self.len += 1;
        return true;
    }

    pub fn compose(self: *SpyBackend) Error!void {
        if (!self.record('C')) return Error.InvalidState;
    }

    pub fn systemInit(self: *SpyBackend) bool {
        return self.record('S');
    }

    pub fn registerErrorCb(self: *SpyBackend) bool {
        return self.record('E');
    }

    pub fn deviceStackInit(self: *SpyBackend) bool {
        return self.record('D');
    }

    pub fn classRegister(self: *SpyBackend) bool {
        return self.record('R');
    }

    pub fn dcdOpen(self: *SpyBackend) bool {
        return self.record('O');
    }

    fn trace(self: *const SpyBackend) []const u8 {
        return self.log[0..self.len];
    }
};

test "valid FS and HS specifications pass static validation" {
    try std.testing.expectEqual(Port.fs, try validateStatic(validSpec()));

    var hs = validSpec();
    hs.port = @backingInt(Port.hs);
    hs.has_hs_device = true;
    hs.hs_device_len = 103;
    try std.testing.expectEqual(Port.hs, try validateStatic(hs));
}

test "invalid port, zero config, or missing pool fail with InvalidArg" {
    var bad = validSpec();
    bad.port = 2;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.configuration = 0;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.has_pool = false;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.pool_bytes = 0;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));
}

test "FS port with HS framework and mismatched HS pointer/length pair are refused" {
    var bad = validSpec();
    bad.has_hs_device = true;
    bad.hs_device_len = 103;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.port = @backingInt(Port.hs);
    bad.has_hs_device = true;
    bad.hs_device_len = 0;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.port = @backingInt(Port.hs);
    bad.has_hs_device = false;
    bad.hs_device_len = 103;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));
}

test "missing ops callbacks, missing error_cb hook, or bad class descriptor refuse" {
    var bad = validSpec();
    bad.has_ops = false;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.has_system_init = false;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.has_error_cb = true;
    bad.has_error_cb_register = false;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.class_name_len = 0;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.class_name_len = class_name_max_len + 1;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));

    bad = validSpec();
    bad.has_class_param = false;
    try std.testing.expectError(Error.InvalidArg, validateStatic(bad));
}

test "pre-built frameworks require non-null non-zero FS, strings, and langid" {
    var bad = validSpec();
    bad.fs_device_len = 0;
    try std.testing.expectError(Error.InvalidArg, validateFrameworks(bad));

    bad = validSpec();
    bad.strings_len = 0;
    try std.testing.expectError(Error.InvalidArg, validateFrameworks(bad));

    bad = validSpec();
    bad.langid_len = 0;
    try std.testing.expectError(Error.InvalidArg, validateFrameworks(bad));
}

test "execute runs compose, systemInit, errorCb, deviceStackInit, classRegister, dcdOpen in order" {
    var spec = validSpec();
    spec.has_device_cfg = true;
    spec.has_error_cb = true;
    var spy = SpyBackend{};
    try execute(spec, &spy);
    try std.testing.expectEqualStrings("CSEDRO", spy.trace());
}

test "execute omits optional compose, errorCb, and dcdOpen steps when unset" {
    var spec = validSpec();
    spec.has_dcd_open = false;
    var spy = SpyBackend{};
    try execute(spec, &spy);
    try std.testing.expectEqualStrings("SDR", spy.trace());
}

test "execute halts immediately on failing step without invoking later stages" {
    var spec = validSpec();
    spec.has_device_cfg = true;
    spec.has_error_cb = true;

    inline for ([_]struct { step: u8, want: []const u8 }{
        .{ .step = 'C', .want = "" },
        .{ .step = 'S', .want = "C" },
        .{ .step = 'E', .want = "CS" },
        .{ .step = 'D', .want = "CSE" },
        .{ .step = 'R', .want = "CSED" },
        .{ .step = 'O', .want = "CSEDR" },
    }) |tc| {
        var spy = SpyBackend{ .fail_on = tc.step };
        try std.testing.expectError(Error.InvalidState, execute(spec, &spy));
        try std.testing.expectEqualStrings(tc.want, spy.trace());
    }
}
