//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX device-controller-driver bridge to `ra8_usb` and `ra8_usb_pal`
//! `ux_device_port_stack_ops*` seam implementation.

const std = @import("std");
pub const dvst = @import("dcd_internal/dvst.zig");
pub const dvst_default = @import("dcd_internal/dvst_default.zig");
pub const ep = @import("dcd_internal/ep.zig");
pub const irq = @import("dcd_internal/irq.zig");
pub const isr = @import("dcd_internal/isr.zig");
pub const setup = @import("dcd_internal/setup.zig");
pub const state = @import("dcd_internal/state.zig");
pub const xfer = @import("dcd_internal/xfer.zig");
pub const ux_dcd_ra8_usb_irq = irq.ux_dcd_ra8_usb_irq;
const c = state.c;

const is_polled_only = @hasDecl(c, "RA8_USB_POLLED_ONLY");

comptime {
    state.exportAll();
    _ = &ep._ux_dcd_ra8_usb_function;
    _ = &irq.ux_dcd_ra8_usb_irq;
}

fn initStormGuard(speed: c.ra8_usb_speed_t) void {
    var slot: u16 = 0;
    if (c.ra8_isr_lookup_slot(isr.pickEvent(speed), &slot) == c.k_ra8_ok) {
        state.s_usb_irq_slot = slot;
    }
}

fn initBindOwner(speed: c.ra8_usb_speed_t) c.ra8_err_t {
    if (c._ux_system_slave == null) {
        return c.k_ra8_err_invalid_state;
    }
    const owner: *c.UX_SLAVE_DCD = &c._ux_system_slave.*.ux_system_slave_dcd;
    owner.ux_slave_dcd_status = c.UX_DCD_STATUS_OPERATIONAL;
    owner.ux_slave_dcd_controller_type = state.k_ra8_usb_dcd_controller_id;
    owner.ux_slave_dcd_function = &ep._ux_dcd_ra8_usb_function;
    owner.ux_slave_dcd_controller_hardware = &state.g_dcd;

    state.g_dcd.speed = speed;
    state.g_dcd.owner = owner;
    state.g_dcd.state = c.k_ux_dcd_ra8_usb_state_ready;

    for (0..c.k_ux_dcd_ra8_usb_max_pipes) |i| {
        state.g_dcd.pipes[i].xfer = null;
    }

    if (comptime !is_polled_only) {
        var rc = c.ra8_isr_init();
        if (rc != c.k_ra8_ok) return rc;
        rc = c.ra8_isr_register(
            isr.pickEvent(speed),
            isr.pickIsr(speed),
            null,
            state.k_ra8_usb_dcd_isr_prio,
            null,
        );
        if (rc != c.k_ra8_ok) return rc;
        initStormGuard(speed);
    }
    return c.k_ra8_ok;
}

fn initParseFramework(device: [*c]c.UX_SLAVE_DEVICE) void {
    if (c._ux_system_slave.*.ux_system_slave_speed == c.UX_HIGH_SPEED_DEVICE) {
        c._ux_system_slave.*.ux_system_slave_device_framework =
            c._ux_system_slave.*.ux_system_slave_device_framework_high_speed;
        c._ux_system_slave.*.ux_system_slave_device_framework_length =
            c._ux_system_slave.*.ux_system_slave_device_framework_length_high_speed;
    } else {
        c._ux_system_slave.*.ux_system_slave_device_framework =
            c._ux_system_slave.*.ux_system_slave_device_framework_full_speed;
        c._ux_system_slave.*.ux_system_slave_device_framework_length =
            c._ux_system_slave.*.ux_system_slave_device_framework_length_full_speed;
    }

    if (c._ux_system_slave.*.ux_system_slave_device_framework != null) {
        _ = c._ux_utility_descriptor_parse(
            c._ux_system_slave.*.ux_system_slave_device_framework,
            @ptrCast(c._ux_system_device_descriptor_structure),
            c.UX_DEVICE_DESCRIPTOR_ENTRIES,
            @ptrCast(&device.*.ux_slave_device_descriptor),
        );
    }
}

fn uxMsToTick(ms: c.ULONG) c.ULONG {
    return (ms * c.UX_PERIODIC_RATE) / 1000;
}

fn initSetupEp0(device: [*c]c.UX_SLAVE_DEVICE, owner: [*c]c.UX_SLAVE_DCD) void {
    const tr = &device.*.ux_slave_device_control_endpoint.ux_slave_endpoint_transfer_request;
    tr.*.ux_slave_transfer_request_timeout = uxMsToTick(c.UX_CONTROL_TRANSFER_TIMEOUT);
    tr.*.ux_slave_transfer_request_current_data_pointer = tr.*.ux_slave_transfer_request_data_pointer;
    tr.*.ux_slave_transfer_request_endpoint = &device.*.ux_slave_device_control_endpoint;
    device.*.ux_slave_device_control_endpoint.ux_slave_endpoint_descriptor.wMaxPacketSize =
        device.*.ux_slave_device_descriptor.bMaxPacketSize0;
    tr.*.ux_slave_transfer_request_requested_length =
        device.*.ux_slave_device_descriptor.bMaxPacketSize0;
    tr.*.ux_slave_transfer_request_transfer_length =
        device.*.ux_slave_device_descriptor.bMaxPacketSize0;

    _ = ep._ux_dcd_ra8_usb_function(
        owner,
        c.UX_DCD_CREATE_ENDPOINT,
        &device.*.ux_slave_device_control_endpoint,
    );

    device.*.ux_slave_device_control_endpoint.ux_slave_endpoint_state = c.UX_ENDPOINT_RESET;
    tr.*.ux_slave_transfer_request_phase = c.UX_TRANSFER_PHASE_DATA_IN;
    device.*.ux_slave_device_state = c.UX_DEVICE_ATTACHED;
}

/// Enable bridge-side in-ISR auto-echo on the configured pipe pair.
pub export fn ux_dcd_ra8_usb_auto_echo_enable(out_pipe: u8, in_pipe: u8) callconv(.c) void {
    state.g_dcd_auto_echo_out_pipe = out_pipe;
    state.g_dcd_auto_echo_in_pipe = in_pipe;
    state.volWrite(u32, &state.g_dcd_auto_echo_enable, 1);
}

/// Storm-guard recovery + stalled transfer watchdog kick (1 ms SysTick hook).
pub export fn ux_dcd_ra8_usb_irq_reenable() callconv(.c) void {
    state.volWrite(u32, &state.g_isr_spurious_run, 0);
    state.nvicSetEnabled(state.s_usb_irq_slot, true);

    var stashed = false;
    var i: usize = 1;
    while (i < c.k_ux_dcd_ra8_usb_max_pipes) : (i += 1) {
        if (state.g_dcd.pipes[i].xfer != null) {
            stashed = true;
        }
    }
    if (stashed) {
        state.nvicPend(state.s_usb_irq_slot);
    }
}

/// Bring up the USBX DCD bridge for the selected RA8 USB controller.
pub export fn ux_dcd_ra8_usb_initialize(speed: c.ra8_usb_speed_t) callconv(.c) c.ra8_err_t {
    if (speed > c.k_ra8_usb_speed_hs) {
        return c.k_ra8_err_invalid_arg;
    }
    var rc = c.ra8_usb_device_init(speed);
    if (rc != c.k_ra8_ok) return rc;

    c.ra8_usb_attach_handler(speed, &isr.eventCb, null);

    rc = initBindOwner(speed);
    if (rc != c.k_ra8_ok) return rc;

    c._ux_system_slave.*.ux_system_slave_speed = if (speed == c.k_ra8_usb_speed_hs)
        c.UX_HIGH_SPEED_DEVICE
    else
        c.UX_FULL_SPEED_DEVICE;

    const device = &c._ux_system_slave.*.ux_system_slave_device;
    initParseFramework(device);
    initSetupEp0(device, state.g_dcd.owner);

    if (speed == c.k_ra8_usb_speed_hs) {
        if (state.regBlock(c.k_ra8_usb_speed_hs)) |reg| {
            state.volWrite(u16, &state.g_syscfg_after_dcd_init, reg.SYSCFG);
        }
        state.volWrite(u16, &state.g_lpsts_after_dcd_init, state.readLpsts());
    }

    state.logInfo("DCD bridge installed");
    return c.k_ra8_ok;
}

/// Tear down the USBX DCD bridge.
pub export fn ux_dcd_ra8_usb_uninitialize() callconv(.c) c.ra8_err_t {
    if (state.g_dcd.state == c.k_ux_dcd_ra8_usb_state_uninit) {
        return c.k_ra8_err_invalid_state;
    }
    c.ra8_usb_attach_handler(state.g_dcd.speed, null, null);
    _ = c.ra8_usb_device_deinit(state.g_dcd.speed);
    if (state.g_dcd.owner) |owner| {
        owner.*.ux_slave_dcd_status = c.UX_DCD_STATUS_HALTED;
        owner.*.ux_slave_dcd_function = null;
    }
    state.g_dcd.state = c.k_ux_dcd_ra8_usb_state_uninit;
    state.g_dcd.owner = null;
    return c.k_ra8_ok;
}

/// Query the DCD bridge lifecycle state.
pub export fn ux_dcd_ra8_usb_state() callconv(.c) c.ra8_usb_dcd_state_t {
    return state.g_dcd.state;
}

// ---------------------------------------------------------------------------
// USBX stack-ops seam implementation for ra8_usb_device_open
// ---------------------------------------------------------------------------

var s_port_error_cb: c.ra8_usb_device_error_cb_t = null;
var s_port_class_entry: c.ra8_usb_device_class_entry_fn_t = null;
var s_port_class_name: [64]c.UCHAR = @splat(0);

fn portErrorTrampoline(system_level: c.UINT, system_context: c.UINT, error_code: c.UINT) callconv(.c) void {
    if (s_port_error_cb) |cb| {
        cb(system_level, system_context, error_code);
    }
}

fn portClassTrampoline(command: [*c]c.UX_SLAVE_CLASS_COMMAND) callconv(.c) c.UINT {
    const entry = s_port_class_entry orelse return c.UX_ERROR;
    return entry(@ptrCast(command));
}

fn portSystemInit(pool: ?*anyopaque, pool_bytes: u32) callconv(.c) c.ra8_err_t {
    if (pool == null or pool_bytes == 0) {
        return c.k_ra8_err_invalid_arg;
    }
    return if (c._ux_system_initialize(pool, pool_bytes, null, 0) == c.UX_SUCCESS)
        c.k_ra8_ok
    else
        c.k_ra8_err_invalid_state;
}

fn portErrorCbRegister(error_cb: c.ra8_usb_device_error_cb_t) callconv(.c) c.ra8_err_t {
    s_port_error_cb = error_cb;
    if (error_cb != null) {
        c._ux_utility_error_callback_register(&portErrorTrampoline);
    } else {
        c._ux_utility_error_callback_register(null);
    }
    return c.k_ra8_ok;
}

fn portDeviceStackInit(
    hs_device_fw: [*c]u8,
    hs_device_fw_len: u32,
    fs_device_fw: [*c]u8,
    fs_device_fw_len: u32,
    strings_fw: [*c]u8,
    strings_fw_len: u32,
    langid_fw: [*c]u8,
    langid_fw_len: u32,
) callconv(.c) c.ra8_err_t {
    const status = c._ux_device_stack_initialize(
        @ptrCast(hs_device_fw),
        hs_device_fw_len,
        @ptrCast(fs_device_fw),
        fs_device_fw_len,
        @ptrCast(strings_fw),
        strings_fw_len,
        @ptrCast(langid_fw),
        langid_fw_len,
        null,
    );
    return if (status == c.UX_SUCCESS) c.k_ra8_ok else c.k_ra8_err_invalid_state;
}

fn portClassRegister(
    class_name: [*c]const u8,
    class_entry: c.ra8_usb_device_class_entry_fn_t,
    configuration: u8,
    interface: u8,
    class_param: ?*anyopaque,
) callconv(.c) c.ra8_err_t {
    if (class_name == null or class_entry == null or class_param == null) {
        return c.k_ra8_err_invalid_arg;
    }

    var len: usize = 0;
    while (len < s_port_class_name.len and class_name[len] != 0) : (len += 1) {
        s_port_class_name[len] = class_name[len];
    }
    if (len == 0 or len >= s_port_class_name.len) {
        return c.k_ra8_err_invalid_arg;
    }
    s_port_class_name[len] = 0;
    s_port_class_entry = class_entry;

    const status = c._ux_device_stack_class_register(
        &s_port_class_name,
        &portClassTrampoline,
        configuration,
        interface,
        class_param,
    );
    return if (status == c.UX_SUCCESS) c.k_ra8_ok else c.k_ra8_err_invalid_state;
}

fn portDcdOpen(port: c.ra8_usb_device_port_t) callconv(.c) c.ra8_err_t {
    const speed: c.ra8_usb_speed_t = if (port == c.k_ra8_usb_device_port_hs)
        c.k_ra8_usb_speed_hs
    else
        c.k_ra8_usb_speed_fs;
    return ux_dcd_ra8_usb_initialize(speed);
}

const s_stack_ops: c.ra8_usb_stack_ops_t = .{
    .system_init = &portSystemInit,
    .error_cb_register = &portErrorCbRegister,
    .device_stack_init = &portDeviceStackInit,
    .class_register = &portClassRegister,
    .dcd_open = null,
};

const s_stack_ops_with_dcd: c.ra8_usb_stack_ops_t = .{
    .system_init = &portSystemInit,
    .error_cb_register = &portErrorCbRegister,
    .device_stack_init = &portDeviceStackInit,
    .class_register = &portClassRegister,
    .dcd_open = &portDcdOpen,
};

/// Return the USBX stack ops table without automatic DCD initialisation.
pub export fn ux_device_port_stack_ops() callconv(.c) *const c.ra8_usb_stack_ops_t {
    return &s_stack_ops;
}

/// Return the USBX stack ops table including `ux_dcd_ra8_usb_initialize`.
pub export fn ux_device_port_stack_ops_with_dcd() callconv(.c) *const c.ra8_usb_stack_ops_t {
    return &s_stack_ops_with_dcd;
}
