//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `port/usbx` Zig middleware glue (`ux_dcd_ra8_usb` and
//! `ux_device_class_storage_inquiry`).

const std = @import("std");
const c = @import("c");
const dcd = @import("ux_dcd");
const inq = @import("ux_inquiry");

const state = dcd.state;

// ---------------------------------------------------------------------------
// Mock USBX / ThreadX / RA8 HAL C runtime symbols
// ---------------------------------------------------------------------------

var mock_slave: c.UX_SYSTEM_SLAVE = std.mem.zeroes(c.UX_SYSTEM_SLAVE);
var mock_ctrl_buf: [256]u8 = @splat(0);
var mock_hs_fw: [64]u8 = @splat(0x11);
var mock_fs_fw: [64]u8 = @splat(0x22);

pub export var _ux_system_slave: [*c]c.UX_SYSTEM_SLAVE = &mock_slave;
pub export var _ux_system_device_descriptor_structure: [16]c.UCHAR = @splat(0);

var mock_sem_status: c.UINT = c.TX_SUCCESS;
var mock_sem_puts: u32 = 0;
var mock_sem_gets: u32 = 0;
var mock_ctrl_req_rc: c.UINT = c.UX_SUCCESS;
var mock_ctrl_req_calls: u32 = 0;
var mock_disconnect_calls: u32 = 0;
var mock_stall_calls: u32 = 0;
var mock_last_stalled_ep: [*c]c.UX_SLAVE_ENDPOINT = null;
var mock_stack_xfer_calls: u32 = 0;
var mock_last_stack_xfer_len: c.ULONG = 0;
var mock_err_cb: ?*const fn (c.UINT, c.UINT, c.UINT) callconv(.c) void = null;

var mock_hal_init_rc: c.ra8_err_t = c.k_ra8_ok;
var mock_isr_slot: u16 = 7;
var mock_registered_isr: c.ra8_isr_handler_t = null;
var mock_attached_fn: c.ra8_usb_event_fn_t = null;
var mock_attached_ctx: ?*anyopaque = null;
var mock_intsts0_snap: u16 = 0;
var mock_dispatch_calls: u32 = 0;
var mock_clear_status_calls: u32 = 0;
var mock_busreset_rearm_calls: u32 = 0;
var mock_cfg_ep_calls: u32 = 0;
var mock_cfg_ep_rc: c.ra8_err_t = c.k_ra8_ok;
var mock_last_cfg_type: c.ra8_usb_ep_type_t = 0;
var mock_last_cfg_dir: c.ra8_usb_ep_dir_t = 0;
var mock_stall_ep_calls: u32 = 0;
var mock_queue_in_calls: u32 = 0;
var mock_queue_in_rc: c.ra8_err_t = c.k_ra8_ok;
var mock_queue_in_last_len: u16 = 0;
var mock_queue_in_last_buf: [512]u8 = @splat(0);
var mock_queue_out_rc: c.ra8_err_t = c.k_ra8_ok;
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
var mock_read_setup_rc: c.ra8_err_t = c.k_ra8_ok;
var mock_read_setup_pkt: c.ra8_usb_setup_t = std.mem.zeroes(c.ra8_usb_setup_t);
var mock_chg_fn_calls: u32 = 0;
var mock_chg_fn_last: c_ulong = 0;

fn mockChangeFn(new_state: c.ULONG) callconv(.c) c.UINT {
    mock_chg_fn_calls += 1;
    mock_chg_fn_last = new_state;
    return c.UX_SUCCESS;
}

pub export fn tx_semaphore_get(_: [*c]c.TX_SEMAPHORE, _: c.ULONG) callconv(.c) c.UINT {
    mock_sem_gets += 1;
    return mock_sem_status;
}

pub export fn tx_semaphore_put(_: [*c]c.TX_SEMAPHORE) callconv(.c) c.UINT {
    mock_sem_puts += 1;
    return c.TX_SUCCESS;
}

pub export fn _ux_system_initialize(_: ?*anyopaque, sz: c.ULONG, _: ?*anyopaque, _: c.ULONG) callconv(.c) c.UINT {
    return if (sz > 0) c.UX_SUCCESS else c.UX_ERROR;
}

pub export fn _ux_utility_descriptor_parse(_: [*c]c.UCHAR, _: [*c]c.UCHAR, _: c.UINT, out: [*c]c.UCHAR) callconv(.c) c.UINT {
    const desc: *c.UX_SLAVE_DEVICE_DESCRIPTOR = @ptrCast(@alignCast(out));
    desc.bMaxPacketSize0 = 64;
    return c.UX_SUCCESS;
}

pub export fn _ux_utility_error_callback_register(cb: ?*const fn (c.UINT, c.UINT, c.UINT) callconv(.c) void) callconv(.c) void {
    mock_err_cb = cb;
}

pub export fn _ux_utility_memory_copy(dst: ?*anyopaque, src: ?*anyopaque, len: c.ULONG) callconv(.c) void {
    if (len == 0) return;
    const d: [*]u8 = @ptrCast(dst.?);
    const s: [*]const u8 = @ptrCast(src.?);
    @memcpy(d[0..@intCast(len)], s[0..@intCast(len)]);
}

pub export fn _ux_utility_memory_set(dst: ?*anyopaque, val: c.UCHAR, len: c.ULONG) callconv(.c) void {
    if (len == 0) return;
    const d: [*]u8 = @ptrCast(dst.?);
    @memset(d[0..@intCast(len)], val);
}

pub export fn _ux_utility_short_put_big_endian(addr: [*c]c.UCHAR, val: c.USHORT) callconv(.c) void {
    addr[0] = @truncate((val >> 8) & 0xFF);
    addr[1] = @truncate(val & 0xFF);
}

pub export fn _ux_device_stack_initialize(_: [*c]c.UCHAR, _: c.ULONG, _: [*c]c.UCHAR, _: c.ULONG, _: [*c]c.UCHAR, _: c.ULONG, _: [*c]c.UCHAR, _: c.ULONG, _: ?*const fn (c.ULONG) callconv(.c) c.UINT) callconv(.c) c.UINT {
    return c.UX_SUCCESS;
}

pub export fn _ux_device_stack_class_register(_: [*c]c.UCHAR, _: ?*const fn ([*c]c.UX_SLAVE_CLASS_COMMAND) callconv(.c) c.UINT, _: c.ULONG, _: c.ULONG, _: ?*anyopaque) callconv(.c) c.UINT {
    return c.UX_SUCCESS;
}

pub export fn _ux_device_stack_control_request_process(_: [*c]c.UX_SLAVE_TRANSFER) callconv(.c) c.UINT {
    mock_ctrl_req_calls += 1;
    return mock_ctrl_req_rc;
}

pub export fn _ux_device_stack_disconnect() callconv(.c) c.UINT {
    mock_disconnect_calls += 1;
    return c.UX_SUCCESS;
}

pub export fn _ux_device_stack_endpoint_stall(ep: [*c]c.UX_SLAVE_ENDPOINT) callconv(.c) c.UINT {
    mock_stall_calls += 1;
    mock_last_stalled_ep = ep;
    return c.UX_SUCCESS;
}

pub export fn _ux_device_stack_transfer_request(tr: [*c]c.UX_SLAVE_TRANSFER, len: c.ULONG, _: c.ULONG) callconv(.c) c.UINT {
    mock_stack_xfer_calls += 1;
    mock_last_stack_xfer_len = len;
    tr.*.ux_slave_transfer_request_actual_length = len;
    return c.UX_SUCCESS;
}

pub export fn ra8_log_emit_info(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}

pub export fn ra8_isr_init() callconv(.c) c.ra8_err_t {
    return c.k_ra8_ok;
}

pub export fn ra8_isr_register(_: c.ra8_elc_event_t, handler: c.ra8_isr_handler_t, _: ?*anyopaque, _: u8, _: ?*u16) callconv(.c) c.ra8_err_t {
    mock_registered_isr = handler;
    return c.k_ra8_ok;
}

pub export fn ra8_isr_lookup_slot(_: c.ra8_elc_event_t, out_slot: [*c]u16) callconv(.c) c.ra8_err_t {
    out_slot.* = mock_isr_slot;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_device_init(_: c.ra8_usb_speed_t) callconv(.c) c.ra8_err_t {
    return mock_hal_init_rc;
}

pub export fn ra8_usb_device_deinit(_: c.ra8_usb_speed_t) callconv(.c) c.ra8_err_t {
    return c.k_ra8_ok;
}

pub export fn ra8_usb_attach_handler(_: c.ra8_usb_speed_t, fn_ptr: c.ra8_usb_event_fn_t, ctx: ?*anyopaque) callconv(.c) void {
    mock_attached_fn = fn_ptr;
    mock_attached_ctx = ctx;
}

pub export fn ra8_usb_intsts0_snapshot(_: c.ra8_usb_speed_t) callconv(.c) u16 {
    return mock_intsts0_snap;
}

pub export fn ra8_usb_dispatch(_: c.ra8_usb_speed_t) callconv(.c) void {
    mock_dispatch_calls += 1;
}

pub export fn ra8_usb_clear_status(_: c.ra8_usb_speed_t, _: u16) callconv(.c) c.ra8_err_t {
    mock_clear_status_calls += 1;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_device_busreset_rearm(_: c.ra8_usb_speed_t) callconv(.c) c.ra8_err_t {
    mock_busreset_rearm_calls += 1;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_configure_endpoint(_: c.ra8_usb_speed_t, _: u8, _: u8, dir: c.ra8_usb_ep_dir_t, ep_type: c.ra8_usb_ep_type_t, _: u16) callconv(.c) c.ra8_err_t {
    mock_cfg_ep_calls += 1;
    mock_last_cfg_dir = dir;
    mock_last_cfg_type = ep_type;
    return mock_cfg_ep_rc;
}

pub export fn ra8_usb_stall_endpoint(_: c.ra8_usb_speed_t, _: u8) callconv(.c) c.ra8_err_t {
    mock_stall_ep_calls += 1;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_queue_in(_: c.ra8_usb_speed_t, _: u8, data: [*c]const u8, len: u16) callconv(.c) c.ra8_err_t {
    mock_queue_in_calls += 1;
    mock_queue_in_last_len = len;
    if (mock_queue_in_rc == c.k_ra8_ok and len > 0 and data != null) {
        @memcpy(mock_queue_in_last_buf[0..len], data[0..len]);
    }
    return mock_queue_in_rc;
}

pub export fn ra8_usb_queue_out(_: c.ra8_usb_speed_t, _: u8, data: [*c]u8, in_out_len: [*c]u16, _: bool) callconv(.c) c.ra8_err_t {
    if (mock_queue_out_rc != c.k_ra8_ok) return mock_queue_out_rc;
    const cap = in_out_len.*;
    const n = if (mock_queue_out_len < cap) mock_queue_out_len else cap;
    if (n > 0) @memcpy(data[0..n], mock_queue_out_data[0..n]);
    in_out_len.* = n;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_rearm_out_pipe(_: c.ra8_usb_speed_t, _: u8) callconv(.c) c.ra8_err_t {
    mock_rearm_calls += 1;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_park_out_pipe(_: c.ra8_usb_speed_t, _: u8) callconv(.c) c.ra8_err_t {
    mock_park_calls += 1;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_control_response(_: c.ra8_usb_speed_t, accept: bool) callconv(.c) c.ra8_err_t {
    mock_ctrl_resp_calls += 1;
    mock_ctrl_resp_last_accept = accept;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_dcp_in_data(_: c.ra8_usb_speed_t, _: [*c]const u8, _: u16) callconv(.c) c.ra8_err_t {
    mock_dcp_in_calls += 1;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_dcp_out_arm(_: c.ra8_usb_speed_t) callconv(.c) c.ra8_err_t {
    mock_dcp_out_arm_calls += 1;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_dcp_out_read(_: c.ra8_usb_speed_t, buf: [*c]u8, cap: u16, out_rx: [*c]u16) callconv(.c) c.ra8_err_t {
    const n = if (mock_dcp_out_read_len < cap) mock_dcp_out_read_len else cap;
    if (n > 0) @memcpy(buf[0..n], mock_dcp_out_read_data[0..n]);
    out_rx.* = n;
    return c.k_ra8_ok;
}

pub export fn ra8_usb_read_setup_unconditional(_: c.ra8_usb_speed_t, out_setup: [*c]c.ra8_usb_setup_t) callconv(.c) c.ra8_err_t {
    if (mock_read_setup_rc != c.k_ra8_ok) return mock_read_setup_rc;
    out_setup.* = mock_read_setup_pkt;
    return c.k_ra8_ok;
}

fn resetHarness() void {
    if (dcd.ux_dcd_ra8_usb_state() != c.k_ux_dcd_ra8_usb_state_uninit) {
        _ = dcd.ux_dcd_ra8_usb_uninitialize();
    }
    _ux_system_slave = &mock_slave;
    mock_slave = std.mem.zeroes(c.UX_SYSTEM_SLAVE);
    mock_slave.ux_system_slave_device.ux_slave_device_control_endpoint.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_data_pointer = &mock_ctrl_buf;
    mock_slave.ux_system_slave_device_framework_high_speed = &mock_hs_fw;
    mock_slave.ux_system_slave_device_framework_high_speed = &mock_hs_fw;
    mock_slave.ux_system_slave_device_framework_length_high_speed = mock_hs_fw.len;
    mock_slave.ux_system_slave_device_framework_full_speed = &mock_fs_fw;
    mock_slave.ux_system_slave_device_framework_length_full_speed = mock_fs_fw.len;
    mock_slave.ux_system_slave_change_function = &mockChangeFn;

    state.g_diag = std.mem.zeroes(c.ra8_usb_dcd_diag_t);
    state.g_dcd_auto_echo_enable = 0;
    state.g_orphan_len = 0;
    state.g_orphan_pipe = 0;
    state.g_ctrl_out_pending = false;
    state.g_ctrl_out_tr = null;
    state.g_ctrl_out_done = 0;
    state.g_setup_dispatch_count = 0;
    state.g_setup_packet_count = 0;
    state.g_last_dispatched_usbreq = 0;
    state.g_dvst_irq_count = 0;
    state.g_ctrt_irq_count = 0;
    state.g_isr_invocations = 0;
    state.g_isr_spurious_run = 0;
    state.g_dcd_irq_spurious_mask_count = 0;
    state.host_regs_fs = std.mem.zeroes(c.r_usb_regs_t);
    state.host_regs_hs = std.mem.zeroes(c.r_usb_regs_t);
    state.host_lpsts = 0x4000;
    state.host_nvic_enabled = false;
    state.host_nvic_pend_count = 0;

    mock_sem_status = c.TX_SUCCESS;
    mock_sem_puts = 0;
    mock_sem_gets = 0;
    mock_ctrl_req_rc = c.UX_SUCCESS;
    mock_ctrl_req_calls = 0;
    mock_disconnect_calls = 0;
    mock_stall_calls = 0;
    mock_stack_xfer_calls = 0;
    mock_hal_init_rc = c.k_ra8_ok;
    mock_cfg_ep_rc = c.k_ra8_ok;
    mock_cfg_ep_calls = 0;
    mock_stall_ep_calls = 0;
    mock_queue_in_calls = 0;
    mock_queue_in_rc = c.k_ra8_ok;
    mock_queue_out_rc = c.k_ra8_ok;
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

test "ux_dcd initialize, EP0 setup, and uninitialize lifecycle" {
    resetHarness();
    try std.testing.expectEqual(@as(c.ra8_usb_dcd_state_t, c.k_ux_dcd_ra8_usb_state_uninit), dcd.ux_dcd_ra8_usb_state());
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), dcd.ux_dcd_ra8_usb_uninitialize());
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), dcd.ux_dcd_ra8_usb_initialize(9));

    state.host_regs_hs.SYSCFG = 0x0401;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), dcd.ux_dcd_ra8_usb_initialize(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(@as(c.ra8_usb_dcd_state_t, c.k_ux_dcd_ra8_usb_state_ready), dcd.ux_dcd_ra8_usb_state());
    try std.testing.expectEqual(@as(u16, 0x0401), state.g_syscfg_after_dcd_init);
    try std.testing.expectEqual(@as(u16, 0x4000), state.g_lpsts_after_dcd_init);
    try std.testing.expectEqual(@as(c.ULONG, c.UX_DEVICE_ATTACHED), mock_slave.ux_system_slave_device.ux_slave_device_state);
    try std.testing.expect(mock_registered_isr != null);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), dcd.ux_dcd_ra8_usb_uninitialize());
    try std.testing.expectEqual(@as(c.ra8_usb_dcd_state_t, c.k_ux_dcd_ra8_usb_state_uninit), dcd.ux_dcd_ra8_usb_state());
}

test "ux_dcd function dispatcher handles endpoint create, stall, destroy, state change" {
    resetHarness();
    try std.testing.expectEqual(@as(c_uint, c.UX_CONTROLLER_UNKNOWN), dcd.ep._ux_dcd_ra8_usb_function(null, c.UX_DCD_GET_FRAME_NUMBER, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), dcd.ux_dcd_ra8_usb_initialize(c.k_ra8_usb_speed_fs));

    var ep_out = std.mem.zeroes(c.UX_SLAVE_ENDPOINT);
    ep_out.ux_slave_endpoint_descriptor.bEndpointAddress = 0x02;
    ep_out.ux_slave_endpoint_descriptor.bmAttributes = 0x02;
    ep_out.ux_slave_endpoint_descriptor.wMaxPacketSize = 64;
    try std.testing.expectEqual(@as(c_uint, c.UX_SUCCESS), dcd.ep._ux_dcd_ra8_usb_function(null, c.UX_DCD_CREATE_ENDPOINT, &ep_out));
    try std.testing.expectEqual(@as(u32, 1), mock_park_calls);
    try std.testing.expectEqual(@as(u8, 0), state.g_dcd.pipes[2].dir_in);

    try std.testing.expectEqual(@as(c_uint, c.UX_SUCCESS), dcd.ep._ux_dcd_ra8_usb_function(null, c.UX_DCD_STALL_ENDPOINT, &ep_out));
    try std.testing.expectEqual(@as(u32, 1), mock_stall_ep_calls);

    try std.testing.expectEqual(@as(c_uint, c.UX_SUCCESS), dcd.ep._ux_dcd_ra8_usb_function(null, c.UX_DCD_CHANGE_STATE, @ptrFromInt(c.UX_DEVICE_CONFIGURED)));
    try std.testing.expectEqual(@as(c.ra8_usb_dcd_state_t, c.k_ux_dcd_ra8_usb_state_active), dcd.ux_dcd_ra8_usb_state());
    try std.testing.expectEqual(@as(u32, 1), state.g_diag.chg_state_configured);

    try std.testing.expectEqual(@as(c_uint, c.UX_SUCCESS), dcd.ep._ux_dcd_ra8_usb_function(null, c.UX_DCD_DESTROY_ENDPOINT, &ep_out));
    try std.testing.expectEqual(@as(c_uint, c.UX_FUNCTION_NOT_SUPPORTED), dcd.ep._ux_dcd_ra8_usb_function(null, 999, null));
}

test "ux_dcd orphan OUT capture and consumption on subsequent transfer request" {
    resetHarness();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), dcd.ux_dcd_ra8_usb_initialize(c.k_ra8_usb_speed_fs));

    var ep_out = std.mem.zeroes(c.UX_SLAVE_ENDPOINT);
    ep_out.ux_slave_endpoint_descriptor.bEndpointAddress = 0x02;
    ep_out.ux_slave_endpoint_descriptor.bmAttributes = 0x02;
    ep_out.ux_slave_endpoint_descriptor.wMaxPacketSize = 64;
    _ = dcd.ep._ux_dcd_ra8_usb_function(null, c.UX_DCD_CREATE_ENDPOINT, &ep_out);

    mock_queue_out_data[0] = 0x55;
    mock_queue_out_data[1] = 0x53;
    mock_queue_out_len = 31;
    dcd.ux_dcd_ra8_usb_irq(c.k_ra8_usb_speed_fs, 1 << c.k_ra8_int0_bit_brdy);
    try std.testing.expectEqual(@as(u16, 31), state.g_orphan_len);
    try std.testing.expectEqual(@as(u8, 2), state.g_orphan_pipe);

    var rx_buf: [64]u8 = @splat(0);
    var tr = std.mem.zeroes(c.UX_SLAVE_TRANSFER);
    tr.ux_slave_transfer_request_endpoint = &ep_out;
    tr.ux_slave_transfer_request_data_pointer = &rx_buf;
    tr.ux_slave_transfer_request_requested_length = 64;
    try std.testing.expectEqual(@as(c_uint, c.UX_SUCCESS), dcd.ep._ux_dcd_ra8_usb_function(null, c.UX_DCD_TRANSFER_REQUEST, &tr));
    try std.testing.expectEqual(@as(u16, 0), state.g_orphan_len);
    try std.testing.expectEqual(@as(c.ULONG, 31), tr.ux_slave_transfer_request_actual_length);
    try std.testing.expectEqual(@as(u8, 0x55), rx_buf[0]);
    try std.testing.expectEqual(@as(u32, 1), mock_sem_puts);
}

test "ux_dcd IRQ DVST speed tracking, CTRT SET_ADDRESS short-circuit, and deferred ctrl OUT" {
    resetHarness();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), dcd.ux_dcd_ra8_usb_initialize(c.k_ra8_usb_speed_hs));

    // DVST with RHST=FS (2) re-aims framework and enters Default re-arm.
    state.host_regs_hs.DVSTCTR0 = 0x0002;
    state.host_regs_hs.USBREQ = 0x0680; // GET_DESCRIPTOR
    state.host_regs_hs.USBLENG = 0x0012;
    const dvst_default_sts: u16 = (@as(u16, 1) << c.k_ra8_int0_bit_dvst) | c.k_ra8_dvsq_default;
    dcd.ux_dcd_ra8_usb_irq(c.k_ra8_usb_speed_hs, dvst_default_sts);
    try std.testing.expectEqual(@as(c.UINT, c.UX_FULL_SPEED_DEVICE), mock_slave.ux_system_slave_speed);
    try std.testing.expectEqual(@as(u32, 1), mock_busreset_rearm_calls);
    try std.testing.expectEqual(@as(u32, 1), mock_ctrl_req_calls);

    // CTRT + VALID with SET_ADDRESS (0x0500, wLength=0) clears VALID and skips chapter-9.
    state.host_regs_hs.USBREQ = 0x0500;
    state.host_regs_hs.USBLENG = 0;
    state.host_regs_hs.INTSTS0 = c.k_ra8_intsts0_mask_valid;
    dcd.ux_dcd_ra8_usb_irq(c.k_ra8_usb_speed_hs, (@as(u16, 1) << c.k_ra8_int0_bit_ctrt) | c.k_ra8_intsts0_mask_valid);
    try std.testing.expectEqual(@as(u16, 0), state.host_regs_hs.INTSTS0 & c.k_ra8_intsts0_mask_valid);
    try std.testing.expectEqual(@as(u32, 1), mock_ctrl_req_calls);

    // Deferred control-OUT data stage (e.g. DFU_DNLOAD): arms DCP on SETUP, drains on BRDY.
    const dfu_setup = c.ra8_usb_setup_t{
        .bm_request_type = 0x21,
        .b_request = 0x01,
        .w_value = 0,
        .w_index = 0,
        .w_length = 4,
    };
    try std.testing.expectEqual(@as(c_uint, c.UX_SUCCESS), dcd.setup.dispatchSetup(&dfu_setup));
    try std.testing.expect(state.g_ctrl_out_pending);
    try std.testing.expectEqual(@as(u32, 1), mock_dcp_out_arm_calls);

    mock_dcp_out_read_data[0] = 0xDE;
    mock_dcp_out_read_data[1] = 0xAD;
    mock_dcp_out_read_len = 4;
    state.host_regs_hs.BRDYSTS = 0x0001;
    dcd.ux_dcd_ra8_usb_irq(c.k_ra8_usb_speed_hs, 1 << c.k_ra8_int0_bit_brdy);
    try std.testing.expect(!state.g_ctrl_out_pending);
    try std.testing.expectEqual(@as(u32, 1), state.g_ctrl_out_done);
    try std.testing.expectEqual(@as(u8, 0xDE), mock_ctrl_buf[0]);
    try std.testing.expectEqual(@as(u32, 2), mock_ctrl_req_calls);
}

test "ux_dcd storm guard masks after threshold and reenable clears run counter + pends stashed pipe" {
    resetHarness();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), dcd.ux_dcd_ra8_usb_initialize(c.k_ra8_usb_speed_fs));

    mock_intsts0_snap = 0x0090; // status bits only, no event
    var n: u32 = 0;
    while (n < state.k_ra8_usb_storm_mask_run) : (n += 1) {
        dcd.isr.usbfsIsr(null);
    }
    try std.testing.expect(!state.host_nvic_enabled);
    try std.testing.expectEqual(@as(u32, 1), state.g_dcd_irq_spurious_mask_count);

    var dummy_tr = std.mem.zeroes(c.UX_SLAVE_TRANSFER);
    state.g_dcd.pipes[1].xfer = &dummy_tr;
    dcd.ux_dcd_ra8_usb_irq_reenable();
    try std.testing.expect(state.host_nvic_enabled);
    try std.testing.expectEqual(@as(u32, 0), state.g_isr_spurious_run);
    try std.testing.expectEqual(@as(u32, 1), state.host_nvic_pend_count);
}

test "ux_device_port_stack_ops opens USBX stack cleanly" {
    resetHarness();
    const ops = dcd.ux_device_port_stack_ops_with_dcd();
    var pool: [128]u8 = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), ops.system_init.?(&pool, pool.len));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), ops.error_cb_register.?(null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), ops.device_stack_init.?(&mock_hs_fw, 64, &mock_fs_fw, 64, &mock_hs_fw, 1, &mock_fs_fw, 1));
    var dummy_param: u32 = 1;
    const dummy_entry = struct {
        fn run(_: ?*anyopaque) callconv(.c) u32 {
            return c.UX_SUCCESS;
        }
    }.run;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), ops.class_register.?("cdc_acm", &dummy_entry, 1, 0, &dummy_param));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), ops.dcd_open.?(c.k_ra8_usb_device_port_fs));
    try std.testing.expectEqual(@as(c.ra8_usb_dcd_state_t, c.k_ux_dcd_ra8_usb_state_ready), dcd.ux_dcd_ra8_usb_state());
}

test "ux_device_class_storage_inquiry handles SPC-2 standard, VPD 0x00, VPD 0x80, and rejects bad requests" {
    resetHarness();
    var vendor_id: [8]u8 = "RA8D2   ".*;
    var product_id: [16]u8 = "USBX MSC DRIVE  ".*;
    var product_rev: [4]u8 = "0100".*;
    var product_serial: [20]u8 = "SER12345678901234567".*;
    var storage = std.mem.zeroes(c.UX_SLAVE_CLASS_STORAGE);
    storage.ux_slave_class_storage_vendor_id = &vendor_id;
    storage.ux_slave_class_storage_product_id = &product_id;
    storage.ux_slave_class_storage_product_rev = &product_rev;
    storage.ux_slave_class_storage_product_serial = &product_serial;
    storage.ux_slave_class_storage_lun[1].ux_slave_class_storage_media_type = 0;
    storage.ux_slave_class_storage_lun[1].ux_slave_class_storage_media_removable_flag = 0x80;
    storage.ux_slave_class_storage_cbw_flags = 0x80;
    storage.ux_slave_class_storage_host_length = 36;

    var buf: [64]u8 = @splat(0xAA);
    var ep_in = std.mem.zeroes(c.UX_SLAVE_ENDPOINT);
    var ep_out = std.mem.zeroes(c.UX_SLAVE_ENDPOINT);
    ep_in.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_data_pointer = &buf;

    // Standard INQUIRY on LUN 1 -> SPC-2 version 0x04, response format 0x02.
    var cdb: [6]c.UCHAR = .{ 0x12, 0x00, 0x00, 0x00, 36, 0x00 };
    try std.testing.expectEqual(@as(c.UINT, c.UX_SUCCESS), inq._ux_device_class_storage_inquiry(&storage, 1, &ep_in, &ep_out, &cdb));
    try std.testing.expectEqual(@as(u8, 0x04), buf[2]);
    try std.testing.expectEqual(@as(u8, 0x02), buf[3]);
    try std.testing.expectEqual(@as(c.ULONG, 36), mock_last_stack_xfer_len);

    // VPD page 0x00 -> lists pages 0x00 and 0x80 (6 bytes, short host length -> residue + IN stall).
    cdb = .{ 0x12, 0x01, 0x00, 0x00, 36, 0x00 };
    try std.testing.expectEqual(@as(c.UINT, c.UX_SUCCESS), inq._ux_device_class_storage_inquiry(&storage, 1, &ep_in, &ep_out, &cdb));
    try std.testing.expectEqual(@as(u8, 2), buf[3]);
    try std.testing.expectEqual(@as(u8, 0x00), buf[4]);
    try std.testing.expectEqual(@as(u8, 0x80), buf[5]);
    try std.testing.expectEqual(@as(c.ULONG, 30), storage.ux_slave_class_storage_csw_residue);
    try std.testing.expectEqual(@as(u32, 1), mock_stall_calls);

    // VPD page 0x80 -> 24-byte unit serial.
    storage.ux_slave_class_storage_host_length = 24;
    cdb = .{ 0x12, 0x01, 0x80, 0x00, 24, 0x00 };
    try std.testing.expectEqual(@as(c.UINT, c.UX_SUCCESS), inq._ux_device_class_storage_inquiry(&storage, 1, &ep_in, &ep_out, &cdb));
    try std.testing.expectEqual(@as(c.ULONG, 24), mock_last_stack_xfer_len);
    try std.testing.expectEqualSlices(u8, "SER12345678901234567", buf[4..24]);

    // Invalid VPD page -> ILLEGAL REQUEST sense code + CSW_FAILED.
    cdb = .{ 0x12, 0x01, 0x99, 0x00, 24, 0x00 };
    try std.testing.expectEqual(@as(c.UINT, c.UX_ERROR), inq._ux_device_class_storage_inquiry(&storage, 1, &ep_in, &ep_out, &cdb));
    try std.testing.expectEqual(@as(c.UCHAR, c.UX_SLAVE_CLASS_STORAGE_CSW_FAILED), storage.ux_slave_class_storage_csw_status);
    try std.testing.expectEqual(@as(c.ULONG, 0x00012605), storage.ux_slave_class_storage_lun[1].ux_slave_class_storage_request_sense_status);

    // Direction bit clear with host_length > 0 -> PHASE_ERROR + OUT stall.
    storage.ux_slave_class_storage_cbw_flags = 0x00;
    try std.testing.expectEqual(@as(c.UINT, c.UX_ERROR), inq._ux_device_class_storage_inquiry(&storage, 1, &ep_in, &ep_out, &cdb));
    try std.testing.expectEqual(@as(c.UCHAR, c.UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR), storage.ux_slave_class_storage_csw_status);
}
