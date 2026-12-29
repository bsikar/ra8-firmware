//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal.abi` forwarders for USB host, device, and class drivers.

const hal_common = @import("../hal_common.zig");
const Err = u16;
const root = @import("../ra8_hal.zig");
const usb = root.usb;
pub inline fn ra8_usb_host_init(_p0: u8) Err {
    const target = @import("../usb_irq.zig").ra8_usb_host_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_host_deinit(_p0: u8) Err {
    const target = @import("../usb_irq.zig").ra8_usb_host_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_host_bus_reset(_p0: u8, _p1: bool) Err {
    const target = @import("../usb_irq.zig").ra8_usb_host_bus_reset;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_host_set_uact(_p0: u8, _p1: bool) Err {
    const target = @import("../usb_irq.zig").ra8_usb_host_set_uact;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_host_set_target(_p0: u8, _p1: u8) Err {
    const target = @import("../usb_host_bulk.zig").ra8_usb_host_set_target;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_host_line_state(_p0: u8) Err {
    const target = @import("../usb_host_bulk.zig").ra8_usb_host_line_state;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_host_control_xfer(_p0: u8, _p1: ?*const anyopaque, _p2: ?[*]u8, _p3: u16, _p4: ?*u16) Err {
    const target = @import("../usb_host_ctrl.zig").ra8_usb_host_control_xfer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_usb_device_init(_p0: u8) Err {
    const target = @import("../usb_device.zig").ra8_usb_device_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_device_deinit(_p0: u8) Err {
    const target = @import("../usb_device.zig").ra8_usb_device_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_device_attach(_p0: u8, _p1: bool) Err {
    const target = @import("../usb_device.zig").ra8_usb_device_attach;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_attach_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) void {
    const target = @import("../usb_irq.zig").ra8_usb_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2));
}
pub inline fn ra8_usb_dispatch(_p0: u8) void {
    const target = @import("../usb_irq.zig").ra8_usb_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_usb_intsts0_snapshot(_p0: u8) u16 {
    const target = @import("../usb_irq.zig").ra8_usb_intsts0_snapshot;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_clear_status(_p0: u8, _p1: u16) Err {
    const target = @import("../usb_device.zig").ra8_usb_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_device_busreset_rearm(_p0: u8) Err {
    const target = @import("../usb_device.zig").ra8_usb_device_busreset_rearm;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_configure_endpoint(_p0: u8, _p1: u8, _p2: u8, _p3: u8, _p4: u8, _p5: u16) Err {
    const target = @import("../usb_device.zig").ra8_usb_configure_endpoint;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_usb_stall_endpoint(_p0: u8, _p1: u8) Err {
    const target = @import("../usb_device.zig").ra8_usb_stall_endpoint;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_queue_in(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u16) Err {
    const target = @import("../usb_xfer.zig").ra8_usb_queue_in;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_queue_out(_p0: u8, _p1: u8, _p2: ?[*]u8, _p3: ?*u16, _p4: bool) Err {
    const target = @import("../usb_xfer.zig").ra8_usb_queue_out;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_usb_rearm_out_pipe(_p0: u8, _p1: u8) Err {
    const target = @import("../usb_xfer.zig").ra8_usb_rearm_out_pipe;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_park_out_pipe(_p0: u8, _p1: u8) Err {
    const target = @import("../usb_xfer.zig").ra8_usb_park_out_pipe;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_read_setup_unconditional(_p0: u8, _p1: ?*usb.Setup) Err {
    const target = @import("../usb_xfer.zig").ra8_usb_read_setup_unconditional;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_control_response(_p0: u8, _p1: bool) Err {
    const target = @import("../usb_xfer.zig").ra8_usb_control_response;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_dcp_in_data(_p0: u8, _p1: ?[*]const u8, _p2: u16) Err {
    const target = @import("../usb_xfer.zig").ra8_usb_dcp_in_data;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_dcp_out_arm(_p0: u8) Err {
    const target = @import("../usb_host_ctrl.zig").ra8_usb_dcp_out_arm;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_dcp_out_read(_p0: u8, _p1: ?[*]u8, _p2: u16, _p3: ?*u16) Err {
    const target = @import("../usb_host_ctrl.zig").ra8_usb_dcp_out_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_cdc_attach(_p0: bool) Err {
    const target = @import("../usb_cdc.zig").ra8_usb_cdc_attach;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_cdc_deinit() Err {
    const target = @import("../usb_cdc.zig").ra8_usb_cdc_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_cdc_get_line_coding(_p0: ?*anyopaque) Err {
    const target = @import("../usb_cdc.zig").ra8_usb_cdc_get_line_coding;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_cdc_get_line_state(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_cdc.zig").ra8_usb_cdc_get_line_state;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_cdc_handle_setup(_p0: ?*const anyopaque) Err {
    const target = @import("../usb_cdc.zig").ra8_usb_cdc_handle_setup;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_cdc_init(_p0: u8) Err {
    const target = @import("../usb_cdc.zig").ra8_usb_cdc_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_cdc_recv(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_cdc.zig").ra8_usb_cdc_recv;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_cdc_send(_p0: ?*const anyopaque, _p1: u16) Err {
    const target = @import("../usb_cdc.zig").ra8_usb_cdc_send;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_composite_close() Err {
    const target = @import("../usb_composite.zig").ra8_usb_composite_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_composite_dispatch_setup(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_composite.zig").ra8_usb_composite_dispatch_setup;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_composite_get_class_count(_p0: ?*anyopaque) Err {
    const target = @import("../usb_composite.zig").ra8_usb_composite_get_class_count;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_composite_get_config_descriptor(_p0: ?*?[*]const u8) Err {
    const target = @import("../usb_composite.zig").ra8_usb_composite_get_config_descriptor;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_composite_get_device_descriptor(_p0: ?*?[*]const u8) Err {
    const target = @import("../usb_composite.zig").ra8_usb_composite_get_device_descriptor;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_composite_init(_p0: u8) Err {
    const target = @import("../usb_composite.zig").ra8_usb_composite_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_composite_register_class(_p0: ?*const anyopaque) Err {
    const target = @import("../usb_composite.zig").ra8_usb_composite_register_class;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_composite_set_descriptors(_p0: ?*const anyopaque, _p1: ?*const anyopaque) Err {
    const target = @import("../usb_composite.zig").ra8_usb_composite_set_descriptors;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_composite_step() Err {
    const target = @import("../usb_composite.zig").ra8_usb_composite_step;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_enter_stop(_p0: u8) Err {
    const target = @import("../usb_irq.zig").ra8_usb_enter_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_exit_stop(_p0: u8) Err {
    const target = @import("../usb_irq.zig").ra8_usb_exit_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_get_device_state(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../usb_device.zig").ra8_usb_get_device_state;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_get_status(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../usb_device.zig").ra8_usb_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_haud_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_haud.zig").ra8_usb_haud_attach_callback;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_haud_close() Err {
    const target = @import("../usb_haud.zig").ra8_usb_haud_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_haud_init(_p0: u8) Err {
    const target = @import("../usb_haud.zig").ra8_usb_haud_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_haud_recv_samples(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
    const target = @import("../usb_haud.zig").ra8_usb_haud_recv_samples;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_haud_send_samples(_p0: ?*const anyopaque, _p1: u16) Err {
    const target = @import("../usb_haud.zig").ra8_usb_haud_send_samples;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_haud_set_format(_p0: u8, _p1: u8, _p2: u32) Err {
    const target = @import("../usb_haud.zig").ra8_usb_haud_set_format;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_haud_set_mute(_p0: u8, _p1: bool) Err {
    const target = @import("../usb_haud.zig").ra8_usb_haud_set_mute;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_haud_set_volume(_p0: u8, _p1: i16) Err {
    const target = @import("../usb_haud.zig").ra8_usb_haud_set_volume;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_haud_step() Err {
    const target = @import("../usb_haud.zig").ra8_usb_haud_step;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_hcdc_ecm_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_attach_callback;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hcdc_ecm_close() Err {
    const target = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_hcdc_ecm_get_link_status(_p0: ?*anyopaque) Err {
    const target = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_get_link_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_hcdc_ecm_init(_p0: u8) Err {
    const target = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_hcdc_ecm_parse_mac(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_parse_mac;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hcdc_ecm_recv_frame(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
    const target = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_recv_frame;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_hcdc_ecm_send_frame(_p0: ?*const anyopaque, _p1: u16) Err {
    const target = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_send_frame;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hcdc_ecm_set_packet_filter(_p0: u16) Err {
    const target = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_set_packet_filter;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_hcdc_ecm_step() Err {
    const target = @import("../usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_step;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_hhid_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_hhid.zig").ra8_usb_hhid_attach_callback;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hhid_close() Err {
    const target = @import("../usb_hhid.zig").ra8_usb_hhid_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_hhid_get_input_report(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
    const target = @import("../usb_hhid.zig").ra8_usb_hhid_get_input_report;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_hhid_get_report(_p0: u8, _p1: u8, _p2: ?*anyopaque, _p3: u16, _p4: ?*anyopaque) Err {
    const target = @import("../usb_hhid.zig").ra8_usb_hhid_get_report;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_usb_hhid_init(_p0: u8) Err {
    const target = @import("../usb_hhid.zig").ra8_usb_hhid_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_hhid_set_idle(_p0: u8, _p1: u8) Err {
    const target = @import("../usb_hhid.zig").ra8_usb_hhid_set_idle;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hhid_set_protocol(_p0: u8) Err {
    const target = @import("../usb_hhid.zig").ra8_usb_hhid_set_protocol;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_hhid_set_report(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u16) Err {
    const target = @import("../usb_hhid.zig").ra8_usb_hhid_set_report;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_hhid_step() Err {
    const target = @import("../usb_hhid.zig").ra8_usb_hhid_step;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_hhub_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_hhub.zig").ra8_usb_hhub_attach_callback;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hhub_clear_port_feature(_p0: u8, _p1: u16) Err {
    const target = @import("../usb_hhub.zig").ra8_usb_hhub_clear_port_feature;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hhub_close() Err {
    const target = @import("../usb_hhub.zig").ra8_usb_hhub_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_hhub_get_port_count(_p0: ?*anyopaque) Err {
    const target = @import("../usb_hhub.zig").ra8_usb_hhub_get_port_count;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_hhub_get_port_status(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../usb_hhub.zig").ra8_usb_hhub_get_port_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hhub_init(_p0: u8) Err {
    const target = @import("../usb_hhub.zig").ra8_usb_hhub_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_hhub_set_port_feature(_p0: u8, _p1: u16) Err {
    const target = @import("../usb_hhub.zig").ra8_usb_hhub_set_port_feature;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hhub_step() Err {
    const target = @import("../usb_hhub.zig").ra8_usb_hhub_step;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_hmsc_attach_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_hmsc.zig").ra8_usb_hmsc_attach_callback;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hmsc_build_cbw(_p0: u8, _p1: u32, _p2: bool, _p3: ?*const anyopaque, _p4: u8, _p5: ?*anyopaque) Err {
    const target = @import("../usb_hmsc.zig").ra8_usb_hmsc_build_cbw;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_usb_hmsc_close() Err {
    const target = @import("../usb_hmsc.zig").ra8_usb_hmsc_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_hmsc_decode_csw(_p0: ?*const anyopaque, _p1: u32, _p2: ?*anyopaque) Err {
    const target = @import("../usb_hmsc.zig").ra8_usb_hmsc_decode_csw;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_hmsc_enumerate(_p0: ?*anyopaque) Err {
    const target = @import("../usb_hmsc_enum.zig").ra8_usb_hmsc_enumerate;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_hmsc_init(_p0: u8) Err {
    const target = @import("../usb_hmsc.zig").ra8_usb_hmsc_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_hmsc_inquiry(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../usb_hmsc.zig").ra8_usb_hmsc_inquiry;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_hmsc_read10(_p0: u8, _p1: u32, _p2: u16, _p3: ?*anyopaque) Err {
    const target = @import("../usb_hmsc.zig").ra8_usb_hmsc_read10;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_hmsc_read_capacity(_p0: u8, _p1: ?*anyopaque, _p2: ?*anyopaque) Err {
    const target = @import("../usb_hmsc.zig").ra8_usb_hmsc_read_capacity;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_hmsc_write10(_p0: u8, _p1: u32, _p2: u16, _p3: ?*const anyopaque) Err {
    const target = @import("../usb_hmsc.zig").ra8_usb_hmsc_write10;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_host_bulk_in(_p0: u8, _p1: u8, _p2: ?*anyopaque, _p3: u16, _p4: ?*anyopaque) Err {
    const target = @import("../usb_host_bulk.zig").ra8_usb_host_bulk_in;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_usb_host_bulk_out(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u16) Err {
    const target = @import("../usb_host_bulk.zig").ra8_usb_host_bulk_out;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_host_ctrl_stage() u8 {
    const target = @import("../usb_host_ctrl.zig").ra8_usb_host_ctrl_stage;
    return hal_common.coerceRet(u8, target());
}
pub inline fn ra8_usb_host_pipe_setup(_p0: u8, _p1: u8, _p2: u8, _p3: u8, _p4: bool, _p5: u16) Err {
    const target = @import("../usb_host_bulk.zig").ra8_usb_host_pipe_setup;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_usb_host_setup_request(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../usb_irq.zig").ra8_usb_host_setup_request;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_paud_attach_setup_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_attach_setup_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_paud_close() Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_paud_get_format(_p0: ?*anyopaque) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_get_format;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_paud_get_volume(_p0: ?*anyopaque) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_get_volume;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_paud_handle_setup(_p0: ?*const anyopaque) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_handle_setup;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_paud_init(_p0: u8) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_paud_recv_frame(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_recv_frame;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_paud_send_frame(_p0: ?*const anyopaque, _p1: u16) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_send_frame;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_paud_set_descriptors(_p0: ?*const anyopaque, _p1: u16) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_set_descriptors;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_paud_set_format(_p0: usb.PaudFormat) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_set_format;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_paud_set_volume(_p0: i16) Err {
    const target = @import("../usb_paud.zig").ra8_usb_paud_set_volume;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_phid_attach_setup_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_phid.zig").ra8_usb_phid_attach_setup_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_phid_close() Err {
    const target = @import("../usb_phid.zig").ra8_usb_phid_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_phid_get_idle(_p0: ?*anyopaque) Err {
    const target = @import("../usb_phid.zig").ra8_usb_phid_get_idle;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_phid_get_protocol(_p0: ?*anyopaque) Err {
    const target = @import("../usb_phid.zig").ra8_usb_phid_get_protocol;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_phid_handle_setup(_p0: ?*const anyopaque) Err {
    const target = @import("../usb_phid.zig").ra8_usb_phid_handle_setup;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_phid_init(_p0: u8) Err {
    const target = @import("../usb_phid.zig").ra8_usb_phid_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_phid_recv_report(_p0: u8, _p1: ?*anyopaque, _p2: u16, _p3: ?*anyopaque) Err {
    const target = @import("../usb_phid.zig").ra8_usb_phid_recv_report;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_phid_send_report(_p0: u8, _p1: ?*const anyopaque, _p2: u16) Err {
    const target = @import("../usb_phid.zig").ra8_usb_phid_send_report;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_phid_set_descriptors(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u16) Err {
    const target = @import("../usb_phid.zig").ra8_usb_phid_set_descriptors;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_pmsc_attach_storage(_p0: ?*const anyopaque) Err {
    const target = @import("../usb_pmsc.zig").ra8_usb_pmsc_attach_storage;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_pmsc_build_csw(_p0: u8, _p1: u32, _p2: ?*anyopaque) Err {
    const target = @import("../usb_pmsc.zig").ra8_usb_pmsc_build_csw;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_pmsc_close() Err {
    const target = @import("../usb_pmsc.zig").ra8_usb_pmsc_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_pmsc_dispatch_command(_p0: ?*anyopaque, _p1: u32, _p2: ?*anyopaque, _p3: ?*anyopaque) Err {
    const target = @import("../usb_pmsc.zig").ra8_usb_pmsc_dispatch_command;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_pmsc_feed_cbw(_p0: ?*const anyopaque) Err {
    const target = @import("../usb_pmsc.zig").ra8_usb_pmsc_feed_cbw;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_pmsc_init(_p0: u8) Err {
    const target = @import("../usb_pmsc.zig").ra8_usb_pmsc_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_pmsc_step() Err {
    const target = @import("../usb_pmsc.zig").ra8_usb_pmsc_step;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_pprn_attach_setup_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_pprn.zig").ra8_usb_pprn_attach_setup_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_pprn_close() Err {
    const target = @import("../usb_pprn.zig").ra8_usb_pprn_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_pprn_get_port_status(_p0: ?*anyopaque) Err {
    const target = @import("../usb_pprn.zig").ra8_usb_pprn_get_port_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_pprn_handle_setup(_p0: ?*const anyopaque) Err {
    const target = @import("../usb_pprn.zig").ra8_usb_pprn_handle_setup;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_pprn_init(_p0: u8) Err {
    const target = @import("../usb_pprn.zig").ra8_usb_pprn_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_pprn_recv(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
    const target = @import("../usb_pprn.zig").ra8_usb_pprn_recv;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_pprn_send(_p0: ?*const anyopaque, _p1: u16) Err {
    const target = @import("../usb_pprn.zig").ra8_usb_pprn_send;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_pprn_set_descriptors(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u16) Err {
    const target = @import("../usb_pprn.zig").ra8_usb_pprn_set_descriptors;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_usb_pprn_set_port_status(_p0: u8) Err {
    const target = @import("../usb_pprn.zig").ra8_usb_pprn_set_port_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_pvnd_attach_setup_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../usb_pvnd.zig").ra8_usb_pvnd_attach_setup_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_pvnd_close() Err {
    const target = @import("../usb_pvnd.zig").ra8_usb_pvnd_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_usb_pvnd_handle_setup(_p0: ?*const anyopaque) Err {
    const target = @import("../usb_pvnd.zig").ra8_usb_pvnd_handle_setup;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_pvnd_init(_p0: u8) Err {
    const target = @import("../usb_pvnd.zig").ra8_usb_pvnd_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_usb_pvnd_recv(_p0: ?*anyopaque, _p1: u16, _p2: ?*anyopaque) Err {
    const target = @import("../usb_pvnd.zig").ra8_usb_pvnd_recv;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_usb_pvnd_send(_p0: ?*const anyopaque, _p1: u16) Err {
    const target = @import("../usb_pvnd.zig").ra8_usb_pvnd_send;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_pvnd_set_descriptors(_p0: ?*const anyopaque, _p1: u16) Err {
    const target = @import("../usb_pvnd.zig").ra8_usb_pvnd_set_descriptors;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_read_setup_if_valid(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../usb_xfer.zig").ra8_usb_read_setup_if_valid;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_usb_set_address(_p0: u8, _p1: u8) Err {
    const target = @import("../usb_device.zig").ra8_usb_set_address;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
