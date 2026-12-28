//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX device-controller-driver bridge to `ra8_usb` and `ra8_usb_pal`
//! `ux_device_port_stack_ops*` seam implementation.

const builtin = @import("builtin");
const std = @import("std");
pub const dvst = @import("dcd_internal/dvst.zig");
pub const dvst_default = @import("dcd_internal/dvst_default.zig");
pub const ep = @import("dcd_internal/ep.zig");
pub const irq = @import("dcd_internal/irq.zig");
pub const isr = @import("dcd_internal/isr.zig");
pub const setup = @import("dcd_internal/setup.zig");
pub const runtime_hooks = @import("dcd_internal/runtime_hooks.zig");
pub const state = @import("dcd_internal/state.zig");
pub const runtime = if (!builtin.is_test) @import("ra8_usb_core_runtime") else struct {};
pub const xfer = @import("dcd_internal/xfer.zig");
pub const ux_dcd_ra8_usb_irq = irq.ux_dcd_ra8_usb_irq;

const fw_core = state.fw_core;
const ra8_hal = state.ra8_hal;
const usb_pal = state.usb_pal;
const ux = state.ux;

comptime {
    state.exportAll();
    _ = &ep._ux_dcd_ra8_usb_function;
    if (!builtin.is_test) _ = runtime;
    _ = &irq.ux_dcd_ra8_usb_irq;
}

fn initStormGuard(speed: u8) void {
    var slot: u16 = 0;
    if (ra8_hal.abi.ra8_isr_lookup_slot(isr.pickEvent(speed), &slot) == fw_core.err.k_ra8_ok) {
        state.usb_irq_slot = slot;
    }
}

fn initBindOwner(speed: u8) u16 {
    const slave = runtime_hooks.slave() orelse return fw_core.err.k_ra8_err_invalid_state;
    const owner: *ux.UxSlaveDcd = &slave.ux_system_slave_dcd;
    owner.ux_slave_dcd_status = ux.UX_DCD_STATUS_OPERATIONAL;
    owner.ux_slave_dcd_controller_type = state.ra8_usb_dcd_controller_id;
    owner.ux_slave_dcd_function = &ep._ux_dcd_ra8_usb_function;
    owner.ux_slave_dcd_controller_hardware = &state.dcd;

    state.dcd.speed = speed;
    state.dcd.owner = owner;
    state.dcd.state = state.ux_dcd_ra8_usb_state_ready;

    for (0..state.ux_dcd_ra8_usb_max_pipes) |i| {
        state.dcd.pipes[i].xfer = null;
    }

    if (comptime !state.options.polled_only) {
        var rc = ra8_hal.abi.ra8_isr_init();
        if (rc != fw_core.err.k_ra8_ok) return rc;
        rc = ra8_hal.abi.ra8_isr_register(
            isr.pickEvent(speed),
            isr.pickIsr(speed),
            null,
            state.ra8_usb_dcd_isr_prio,
            null,
        );
        if (rc != fw_core.err.k_ra8_ok) return rc;
        initStormGuard(speed);
    }
    return fw_core.err.k_ra8_ok;
}

fn initParseFramework(device: *ux.UxSlaveDevice) void {
    const slave = runtime_hooks.slave() orelse return;
    if (slave.ux_system_slave_speed == ux.UX_HIGH_SPEED_DEVICE) {
        slave.ux_system_slave_device_framework = slave.ux_system_slave_device_framework_high_speed;
        slave.ux_system_slave_device_framework_length = slave.ux_system_slave_device_framework_length_high_speed;
    } else {
        slave.ux_system_slave_device_framework = slave.ux_system_slave_device_framework_full_speed;
        slave.ux_system_slave_device_framework_length = slave.ux_system_slave_device_framework_length_full_speed;
    }

    if (slave.ux_system_slave_device_framework) |fw| {
        _ = ux.parseDescriptor(
            fw[0..slave.ux_system_slave_device_framework_length],
            ux.device_descriptor_structure[0..ux.UX_DEVICE_DESCRIPTOR_ENTRIES],
            @import("std").mem.asBytes(&device.ux_slave_device_descriptor),
        );
    }
}

fn initSetupEp0(device: *ux.UxSlaveDevice, owner: ?*ux.UxSlaveDcd) void {
    const tr = &device.ux_slave_device_control_endpoint.ux_slave_endpoint_transfer_request;
    device.ux_slave_device_control_endpoint.ux_slave_endpoint_device = device;
    device.ux_slave_device_control_endpoint.ux_slave_endpoint_descriptor.bEndpointAddress = 0;

    tr.ux_slave_transfer_request_endpoint = &device.ux_slave_device_control_endpoint;
    device.ux_slave_device_control_endpoint.ux_slave_endpoint_descriptor.wMaxPacketSize =
        device.ux_slave_device_descriptor.bMaxPacketSize0;
    tr.ux_slave_transfer_request_requested_length =
        device.ux_slave_device_descriptor.bMaxPacketSize0;
    tr.ux_slave_transfer_request_transfer_length =
        device.ux_slave_device_descriptor.bMaxPacketSize0;

    _ = ep._ux_dcd_ra8_usb_function(
        owner,
        ux.UX_DCD_CREATE_ENDPOINT,
        &device.ux_slave_device_control_endpoint,
    );

    device.ux_slave_device_control_endpoint.ux_slave_endpoint_state = ux.UX_ENDPOINT_RESET;
    tr.ux_slave_transfer_request_phase = ux.UX_TRANSFER_PHASE_DATA_IN;
    device.ux_slave_device_state = ux.UX_DEVICE_ATTACHED;
}

/// Enable bridge-side in-ISR auto-echo on the configured pipe pair.
pub fn ux_dcd_ra8_usb_auto_echo_enable(out_pipe: u8, in_pipe: u8) void {
    state.dcd_auto_echo_out_pipe = out_pipe;
    state.dcd_auto_echo_in_pipe = in_pipe;
    state.volWrite(bool, &state.dcd_auto_echo_enable, true);
}

/// Storm-guard recovery + stalled transfer watchdog kick (1 ms SysTick hook).
pub export fn ux_dcd_ra8_usb_irq_reenable() callconv(.c) void {
    state.volWrite(u32, &state.isr_spurious_run, 0);
    state.nvicSetEnabled(state.usb_irq_slot, true);

    var stashed = false;
    var i: usize = 1;
    while (i < state.ux_dcd_ra8_usb_max_pipes) : (i += 1) {
        if (state.dcd.pipes[i].xfer != null) {
            stashed = true;
        }
    }
    if (stashed) {
        state.nvicPend(state.usb_irq_slot);
    }
}

/// Bring up the USBX DCD bridge for the selected RA8 USB controller.
pub export fn ux_dcd_ra8_usb_initialize(speed: u8) callconv(.c) u16 {
    if (speed > ra8_hal.usb.speed_hs) {
        return fw_core.err.k_ra8_err_invalid_arg;
    }
    var rc = ra8_hal.abi.ra8_usb_device_init(speed);
    if (rc != fw_core.err.k_ra8_ok) return rc;

    ra8_hal.abi.ra8_usb_attach_handler(speed, &isr.eventCb, null);

    rc = initBindOwner(speed);
    if (rc != fw_core.err.k_ra8_ok) return rc;

    const slave = runtime_hooks.slave() orelse return fw_core.err.k_ra8_err_invalid_state;
    slave.ux_system_slave_speed = if (speed == ra8_hal.usb.speed_hs)
        ux.UX_HIGH_SPEED_DEVICE
    else
        ux.UX_FULL_SPEED_DEVICE;

    const device = &slave.ux_system_slave_device;
    initParseFramework(device);
    initSetupEp0(device, state.dcd.owner);

    if (speed == ra8_hal.usb.speed_hs) {
        if (state.regBlock(ra8_hal.usb.speed_hs)) |reg| {
            state.volWrite(u16, &state.syscfg_after_dcd_init, reg.SYSCFG);
        }
        state.volWrite(u16, &state.lpsts_after_dcd_init, state.readLpsts());
    }

    state.logInfo("DCD bridge installed");
    return fw_core.err.k_ra8_ok;
}

/// Tear down the USBX DCD bridge.
pub fn ux_dcd_ra8_usb_uninitialize() u16 {
    if (state.dcd.state == state.ux_dcd_ra8_usb_state_uninit) {
        return fw_core.err.k_ra8_err_invalid_state;
    }
    ra8_hal.abi.ra8_usb_attach_handler(state.dcd.speed, null, null);
    _ = ra8_hal.abi.ra8_usb_device_deinit(state.dcd.speed);
    if (state.dcd.owner) |owner| {
        owner.ux_slave_dcd_status = ux.UX_DCD_STATUS_HALTED;
        owner.ux_slave_dcd_function = null;
    }
    state.dcd.state = state.ux_dcd_ra8_usb_state_uninit;
    state.dcd.owner = null;
    return fw_core.err.k_ra8_ok;
}

/// Query the DCD bridge lifecycle state.
pub fn ux_dcd_ra8_usb_state() callconv(.c) u8 {
    return state.dcd.state;
}

// USBX stack-ops seam implementation for ra8_usb_device_open

var port_error_cb: ?usb_pal.ErrorCb = null;
var port_class_entry: ?usb_pal.ClassEntryFn = null;
var port_class_name: [64]u8 = @splat(0);

fn portErrorTrampoline(system_level: u32, system_context: u32, error_code: u32) callconv(.c) void {
    if (port_error_cb) |cb| {
        cb(system_level, system_context, error_code);
    }
}

fn portClassTrampoline(command: ?*ux.UxSlaveClassCommand) callconv(.c) u32 {
    const entry = port_class_entry orelse return ux.UX_ERROR;
    return entry(@ptrCast(command));
}

fn portSystemInit(pool: ?*anyopaque, pool_bytes: u32) callconv(.c) u16 {
    if (pool == null or pool_bytes == 0) {
        return fw_core.err.k_ra8_err_invalid_arg;
    }
    return if (runtime_hooks.systemInitialize(pool, pool_bytes, null, 0) == ux.UX_SUCCESS)
        fw_core.err.k_ra8_ok
    else
        fw_core.err.k_ra8_err_invalid_state;
}

fn portErrorCbRegister(error_cb: ?usb_pal.ErrorCb) callconv(.c) u16 {
    port_error_cb = error_cb;
    if (error_cb != null) {
        runtime_hooks.errorCallbackRegister(&portErrorTrampoline);
    } else {
        runtime_hooks.errorCallbackRegister(null);
    }
    return fw_core.err.k_ra8_ok;
}

fn portDeviceStackInit(
    hs_device_fw: ?[*]u8,
    hs_device_fw_len: u32,
    fs_device_fw: ?[*]u8,
    fs_device_fw_len: u32,
    strings_fw: ?[*]u8,
    strings_fw_len: u32,
    langid_fw: ?[*]u8,
    langid_fw_len: u32,
) callconv(.c) u16 {
    const status = runtime_hooks.deviceStackInitialize(
        hs_device_fw,
        hs_device_fw_len,
        fs_device_fw,
        fs_device_fw_len,
        strings_fw,
        strings_fw_len,
        langid_fw,
        langid_fw_len,
        null,
    );
    return if (status == ux.UX_SUCCESS) fw_core.err.k_ra8_ok else fw_core.err.k_ra8_err_invalid_state;
}

fn portClassRegister(
    class_name_z: [*:0]const u8,
    class_entry: usb_pal.ClassEntryFn,
    configuration: u8,
    interface: u8,
    class_param: ?*anyopaque,
) callconv(.c) u16 {
    const param = class_param orelse return fw_core.err.k_ra8_err_invalid_arg;

    const name = std.mem.sliceTo(class_name_z, 0);
    if (name.len == 0 or name.len >= port_class_name.len) {
        return fw_core.err.k_ra8_err_invalid_arg;
    }
    @memcpy(port_class_name[0..name.len], name);
    port_class_name[name.len] = 0;
    port_class_entry = class_entry;

    const status = runtime_hooks.deviceStackClassRegister(
        @ptrCast(&port_class_name),
        &portClassTrampoline,
        configuration,
        interface,
        param,
    );
    return if (status == ux.UX_SUCCESS) fw_core.err.k_ra8_ok else fw_core.err.k_ra8_err_invalid_state;
}

fn portDcdOpen(port: u8) callconv(.c) u16 {
    const speed: u8 = if (port == usb_pal.device_port_hs)
        ra8_hal.usb.speed_hs
    else
        ra8_hal.usb.speed_fs;
    return ux_dcd_ra8_usb_initialize(speed);
}

const stack_ops: usb_pal.StackOps = .{
    .system_init = &portSystemInit,
    .error_cb_register = &portErrorCbRegister,
    .device_stack_init = &portDeviceStackInit,
    .class_register = &portClassRegister,
    .dcd_open = null,
};

const stack_ops_with_dcd: usb_pal.StackOps = .{
    .system_init = &portSystemInit,
    .error_cb_register = &portErrorCbRegister,
    .device_stack_init = &portDeviceStackInit,
    .class_register = &portClassRegister,
    .dcd_open = &portDcdOpen,
};

/// Return the USBX stack ops table without automatic DCD initialisation.
pub fn ux_device_port_stack_ops() *const usb_pal.StackOps {
    return &stack_ops;
}

/// Return the USBX stack ops table including `ux_dcd_ra8_usb_initialize`.
pub fn ux_device_port_stack_ops_with_dcd() *const usb_pal.StackOps {
    return &stack_ops_with_dcd;
}
