//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig host test double for `ra8_hal` used by `ra8_usb_core` unit tests.

const real = @import("real_ra8_hal");

pub const AbiHooks = struct {
    isr_init: ?*const fn () u16 = null,
    isr_register: ?*const fn (u16, ?*const anyopaque, ?*anyopaque, u8, ?*u16) u16 = null,
    isr_lookup_slot: ?*const fn (u16, *u16) u16 = null,
    usb_device_init: ?*const fn (u8) u16 = null,
    usb_device_deinit: ?*const fn (u8) u16 = null,
    usb_attach_handler: ?*const fn (u8, ?real.usb.EventFn, ?*anyopaque) void = null,
    usb_intsts0_snapshot: ?*const fn (u8) u16 = null,
    usb_dispatch: ?*const fn (u8) void = null,
    usb_clear_status: ?*const fn (u8, u16) u16 = null,
    usb_device_busreset_rearm: ?*const fn (u8) u16 = null,
    usb_configure_endpoint: ?*const fn (u8, u8, u8, u8, u8, u16) u16 = null,
    usb_stall_endpoint: ?*const fn (u8, u8) u16 = null,
    usb_queue_in: ?*const fn (u8, u8, ?[*]const u8, u16) u16 = null,
    usb_queue_out: ?*const fn (u8, u8, [*]u8, *u16, bool) u16 = null,
    usb_rearm_out_pipe: ?*const fn (u8, u8) u16 = null,
    usb_park_out_pipe: ?*const fn (u8, u8) u16 = null,
    usb_control_response: ?*const fn (u8, bool) u16 = null,
    usb_dcp_in_data: ?*const fn (u8, ?[*]const u8, u16) u16 = null,
    usb_dcp_out_arm: ?*const fn (u8) u16 = null,
    usb_dcp_out_read: ?*const fn (u8, [*]u8, u16, *u16) u16 = null,
    usb_read_setup_unconditional: ?*const fn (u8, *real.usb.Setup) u16 = null,
};

pub var abi_hooks: AbiHooks = .{};

pub const isr = struct {
    pub fn init() u16 {
        if (abi_hooks.isr_init) |cb| return cb();
        return 0;
    }
    pub fn register(event: u16, handler: anytype, ctx: ?*anyopaque, prio: u8, out_slot: ?*u16) u16 {
        if (abi_hooks.isr_register) |cb| {
            const raw: ?*const anyopaque = if (@typeInfo(@TypeOf(handler)) == .optional) (if (handler) |h| @ptrCast(h) else null) else @ptrCast(handler);
            return cb(event, raw, ctx, prio, out_slot);
        }
        return 0;
    }
    pub fn lookupSlot(event: u16, out_slot: *u16) u16 {
        if (abi_hooks.isr_lookup_slot) |cb| return cb(event, out_slot);
        return 0;
    }
};

pub const usb = struct {
    pub const EventFn = real.usb.EventFn;
    pub const Setup = real.usb.Setup;
    pub const speed_fs = real.usb.speed_fs;
    pub const speed_hs = real.usb.speed_hs;
    pub const ep_dir_out = real.usb.ep_dir_out;
    pub const ep_dir_in = real.usb.ep_dir_in;
    pub const ep_type_bulk = real.usb.ep_type_bulk;
    pub const ep_type_intr = real.usb.ep_type_intr;
    pub const ep_type_iso = real.usb.ep_type_iso;

    pub const device = struct {
        pub fn init(speed: u8) u16 {
            if (abi_hooks.usb_device_init) |cb| return cb(speed);
            return 0;
        }
        pub fn deinit(speed: u8) u16 {
            if (abi_hooks.usb_device_deinit) |cb| return cb(speed);
            return 0;
        }
    };

    pub fn attachHandler(speed: u8, fn_ptr: ?EventFn, ctx: ?*anyopaque) void {
        if (abi_hooks.usb_attach_handler) |cb| cb(speed, fn_ptr, ctx);
    }
    pub fn intsts0Snapshot(speed: u8) u16 {
        if (abi_hooks.usb_intsts0_snapshot) |cb| return cb(speed);
        return 0;
    }
    pub fn dispatch(speed: u8) void {
        if (abi_hooks.usb_dispatch) |cb| cb(speed);
    }
    pub fn clearStatus(speed: u8, mask: u16) u16 {
        if (abi_hooks.usb_clear_status) |cb| return cb(speed, mask);
        return 0;
    }
    pub fn deviceBusresetRearm(speed: u8) u16 {
        if (abi_hooks.usb_device_busreset_rearm) |cb| return cb(speed);
        return 0;
    }
    pub fn configureEndpoint(speed: u8, pipe: u8, ep_num: u8, dir: u8, ep_type: u8, mps: u16) u16 {
        if (abi_hooks.usb_configure_endpoint) |cb| return cb(speed, pipe, ep_num, dir, ep_type, mps);
        return 0;
    }
    pub fn stallEndpoint(speed: u8, pipe: u8) u16 {
        if (abi_hooks.usb_stall_endpoint) |cb| return cb(speed, pipe);
        return 0;
    }
    pub fn queueIn(speed: u8, pipe: u8, data: ?[*]const u8, len: u16) u16 {
        if (abi_hooks.usb_queue_in) |cb| return cb(speed, pipe, data, len);
        return 0;
    }
    pub fn queueOut(speed: u8, pipe: u8, data: [*]u8, in_out_len: *u16, wait: bool) u16 {
        if (abi_hooks.usb_queue_out) |cb| return cb(speed, pipe, data, in_out_len, wait);
        return 0;
    }
    pub fn rearmOutPipe(speed: u8, pipe: u8) u16 {
        if (abi_hooks.usb_rearm_out_pipe) |cb| return cb(speed, pipe);
        return 0;
    }
    pub fn parkOutPipe(speed: u8, pipe: u8) u16 {
        if (abi_hooks.usb_park_out_pipe) |cb| return cb(speed, pipe);
        return 0;
    }
    pub fn controlResponse(speed: u8, accept: bool) u16 {
        if (abi_hooks.usb_control_response) |cb| return cb(speed, accept);
        return 0;
    }
    pub fn dcpInData(speed: u8, data: ?[*]const u8, len: u16) u16 {
        if (abi_hooks.usb_dcp_in_data) |cb| return cb(speed, data, len);
        return 0;
    }
    pub fn dcpOutArm(speed: u8) u16 {
        if (abi_hooks.usb_dcp_out_arm) |cb| return cb(speed);
        return 0;
    }
    pub fn dcpOutRead(speed: u8, buf: [*]u8, cap: u16, out_len: *u16) u16 {
        if (abi_hooks.usb_dcp_out_read) |cb| return cb(speed, buf, cap, out_len);
        return 0;
    }
    pub fn readSetupUnconditional(speed: u8, out_setup: *Setup) u16 {
        if (abi_hooks.usb_read_setup_unconditional) |cb| return cb(speed, out_setup);
        return 0;
    }
};
