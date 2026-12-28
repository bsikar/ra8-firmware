//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the USB device composite multiplexer (RA8FW-773), which
//! replaces ra8_usb_composite. Same symbols, guard order, error codes
//! and log strings. Logic is in internal/usb_composite.zig.

const common = @import("hal_common.zig");
const m = @import("internal/usb_composite.zig");

const tag = "USBCOMP";
const ok = m.ok;
const hw_init_failed: u16 = 0x201;

inline fn ra8_usb_device_init(_p0: u8) u16 {
    const target = @import("usb_device.zig").ra8_usb_device_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_device_deinit(_p0: u8) u16 {
    const target = @import("usb_device.zig").ra8_usb_device_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_set_address(_p0: u8, _p1: u8) u16 {
    const target = @import("usb_device.zig").ra8_usb_set_address;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

pub const mux_slot = common.SharedVar(m.Mux, "__ra8_hal_usb_composite_mux", .{});

fn needInit() ?u16 {
    if (!mux_slot.ptr().*.initialized) return m.err_invalid_state;
    return null;
}

/// RA8_CHECK_NULL_PTR: log the message and return null_ptr.
fn nullErr(message: [:0]const u8) u16 {
    common.logError(tag, message);
    return m.err_null_ptr;
}

fn nullCheck(p: anytype, message: [:0]const u8) ?u16 {
    if (p != null) return null;
    return nullErr(message);
}

pub fn ra8_usb_composite_init(speed: u8) u16 {
    if (!m.speedOk(speed)) return m.err_invalid_arg;
    const usb_err = ra8_usb_device_init(speed);
    if (usb_err != ok) {
        common.logErrorVal(tag, "ra8_usb_device_init failed", usb_err);
        return hw_init_failed;
    }
    mux_slot.ptr().* = m.Mux.fresh(speed);
    common.logInfoVal(tag, "composite ready", speed);
    return ok;
}

pub fn ra8_usb_composite_close() u16 {
    if (needInit()) |e| return e;
    var i = mux_slot.ptr().*.class_count;
    while (i > 0) : (i -= 1) {
        const cl = &mux_slot.ptr().*.classes[i - 1];
        if (cl.close) |close| _ = close(cl.ctx);
    }
    const deinit_err = ra8_usb_device_deinit(mux_slot.ptr().*.speed);
    mux_slot.ptr().*.shut();
    if (deinit_err != ok) {
        common.logErrorVal(tag, "ra8_usb_device_deinit failed", deinit_err);
        return deinit_err;
    }
    return ok;
}

pub fn ra8_usb_composite_register_class(class_layer: ?*const m.Class) u16 {
    if (needInit()) |e| return e;
    const cl = class_layer orelse return m.err_null_ptr;
    if (mux_slot.ptr().*.admit(cl)) |e| return e;
    const slot = mux_slot.ptr().*.claim(cl);
    // Init runs last; a failure leaves the class registered, as in C.
    const init_fn = cl.init orelse return m.err_null_ptr;
    const init_err = init_fn(cl.ctx);
    if (init_err != ok) {
        common.logErrorVal(tag, "class init failed", init_err);
        return init_err;
    }
    common.logInfoVal(tag, "class registered", slot);
    return ok;
}

pub fn ra8_usb_composite_set_descriptors(device_desc: ?[*]const u8, config_desc: ?[*]const u8) u16 {
    if (needInit()) |e| return e;
    if (nullCheck(device_desc, "set_descriptors: device")) |e| return e;
    if (nullCheck(config_desc, "set_descriptors: config")) |e| return e;
    mux_slot.ptr().*.device_desc = device_desc;
    mux_slot.ptr().*.config_desc = config_desc;
    common.logInfo(tag, "descriptors cached");
    return ok;
}

pub fn ra8_usb_composite_step() u16 {
    if (needInit()) |e| return e;
    mux_slot.ptr().*.step();
    return ok;
}

fn standard(setup: *const m.Setup) u16 {
    if (setup.b_request != m.std_set_address) return ok;
    if (setup.w_value > m.max_address) return m.err_invalid_arg;
    return ra8_usb_set_address(mux_slot.ptr().*.speed, @intCast(setup.w_value));
}

pub fn ra8_usb_composite_dispatch_setup(setup: ?*const m.Setup, out_handler_class: ?*u8) u16 {
    if (needInit()) |e| return e;
    const s = setup orelse return nullErr("dispatch_setup: setup");
    const out = out_handler_class orelse return nullErr("dispatch_setup: out_handler");
    if (m.isStandard(s)) {
        mux_slot.ptr().*.last_handler = m.handler_self;
        out.* = m.handler_self;
        return standard(s);
    }
    const idx = mux_slot.ptr().*.owner(m.interfaceOf(s)) orelse return m.err_not_found;
    const cl = &mux_slot.ptr().*.classes[idx];
    const handle = cl.handle_setup orelse return m.err_null_ptr;
    const route_err = handle(cl.ctx, s);
    mux_slot.ptr().*.last_handler = idx;
    out.* = idx;
    return route_err;
}

pub fn ra8_usb_composite_get_class_count(out_count: ?*u8) u16 {
    if (needInit()) |e| return e;
    const out = out_count orelse return nullErr("get_class_count: out");
    out.* = mux_slot.ptr().*.class_count;
    return ok;
}

pub fn ra8_usb_composite_get_device_descriptor(out_desc: ?*?[*]const u8) u16 {
    if (needInit()) |e| return e;
    const out = out_desc orelse return nullErr("get_device_descriptor: out");
    out.* = mux_slot.ptr().*.device_desc;
    return ok;
}

pub fn ra8_usb_composite_get_config_descriptor(out_desc: ?*?[*]const u8) u16 {
    if (needInit()) |e| return e;
    const out = out_desc orelse return nullErr("get_config_descriptor: out");
    out.* = mux_slot.ptr().*.config_desc;
    return ok;
}
