//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` USB internal host-test helpers and states.

const hal_common = @import("../hal_common.zig");
const hal_abi = @import("../ra8_hal.zig").abi;
const hmsc_mod = @import("../internal/usb_hmsc.zig");
const pmsc_mod = @import("../internal/usb_pmsc.zig");
const scsi_mod = @import("../internal/usb_pmsc_scsi.zig");

pub const HmscDevice = hmsc_mod.HmscDevice;
pub const HmscState = hmsc_mod.HmscState;
pub const PmscStorage = scsi_mod.Storage;
pub const PmscState = scsi_mod.State;

pub const pmsc_state_idle: u8 = pmsc_mod.state_idle;
pub const pmsc_state_cbw_rx: u8 = pmsc_mod.state_cbw_rx;
pub const pmsc_state_cdb_decode: u8 = pmsc_mod.state_cdb_decode;
pub const pmsc_state_data_tx: u8 = pmsc_mod.state_data_tx;
pub const pmsc_state_data_rx: u8 = pmsc_mod.state_data_rx;
pub const pmsc_state_csw_tx: u8 = pmsc_mod.state_csw_tx;
pub const pmsc_cbw_len: u16 = @intCast(pmsc_mod.cbw_len);
pub const pmsc_csw_len: u16 = @intCast(pmsc_mod.csw_len);
pub const pmsc_cdb_max_len: u16 = pmsc_mod.cdb_max_len;

pub const dcp_pipe0_bit: u16 = 0x0001;
pub const setup_dir_in: u8 = 0x0080;
pub const devsel_shift: u16 = 12;
pub const devsel_field_mask: u16 = 0x000F;
pub const pipemaxp_mxps: u16 = 0x07FF;

pub fn hmscState() *HmscState {
    return @import("../usb_hmsc.zig").g_usb_hmsc_state_slot.ptr();
}
pub fn pmscState() *PmscState {
    return @import("../usb_pmsc.zig").g_usb_pmsc_state_slot.ptr();
}
pub fn dcpLastErr() *u8 {
    return @import("../usb_xfer.zig").g_dcp_last_err_slot.ptr();
}

pub inline fn ra8_usb_cdc_test_apply_line_coding(_p0: ?[*]const u8, _p1: u16) void {
    const target = @import("../usb_cdc.zig").ra8_usb_cdc_test_apply_line_coding;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1));
}
const pmsc_scsi_unit = @import("../usb_pmsc_scsi.zig");
pub fn zeroBytes(dst: [*]u8, len: u32) void {
    @memset(dst[0..len], 0);
}
pub const handleInquiry = pmsc_scsi_unit.handleInquiry;
pub const handleReadCapacity = pmsc_scsi_unit.handleReadCapacity;
pub const handleRequestSense = pmsc_scsi_unit.handleRequestSense;
pub const handleModeSense = pmsc_scsi_unit.handleModeSense;
pub const handleRead10 = pmsc_scsi_unit.handleRead10;
pub const handleWrite10 = pmsc_scsi_unit.handleWrite10;

pub const speed_fs: u8 = 0;
pub const speed_hs: u8 = 1;
pub const ep_dir_out: u8 = 0;
pub const ep_dir_in: u8 = 1;
pub const ep_type_bulk: u8 = 0;
pub const ep_type_intr: u8 = 1;
pub const ep_type_iso: u8 = 2;

pub const EventFn = *const fn (ctx: ?*anyopaque, speed: u8, status_mask: u16) callconv(.c) void;

pub const Setup = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
};

pub const cdc = struct {
    inline fn ra8_usb_cdc_init(_p0: u8) u16 {
        const target = @import("../usb_cdc.zig").ra8_usb_cdc_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    inline fn ra8_usb_cdc_deinit() u16 {
        const target = @import("../usb_cdc.zig").ra8_usb_cdc_deinit;
        return hal_common.coerceRet(u16, target());
    }
    inline fn ra8_usb_cdc_attach(_p0: bool) u16 {
        const target = @import("../usb_cdc.zig").ra8_usb_cdc_attach;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    inline fn ra8_usb_cdc_send(_p0: ?[*]const u8, _p1: u16) u16 {
        const target = @import("../usb_cdc.zig").ra8_usb_cdc_send;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    inline fn ra8_usb_cdc_recv(_p0: ?[*]u8, _p1: ?*u16) u16 {
        const target = @import("../usb_cdc.zig").ra8_usb_cdc_recv;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    inline fn ra8_usb_cdc_get_line_state(_p0: ?*bool, _p1: ?*bool) u16 {
        const target = @import("../usb_cdc.zig").ra8_usb_cdc_get_line_state;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }

    pub const init = ra8_usb_cdc_init;

    pub const deinit = ra8_usb_cdc_deinit;

    pub const attach = ra8_usb_cdc_attach;

    pub fn send(data: []const u8) u16 {
        return ra8_usb_cdc_send(data.ptr, @intCast(data.len));
    }

    pub fn recv(out_buf: []u8, inout_len: *u16) u16 {
        return ra8_usb_cdc_recv(out_buf.ptr, inout_len);
    }

    pub fn getLineState(out_dtr: *bool, out_rts: *bool) u16 {
        return ra8_usb_cdc_get_line_state(out_dtr, out_rts);
    }
};

pub const device = struct {
    const ra8_usb_device_init = hal_abi.ra8_usb_device_init;
    const ra8_usb_device_deinit = hal_abi.ra8_usb_device_deinit;
    const ra8_usb_device_attach = hal_abi.ra8_usb_device_attach;
    inline fn ra8_usb_get_status(_p0: u8, _p1: ?*u16) u16 {
        const target = @import("../usb_device.zig").ra8_usb_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }

    pub const init = ra8_usb_device_init;

    pub const deinit = ra8_usb_device_deinit;

    pub const attach = ra8_usb_device_attach;

    pub fn getStatus(speed: u8, out_mask: *u16) u16 {
        return ra8_usb_get_status(speed, out_mask);
    }
};

pub const composite = struct {
    inline fn ra8_usb_composite_init(_p0: u8) u16 {
        const target = @import("../usb_composite.zig").ra8_usb_composite_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    inline fn ra8_usb_composite_close() u16 {
        const target = @import("../usb_composite.zig").ra8_usb_composite_close;
        return hal_common.coerceRet(u16, target());
    }
    inline fn ra8_usb_composite_step() u16 {
        const target = @import("../usb_composite.zig").ra8_usb_composite_step;
        return hal_common.coerceRet(u16, target());
    }
    inline fn ra8_usb_composite_get_class_count(_p0: ?*u8) u16 {
        const target = @import("../usb_composite.zig").ra8_usb_composite_get_class_count;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }

    pub const init = ra8_usb_composite_init;

    pub const close = ra8_usb_composite_close;

    pub const step = ra8_usb_composite_step;

    pub fn getClassCount(out_count: *u8) u16 {
        return ra8_usb_composite_get_class_count(out_count);
    }
};

test "usb facade exposes cdc, device, and composite namespaces" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(cdc, "send"));
    try std.testing.expect(@hasDecl(device, "attach"));
    try std.testing.expect(@hasDecl(composite, "step"));
}
pub const PaudFormat = @import("../internal/usb_paud.zig").Format;
