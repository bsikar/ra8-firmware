//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB device composite multiplexer (RA8FW-773), ported from
//! ra8_usb_composite.c: interface ownership, class validation and
//! collision checks, SETUP routing by bmRequestType, and the starter
//! step machine. The HAL export is in usb_composite.zig.

const std = @import("std");

pub const ok: u16 = 0;
pub const err_no_mem: u16 = 0x102;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_not_found: u16 = 0x106;
pub const err_exists: u16 = 0x10C;
pub const err_null_ptr: u16 = 0x504;

pub const max_classes: u8 = 4;
pub const max_ifs: u8 = 16;
pub const max_address: u16 = 127;
/// Handler index reported when the composite layer answered itself.
pub const handler_self: u8 = max_classes;

pub const req_type_mask: u8 = 0x60;
pub const req_type_standard: u8 = 0x00;
pub const std_set_address: u8 = 0x05;

pub const InitFn = *const fn (?*anyopaque) callconv(.c) u16;
pub const SetupFn = *const fn (?*anyopaque, *const Setup) callconv(.c) u16;
pub const CloseFn = *const fn (?*anyopaque) callconv(.c) u16;

/// Mirror of ra8_usb_setup_t.
pub const Setup = extern struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,
};

/// Mirror of ra8_usb_composite_class_t.
pub const Class = extern struct {
    first: u8 = 0,
    count: u8 = 0,
    init: ?InitFn = null,
    handle_setup: ?SetupFn = null,
    close: ?CloseFn = null,
    ctx: ?*anyopaque = null,
};

comptime {
    const p = @sizeOf(usize);
    std.debug.assert(@sizeOf(Setup) == 8);
    std.debug.assert(@offsetOf(Class, "init") == p);
    std.debug.assert(@offsetOf(Class, "ctx") == 4 * p);
    std.debug.assert(@sizeOf(Class) == 5 * p);
}

pub const Phase = enum(u8) { idle, setup_rx, std_dispatch, class_dispatch, done };

/// The C s_state.
pub const Mux = struct {
    initialized: bool = false,
    speed: u8 = 0,
    phase: Phase = .idle,
    class_count: u8 = 0,
    classes: [max_classes]Class = @splat(.{}),
    owner_plus_one: [max_ifs]u8 = @splat(0),
    device_desc: ?[*]const u8 = null,
    config_desc: ?[*]const u8 = null,
    last_handler: u8 = handler_self,

    /// State init() leaves behind for `speed`.
    pub fn fresh(speed: u8) Mux {
        return .{ .initialized = true, .speed = speed };
    }

    /// Close's reset: keeps classes[], phase and last_handler like the C.
    pub fn shut(m: *Mux) void {
        m.initialized = false;
        m.class_count = 0;
        m.device_desc = null;
        m.config_desc = null;
        m.owner_plus_one = @splat(0);
    }

    /// First failing check of register_class after the init guard.
    pub fn admit(m: *const Mux, cl: *const Class) ?u16 {
        if (validate(cl)) |e| return e;
        if (m.class_count >= max_classes) return err_no_mem;
        if (m.collides(cl)) return err_exists;
        return null;
    }

    pub fn collides(m: *const Mux, cl: *const Class) bool {
        if (@as(u16, cl.first) + cl.count > max_ifs) return true;
        for (0..cl.count) |i| {
            if (m.owner_plus_one[cl.first + i] != 0) return true;
        }
        return false;
    }

    /// Stores the class and marks its interfaces; returns its slot.
    pub fn claim(m: *Mux, cl: *const Class) u8 {
        const slot = m.class_count;
        m.classes[slot] = cl.*;
        for (0..cl.count) |i| m.owner_plus_one[cl.first + i] = slot + 1;
        m.class_count = slot + 1;
        return slot;
    }

    pub fn owner(m: *const Mux, if_num: u8) ?u8 {
        if (if_num >= max_ifs) return null;
        const slot = m.owner_plus_one[if_num];
        if (slot == 0) return null;
        return slot - 1;
    }

    pub fn step(m: *Mux) void {
        m.phase = switch (m.phase) {
            .idle => .setup_rx,
            .setup_rx => .std_dispatch,
            .std_dispatch => .class_dispatch,
            .class_dispatch => .done,
            .done => .idle,
        };
    }
};

pub fn validate(cl: *const Class) ?u16 {
    if (cl.init == null or cl.handle_setup == null or cl.close == null) return err_null_ptr;
    if (cl.count == 0) return err_invalid_arg;
    if (@as(u16, cl.first) + cl.count > max_ifs) return err_invalid_arg;
    return null;
}

pub fn isStandard(s: *const Setup) bool {
    return s.bm_request_type & req_type_mask == req_type_standard;
}

/// Interface number a class request targets (wIndex low byte).
pub fn interfaceOf(s: *const Setup) u8 {
    return @truncate(s.w_index);
}

pub fn speedOk(speed: u8) bool {
    return speed == 0 or speed == 1;
}

const test_sut = @This();

fn initOk(_: ?*anyopaque) callconv(.c) u16 {
    return 0;
}
fn setupEcho(ctx: ?*anyopaque, s: *const test_sut.Setup) callconv(.c) u16 {
    const raw = ctx orelse return test_sut.err_null_ptr;
    const seen: *u8 = @ptrCast(raw);
    seen.* = s.b_request;
    return 0;
}

fn class(first: u8, count: u8) test_sut.Class {
    return .{ .first = first, .count = count, .init = initOk, .handle_setup = setupEcho, .close = initOk };
}

test "validate: null callbacks, empty and overflowing ranges" {
    var c = class(0, 2);
    try std.testing.expectEqual(@as(?u16, null), test_sut.validate(&c));
    c.close = null;
    try std.testing.expectEqual(@as(?u16, test_sut.err_null_ptr), test_sut.validate(&c));
    try std.testing.expectEqual(@as(?u16, test_sut.err_invalid_arg), test_sut.validate(&class(3, 0)));
    try std.testing.expectEqual(@as(?u16, test_sut.err_invalid_arg), test_sut.validate(&class(15, 2)));
    try std.testing.expectEqual(@as(?u16, null), test_sut.validate(&class(14, 2)));
}

test "claim marks interfaces and owner maps back to the slot" {
    var mux = test_sut.Mux.fresh(1);
    try std.testing.expectEqual(@as(u8, 0), mux.claim(&class(0, 2)));
    try std.testing.expectEqual(@as(u8, 1), mux.claim(&class(2, 1)));
    try std.testing.expectEqual(@as(?u8, 0), mux.owner(1));
    try std.testing.expectEqual(@as(?u8, 1), mux.owner(2));
    try std.testing.expectEqual(@as(?u8, null), mux.owner(3));
    try std.testing.expectEqual(@as(?u8, null), mux.owner(16));
    try std.testing.expectEqual(@as(u8, 2), mux.class_count);
}

test "admit rejects collisions and a full table" {
    var mux = test_sut.Mux.fresh(0);
    _ = mux.claim(&class(4, 2));
    try std.testing.expectEqual(@as(?u16, test_sut.err_exists), mux.admit(&class(5, 1)));
    try std.testing.expectEqual(@as(?u16, null), mux.admit(&class(6, 1)));
    _ = mux.claim(&class(6, 1));
    _ = mux.claim(&class(7, 1));
    _ = mux.claim(&class(8, 1));
    try std.testing.expectEqual(@as(?u16, test_sut.err_no_mem), mux.admit(&class(9, 1)));
}

test "step cycles through the five phases" {
    var mux = test_sut.Mux.fresh(0);
    const order = [_]test_sut.Phase{ .setup_rx, .std_dispatch, .class_dispatch, .done, .idle };
    for (order) |p| {
        mux.step();
        try std.testing.expectEqual(p, mux.phase);
    }
}

test "routing helpers read bmRequestType and wIndex" {
    const std_req = test_sut.Setup{ .bm_request_type = 0x80, .b_request = 6, .w_value = 0, .w_index = 0, .w_length = 18 };
    const cls_req = test_sut.Setup{ .bm_request_type = 0x21, .b_request = 0x20, .w_value = 0, .w_index = 0x0302, .w_length = 7 };
    try std.testing.expect(test_sut.isStandard(&std_req));
    try std.testing.expect(!test_sut.isStandard(&cls_req));
    try std.testing.expectEqual(@as(u8, 2), test_sut.interfaceOf(&cls_req));
}

test "shut clears ownership but keeps the class array" {
    var mux = test_sut.Mux.fresh(1);
    _ = mux.claim(&class(0, 1));
    mux.shut();
    try std.testing.expect(!mux.initialized);
    try std.testing.expectEqual(@as(u8, 0), mux.class_count);
    try std.testing.expectEqual(@as(?u8, null), mux.owner(0));
    try std.testing.expectEqual(@as(u8, 1), mux.classes[0].count);
}

test "class handle_setup callback receives the setup" {
    var seen: u8 = 0;
    var c = class(0, 1);
    c.ctx = &seen;
    const s = test_sut.Setup{ .bm_request_type = 0x21, .b_request = 0x22, .w_value = 0, .w_index = 0, .w_length = 0 };
    const handler = c.handle_setup orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u16, 0), handler(c.ctx, &s));
    try std.testing.expectEqual(@as(u8, 0x22), seen);
}

test "collides treats out-of-range interface spans safely without trapping" {
    const mux = test_sut.Mux.fresh(0);
    try std.testing.expect(mux.collides(&class(15, 2)));
}
