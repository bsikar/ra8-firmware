//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public symbol layer for `ra8_usb_pal`. Exports every `ra8_usb_pal_*`
//! symbol and keeps the Ring-3 `ra8_usb` driver and the
//! logger as link-time seams so host suites substitute their own.

const builtin = @import("builtin");
const std = @import("std");
const core = @import("internal/root.zig");

// The descriptor builders and compose facade ship in the same archive.
// Each export is reached only
// through this block: a file no root imports is never analyzed, so its
// `export fn` never reaches the archive however many tests cover it.
comptime {
    _ = @import("usb_desc.zig");
    _ = @import("usb_compose.zig");
    _ = @import("usb_device_open.zig");
}

const tag = "USBPAL";

// ra8_err_t values used on this surface

const err_ok: u16 = 0;
const err_no_mem: u16 = 0x102;
const err_invalid_arg: u16 = 0x103;
const err_invalid_state: u16 = 0x104;
const err_no_data: u16 = 0x10A;
const err_hw_init_failed: u16 = 0x201;
const err_null_ptr: u16 = 0x504;

// Link-time seams

const log = @import("fw_core").log;
const hal_abi = @import("ra8_hal").abi;
const ra8_log_emit_error = log.emitError;
const ra8_log_emit_error_val = log.emitErrorVal;
const ra8_log_emit_info = log.emitInfo;
const ra8_usb_device_init = hal_abi.ra8_usb_device_init;
const ra8_usb_device_deinit = hal_abi.ra8_usb_device_deinit;
const ra8_usb_device_attach = hal_abi.ra8_usb_device_attach;
fn ra8_usb_attach_handler(speed: u8, fn_ptr: ?UsbEventFn, ctx: ?*anyopaque) void {
    hal_abi.ra8_usb_attach_handler(speed, fn_ptr, ctx);
}

pub const UsbEventFn = *const fn (ctx: ?*anyopaque, speed: u8, status_mask: u16) void;
pub const PalEventFn = *const fn (ctx: ?*anyopaque, speed: u8, event_mask: u16) void;

// Singleton state

const State = struct {
    speed: u8 = 0,
    state: core.PalState = .detached,
    event_fn: ?PalEventFn = null,
    event_ctx: ?*anyopaque = null,
    initialized: bool = false,
    table: core.Table = .{},
};

var local_state: State = .{};
fn getState() *State {
    return &local_state;
}

const is_thumb = (builtin.cpu.arch == .thumb);

fn irqSave() u32 {
    if (comptime is_thumb) {
        const primask = asm volatile ("mrs %[out], primask"
            : [out] "=r" (-> u32),
        );
        asm volatile ("cpsid i" ::: .{ .memory = true });
        return primask;
    }
    return 0;
}

fn irqRestore(primask: u32) void {
    if (comptime is_thumb) {
        if ((primask & 1) == 0) {
            asm volatile ("cpsie i" ::: .{ .memory = true });
        }
    }
}

fn rejectNull(ptr: ?*const anyopaque, message: [:0]const u8) bool {
    if (ptr == null) {
        ra8_log_emit_error(tag, message.ptr);
        return true;
    }
    return false;
}

// Promoted predicates (internal ring/state predicates)

// C23 bool is one byte; use u8 at the exported boundary and return only 0/1.
fn shouldDispatchEvent(
    event_fn: ?*const anyopaque,
    mask: u16,
    none_value: u16,
) u8 {
    return @intFromBool(core.shouldDispatchEvent(event_fn, mask, none_value));
}

fn epOutOfRange(ep_addr: u8, ep_max: u8) u8 {
    return @intFromBool(core.epOutOfRange(ep_addr, ep_max));
}

fn translateEvent(intsts0: u16) u16 {
    return core.translateEvent(intsts0);
}

// ra8_usb event handler installed at init

fn internalUsbEvent(ctx: ?*anyopaque, speed: u8, status_mask: u16) void {
    _ = ctx;
    const saved = irqSave();
    if (!getState().initialized or speed != getState().speed) {
        irqRestore(saved);
        return;
    }
    const pal_mask = core.translateEvent(status_mask);
    const handler = getState().event_fn;
    const handler_ctx = getState().event_ctx;
    irqRestore(saved);
    if (core.shouldDispatchEvent(
        @as(?*const anyopaque, @ptrCast(handler)),
        pal_mask,
        core.event_none,
    )) {
        if (handler) |cb| cb(handler_ctx, speed, pal_mask);
    }
}

// Lifecycle

pub fn ra8_usb_pal_init(speed: u8) u16 {
    if (!core.speedValid(speed)) return err_invalid_arg;

    const usb_err = ra8_usb_device_init(speed);
    if (usb_err != err_ok) {
        ra8_log_emit_error_val(tag, "ra8_usb_device_init failed", usb_err);
        return err_hw_init_failed;
    }

    const saved = irqSave();
    getState().speed = speed;
    getState().state = .detached;
    getState().event_fn = null;
    getState().event_ctx = null;
    getState().table.resetAll();
    getState().initialized = true;
    irqRestore(saved);

    ra8_usb_attach_handler(speed, internalUsbEvent, null);

    ra8_log_emit_info(tag, "PAL ready");
    return err_ok;
}

pub fn ra8_usb_pal_deinit() u16 {
    if (!getState().initialized) return err_invalid_state;

    _ = ra8_usb_device_attach(getState().speed, false);
    ra8_usb_attach_handler(getState().speed, null, null);
    const err = ra8_usb_device_deinit(getState().speed);

    const saved = irqSave();
    getState().initialized = false;
    getState().event_fn = null;
    getState().event_ctx = null;
    getState().state = .detached;
    getState().table.resetAll();
    irqRestore(saved);
    return err;
}

// Match the unchanged C23 bool parameter with its one-byte ABI representation.
pub fn ra8_usb_pal_attach(attached: u8) u16 {
    if (!getState().initialized) return err_invalid_state;

    // `ra8_usb_device_attach` rejects only an invalid controller selector, and
    // a successful init stored a validated one.
    _ = ra8_usb_device_attach(getState().speed, attached != 0);
    getState().state = if (attached != 0) .attached else .detached;
    return err_ok;
}

pub fn ra8_usb_pal_get_state(out_state: ?*u8) u16 {
    if (rejectNull(out_state, "get_state: out_state")) return err_null_ptr;
    if (!getState().initialized) return err_invalid_state;
    out_state.?.* = @backingInt(getState().state);
    return err_ok;
}

// Endpoints

pub fn ra8_usb_pal_ep_open(
    ep_addr_in: u8,
    dir: u8,
    ep_type: u8,
    max_packet: u16,
) u16 {
    const ep_addr = core.maskEpAddr(ep_addr_in);
    if (!getState().initialized) return err_invalid_state;
    if (core.epOutOfRange(ep_addr, core.ep_max)) return err_invalid_arg;
    if (!core.dirValid(dir)) return err_invalid_arg;
    if (!core.typeAndPacketValid(ep_type, max_packet)) return err_invalid_arg;

    getState().table.at(ep_addr).open(
        @fromBackingInt(@intCast(dir)),
        @fromBackingInt(@intCast(ep_type)),
        max_packet,
    );
    return err_ok;
}

pub fn ra8_usb_pal_ep_send(ep_addr_in: u8, data: ?[*]const u8, len: u16) u16 {
    const ep_addr = core.maskEpAddr(ep_addr_in);
    if (!getState().initialized) return err_invalid_state;
    if (core.epOutOfRange(ep_addr, core.ep_max)) return err_invalid_arg;
    if ((len > core.xfer_max) or (data == null and len != 0)) {
        return if (data == null) err_null_ptr else err_invalid_arg;
    }

    const slot = getState().table.at(ep_addr);
    if (!slot.opened) return err_invalid_state;
    if (len > slot.max_packet) return err_invalid_arg;
    if (slot.isFull()) return err_no_mem;

    const payload: []const u8 = if (len > 0) data.?[0..len] else &[_]u8{};
    slot.push(payload) catch return err_no_mem;

    const saved = irqSave();
    const cb = getState().event_fn;
    const cb_ctx = getState().event_ctx;
    const cb_speed = getState().speed;
    irqRestore(saved);
    if (cb) |callback| {
        callback(cb_ctx, cb_speed, core.event_ep_in);
    }
    return err_ok;
}

pub fn ra8_usb_pal_ep_recv(
    ep_addr_in: u8,
    out_buf: ?[*]u8,
    inout_len: ?*u16,
) u16 {
    if (rejectNull(out_buf, "ep_recv: out_buf")) return err_null_ptr;
    if (rejectNull(inout_len, "ep_recv: inout_len")) return err_null_ptr;

    const ep_addr = core.maskEpAddr(ep_addr_in);
    if (!getState().initialized) return err_invalid_state;
    if (core.epOutOfRange(ep_addr, core.ep_max)) return err_invalid_arg;

    const capacity = inout_len.?.*;
    if (capacity == 0) return err_invalid_arg;

    const slot = getState().table.at(ep_addr);
    if (!slot.opened) return err_invalid_state;
    if (slot.isEmpty()) return err_no_data;

    const written = slot.pop(out_buf.?[0..capacity]) catch return err_no_data;
    inout_len.?.* = written;
    return err_ok;
}

pub fn ra8_usb_pal_set_event_handler(
    handler: ?PalEventFn,
    ctx: ?*anyopaque,
) u16 {
    const saved = irqSave();
    defer irqRestore(saved);
    if (!getState().initialized) return err_invalid_state;
    getState().event_fn = handler;
    getState().event_ctx = ctx;
    return err_ok;
}

// Test-only views

pub fn testResetState() void {
    if (!@import("builtin").is_test) @compileError("test-only");
    getState().* = .{};
}

pub fn testState() *State {
    if (!@import("builtin").is_test) @compileError("test-only");
    return getState();
}

pub fn testUsbEventHandler() UsbEventFn {
    if (!@import("builtin").is_test) @compileError("test-only");
    return internalUsbEvent;
}

test "shouldDispatchEvent covers all three MC/DC vectors" {
    var sink: u8 = 0;
    try std.testing.expect(shouldDispatchEvent(null, 0x0001, 0x0000) == 0);
    try std.testing.expect(shouldDispatchEvent(&sink, 0x0001, 0x0000) != 0);
    try std.testing.expect(shouldDispatchEvent(&sink, 0x0000, 0x0000) == 0);
}

test "epOutOfRange and translateEvent match core" {
    try std.testing.expect(epOutOfRange(1, 10) == 0);
    try std.testing.expect(epOutOfRange(0, 10) != 0);
    try std.testing.expect(epOutOfRange(11, 10) != 0);
    try std.testing.expectEqual(core.translateEvent(0), translateEvent(0));
    try std.testing.expectEqual(core.translateEvent(0xFFFF), translateEvent(0xFFFF));
}

test {
    _ = abi_tests;
}

const abi_tests = struct {
    const abi = @import("usb_pal.zig");
    const test_fw_core = @import("fw_core");
    const test_ra8_hal = @import("ra8_hal");

    // INTSTS0 NRDY (bit 9): the one edge bit that translates to a bare error.
    const nrdy: u16 = 1 << 9;
    const speed_fs: u8 = 0;
    const speed_hs: u8 = 1;

    // Log sink

    var log_error_count: u32 = 0;
    var log_info_count: u32 = 0;
    var log_error_val_count: u32 = 0;
    var last_error_message: [*:0]const u8 = "";
    var last_error_value: u32 = 0;

    fn mockLogEmitError(log_tag: [*:0]const u8, message: [*:0]const u8) void {
        _ = log_tag;
        log_error_count += 1;
        last_error_message = message;
    }

    fn mockLogEmitErrorVal(log_tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        _ = log_tag;
        log_error_val_count += 1;
        last_error_message = message;
        last_error_value = value;
    }

    fn mockLogEmitInfo(log_tag: [*:0]const u8, message: [*:0]const u8) void {
        _ = log_tag;
        _ = message;
        log_info_count += 1;
    }

    fn lastErrorIs(expected: []const u8) bool {
        return std.mem.eql(u8, std.mem.span(last_error_message), expected);
    }

    // ra8_usb device-mode fake

    var usb_init_rc: u16 = err_ok;
    var usb_deinit_rc: u16 = err_ok;
    var usb_init_calls: u32 = 0;
    var usb_deinit_calls: u32 = 0;
    var usb_attach_calls: u32 = 0;
    var usb_last_attached: bool = false;
    var usb_handler: ?abi.UsbEventFn = null;
    var usb_handler_speed: u8 = 0xFF;

    fn mockUsbDeviceInit(speed: u8) u16 {
        _ = speed;
        usb_init_calls += 1;
        return usb_init_rc;
    }

    fn mockUsbDeviceDeinit(speed: u8) u16 {
        _ = speed;
        usb_deinit_calls += 1;
        return usb_deinit_rc;
    }

    fn mockUsbDeviceAttach(speed: u8, attached: bool) u16 {
        _ = speed;
        usb_attach_calls += 1;
        usb_last_attached = attached;
        return err_ok;
    }

    fn mockUsbAttachHandler(speed: u8, fn_ptr_raw: ?*const anyopaque, ctx: ?*anyopaque) void {
        const fn_ptr: ?abi.UsbEventFn = if (fn_ptr_raw) |raw| @ptrCast(@alignCast(raw)) else null;
        _ = ctx;
        usb_handler_speed = speed;
        usb_handler = fn_ptr;
    }

    // PAL event sink

    var pal_event_count: u32 = 0;
    var pal_last_mask: u16 = 0;
    var pal_last_speed: u8 = 0xFF;
    var pal_last_ctx: ?*anyopaque = null;

    fn palEvent(ctx: ?*anyopaque, speed: u8, event_mask: u16) void {
        pal_event_count += 1;
        pal_last_ctx = ctx;
        pal_last_speed = speed;
        pal_last_mask = event_mask;
    }

    fn resetAll() void {
        test_fw_core.log.on_error = mockLogEmitError;
        test_fw_core.log.on_error_val = mockLogEmitErrorVal;
        test_fw_core.log.on_info = mockLogEmitInfo;
        test_ra8_hal.abi.on_device_init = mockUsbDeviceInit;
        test_ra8_hal.abi.on_device_deinit = mockUsbDeviceDeinit;
        test_ra8_hal.abi.on_device_attach = mockUsbDeviceAttach;
        test_ra8_hal.abi.on_attach_handler = mockUsbAttachHandler;
        abi.testResetState();
        log_error_count = 0;
        log_info_count = 0;
        log_error_val_count = 0;
        last_error_message = "";
        last_error_value = 0;
        usb_init_rc = err_ok;
        usb_deinit_rc = err_ok;
        usb_init_calls = 0;
        usb_deinit_calls = 0;
        usb_attach_calls = 0;
        usb_last_attached = false;
        usb_handler = null;
        usb_handler_speed = 0xFF;
        pal_event_count = 0;
        pal_last_mask = 0;
        pal_last_speed = 0xFF;
        pal_last_ctx = null;
    }

    fn bringUp() !void {
        resetAll();
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_init(speed_fs));
    }

    fn openBulkIn(ep: u8, max_packet: u16) !void {
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_open(ep, 1, 2, max_packet));
    }

    // init / deinit

    test "init rejects a speed that is neither FS nor HS" {
        resetAll();
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_init(2));
        try std.testing.expectEqual(@as(u32, 0), usb_init_calls);
    }

    test "init brings the driver up and installs the handler" {
        try bringUp();
        try std.testing.expectEqual(@as(u32, 1), usb_init_calls);
        try std.testing.expectEqual(speed_fs, usb_handler_speed);
        try std.testing.expect(usb_handler != null);
        try std.testing.expectEqual(@as(u32, 1), log_info_count);
    }

    test "init at high speed records the negotiated selector" {
        resetAll();
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_init(speed_hs));
        try std.testing.expectEqual(speed_hs, usb_handler_speed);
    }

    test "a failing driver init reports hw_init_failed and logs the driver code" {
        resetAll();
        usb_init_rc = 0x204;
        try std.testing.expectEqual(err_hw_init_failed, abi.ra8_usb_pal_init(speed_fs));
        try std.testing.expectEqual(@as(u32, 1), log_error_val_count);
        try std.testing.expectEqual(@as(u32, 0x204), last_error_value);
        try std.testing.expect(lastErrorIs("ra8_usb_device_init failed"));
    }

    test "a failing driver init leaves the PAL uninitialized" {
        resetAll();
        usb_init_rc = 0x204;
        _ = abi.ra8_usb_pal_init(speed_fs);
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_attach(1));
        try std.testing.expect(usb_handler == null);
    }

    test "init starts detached with no event handler" {
        try bringUp();
        var state: u8 = 0xFF;
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_get_state(&state));
        try std.testing.expectEqual(@as(u8, 0), state);
        try std.testing.expectEqual(@as(u32, 0), pal_event_count);
    }

    test "deinit before init is invalid_state" {
        resetAll();
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_deinit());
        try std.testing.expectEqual(@as(u32, 0), usb_deinit_calls);
    }

    test "deinit detaches, removes the handler and tears the driver down" {
        try bringUp();
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_deinit());
        try std.testing.expect(!usb_last_attached);
        try std.testing.expect(usb_handler == null);
        try std.testing.expectEqual(@as(u32, 1), usb_deinit_calls);
    }

    test "deinit returns the driver's own code and still marks the PAL down" {
        try bringUp();
        usb_deinit_rc = 0x204;
        try std.testing.expectEqual(@as(u16, 0x204), abi.ra8_usb_pal_deinit());
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_attach(1));
    }

    test "deinit clears the installed PAL callback" {
        try bringUp();
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, null);
        _ = abi.ra8_usb_pal_deinit();
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_init(speed_fs));
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, &[_]u8{7}, 1));
        try std.testing.expectEqual(@as(u32, 0), pal_event_count);
    }

    test "deinit empties every endpoint ring" {
        try bringUp();
        try openBulkIn(2, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(2, &[_]u8{1}, 1));
        _ = abi.ra8_usb_pal_deinit();
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_init(speed_fs));
        try openBulkIn(2, 64);
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        try std.testing.expectEqual(err_no_data, abi.ra8_usb_pal_ep_recv(2, &buf, &len));
    }

    // attach / get_state

    test "attach before init is invalid_state" {
        resetAll();
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_attach(1));
    }

    test "attach then detach tracks the cached state" {
        try bringUp();
        var state: u8 = 0xFF;
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_attach(1));
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_get_state(&state));
        try std.testing.expectEqual(@as(u8, 1), state);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_attach(0));
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_get_state(&state));
        try std.testing.expectEqual(@as(u8, 0), state);
    }

    test "attach drives the D+ pull-up through the driver" {
        try bringUp();
        const before = usb_attach_calls;
        _ = abi.ra8_usb_pal_attach(1);
        try std.testing.expectEqual(before + 1, usb_attach_calls);
        try std.testing.expect(usb_last_attached);
    }

    test "get_state rejects a NULL out pointer before the init check" {
        resetAll();
        try std.testing.expectEqual(err_null_ptr, abi.ra8_usb_pal_get_state(null));
        try std.testing.expectEqual(@as(u32, 1), log_error_count);
        try std.testing.expect(lastErrorIs("get_state: out_state"));
    }

    test "get_state before init is invalid_state" {
        resetAll();
        var state: u8 = 0xFF;
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_get_state(&state));
        try std.testing.expectEqual(@as(u8, 0xFF), state);
    }

    // ep_open

    test "ep_open before init is invalid_state" {
        resetAll();
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_ep_open(1, 1, 2, 64));
    }

    test "ep_open rejects endpoint zero and anything past the limit" {
        try bringUp();
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_open(0, 1, 2, 64));
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_open(11, 1, 2, 64));
    }

    test "ep_open accepts the descriptor-shaped address" {
        try bringUp();
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_open(0x83, 1, 2, 64));
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(3, &[_]u8{9}, 1));
    }

    test "ep_open rejects an out-of-range direction" {
        try bringUp();
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_open(1, 2, 2, 64));
    }

    test "ep_open rejects an out-of-range transfer type" {
        try bringUp();
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_open(1, 1, 4, 64));
    }

    test "ep_open rejects a zero or oversize max packet" {
        try bringUp();
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_open(1, 1, 2, 0));
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_open(1, 1, 2, 1025));
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_open(1, 1, 2, 1024));
    }

    test "ep_open guard order: the address is judged before the direction" {
        try bringUp();
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_open(0, 9, 9, 0));
    }

    test "re-opening an endpoint empties its ring" {
        try bringUp();
        try openBulkIn(4, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(4, &[_]u8{1}, 1));
        try openBulkIn(4, 64);
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        try std.testing.expectEqual(err_no_data, abi.ra8_usb_pal_ep_recv(4, &buf, &len));
    }

    test "every endpoint from 1 to the limit opens" {
        try bringUp();
        var ep: u8 = 1;
        while (ep <= 10) : (ep += 1) {
            try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_open(ep, 0, 3, 8));
        }
    }

    // ep_send

    test "ep_send before init is invalid_state" {
        resetAll();
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_ep_send(1, &[_]u8{1}, 1));
    }

    test "ep_send rejects an out-of-range endpoint" {
        try bringUp();
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_send(0, &[_]u8{1}, 1));
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_send(11, &[_]u8{1}, 1));
    }

    test "ep_send reports null_ptr for a NULL buffer with a non-zero length" {
        try bringUp();
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_null_ptr, abi.ra8_usb_pal_ep_send(1, null, 4));
    }

    test "ep_send reports invalid_arg for an oversize length with a real buffer" {
        try bringUp();
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_send(1, &[_]u8{1}, 1025));
    }

    test "ep_send reports null_ptr when both faults are present" {
        try bringUp();
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_null_ptr, abi.ra8_usb_pal_ep_send(1, null, 2000));
    }

    test "ep_send accepts a NULL buffer with a zero length" {
        try bringUp();
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, null, 0));
    }

    test "ep_send on an unopened endpoint is invalid_state" {
        try bringUp();
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_ep_send(5, &[_]u8{1}, 1));
    }

    test "ep_send rejects a packet larger than the endpoint's max" {
        try bringUp();
        try openBulkIn(1, 8);
        const payload: [9]u8 = @splat(0);
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_send(1, &payload, 9));
    }

    test "ep_send fills the ring and then reports no_mem" {
        try bringUp();
        try openBulkIn(1, 64);
        var i: u8 = 0;
        while (i < 4) : (i += 1) {
            try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, &[_]u8{i}, 1));
        }
        try std.testing.expectEqual(err_no_mem, abi.ra8_usb_pal_ep_send(1, &[_]u8{9}, 1));
    }

    test "ep_send fires ep_in on the installed handler" {
        try bringUp();
        var ctx: u32 = 0xC0FFEE;
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, &ctx);
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, &[_]u8{1}, 1));
        try std.testing.expectEqual(@as(u32, 1), pal_event_count);
        try std.testing.expectEqual(@as(u16, 0x0010), pal_last_mask);
        try std.testing.expectEqual(speed_fs, pal_last_speed);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&ctx)), pal_last_ctx);
    }

    test "a rejected ep_send fires no event" {
        try bringUp();
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, null);
        try openBulkIn(1, 8);
        const payload: [9]u8 = @splat(0);
        _ = abi.ra8_usb_pal_ep_send(1, &payload, 9);
        try std.testing.expectEqual(@as(u32, 0), pal_event_count);
    }

    // ep_recv

    test "ep_recv rejects a NULL out buffer first" {
        resetAll();
        var len: u16 = 4;
        try std.testing.expectEqual(err_null_ptr, abi.ra8_usb_pal_ep_recv(1, null, &len));
        try std.testing.expect(lastErrorIs("ep_recv: out_buf"));
    }

    test "ep_recv rejects a NULL length pointer second" {
        resetAll();
        var buf: [4]u8 = undefined;
        try std.testing.expectEqual(err_null_ptr, abi.ra8_usb_pal_ep_recv(1, &buf, null));
        try std.testing.expect(lastErrorIs("ep_recv: inout_len"));
    }

    test "ep_recv null guards run before the init check" {
        resetAll();
        try std.testing.expectEqual(err_null_ptr, abi.ra8_usb_pal_ep_recv(1, null, null));
        try std.testing.expect(lastErrorIs("ep_recv: out_buf"));
    }

    test "ep_recv before init is invalid_state" {
        resetAll();
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_ep_recv(1, &buf, &len));
    }

    test "ep_recv rejects an out-of-range endpoint" {
        try bringUp();
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_recv(0, &buf, &len));
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_recv(11, &buf, &len));
    }

    test "ep_recv rejects a zero capacity" {
        try bringUp();
        try openBulkIn(1, 64);
        var buf: [4]u8 = undefined;
        var len: u16 = 0;
        try std.testing.expectEqual(err_invalid_arg, abi.ra8_usb_pal_ep_recv(1, &buf, &len));
    }

    test "ep_recv on an unopened endpoint is invalid_state" {
        try bringUp();
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_ep_recv(6, &buf, &len));
    }

    test "ep_recv on an empty ring is no_data" {
        try bringUp();
        try openBulkIn(1, 64);
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        try std.testing.expectEqual(err_no_data, abi.ra8_usb_pal_ep_recv(1, &buf, &len));
    }

    test "send then recv round-trips the payload and the length" {
        try bringUp();
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, &[_]u8{ 1, 2, 3 }, 3));
        var buf: [8]u8 = undefined;
        var len: u16 = 8;
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_recv(1, &buf, &len));
        try std.testing.expectEqual(@as(u16, 3), len);
        try std.testing.expectEqualSlices(u8, &[_]u8{ 1, 2, 3 }, buf[0..3]);
    }

    test "ep_recv truncates to the caller's capacity" {
        try bringUp();
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, &[_]u8{ 1, 2, 3, 4, 5 }, 5));
        var buf: [2]u8 = undefined;
        var len: u16 = 2;
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_recv(1, &buf, &len));
        try std.testing.expectEqual(@as(u16, 2), len);
        try std.testing.expectEqualSlices(u8, &[_]u8{ 1, 2 }, buf[0..]);
    }

    test "ep_recv is FIFO and drains the ring" {
        try bringUp();
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, &[_]u8{0xA}, 1));
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, &[_]u8{0xB}, 1));
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        _ = abi.ra8_usb_pal_ep_recv(1, &buf, &len);
        try std.testing.expectEqual(@as(u8, 0xA), buf[0]);
        len = 4;
        _ = abi.ra8_usb_pal_ep_recv(1, &buf, &len);
        try std.testing.expectEqual(@as(u8, 0xB), buf[0]);
        len = 4;
        try std.testing.expectEqual(err_no_data, abi.ra8_usb_pal_ep_recv(1, &buf, &len));
    }

    test "draining the ring makes room for another send" {
        try bringUp();
        try openBulkIn(1, 64);
        var i: u8 = 0;
        while (i < 4) : (i += 1) _ = abi.ra8_usb_pal_ep_send(1, &[_]u8{i}, 1);
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        _ = abi.ra8_usb_pal_ep_recv(1, &buf, &len);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, &[_]u8{0xEE}, 1));
    }

    test "a zero-length packet survives the round trip" {
        try bringUp();
        try openBulkIn(1, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, null, 0));
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_recv(1, &buf, &len));
        try std.testing.expectEqual(@as(u16, 0), len);
    }

    test "ep_recv accepts the descriptor-shaped address" {
        try bringUp();
        try openBulkIn(7, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(0x87, &[_]u8{0x5A}, 1));
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_recv(0x87, &buf, &len));
        try std.testing.expectEqual(@as(u8, 0x5A), buf[0]);
    }

    test "endpoints do not share a ring" {
        try bringUp();
        try openBulkIn(1, 64);
        try openBulkIn(2, 64);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(1, &[_]u8{1}, 1));
        var buf: [4]u8 = undefined;
        var len: u16 = 4;
        try std.testing.expectEqual(err_no_data, abi.ra8_usb_pal_ep_recv(2, &buf, &len));
    }

    // set_event_handler and the installed ra8_usb handler

    test "set_event_handler before init is invalid_state" {
        resetAll();
        try std.testing.expectEqual(err_invalid_state, abi.ra8_usb_pal_set_event_handler(palEvent, null));
    }

    test "set_event_handler accepts NULL as a detach and logs nothing" {
        try bringUp();
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, null);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_set_event_handler(null, null));
        try std.testing.expectEqual(@as(u32, 0), log_error_count);
        try openBulkIn(1, 64);
        _ = abi.ra8_usb_pal_ep_send(1, &[_]u8{1}, 1);
        try std.testing.expectEqual(@as(u32, 0), pal_event_count);
    }

    test "the installed usb handler forwards NRDY as an error event" {
        try bringUp();
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, null);
        usb_handler.?(null, speed_fs, nrdy);
        try std.testing.expectEqual(@as(u32, 1), pal_event_count);
        try std.testing.expectEqual(@as(u16, 0x8000), pal_last_mask);
    }

    test "the installed usb handler drops a snapshot no bit can name" {
        try bringUp();
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, null);
        // CTSQ / DVSQ sub-state bits with no transition bit beside them.
        usb_handler.?(null, speed_fs, 0x0004);
        try std.testing.expectEqual(@as(u32, 0), pal_event_count);
    }

    test "the usb handler drops a clear status (dispatch MC/DC condition 2)" {
        try bringUp();
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, null);
        usb_handler.?(null, speed_fs, 0x0000);
        try std.testing.expectEqual(@as(u32, 0), pal_event_count);
    }

    test "the usb handler drops events with no callback installed (condition 1)" {
        try bringUp();
        usb_handler.?(null, speed_fs, nrdy);
        try std.testing.expectEqual(@as(u32, 0), pal_event_count);
    }

    test "the usb handler drops events from the other controller" {
        try bringUp();
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, null);
        abi.testUsbEventHandler()(null, speed_hs, nrdy);
        try std.testing.expectEqual(@as(u32, 0), pal_event_count);
    }

    test "the usb handler drops events once the PAL is down" {
        try bringUp();
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, null);
        const handler = abi.testUsbEventHandler();
        _ = abi.ra8_usb_pal_deinit();
        handler(null, speed_fs, nrdy);
        try std.testing.expectEqual(@as(u32, 0), pal_event_count);
    }

    test "the usb handler hands the stored context back" {
        try bringUp();
        var ctx: u32 = 42;
        _ = abi.ra8_usb_pal_set_event_handler(palEvent, &ctx);
        usb_handler.?(null, speed_fs, nrdy);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&ctx)), pal_last_ctx);
    }

    test "a full send/recv session over the high-speed controller" {
        resetAll();
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_init(speed_hs));
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_attach(1));
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_open(0x82, 1, 2, 512));
        const payload: [512]u8 = @splat(0x5A);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_send(2, &payload, 512));
        var buf: [512]u8 = undefined;
        var len: u16 = 512;
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_ep_recv(2, &buf, &len));
        try std.testing.expectEqual(@as(u16, 512), len);
        try std.testing.expectEqualSlices(u8, payload[0..], buf[0..]);
        try std.testing.expectEqual(err_ok, abi.ra8_usb_pal_deinit());
    }
};
