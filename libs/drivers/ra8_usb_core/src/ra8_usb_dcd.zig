//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8 USB device-controller-driver bridge to `ra8_usb` and `ra8_usb_pal`
//! `portStackOps*` seam implementation.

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
pub const ra8UsbDcdIrq = irq.ra8UsbDcdIrq;

const fw_core = state.fw_core;
const ra8_hal = state.ra8_hal;
const usb_pal = state.usb_pal;
const usb_types = state.usb_types;

comptime {
    state.exportAll();
    _ = &ep._ra8_usb_dcd_function;
    if (!builtin.is_test) _ = runtime;
    _ = &irq.ra8UsbDcdIrq;
}

fn initStormGuard(speed: u8) void {
    var slot: u16 = 0;
    if (ra8_hal.abi.ra8_isr_lookup_slot(isr.pickEvent(speed), &slot) == fw_core.err.ok) {
        state.usb_irq_slot = slot;
    }
}

fn initBindOwner(speed: u8) u16 {
    const slave = runtime_hooks.deviceSystem() orelse return fw_core.err.invalid_state;
    const owner: *usb_types.Dcd = &slave.dcd;
    owner.status = usb_types.dcd_status_operational;
    owner.controller_type = state.ra8_usb_dcd_controller_id;
    owner.function = &ep._ra8_usb_dcd_function;
    owner.controller_hardware = &state.dcd;

    state.dcd.speed = speed;
    state.dcd.owner = owner;
    state.dcd.state = state.dcd_state_ready;

    for (0..state.ra8_usb_dcd_max_pipes) |i| {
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

fn initParseFramework(device: *usb_types.Device) void {
    const slave = runtime_hooks.deviceSystem() orelse return;
    if (slave.speed == usb_types.speed_high) {
        slave.device_framework = slave.device_framework_hs;
        slave.device_framework_len = slave.device_framework_hs_len;
    } else {
        slave.device_framework = slave.device_framework_fs;
        slave.device_framework_len = slave.device_framework_fs_len;
    }

    if (slave.device_framework) |fw| {
        _ = usb_types.parseDescriptor(
            fw[0..slave.device_framework_len],
            usb_types.device_descriptor_structure[0..usb_types.device_descriptor_entries],
            @import("std").mem.asBytes(&device.descriptor),
        );
    }
}

fn initSetupEp0(device: *usb_types.Device, owner: ?*usb_types.Dcd) void {
    const tr = &device.control_endpoint.transfer_request;
    device.control_endpoint.device = device;
    device.control_endpoint.descriptor.bEndpointAddress = 0;

    tr.endpoint = &device.control_endpoint;
    device.control_endpoint.descriptor.wMaxPacketSize =
        device.descriptor.bMaxPacketSize0;
    tr.requested_len =
        device.descriptor.bMaxPacketSize0;
    tr.transfer_len =
        device.descriptor.bMaxPacketSize0;

    _ = ep._ra8_usb_dcd_function(
        owner,
        usb_types.dcd_cmd_create_endpoint,
        &device.control_endpoint,
    );

    device.control_endpoint.state = usb_types.endpoint_reset;
    tr.phase = usb_types.transfer_phase_data_in;
    device.state = usb_types.device_state_attached;
}

/// Enable bridge-side in-ISR auto-echo on the configured pipe pair.
pub fn ra8UsbDcdAutoEchoEnable(out_pipe: u8, in_pipe: u8) void {
    state.dcd_auto_echo_out_pipe = out_pipe;
    state.dcd_auto_echo_in_pipe = in_pipe;
    state.volWrite(bool, &state.dcd_auto_echo_enable, true);
}

/// Storm-guard recovery + stalled transfer watchdog kick (1 ms SysTick hook).
pub fn ra8UsbDcdIrqReenable() void {
    state.volWrite(u32, &state.isr_spurious_run, 0);
    state.nvicSetEnabled(state.usb_irq_slot, true);

    var stashed = false;
    var i: usize = 1;
    while (i < state.ra8_usb_dcd_max_pipes) : (i += 1) {
        if (state.dcd.pipes[i].xfer != null) {
            stashed = true;
        }
    }
    if (stashed) {
        state.nvicPend(state.usb_irq_slot);
    }
}

/// Bring up the ra8_usb_core DCD bridge for the selected RA8 USB controller.
pub fn ra8UsbDcdInit(speed: u8) u16 {
    if (speed > ra8_hal.usb.speed_hs) {
        return fw_core.err.invalid_arg;
    }
    var rc = ra8_hal.abi.ra8_usb_device_init(speed);
    if (rc != fw_core.err.ok) return rc;

    ra8_hal.abi.ra8_usb_attach_handler(speed, &isr.eventCb, null);
    fw_core.time.setUsbHook(&ra8UsbDcdIrqReenable);

    rc = initBindOwner(speed);
    if (rc != fw_core.err.ok) return rc;

    const slave = runtime_hooks.deviceSystem() orelse return fw_core.err.invalid_state;
    slave.speed = if (speed == ra8_hal.usb.speed_hs)
        usb_types.speed_high
    else
        usb_types.speed_full;

    const device = &slave.device;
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

/// Tear down the ra8_usb_core DCD bridge.
pub fn ra8UsbDcdDeinit() u16 {
    if (state.dcd.state == state.dcd_state_uninit) {
        return fw_core.err.invalid_state;
    }
    ra8_hal.abi.ra8_usb_attach_handler(state.dcd.speed, null, null);
    _ = ra8_hal.abi.ra8_usb_device_deinit(state.dcd.speed);
    if (state.dcd.owner) |owner| {
        owner.status = usb_types.dcd_status_halted;
        owner.function = null;
    }
    state.dcd.state = state.dcd_state_uninit;
    state.dcd.owner = null;
    return fw_core.err.ok;
}

/// Query the DCD bridge lifecycle state.
pub fn dcd_state() u8 {
    return state.dcd.state;
}

// ra8_usb_core stack-ops seam implementation for ra8_usb_device_open

var port_error_cb: ?usb_pal.ErrorCb = null;
var port_class_entry: ?usb_pal.ClassEntryFn = null;
var port_class_name: [64]u8 = @splat(0);

fn portErrorTrampoline(system_level: u32, system_context: u32, error_code: u32) void {
    if (port_error_cb) |cb| {
        cb(system_level, system_context, error_code);
    }
}

fn portClassTrampoline(command: ?*usb_types.ClassCommand) u32 {
    const entry = port_class_entry orelse return usb_types.status_error;
    return entry(@ptrCast(command));
}

fn portSystemInit(pool: ?*anyopaque, pool_bytes: u32) u16 {
    if (pool == null or pool_bytes == 0) {
        return fw_core.err.invalid_arg;
    }
    return if (runtime_hooks.systemInitialize(pool, pool_bytes, null, 0) == usb_types.status_ok)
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
    return if (status == usb_types.status_ok) fw_core.err.ok else fw_core.err.invalid_state;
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
    return if (status == usb_types.status_ok) fw_core.err.ok else fw_core.err.invalid_state;
}

fn portDcdOpen(port: u8) u16 {
    const speed: u8 = if (port == usb_pal.device_port_hs)
        ra8_hal.usb.speed_hs
    else
        ra8_hal.usb.speed_fs;
    return ra8UsbDcdInit(speed);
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

/// Return the ra8_usb_core stack ops table without automatic DCD initialisation.
pub fn portStackOps() *const usb_pal.StackOps {
    return &stack_ops;
}

/// Return the ra8_usb_core stack ops table including `ra8UsbDcdInit`.
pub fn portStackOpsWithDcd() *const usb_pal.StackOps {
    return &stack_ops_with_dcd;
}

test {
    _ = dcd_port_tests;
}

const dcd_port_tests = struct {
    const dcd = @import("ra8_usb_dcd.zig");

    const soc = state.soc;

    // Mock `ra8_usb_core` / `fw_rtos` / RA8 HAL C-ABI runtime symbols

    var mock_slave: usb_types.DeviceSystem = .{};
    var mock_ctrl_buf: [256]u8 = @splat(0);
    var mock_hs_fw: [64]u8 = @splat(0x11);
    var mock_fs_fw: [64]u8 = @splat(0x22);

    var mock_sem_status: u32 = usb_types.rtos_ok;
    var mock_sem_puts: u32 = 0;
    var mock_sem_gets: u32 = 0;
    var mock_ctrl_req_rc: u32 = usb_types.status_ok;
    var mock_ctrl_req_calls: u32 = 0;
    var mock_disconnect_calls: u32 = 0;
    var mock_stall_calls: u32 = 0;
    var mock_last_stalled_ep: ?*usb_types.Endpoint = null;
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
        return usb_types.status_ok;
    }

    fn mockSemGet(_: *usb_types.RtosSemaphore, _: usize) u32 {
        mock_sem_gets += 1;
        return mock_sem_status;
    }

    fn mockSemPut(_: *usb_types.RtosSemaphore) u32 {
        mock_sem_puts += 1;
        return usb_types.rtos_ok;
    }

    fn mockSystemInit(_: ?*anyopaque, sz: usize, _: ?*anyopaque, _: usize) u32 {
        return if (sz > 0) usb_types.status_ok else usb_types.status_error;
    }

    fn mockErrorCallbackRegister(cb: ?*const fn (u32, u32, u32) void) void {
        mock_err_cb = cb;
    }

    fn mockDeviceStackInit(_: ?[*]u8, _: usize, _: ?[*]u8, _: usize, _: ?[*]u8, _: usize, _: ?[*]u8, _: usize, _: ?*const fn (usize) u32) u32 {
        return usb_types.status_ok;
    }

    fn mockDeviceStackClassRegister(_: ?[*:0]u8, _: ?usb_types.ClassEntryFn, _: usize, _: usize, _: ?*anyopaque) u32 {
        return usb_types.status_ok;
    }

    fn mockControlRequestProcess(_: ?*usb_types.Transfer) u32 {
        mock_ctrl_req_calls += 1;
        return mock_ctrl_req_rc;
    }

    fn mockDisconnect() u32 {
        mock_disconnect_calls += 1;
        return usb_types.status_ok;
    }

    fn mockEndpointStall(endpoint: ?*usb_types.Endpoint) u32 {
        mock_stall_calls += 1;
        mock_last_stalled_ep = endpoint;
        return usb_types.status_ok;
    }

    fn mockTransferRequest(tr: ?*usb_types.Transfer, len: usize, _: usize) u32 {
        mock_stack_xfer_calls += 1;
        mock_last_stack_xfer_len = len;
        tr.?.actual_len = len;
        return usb_types.status_ok;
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
        usb_types.setRtosOps(.{
            .sem_take = mockSemGet,
            .sem_give = mockSemPut,
        });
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
        if (dcd.dcd_state() != state.dcd_state_uninit) {
            _ = dcd.ra8UsbDcdDeinit();
        }
        dcd.runtime_hooks.hooks = .{
            .device_system = &mock_slave,
            .system_initialize = &mockSystemInit,
            .error_callback_register = &mockErrorCallbackRegister,
            .device_stack_initialize = &mockDeviceStackInit,
            .device_stack_class_register = &mockDeviceStackClassRegister,
            .device_stack_disconnect = &mockDisconnect,
            .device_stack_control_request_process = &mockControlRequestProcess,
        };
        mock_slave = .{};
        mock_slave.device.control_endpoint.transfer_request.data_ptr = &mock_ctrl_buf;
        mock_hs_fw[7] = 64;
        mock_fs_fw[7] = 64;
        mock_slave.device_framework_hs = &mock_hs_fw;
        mock_slave.device_framework_hs_len = mock_hs_fw.len;
        mock_slave.device_framework_fs = &mock_fs_fw;
        mock_slave.device_framework_fs_len = mock_fs_fw.len;
        mock_slave.change_fn = &mockChangeFn;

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
        mock_sem_status = usb_types.rtos_ok;
        mock_sem_puts = 0;
        mock_sem_gets = 0;
        mock_ctrl_req_rc = usb_types.status_ok;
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

    test "usb_dcd initialize, EP0 setup, and uninitialize lifecycle" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(state.dcd_state_uninit, dcd.dcd_state());
        try std.testing.expectEqual(fw_core.err.invalid_state, dcd.ra8UsbDcdDeinit());
        try std.testing.expectEqual(fw_core.err.invalid_arg, dcd.ra8UsbDcdInit(9));

        state.host_regs_hs.SYSCFG = 0x0401;
        try std.testing.expectEqual(fw_core.err.ok, dcd.ra8UsbDcdInit(ra8_hal.usb.speed_hs));
        try std.testing.expectEqual(state.dcd_state_ready, dcd.dcd_state());
        try std.testing.expectEqual(@as(u16, 0x0401), state.syscfg_after_dcd_init);
        try std.testing.expectEqual(@as(u16, 0x4000), state.lpsts_after_dcd_init);
        try std.testing.expectEqual(usb_types.device_state_attached, mock_slave.device.state);
        try std.testing.expect(mock_registered_isr != null);

        try std.testing.expectEqual(fw_core.err.ok, dcd.ra8UsbDcdDeinit());
        try std.testing.expectEqual(state.dcd_state_uninit, dcd.dcd_state());
    }

    test "usb_dcd function dispatcher handles endpoint create, stall, destroy, state change" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(usb_types.controller_unknown, dcd.ep._ra8_usb_dcd_function(null, usb_types.dcd_cmd_get_frame_number, null));
        try std.testing.expectEqual(fw_core.err.ok, dcd.ra8UsbDcdInit(ra8_hal.usb.speed_fs));

        var ep_out: usb_types.Endpoint = .{};
        ep_out.descriptor.bEndpointAddress = 0x02;
        ep_out.descriptor.bmAttributes = 0x02;
        ep_out.descriptor.wMaxPacketSize = 64;
        try std.testing.expectEqual(usb_types.status_ok, dcd.ep._ra8_usb_dcd_function(null, usb_types.dcd_cmd_create_endpoint, &ep_out));
        try std.testing.expectEqual(@as(u32, 1), mock_park_calls);
        try std.testing.expectEqual(@as(u8, 0), state.dcd.pipes[2].dir_in);

        try std.testing.expectEqual(usb_types.status_ok, dcd.ep._ra8_usb_dcd_function(null, usb_types.dcd_cmd_stall_endpoint, &ep_out));
        try std.testing.expectEqual(@as(u32, 1), mock_stall_ep_calls);

        try std.testing.expectEqual(usb_types.status_ok, dcd.ep._ra8_usb_dcd_function(null, usb_types.dcd_cmd_change_state, @ptrFromInt(usb_types.device_state_configured)));
        try std.testing.expectEqual(state.dcd_state_active, dcd.dcd_state());
        try std.testing.expectEqual(@as(u32, 1), state.diag.chg_state_configured);

        try std.testing.expectEqual(usb_types.status_ok, dcd.ep._ra8_usb_dcd_function(null, usb_types.dcd_cmd_destroy_endpoint, &ep_out));
        try std.testing.expectEqual(usb_types.status_not_supported, dcd.ep._ra8_usb_dcd_function(null, 999, null));
    }

    test "usb_dcd orphan OUT capture and consumption on subsequent transfer request" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(fw_core.err.ok, dcd.ra8UsbDcdInit(ra8_hal.usb.speed_fs));

        var ep_out: usb_types.Endpoint = .{};
        ep_out.descriptor.bEndpointAddress = 0x02;
        ep_out.descriptor.bmAttributes = 0x02;
        ep_out.descriptor.wMaxPacketSize = 64;
        _ = dcd.ep._ra8_usb_dcd_function(null, usb_types.dcd_cmd_create_endpoint, &ep_out);

        mock_queue_out_data[0] = 0x55;
        mock_queue_out_data[1] = 0x53;
        mock_queue_out_len = 31;
        dcd.ra8UsbDcdIrq(ra8_hal.usb.speed_fs, 1 << soc.usb.ra8_int0_bit_brdy);
        try std.testing.expectEqual(@as(u16, 31), state.orphan_len);
        try std.testing.expectEqual(@as(u8, 2), state.orphan_pipe);

        var rx_buf: [64]u8 = @splat(0);
        var tr: usb_types.Transfer = .{};
        tr.endpoint = &ep_out;
        tr.data_ptr = &rx_buf;
        tr.requested_len = 64;
        try std.testing.expectEqual(usb_types.status_ok, dcd.ep._ra8_usb_dcd_function(null, usb_types.dcd_cmd_transfer_request, &tr));
        try std.testing.expectEqual(@as(u16, 0), state.orphan_len);
        try std.testing.expectEqual(@as(usize, 31), tr.actual_len);
        try std.testing.expectEqual(@as(u8, 0x55), rx_buf[0]);
        try std.testing.expectEqual(@as(u32, 1), mock_sem_puts);
    }

    test "usb_dcd IRQ DVST speed tracking, CTRT SET_ADDRESS short-circuit, and deferred ctrl OUT" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(fw_core.err.ok, dcd.ra8UsbDcdInit(ra8_hal.usb.speed_hs));

        // DVST with RHST=FS (2) re-aims framework and enters Default re-arm.
        state.host_regs_hs.DVSTCTR0 = 0x0002;
        state.host_regs_hs.USBREQ = 0x0680; // GET_DESCRIPTOR
        state.host_regs_hs.USBLENG = 0x0012;
        const dvst_default_sts: u16 = (@as(u16, 1) << soc.usb.ra8_int0_bit_dvst) | soc.usb.ra8_dvsq_default;
        dcd.ra8UsbDcdIrq(ra8_hal.usb.speed_hs, dvst_default_sts);
        try std.testing.expectEqual(usb_types.speed_full, mock_slave.speed);
        try std.testing.expectEqual(@as(u32, 1), mock_busreset_rearm_calls);
        try std.testing.expectEqual(@as(u32, 1), mock_ctrl_req_calls);

        // CTRT + VALID with SET_ADDRESS (0x0500, wLength=0) clears VALID and skips chapter-9.
        state.host_regs_hs.USBREQ = 0x0500;
        state.host_regs_hs.USBLENG = 0;
        state.host_regs_hs.INTSTS0 = soc.usb.ra8_intsts0_mask_valid;
        dcd.ra8UsbDcdIrq(ra8_hal.usb.speed_hs, (@as(u16, 1) << soc.usb.ra8_int0_bit_ctrt) | soc.usb.ra8_intsts0_mask_valid);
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
        try std.testing.expectEqual(usb_types.status_ok, dcd.setup.dispatchSetup(&dfu_setup));
        try std.testing.expect(state.ctrl_out_pending);
        try std.testing.expectEqual(@as(u32, 1), mock_dcp_out_arm_calls);

        mock_dcp_out_read_data[0] = 0xDE;
        mock_dcp_out_read_data[1] = 0xAD;
        mock_dcp_out_read_len = 4;
        state.host_regs_hs.BRDYSTS = 0x0001;
        dcd.ra8UsbDcdIrq(ra8_hal.usb.speed_hs, 1 << soc.usb.ra8_int0_bit_brdy);
        try std.testing.expect(!state.ctrl_out_pending);
        try std.testing.expect(state.ctrl_out_done);
        try std.testing.expectEqual(@as(u8, 0xDE), mock_ctrl_buf[0]);
        try std.testing.expectEqual(@as(u32, 2), mock_ctrl_req_calls);
    }

    test "usb_dcd storm guard masks after threshold and reenable clears run counter + pends stashed pipe" {
        installPortHooks();
        resetHarness();
        try std.testing.expectEqual(fw_core.err.ok, dcd.ra8UsbDcdInit(ra8_hal.usb.speed_fs));

        mock_intsts0_snap = 0x0090; // status bits only, no event
        var n: u32 = 0;
        while (n < state.ra8_usb_storm_mask_run) : (n += 1) {
            dcd.isr.usbfsIsr(null);
        }
        try std.testing.expect(!state.host_nvic_enabled);
        try std.testing.expectEqual(@as(u32, 1), state.dcd_irq_spurious_mask_count);

        var dummy_tr: usb_types.Transfer = .{};
        state.dcd.pipes[1].xfer = &dummy_tr;
        dcd.ra8UsbDcdIrqReenable();
        try std.testing.expect(state.host_nvic_enabled);
        try std.testing.expectEqual(@as(u32, 0), state.isr_spurious_run);
        try std.testing.expectEqual(@as(u32, 1), state.host_nvic_pend_count);
    }

    test "portStackOps opens ra8_usb_core stack cleanly" {
        installPortHooks();
        resetHarness();
        const ops = dcd.portStackOpsWithDcd();
        var pool: [128]u8 = @splat(0);
        try std.testing.expectEqual(fw_core.err.ok, ops.system_init.?(&pool, pool.len));
        try std.testing.expectEqual(fw_core.err.ok, ops.error_cb_register.?(null));
        try std.testing.expectEqual(fw_core.err.ok, ops.device_stack_init.?(&mock_hs_fw, 64, &mock_fs_fw, 64, &mock_hs_fw, 1, &mock_fs_fw, 1));
        var dummy_param: u32 = 1;
        const dummy_entry = struct {
            fn run(_: ?*anyopaque) u32 {
                return usb_types.status_ok;
            }
        }.run;
        try std.testing.expectEqual(fw_core.err.ok, ops.class_register.?("cdc_acm", &dummy_entry, 1, 0, &dummy_param));
        try std.testing.expectEqual(fw_core.err.ok, ops.dcd_open.?(usb_pal.device_port_fs));
        try std.testing.expectEqual(state.dcd_state_ready, dcd.dcd_state());
    }

    test "usb_dcd diag rings are active on host tests and record trace events" {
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
