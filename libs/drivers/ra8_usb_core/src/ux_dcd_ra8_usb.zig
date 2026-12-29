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
    if (ra8_hal.abi.ra8_isr_lookup_slot(isr.pickEvent(speed), &slot) == fw_core.err.ok) {
        state.usb_irq_slot = slot;
    }
}

fn initBindOwner(speed: u8) u16 {
    const slave = runtime_hooks.slave() orelse return fw_core.err.invalid_state;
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
        if (rc != fw_core.err.ok) return rc;
        rc = ra8_hal.abi.ra8_isr_register(
            isr.pickEvent(speed),
            isr.pickIsr(speed),
            null,
            state.ra8_usb_dcd_isr_prio,
            null,
        );
        if (rc != fw_core.err.ok) return rc;
        initStormGuard(speed);
    }
    return fw_core.err.ok;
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
pub fn ux_dcd_ra8_usb_irq_reenable() void {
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
pub fn ux_dcd_ra8_usb_initialize(speed: u8) u16 {
    if (speed > ra8_hal.usb.speed_hs) {
        return fw_core.err.invalid_arg;
    }
    var rc = ra8_hal.abi.ra8_usb_device_init(speed);
    if (rc != fw_core.err.ok) return rc;

    ra8_hal.abi.ra8_usb_attach_handler(speed, &isr.eventCb, null);
    fw_core.time.setUsbHook(&ux_dcd_ra8_usb_irq_reenable);

    rc = initBindOwner(speed);
    if (rc != fw_core.err.ok) return rc;

    const slave = runtime_hooks.slave() orelse return fw_core.err.invalid_state;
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
    return fw_core.err.ok;
}

/// Tear down the USBX DCD bridge.
pub fn ux_dcd_ra8_usb_uninitialize() u16 {
    if (state.dcd.state == state.ux_dcd_ra8_usb_state_uninit) {
        return fw_core.err.invalid_state;
    }
    ra8_hal.abi.ra8_usb_attach_handler(state.dcd.speed, null, null);
    _ = ra8_hal.abi.ra8_usb_device_deinit(state.dcd.speed);
    if (state.dcd.owner) |owner| {
        owner.ux_slave_dcd_status = ux.UX_DCD_STATUS_HALTED;
        owner.ux_slave_dcd_function = null;
    }
    state.dcd.state = state.ux_dcd_ra8_usb_state_uninit;
    state.dcd.owner = null;
    return fw_core.err.ok;
}

/// Query the DCD bridge lifecycle state.
pub fn ux_dcd_ra8_usb_state() u8 {
    return state.dcd.state;
}

// USBX stack-ops seam implementation for ra8_usb_device_open

var port_error_cb: ?usb_pal.ErrorCb = null;
var port_class_entry: ?usb_pal.ClassEntryFn = null;
var port_class_name: [64]u8 = @splat(0);

fn portErrorTrampoline(system_level: u32, system_context: u32, error_code: u32) void {
    if (port_error_cb) |cb| {
        cb(system_level, system_context, error_code);
    }
}

fn portClassTrampoline(command: ?*ux.UxSlaveClassCommand) u32 {
    const entry = port_class_entry orelse return ux.UX_ERROR;
    return entry(@ptrCast(command));
}

fn portSystemInit(pool: ?*anyopaque, pool_bytes: u32) u16 {
    if (pool == null or pool_bytes == 0) {
        return fw_core.err.invalid_arg;
    }
    return if (runtime_hooks.systemInitialize(pool, pool_bytes, null, 0) == ux.UX_SUCCESS)
        fw_core.err.ok
    else
        fw_core.err.invalid_state;
}

fn portErrorCbRegister(error_cb: ?usb_pal.ErrorCb) u16 {
    port_error_cb = error_cb;
    if (error_cb != null) {
        runtime_hooks.errorCallbackRegister(&portErrorTrampoline);
    } else {
        runtime_hooks.errorCallbackRegister(null);
    }
    return fw_core.err.ok;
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
) u16 {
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
    return if (status == ux.UX_SUCCESS) fw_core.err.ok else fw_core.err.invalid_state;
}

fn portClassRegister(
    class_name_z: [*:0]const u8,
    class_entry: usb_pal.ClassEntryFn,
    configuration: u8,
    interface: u8,
    class_param: ?*anyopaque,
) u16 {
    const param = class_param orelse return fw_core.err.invalid_arg;

    const name = std.mem.sliceTo(class_name_z, 0);
    if (name.len == 0 or name.len >= port_class_name.len) {
        return fw_core.err.invalid_arg;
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
    return if (status == ux.UX_SUCCESS) fw_core.err.ok else fw_core.err.invalid_state;
}

fn portDcdOpen(port: u8) u16 {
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

test {
    _ = usbx_port_tests;
}

const usbx_port_tests = struct {
    const dcd = @import("ux_dcd_ra8_usb.zig");

    const soc = state.soc;

    // Mock `ra8_usb_core` / `fw_rtos` / RA8 HAL C-ABI runtime symbols

    var mock_slave: ux.UxSystemSlave = .{};
    var mock_ctrl_buf: [256]u8 = @splat(0);
    var mock_hs_fw: [64]u8 = @splat(0x11);
    var mock_fs_fw: [64]u8 = @splat(0x22);

    var mock_sem_status: u32 = ux.TX_SUCCESS;
    var mock_sem_puts: u32 = 0;
    var mock_sem_gets: u32 = 0;
    var mock_ctrl_req_rc: u32 = ux.UX_SUCCESS;
    var mock_ctrl_req_calls: u32 = 0;
    var mock_disconnect_calls: u32 = 0;
    var mock_stall_calls: u32 = 0;
    var mock_last_stalled_ep: ?*ux.UxSlaveEndpoint = null;
    var mock_stack_xfer_calls: u32 = 0;
    var mock_last_stack_xfer_len: usize = 0;
    var mock_err_cb: ?*const fn (u32, u32, u32) void = null;

    var mock_hal_init_rc: u16 = fw_core.err.ok;
    var mock_isr_slot: u16 = 7;
    var mock_registered_isr: ?dcd.isr.IsrHandler = null;
    var mock_attached_fn: ?ra8_hal.usb.EventFn = null;
    var mock_attached_ctx: ?*anyopaque = null;
    var mock_intsts0_snap: u16 = 0;
    var mock_dispatch_calls: u32 = 0;
    var mock_clear_status_calls: u32 = 0;
    var mock_busreset_rearm_calls: u32 = 0;
    var mock_cfg_ep_calls: u32 = 0;
    var mock_cfg_ep_rc: u16 = fw_core.err.ok;
    var mock_last_cfg_type: u8 = 0;
    var mock_last_cfg_dir: u8 = 0;
    var mock_stall_ep_calls: u32 = 0;
    var mock_queue_in_calls: u32 = 0;
    var mock_queue_in_rc: u16 = fw_core.err.ok;
    var mock_queue_in_last_len: u16 = 0;
    var mock_queue_in_last_buf: [512]u8 = @splat(0);
    var mock_queue_out_rc: u16 = fw_core.err.ok;
    var mock_queue_out_data: [64]u8 = @splat(0);
    var mock_queue_out_len: u16 = 0;
    var mock_rearm_calls: u32 = 0;
    var mock_park_calls: u32 = 0;
    var mock_ctrl_resp_calls: u32 = 0;
    var mock_ctrl_resp_last_accept: bool = false;
    var mock_dcp_in_calls: u32 = 0;
    var mock_dcp_out_arm_calls: u32 = 0;
    var mock_dcp_out_read_data: [64]u8 = @splat(0);
    var mock_dcp_out_read_len: u16 = 0;
    var mock_read_setup_rc: u16 = fw_core.err.ok;
    var mock_read_setup_pkt: ra8_hal.usb.Setup = .{};
    var mock_chg_fn_calls: u32 = 0;
    var mock_chg_fn_last: usize = 0;

    fn mockChangeFn(new_state: usize) u32 {
        mock_chg_fn_calls += 1;
        mock_chg_fn_last = new_state;
        return ux.UX_SUCCESS;
    }

    fn mockSemGet(_: *ux.TxSemaphore, _: usize) u32 {
        mock_sem_gets += 1;
        return mock_sem_status;
    }

    fn mockSemPut(_: *ux.TxSemaphore) u32 {
        mock_sem_puts += 1;
        return ux.TX_SUCCESS;
    }

    fn mockUxSystemInitialize(_: ?*anyopaque, sz: usize, _: ?*anyopaque, _: usize) u32 {
        return if (sz > 0) ux.UX_SUCCESS else ux.UX_ERROR;
    }

    fn mockUxErrorCallbackRegister(cb: ?*const fn (u32, u32, u32) void) void {
        mock_err_cb = cb;
    }

    fn mockUxDeviceStackInitialize(_: ?[*]u8, _: usize, _: ?[*]u8, _: usize, _: ?[*]u8, _: usize, _: ?[*]u8, _: usize, _: ?*const fn (usize) u32) u32 {
        return ux.UX_SUCCESS;
    }

    fn mockUxDeviceStackClassRegister(_: ?[*:0]u8, _: ?ux.ClassEntryFn, _: usize, _: usize, _: ?*anyopaque) u32 {
        return ux.UX_SUCCESS;
    }

    fn mockUxControlRequestProcess(_: ?*ux.UxSlaveTransfer) u32 {
        mock_ctrl_req_calls += 1;
        return mock_ctrl_req_rc;
    }

    fn mockUxDisconnect() u32 {
        mock_disconnect_calls += 1;
        return ux.UX_SUCCESS;
    }

    fn mockEndpointStall(endpoint: ?*ux.UxSlaveEndpoint) u32 {
        mock_stall_calls += 1;
        mock_last_stalled_ep = endpoint;
        return ux.UX_SUCCESS;
    }

    fn mockTransferRequest(tr: ?*ux.UxSlaveTransfer, len: usize, _: usize) u32 {
        mock_stack_xfer_calls += 1;
        mock_last_stack_xfer_len = len;
        tr.?.ux_slave_transfer_request_actual_length = len;
        return ux.UX_SUCCESS;
    }

    fn mockIsrInit() u16 {
        return fw_core.err.ok;
    }

    fn mockIsrRegister(_: u16, handler_raw: ?*const anyopaque, _: ?*anyopaque, _: u8, _: ?*u16) u16 {
        const handler: ?dcd.isr.IsrHandler = if (handler_raw) |h| @ptrCast(@alignCast(h)) else null;
        mock_registered_isr = handler;
        return fw_core.err.ok;
    }

    fn mockIsrLookupSlot(_: u16, out_slot: *u16) u16 {
        out_slot.* = mock_isr_slot;
        return fw_core.err.ok;
    }

    fn mockUsbDeviceInit(_: u8) u16 {
        return mock_hal_init_rc;
    }

    fn mockUsbDeviceDeinit(_: u8) u16 {
        return fw_core.err.ok;
    }

    fn mockUsbAttachHandler(_: u8, fn_ptr: ?ra8_hal.usb.EventFn, ctx: ?*anyopaque) void {
        mock_attached_fn = fn_ptr;
        mock_attached_ctx = ctx;
    }

    fn mockUsbIntsts0Snapshot(_: u8) u16 {
        return mock_intsts0_snap;
    }

    fn mockUsbDispatch(_: u8) void {
        mock_dispatch_calls += 1;
    }

    fn mockUsbClearStatus(_: u8, _: u16) u16 {
        mock_clear_status_calls += 1;
        return fw_core.err.ok;
    }

    fn mockUsbBusresetRearm(_: u8) u16 {
        mock_busreset_rearm_calls += 1;
        return fw_core.err.ok;
    }

    fn mockUsbConfigureEndpoint(_: u8, _: u8, _: u8, dir: u8, ep_type: u8, _: u16) u16 {
        mock_cfg_ep_calls += 1;
        mock_last_cfg_dir = dir;
        mock_last_cfg_type = ep_type;
        return mock_cfg_ep_rc;
    }

    fn mockUsbStallEndpoint(_: u8, _: u8) u16 {
        mock_stall_ep_calls += 1;
        return fw_core.err.ok;
    }

    fn mockUsbQueueIn(_: u8, _: u8, data: ?[*]const u8, len: u16) u16 {
        mock_queue_in_calls += 1;
        mock_queue_in_last_len = len;
        if (len > 0 and data != null) {
            const n = @min(len, mock_queue_in_last_buf.len);
            @memcpy(mock_queue_in_last_buf[0..n], data.?[0..n]);
        }
        return mock_queue_in_rc;
    }

    fn mockUsbQueueOut(_: u8, _: u8, data: [*]u8, in_out_len: *u16, _: bool) u16 {
        if (mock_queue_out_rc != fw_core.err.ok) return mock_queue_out_rc;
        const cap = in_out_len.*;
        const n = if (mock_queue_out_len < cap) mock_queue_out_len else cap;
        if (n > 0) @memcpy(data[0..n], mock_queue_out_data[0..n]);
        in_out_len.* = n;
        return fw_core.err.ok;
    }

    fn mockUsbRearmOutPipe(_: u8, _: u8) u16 {
        mock_rearm_calls += 1;
        return fw_core.err.ok;
    }

    fn mockUsbParkOutPipe(_: u8, _: u8) u16 {
        mock_park_calls += 1;
        return fw_core.err.ok;
    }

    fn mockUsbControlResponse(_: u8, accept: bool) u16 {
        mock_ctrl_resp_calls += 1;
        mock_ctrl_resp_last_accept = accept;
        return fw_core.err.ok;
    }

    fn mockUsbDcpInData(_: u8, _: ?[*]const u8, _: u16) u16 {
        mock_dcp_in_calls += 1;
        return fw_core.err.ok;
    }

    fn mockUsbDcpOutArm(_: u8) u16 {
        mock_dcp_out_arm_calls += 1;
        return fw_core.err.ok;
    }

    fn mockUsbDcpOutRead(_: u8, buf: [*]u8, cap: u16, out_rx: *u16) u16 {
        const n = if (mock_dcp_out_read_len < cap) mock_dcp_out_read_len else cap;
        if (n > 0) @memcpy(buf[0..n], mock_dcp_out_read_data[0..n]);
        out_rx.* = n;
        return fw_core.err.ok;
    }

    fn mockUsbReadSetupUnconditional(_: u8, out_setup: *ra8_hal.usb.Setup) u16 {
        if (mock_read_setup_rc != fw_core.err.ok) return mock_read_setup_rc;
        out_setup.* = mock_read_setup_pkt;
        return fw_core.err.ok;
    }

    fn installPortHooks() void {
        ux.tx_hooks = .{
            .semaphore_get = mockSemGet,
            .semaphore_put = mockSemPut,
        };
        ra8_hal.abi_hooks = .{
            .isr_init = mockIsrInit,
            .isr_register = mockIsrRegister,
            .isr_lookup_slot = mockIsrLookupSlot,
            .usb_device_init = mockUsbDeviceInit,
            .usb_device_deinit = mockUsbDeviceDeinit,
            .usb_attach_handler = mockUsbAttachHandler,
            .usb_intsts0_snapshot = mockUsbIntsts0Snapshot,
            .usb_dispatch = mockUsbDispatch,
            .usb_clear_status = mockUsbClearStatus,
            .usb_device_busreset_rearm = mockUsbBusresetRearm,
            .usb_configure_endpoint = mockUsbConfigureEndpoint,
            .usb_stall_endpoint = mockUsbStallEndpoint,
            .usb_queue_in = mockUsbQueueIn,
            .usb_queue_out = mockUsbQueueOut,
            .usb_rearm_out_pipe = mockUsbRearmOutPipe,
            .usb_park_out_pipe = mockUsbParkOutPipe,
            .usb_control_response = mockUsbControlResponse,
            .usb_dcp_in_data = mockUsbDcpInData,
            .usb_dcp_out_arm = mockUsbDcpOutArm,
            .usb_dcp_out_read = mockUsbDcpOutRead,
            .usb_read_setup_unconditional = mockUsbReadSetupUnconditional,
        };
    }

    fn resetDcdGlobals() void {
        installPortHooks();
        if (dcd.ux_dcd_ra8_usb_state() != state.ux_dcd_ra8_usb_state_uninit) {
            _ = dcd.ux_dcd_ra8_usb_uninitialize();
        }
        dcd.runtime_hooks.hooks = .{
            .slave = &mock_slave,
            .system_initialize = &mockUxSystemInitialize,
            .error_callback_register = &mockUxErrorCallbackRegister,
            .device_stack_initialize = &mockUxDeviceStackInitialize,
            .device_stack_class_register = &mockUxDeviceStackClassRegister,
            .device_stack_disconnect = &mockUxDisconnect,
            .device_stack_control_request_process = &mockUxControlRequestProcess,
        };
        mock_slave = .{};
        mock_slave.ux_system_slave_device.ux_slave_device_control_endpoint.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_data_pointer = &mock_ctrl_buf;
        mock_hs_fw[7] = 64;
        mock_fs_fw[7] = 64;
        mock_slave.ux_system_slave_device_framework_high_speed = &mock_hs_fw;
        mock_slave.ux_system_slave_device_framework_length_high_speed = mock_hs_fw.len;
        mock_slave.ux_system_slave_device_framework_full_speed = &mock_fs_fw;
        mock_slave.ux_system_slave_device_framework_length_full_speed = mock_fs_fw.len;
        mock_slave.ux_system_slave_change_function = &mockChangeFn;

        state.diag = .{};
        state.dcd_auto_echo_enable = false;
        state.orphan_len = 0;
        state.orphan_pipe = 0;
        state.ctrl_out_pending = false;
        state.ctrl_out_tr = null;
        state.ctrl_out_done = false;
        state.setup_dispatch_count = 0;
        state.setup_packet_count = 0;
        state.last_dispatched_usbreq = 0;
        state.dvst_irq_count = 0;
        state.ctrt_irq_count = 0;
        state.isr_invocations = 0;
        state.isr_spurious_run = 0;
        state.dcd_irq_spurious_mask_count = 0;
        state.host_regs_fs = .{};
        state.host_regs_hs = .{};
        state.host_lpsts = 0x4000;
        state.host_nvic_enabled = false;
        state.host_nvic_pend_count = 0;
    }

    fn resetMockCounters() void {
        mock_sem_status = ux.TX_SUCCESS;
        mock_sem_puts = 0;
        mock_sem_gets = 0;
        mock_ctrl_req_rc = ux.UX_SUCCESS;
        mock_ctrl_req_calls = 0;
        mock_disconnect_calls = 0;
        mock_stall_calls = 0;
        mock_stack_xfer_calls = 0;
        mock_hal_init_rc = fw_core.err.ok;
        mock_cfg_ep_rc = fw_core.err.ok;
        mock_cfg_ep_calls = 0;
        mock_stall_ep_calls = 0;
        mock_queue_in_calls = 0;
        mock_queue_in_rc = fw_core.err.ok;
        mock_queue_out_rc = fw_core.err.ok;
        mock_queue_out_len = 0;
        mock_rearm_calls = 0;
        mock_park_calls = 0;
        mock_ctrl_resp_calls = 0;
        mock_dcp_in_calls = 0;
        mock_dcp_out_arm_calls = 0;
        mock_dcp_out_read_len = 0;
        mock_busreset_rearm_calls = 0;
        mock_dispatch_calls = 0;
        mock_clear_status_calls = 0;
        mock_chg_fn_calls = 0;
    }

    fn resetHarness() void {
        resetDcdGlobals();
        resetMockCounters();
    }

    test "ux_dcd initialize, EP0 setup, and uninitialize lifecycle" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(state.ux_dcd_ra8_usb_state_uninit, dcd.ux_dcd_ra8_usb_state());
        try std.testing.expectEqual(fw_core.err.invalid_state, dcd.ux_dcd_ra8_usb_uninitialize());
        try std.testing.expectEqual(fw_core.err.invalid_arg, dcd.ux_dcd_ra8_usb_initialize(9));

        state.host_regs_hs.SYSCFG = 0x0401;
        try std.testing.expectEqual(fw_core.err.ok, dcd.ux_dcd_ra8_usb_initialize(ra8_hal.usb.speed_hs));
        try std.testing.expectEqual(state.ux_dcd_ra8_usb_state_ready, dcd.ux_dcd_ra8_usb_state());
        try std.testing.expectEqual(@as(u16, 0x0401), state.syscfg_after_dcd_init);
        try std.testing.expectEqual(@as(u16, 0x4000), state.lpsts_after_dcd_init);
        try std.testing.expectEqual(ux.UX_DEVICE_ATTACHED, mock_slave.ux_system_slave_device.ux_slave_device_state);
        try std.testing.expect(mock_registered_isr != null);

        try std.testing.expectEqual(fw_core.err.ok, dcd.ux_dcd_ra8_usb_uninitialize());
        try std.testing.expectEqual(state.ux_dcd_ra8_usb_state_uninit, dcd.ux_dcd_ra8_usb_state());
    }

    test "ux_dcd function dispatcher handles endpoint create, stall, destroy, state change" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(ux.UX_CONTROLLER_UNKNOWN, dcd.ep._ux_dcd_ra8_usb_function(null, ux.UX_DCD_GET_FRAME_NUMBER, null));
        try std.testing.expectEqual(fw_core.err.ok, dcd.ux_dcd_ra8_usb_initialize(ra8_hal.usb.speed_fs));

        var ep_out: ux.UxSlaveEndpoint = .{};
        ep_out.ux_slave_endpoint_descriptor.bEndpointAddress = 0x02;
        ep_out.ux_slave_endpoint_descriptor.bmAttributes = 0x02;
        ep_out.ux_slave_endpoint_descriptor.wMaxPacketSize = 64;
        try std.testing.expectEqual(ux.UX_SUCCESS, dcd.ep._ux_dcd_ra8_usb_function(null, ux.UX_DCD_CREATE_ENDPOINT, &ep_out));
        try std.testing.expectEqual(@as(u32, 1), mock_park_calls);
        try std.testing.expectEqual(@as(u8, 0), state.dcd.pipes[2].dir_in);

        try std.testing.expectEqual(ux.UX_SUCCESS, dcd.ep._ux_dcd_ra8_usb_function(null, ux.UX_DCD_STALL_ENDPOINT, &ep_out));
        try std.testing.expectEqual(@as(u32, 1), mock_stall_ep_calls);

        try std.testing.expectEqual(ux.UX_SUCCESS, dcd.ep._ux_dcd_ra8_usb_function(null, ux.UX_DCD_CHANGE_STATE, @ptrFromInt(ux.UX_DEVICE_CONFIGURED)));
        try std.testing.expectEqual(state.ux_dcd_ra8_usb_state_active, dcd.ux_dcd_ra8_usb_state());
        try std.testing.expectEqual(@as(u32, 1), state.diag.chg_state_configured);

        try std.testing.expectEqual(ux.UX_SUCCESS, dcd.ep._ux_dcd_ra8_usb_function(null, ux.UX_DCD_DESTROY_ENDPOINT, &ep_out));
        try std.testing.expectEqual(ux.UX_FUNCTION_NOT_SUPPORTED, dcd.ep._ux_dcd_ra8_usb_function(null, 999, null));
    }

    test "ux_dcd orphan OUT capture and consumption on subsequent transfer request" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(fw_core.err.ok, dcd.ux_dcd_ra8_usb_initialize(ra8_hal.usb.speed_fs));

        var ep_out: ux.UxSlaveEndpoint = .{};
        ep_out.ux_slave_endpoint_descriptor.bEndpointAddress = 0x02;
        ep_out.ux_slave_endpoint_descriptor.bmAttributes = 0x02;
        ep_out.ux_slave_endpoint_descriptor.wMaxPacketSize = 64;
        _ = dcd.ep._ux_dcd_ra8_usb_function(null, ux.UX_DCD_CREATE_ENDPOINT, &ep_out);

        mock_queue_out_data[0] = 0x55;
        mock_queue_out_data[1] = 0x53;
        mock_queue_out_len = 31;
        dcd.ux_dcd_ra8_usb_irq(ra8_hal.usb.speed_fs, 1 << soc.usb.ra8_int0_bit_brdy);
        try std.testing.expectEqual(@as(u16, 31), state.orphan_len);
        try std.testing.expectEqual(@as(u8, 2), state.orphan_pipe);

        var rx_buf: [64]u8 = @splat(0);
        var tr: ux.UxSlaveTransfer = .{};
        tr.ux_slave_transfer_request_endpoint = &ep_out;
        tr.ux_slave_transfer_request_data_pointer = &rx_buf;
        tr.ux_slave_transfer_request_requested_length = 64;
        try std.testing.expectEqual(ux.UX_SUCCESS, dcd.ep._ux_dcd_ra8_usb_function(null, ux.UX_DCD_TRANSFER_REQUEST, &tr));
        try std.testing.expectEqual(@as(u16, 0), state.orphan_len);
        try std.testing.expectEqual(@as(usize, 31), tr.ux_slave_transfer_request_actual_length);
        try std.testing.expectEqual(@as(u8, 0x55), rx_buf[0]);
        try std.testing.expectEqual(@as(u32, 1), mock_sem_puts);
    }

    test "ux_dcd IRQ DVST speed tracking, CTRT SET_ADDRESS short-circuit, and deferred ctrl OUT" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(fw_core.err.ok, dcd.ux_dcd_ra8_usb_initialize(ra8_hal.usb.speed_hs));

        // DVST with RHST=FS (2) re-aims framework and enters Default re-arm.
        state.host_regs_hs.DVSTCTR0 = 0x0002;
        state.host_regs_hs.USBREQ = 0x0680; // GET_DESCRIPTOR
        state.host_regs_hs.USBLENG = 0x0012;
        const dvst_default_sts: u16 = (@as(u16, 1) << soc.usb.ra8_int0_bit_dvst) | soc.usb.ra8_dvsq_default;
        dcd.ux_dcd_ra8_usb_irq(ra8_hal.usb.speed_hs, dvst_default_sts);
        try std.testing.expectEqual(ux.UX_FULL_SPEED_DEVICE, mock_slave.ux_system_slave_speed);
        try std.testing.expectEqual(@as(u32, 1), mock_busreset_rearm_calls);
        try std.testing.expectEqual(@as(u32, 1), mock_ctrl_req_calls);

        // CTRT + VALID with SET_ADDRESS (0x0500, wLength=0) clears VALID and skips chapter-9.
        state.host_regs_hs.USBREQ = 0x0500;
        state.host_regs_hs.USBLENG = 0;
        state.host_regs_hs.INTSTS0 = soc.usb.ra8_intsts0_mask_valid;
        dcd.ux_dcd_ra8_usb_irq(ra8_hal.usb.speed_hs, (@as(u16, 1) << soc.usb.ra8_int0_bit_ctrt) | soc.usb.ra8_intsts0_mask_valid);
        try std.testing.expectEqual(@as(u16, 0), state.host_regs_hs.INTSTS0 & soc.usb.ra8_intsts0_mask_valid);
        try std.testing.expectEqual(@as(u32, 1), mock_ctrl_req_calls);

        // Deferred control-OUT data stage (e.g. DFU_DNLOAD): arms DCP on SETUP, drains on BRDY.
        const dfu_setup = ra8_hal.usb.Setup{
            .bm_request_type = 0x21,
            .b_request = 0x01,
            .w_value = 0,
            .w_index = 0,
            .w_length = 4,
        };
        try std.testing.expectEqual(ux.UX_SUCCESS, dcd.setup.dispatchSetup(&dfu_setup));
        try std.testing.expect(state.ctrl_out_pending);
        try std.testing.expectEqual(@as(u32, 1), mock_dcp_out_arm_calls);

        mock_dcp_out_read_data[0] = 0xDE;
        mock_dcp_out_read_data[1] = 0xAD;
        mock_dcp_out_read_len = 4;
        state.host_regs_hs.BRDYSTS = 0x0001;
        dcd.ux_dcd_ra8_usb_irq(ra8_hal.usb.speed_hs, 1 << soc.usb.ra8_int0_bit_brdy);
        try std.testing.expect(!state.ctrl_out_pending);
        try std.testing.expect(state.ctrl_out_done);
        try std.testing.expectEqual(@as(u8, 0xDE), mock_ctrl_buf[0]);
        try std.testing.expectEqual(@as(u32, 2), mock_ctrl_req_calls);
    }

    test "ux_dcd storm guard masks after threshold and reenable clears run counter + pends stashed pipe" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(fw_core.err.ok, dcd.ux_dcd_ra8_usb_initialize(ra8_hal.usb.speed_fs));

        mock_intsts0_snap = 0x0090; // status bits only, no event
        var n: u32 = 0;
        while (n < state.ra8_usb_storm_mask_run) : (n += 1) {
            dcd.isr.usbfsIsr(null);
        }
        try std.testing.expect(!state.host_nvic_enabled);
        try std.testing.expectEqual(@as(u32, 1), state.dcd_irq_spurious_mask_count);

        var dummy_tr: ux.UxSlaveTransfer = .{};
        state.dcd.pipes[1].xfer = &dummy_tr;
        dcd.ux_dcd_ra8_usb_irq_reenable();
        try std.testing.expect(state.host_nvic_enabled);
        try std.testing.expectEqual(@as(u32, 0), state.isr_spurious_run);
        try std.testing.expectEqual(@as(u32, 1), state.host_nvic_pend_count);
    }

    test "ux_device_port_stack_ops opens USBX stack cleanly" {
        installPortHooks();
        resetHarness();
        const ops = dcd.ux_device_port_stack_ops_with_dcd();
        var pool: [128]u8 = @splat(0);
        try std.testing.expectEqual(fw_core.err.ok, ops.system_init.?(&pool, pool.len));
        try std.testing.expectEqual(fw_core.err.ok, ops.error_cb_register.?(null));
        try std.testing.expectEqual(fw_core.err.ok, ops.device_stack_init.?(&mock_hs_fw, 64, &mock_fs_fw, 64, &mock_hs_fw, 1, &mock_fs_fw, 1));
        var dummy_param: u32 = 1;
        const dummy_entry = struct {
            fn run(_: ?*anyopaque) u32 {
                return ux.UX_SUCCESS;
            }
        }.run;
        try std.testing.expectEqual(fw_core.err.ok, ops.class_register.?("cdc_acm", &dummy_entry, 1, 0, &dummy_param));
        try std.testing.expectEqual(fw_core.err.ok, ops.dcd_open.?(usb_pal.device_port_fs));
        try std.testing.expectEqual(state.ux_dcd_ra8_usb_state_ready, dcd.ux_dcd_ra8_usb_state());
    }

    test "ux_dcd diag rings are active on host tests and record trace events" {
        comptime std.debug.assert(state.enable_diag);
        installPortHooks();
        resetHarness();
        const before = state.traceLen();
        state.traceEvent(state.dcd_trace_kind_setup, 0x06, 0x0100);
        try std.testing.expectEqual(before +% 1, state.traceLen());
        const slot: usize = @intCast(before % state.dcd_trace_entries);
        const expected: u32 = (@as(u32, state.dcd_trace_kind_setup) << state.dcd_trace_kind_shift) |
            (@as(u32, 0x06) << state.dcd_trace_code_shift) |
            0x0100;
        try std.testing.expectEqual(expected, state.traceAt(slot));
    }
};
