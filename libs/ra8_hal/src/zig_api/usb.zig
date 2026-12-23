//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` USB internal host-test helpers and states.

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

pub extern var g_usb_hmsc_state: HmscState;
pub extern var g_usb_pmsc_state: PmscState;

pub extern fn ra8_usb_cdc_test_apply_line_coding(data: ?[*]const u8, len: u16) callconv(.c) void;
const pmsc_scsi_unit = @import("../usb_pmsc_scsi.zig");
pub fn priv_zero_bytes(dst: [*]u8, len: u32) callconv(.c) void {
    @memset(dst[0..len], 0);
}
pub fn priv_handle_inquiry(buf: [*]u8, capacity: u32, out_len: *u32) callconv(.c) u16 {
    return pmsc_scsi_unit.priv_handle_inquiry(buf, capacity, out_len);
}
pub fn priv_handle_read_capacity(buf: [*]u8, capacity: u32, out_len: *u32) callconv(.c) u16 {
    return pmsc_scsi_unit.priv_handle_read_capacity(buf, capacity, out_len);
}
pub fn priv_handle_request_sense(buf: [*]u8, capacity: u32, out_len: *u32) callconv(.c) u16 {
    return pmsc_scsi_unit.priv_handle_request_sense(buf, capacity, out_len);
}
pub fn priv_handle_mode_sense(buf: [*]u8, capacity: u32, out_len: *u32) callconv(.c) u16 {
    return pmsc_scsi_unit.priv_handle_mode_sense(buf, capacity, out_len);
}
pub fn priv_handle_read10(buf: [*]u8, capacity: u32, out_len: *u32) callconv(.c) u16 {
    return pmsc_scsi_unit.priv_handle_read10(buf, capacity, out_len);
}
pub fn priv_handle_write10(buf: ?[*]const u8, out_len: *u32) callconv(.c) u16 {
    return pmsc_scsi_unit.priv_handle_write10(buf, out_len);
}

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
    extern fn ra8_usb_cdc_init(speed: u8) callconv(.c) u16;
    extern fn ra8_usb_cdc_deinit() callconv(.c) u16;
    extern fn ra8_usb_cdc_attach(attached: bool) callconv(.c) u16;
    extern fn ra8_usb_cdc_send(data: ?[*]const u8, len: u16) callconv(.c) u16;
    extern fn ra8_usb_cdc_recv(out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) u16;
    extern fn ra8_usb_cdc_get_line_state(out_dtr: ?*bool, out_rts: ?*bool) callconv(.c) u16;

    pub fn init(speed: u8) u16 {
        return ra8_usb_cdc_init(speed);
    }

    pub fn deinit() u16 {
        return ra8_usb_cdc_deinit();
    }

    pub fn attach(attached: bool) u16 {
        return ra8_usb_cdc_attach(attached);
    }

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
    extern fn ra8_usb_device_init(speed: u8) callconv(.c) u16;
    extern fn ra8_usb_device_deinit(speed: u8) callconv(.c) u16;
    extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) u16;
    extern fn ra8_usb_get_status(speed: u8, out_mask: ?*u16) callconv(.c) u16;

    pub fn init(speed: u8) u16 {
        return ra8_usb_device_init(speed);
    }

    pub fn deinit(speed: u8) u16 {
        return ra8_usb_device_deinit(speed);
    }

    pub fn attach(speed: u8, attached: bool) u16 {
        return ra8_usb_device_attach(speed, attached);
    }

    pub fn getStatus(speed: u8, out_mask: *u16) u16 {
        return ra8_usb_get_status(speed, out_mask);
    }
};

pub const composite = struct {
    extern fn ra8_usb_composite_init(speed: u8) callconv(.c) u16;
    extern fn ra8_usb_composite_close() callconv(.c) u16;
    extern fn ra8_usb_composite_step() callconv(.c) u16;
    extern fn ra8_usb_composite_get_class_count(out_count: ?*u8) callconv(.c) u16;

    pub fn init(speed: u8) u16 {
        return ra8_usb_composite_init(speed);
    }

    pub fn close() u16 {
        return ra8_usb_composite_close();
    }

    pub fn step() u16 {
        return ra8_usb_composite_step();
    }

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
