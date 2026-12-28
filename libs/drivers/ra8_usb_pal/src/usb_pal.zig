//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public symbol layer for `ra8_usb_pal`. Exports every `ra8_usb_pal_*`
//! symbol and keeps the Ring-3 `ra8_usb` driver and the
//! logger as link-time seams so host suites substitute their own.

const builtin = @import("builtin");
const build_config = @import("build_config");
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

pub const UsbEventFn = *const fn (ctx: ?*anyopaque, speed: u8, status_mask: u16) callconv(.c) void;
pub const PalEventFn = *const fn (ctx: ?*anyopaque, speed: u8, event_mask: u16) callconv(.c) void;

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
const use_archive_state = @hasDecl(build_config, "use_archive_state") and build_config.use_archive_state;
extern fn ra8_usb_pal_state() callconv(.c) *State;

fn getState() *State {
    if (comptime use_archive_state) return ra8_usb_pal_state();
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
fn priv_usb_pal_should_dispatch_event(
    event_fn: ?*const anyopaque,
    mask: u16,
    none_value: u16,
) callconv(.c) u8 {
    return @intFromBool(core.shouldDispatchEvent(event_fn, mask, none_value));
}

fn priv_usb_pal_ep_out_of_range(ep_addr: u8, ep_max: u8) callconv(.c) u8 {
    return @intFromBool(core.epOutOfRange(ep_addr, ep_max));
}

fn priv_usb_pal_translate_event(intsts0: u16) callconv(.c) u16 {
    return core.translateEvent(intsts0);
}

// ra8_usb event handler installed at init

fn internalUsbEvent(ctx: ?*anyopaque, speed: u8, status_mask: u16) callconv(.c) void {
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

pub fn ra8_usb_pal_init(speed: u8) callconv(.c) u16 {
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
) callconv(.c) u16 {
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

pub fn ra8_usb_pal_ep_send(ep_addr_in: u8, data: ?[*]const u8, len: u16) callconv(.c) u16 {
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
) callconv(.c) u16 {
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

fn bridgeState() callconv(.c) *State {
    return &local_state;
}

comptime {
    if (!builtin.is_test) {
        if (use_archive_state) {
            @export(&bridgeState, .{ .name = "ra8_usb_pal_state", .linkage = .weak });
        } else {
            @export(&ra8_usb_pal_init, .{ .name = "ra8_usb_pal_init" });
            @export(&ra8_usb_pal_ep_open, .{ .name = "ra8_usb_pal_ep_open" });
            @export(&ra8_usb_pal_ep_send, .{ .name = "ra8_usb_pal_ep_send" });
            @export(&ra8_usb_pal_ep_recv, .{ .name = "ra8_usb_pal_ep_recv" });
            @export(&bridgeState, .{ .name = "ra8_usb_pal_state" });
        }
    }
}

test "priv_usb_pal_should_dispatch_event covers all three MC/DC vectors" {
    var sink: u8 = 0;
    try std.testing.expect(priv_usb_pal_should_dispatch_event(null, 0x0001, 0x0000) == 0);
    try std.testing.expect(priv_usb_pal_should_dispatch_event(&sink, 0x0001, 0x0000) != 0);
    try std.testing.expect(priv_usb_pal_should_dispatch_event(&sink, 0x0000, 0x0000) == 0);
}

test "priv_usb_pal_ep_out_of_range and priv_usb_pal_translate_event match core" {
    try std.testing.expect(priv_usb_pal_ep_out_of_range(1, 10) == 0);
    try std.testing.expect(priv_usb_pal_ep_out_of_range(0, 10) != 0);
    try std.testing.expect(priv_usb_pal_ep_out_of_range(11, 10) != 0);
    try std.testing.expectEqual(core.translateEvent(0), priv_usb_pal_translate_event(0));
    try std.testing.expectEqual(core.translateEvent(0xFFFF), priv_usb_pal_translate_event(0xFFFF));
}
