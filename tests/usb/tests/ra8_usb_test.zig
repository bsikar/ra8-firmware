//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB device-mode driver (ra8_usb.c).

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");

const k_t_fs_odd_b0: u8 = 0x11;
const k_t_fs_odd_b1: u8 = 0x22;
const k_t_fs_odd_b2: u8 = 0x33;
const k_t_hs_head_b2: u8 = 0x30;
const k_t_hs_head_b3: u8 = 0x40;
const k_t_hs_tail2_b0: u8 = 0x55;
const k_t_hs_tail2_b1: u8 = 0x66;
const k_t_hs_tail3_b0: u8 = 0x77;
const k_t_hs_tail3_b1: u8 = 0x88;
const k_t_hs_tail3_b2: u8 = 0x99;

const k_t_req_class: u16 = 0x2106;
const k_t_req_get_desc: u16 = 0x8006;
const k_t_val_arbitrary: u16 = 0x1234;
const k_t_val_device_desc: u16 = 0x0100;
const k_t_indx_arbitrary: u16 = 0x5678;
const k_t_leng_short: u16 = 0x000A;
const k_t_leng_max_packet: u16 = 0x0040;
const k_t_intsts_fs_a: u16 = 0xABCD;
const k_t_intsts_fs_b: u16 = 0xCAFE;
const k_t_intsts_hs: u16 = 0xBABE;
const k_t_cfifo_word_a: u16 = 0xBBAA;
const k_t_cfifo_word_b: u16 = 0xDDCC;

const k_t_fifo_word_tail4: u32 = 0x44332211;
const k_t_fifo_word_tail2: u32 = 0x00006655;
const k_t_fifo_word_tail3: u32 = 0x00887766;

const k_test_usb_dcp_max_packet: u16 = 64;

var s_usb_cb_count: u32 = 0;
var s_usb_cb_last_mask: u16 = 0;

fn stubUsbCb(ctx: ?*anyopaque, speed: c.ra8_usb_speed_t, mask: u16) callconv(.c) void {
    _ = ctx;
    _ = speed;
    s_usb_cb_count += 1;
    s_usb_cb_last_mask = mask;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn prepCb() void {
    prep();
    s_usb_cb_count = 0;
    s_usb_cb_last_mask = 0;
}

fn usbCfifoh(reg: [*c]volatile soc.usb.r_usb_regs_t) *volatile u16 {
    return @ptrFromInt(@intFromPtr(&reg.*.CFIFO) + 2);
}

fn usbCfifohh(reg: [*c]volatile soc.usb.r_usb_regs_t) *volatile u8 {
    return @ptrFromInt(@intFromPtr(&reg.*.CFIFO) + 3);
}

fn usbCfifo32(reg: [*c]volatile soc.usb.r_usb_regs_t) *volatile u32 {
    return @ptrFromInt(@intFromPtr(&reg.*.CFIFO));
}

fn assertHsTailRead(
    hreg: [*c]volatile soc.usb.r_usb_regs_t,
    pipe_bit: u16,
    word: u32,
    tail: u16,
    expect: []const u8,
) !void {
    var out: [4]u8 = @splat(0);
    var len: u16 = tail;
    hreg.*.BRDYSTS = pipe_bit;
    hreg.*.CFIFOCTR = @as(u16, soc.usb.k_ra8_fifoctr_frdy) | tail;
    usbCfifo32(hreg).* = word;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_queue_out(c.k_ra8_usb_speed_hs, 1, &out, &len, true));
    try std.testing.expectEqual(tail, len);
    for (0..tail) |i| {
        try std.testing.expectEqual(expect[i], out[i]);
    }
}

test "ra8_usb_device_init FS sets SYSCFG SCKE+USBE + IRQ enables" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    const scke: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_scke);
    const usbe: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_usbe);
    const mask: u16 = scke | usbe;
    const hsbit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_hse);
    try std.testing.expectEqual(mask, reg.*.SYSCFG & mask);
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & hsbit);

    try std.testing.expectEqual(@as(u16, 0), reg.*.DCPCFG);
    try std.testing.expectEqual(k_test_usb_dcp_max_packet, reg.*.DCPMAXP);
    try std.testing.expectEqual(@as(u16, 0), reg.*.DCPCTR);
    try std.testing.expect((reg.*.INTENB0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_brdy))) != 0);
    try std.testing.expect((reg.*.INTENB0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_bemp))) != 0);
    try std.testing.expect((reg.*.INTENB0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_ctrt))) != 0);
    try std.testing.expect((reg.*.INTENB0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_dvst))) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.INTENB1);
}

test "ra8_usb_device_init FS SCKE timeout" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.SYSCFG));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    c.ra8_fake_mmio_reset();
}

test "ra8_usb_device_init HS sets HSE bit in SYSCFG" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_hs));
    const reg = soc.usb.ra8_usb_hs();
    const hsbit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_hse);
    try std.testing.expect((reg.*.SYSCFG & hsbit) != 0);
}

test "ra8_usb_device_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_device_init(@as(c.ra8_usb_speed_t, 9)),
    );
}

test "ra8_usb_device_attach true sets DPRPU" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_attach(c.k_ra8_usb_speed_fs, true));

    const reg = soc.usb.ra8_usb_fs();
    const dpbit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dpbit) != 0);
}

test "ra8_usb_device_attach false clears DPRPU" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_attach(c.k_ra8_usb_speed_fs, true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_attach(c.k_ra8_usb_speed_fs, false));

    const reg = soc.usb.ra8_usb_fs();
    const dpbit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dprpu);
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dpbit);
}

test "ra8_usb_device_attach HS branch" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_attach(c.k_ra8_usb_speed_hs, true));
    const reg = soc.usb.ra8_usb_hs();
    const dpbit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dpbit) != 0);
}

test "usb deinit" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_deinit(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(@as(u16, 0), soc.usb.ra8_usb_fs().*.INTENB0);
    try std.testing.expectEqual(@as(u16, 0), soc.usb.ra8_usb_fs().*.SYSCFG);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_device_deinit(@as(c.ra8_usb_speed_t, 9)),
    );
}

test "usb status read + clear" {
    prepCb();
    soc.usb.ra8_usb_fs().*.INTSTS0 = k_t_intsts_fs_a;
    var mask: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_get_status(c.k_ra8_usb_speed_fs, &mask));
    try std.testing.expectEqual(@as(u16, 0xABCD), mask);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_clear_status(c.k_ra8_usb_speed_fs, 0x00F0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_get_status(c.k_ra8_usb_speed_fs, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_get_status(@as(c.ra8_usb_speed_t, 9), &mask),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_clear_status(@as(c.ra8_usb_speed_t, 9), 0),
    );
}

test "usb attach + dispatch" {
    prepCb();
    c.ra8_usb_attach_handler(c.k_ra8_usb_speed_fs, stubUsbCb, @ptrFromInt(0xAA));
    soc.usb.ra8_usb_fs().*.INTSTS0 = k_t_intsts_fs_b;
    c.ra8_usb_dispatch(c.k_ra8_usb_speed_fs);
    try std.testing.expectEqual(@as(u32, 1), s_usb_cb_count);
    try std.testing.expectEqual(@as(u16, 0xCAFE), s_usb_cb_last_mask);
}

test "usb power transition" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_enter_stop(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_exit_stop(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_enter_stop(@as(c.ra8_usb_speed_t, 9)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_exit_stop(@as(c.ra8_usb_speed_t, 9)),
    );
}

test "ra8_usb_set_address writes USBADDR low 7 bits" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_set_address(c.k_ra8_usb_speed_fs, 42));
    try std.testing.expectEqual(@as(u16, 42), soc.usb.ra8_usb_fs().*.USBADDR & 0x7F);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_set_address(c.k_ra8_usb_speed_fs, 200));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_set_address(@as(c.ra8_usb_speed_t, 9), 1),
    );
}

test "ra8_usb_get_device_state decodes DVSQ" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var state: c.ra8_usb_dev_state_t = c.k_ra8_usb_dev_state_powered;
    soc.usb.ra8_usb_fs().*.INTSTS0 = @intCast(soc.usb.k_ra8_dvsq_default);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_get_device_state(c.k_ra8_usb_speed_fs, &state));
    try std.testing.expectEqual(c.k_ra8_usb_dev_state_default, state);

    soc.usb.ra8_usb_fs().*.INTSTS0 = @intCast(soc.usb.k_ra8_dvsq_address);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_get_device_state(c.k_ra8_usb_speed_fs, &state));
    try std.testing.expectEqual(c.k_ra8_usb_dev_state_address, state);

    soc.usb.ra8_usb_fs().*.INTSTS0 = @intCast(soc.usb.k_ra8_dvsq_configured);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_get_device_state(c.k_ra8_usb_speed_fs, &state));
    try std.testing.expectEqual(c.k_ra8_usb_dev_state_configured, state);

    soc.usb.ra8_usb_fs().*.INTSTS0 = @intCast(soc.usb.k_ra8_dvsq_suspend);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_get_device_state(c.k_ra8_usb_speed_fs, &state));
    try std.testing.expectEqual(c.k_ra8_usb_dev_state_suspended, state);

    soc.usb.ra8_usb_fs().*.INTSTS0 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_get_device_state(c.k_ra8_usb_speed_fs, &state));
    try std.testing.expectEqual(c.k_ra8_usb_dev_state_powered, state);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_get_device_state(c.k_ra8_usb_speed_fs, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_get_device_state(@as(c.ra8_usb_speed_t, 9), &state),
    );
}

test "ra8_usb_configure_endpoint validates args + writes PIPECFG" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(@as(c.ra8_usb_speed_t, 9), 1, 1, c.k_ra8_usb_ep_dir_in, c.k_ra8_usb_ep_type_bulk, 64),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(c.k_ra8_usb_speed_fs, 0, 1, c.k_ra8_usb_ep_dir_in, c.k_ra8_usb_ep_type_bulk, 64),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(c.k_ra8_usb_speed_fs, 99, 1, c.k_ra8_usb_ep_dir_in, c.k_ra8_usb_ep_type_bulk, 64),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(c.k_ra8_usb_speed_fs, 1, 0, c.k_ra8_usb_ep_dir_in, c.k_ra8_usb_ep_type_bulk, 64),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(c.k_ra8_usb_speed_fs, 1, 99, c.k_ra8_usb_ep_dir_in, c.k_ra8_usb_ep_type_bulk, 64),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(c.k_ra8_usb_speed_fs, 1, 1, @as(c.ra8_usb_ep_dir_t, 9), c.k_ra8_usb_ep_type_bulk, 64),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(c.k_ra8_usb_speed_fs, 1, 1, c.k_ra8_usb_ep_dir_in, @as(c.ra8_usb_ep_type_t, 99), 64),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(c.k_ra8_usb_speed_fs, 1, 1, c.k_ra8_usb_ep_dir_in, c.k_ra8_usb_ep_type_bulk, 0),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_configure_endpoint(c.k_ra8_usb_speed_fs, 1, 5, c.k_ra8_usb_ep_dir_in, c.k_ra8_usb_ep_type_bulk, 64),
    );
    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(@as(u16, 0), reg.*.PIPESEL);
    try std.testing.expectEqual(@as(u16, 5), reg.*.PIPECFG & soc.usb.k_ra8_pipecfg_epnum_mask);
    try std.testing.expect((reg.*.PIPECFG & soc.usb.k_ra8_pipecfg_dir_in) != 0);
    try std.testing.expectEqual(@as(u16, soc.usb.k_ra8_pipecfg_type_bulk), reg.*.PIPECFG & soc.usb.k_ra8_pipecfg_type_mask);
    try std.testing.expectEqual(@as(u16, 64), reg.*.PIPEMAXP);
}

test "ra8_usb_stall_endpoint sets PID = STALL" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_stall_endpoint(c.k_ra8_usb_speed_fs, 0));
    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(@as(u16, soc.usb.k_ra8_pid_stall), reg.*.DCPCTR & soc.usb.k_ra8_pid_mask);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_configure_endpoint(c.k_ra8_usb_speed_fs, 1, 1, c.k_ra8_usb_ep_dir_in, c.k_ra8_usb_ep_type_bulk, 64),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_stall_endpoint(c.k_ra8_usb_speed_fs, 1));
    try std.testing.expectEqual(@as(u16, soc.usb.k_ra8_pid_stall), reg.*.PIPECTR[0] & soc.usb.k_ra8_pid_mask);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_stall_endpoint(c.k_ra8_usb_speed_fs, 99));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_stall_endpoint(@as(c.ra8_usb_speed_t, 9), 1),
    );
}

test "ra8_usb_control_response programs DCPCTR PID + CCPL" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_control_response(c.k_ra8_usb_speed_fs, true));
    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(@as(u16, soc.usb.k_ra8_pid_buf), reg.*.DCPCTR & soc.usb.k_ra8_pid_mask);
    try std.testing.expect((reg.*.DCPCTR & (@as(u16, 1) << @intCast(soc.usb.k_ra8_dcpctr_bit_ccpl))) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_control_response(c.k_ra8_usb_speed_fs, false));
    try std.testing.expectEqual(@as(u16, soc.usb.k_ra8_pid_stall), reg.*.DCPCTR & soc.usb.k_ra8_pid_mask);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_control_response(@as(c.ra8_usb_speed_t, 9), true),
    );
}

test "ra8_usb_read_setup_if_valid decodes USBREQ/USBVAL/USBINDX/USBLENG" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var setup: c.ra8_usb_setup_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_no_data, c.ra8_usb_read_setup_if_valid(c.k_ra8_usb_speed_fs, &setup));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.INTSTS0 = @intCast(soc.usb.k_ra8_intsts0_mask_valid);
    reg.*.USBREQ = k_t_req_class;
    reg.*.USBVAL = k_t_val_arbitrary;
    reg.*.USBINDX = k_t_indx_arbitrary;
    reg.*.USBLENG = k_t_leng_short;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_read_setup_if_valid(c.k_ra8_usb_speed_fs, &setup));
    try std.testing.expectEqual(@as(u8, 0x06), setup.bm_request_type);
    try std.testing.expectEqual(@as(u8, 0x21), setup.b_request);
    try std.testing.expectEqual(@as(u16, 0x1234), setup.w_value);
    try std.testing.expectEqual(@as(u16, 0x5678), setup.w_index);
    try std.testing.expectEqual(@as(u16, 0x000A), setup.w_length);
    try std.testing.expectEqual(@as(u16, 0), reg.*.INTSTS0 & soc.usb.k_ra8_intsts0_mask_valid);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_read_setup_if_valid(c.k_ra8_usb_speed_fs, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_read_setup_if_valid(@as(c.ra8_usb_speed_t, 9), &setup),
    );
}

test "ra8_usb_read_setup_unconditional drains latch when VALID=0" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.INTSTS0 = reg.*.INTSTS0 & ~@as(u16, soc.usb.k_ra8_intsts0_mask_valid);
    reg.*.USBREQ = k_t_req_get_desc;
    reg.*.USBVAL = k_t_val_device_desc;
    reg.*.USBINDX = 0x0000;
    reg.*.USBLENG = k_t_leng_max_packet;

    var setup: c.ra8_usb_setup_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_read_setup_unconditional(c.k_ra8_usb_speed_fs, &setup));
    try std.testing.expectEqual(@as(u8, 0x06), setup.bm_request_type);
    try std.testing.expectEqual(@as(u8, 0x80), setup.b_request);
    try std.testing.expectEqual(@as(u16, 0x0100), setup.w_value);
    try std.testing.expectEqual(@as(u16, 0x0000), setup.w_index);
    try std.testing.expectEqual(@as(u16, 0x0040), setup.w_length);
    try std.testing.expectEqual(@as(u16, 0), reg.*.INTSTS0 & soc.usb.k_ra8_intsts0_mask_valid);

    var setup_again: c.ra8_usb_setup_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_read_setup_unconditional(c.k_ra8_usb_speed_fs, &setup_again));
    try std.testing.expectEqual(@as(u8, 0x06), setup_again.bm_request_type);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_read_setup_unconditional(c.k_ra8_usb_speed_fs, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_read_setup_unconditional(@as(c.ra8_usb_speed_t, 9), &setup),
    );
}

test "ra8_usb_queue_in arg validation" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_queue_in(@as(c.ra8_usb_speed_t, 9), 1, &buf, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, 0, &buf, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, 99, &buf, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, 1, null, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, 1, &buf, 9999));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, 1, &buf, 4));
    try std.testing.expectEqual(@as(u16, 1), reg.*.CFIFOSEL & soc.usb.k_ra8_fifosel_curpipe);
    try std.testing.expect((reg.*.CFIFOSEL & soc.usb.k_ra8_fifosel_isel) != 0);
    try std.testing.expect((reg.*.CFIFOCTR & soc.usb.k_ra8_fifoctr_bval) != 0);
}

test "ra8_usb_queue_out arg validation" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var len: u16 = 8;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, 1, null, &len, true));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, 1, &buf, null, true));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_queue_out(@as(c.ra8_usb_speed_t, 9), 1, &buf, &len, true));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, 0, &buf, &len, true));
    var zero: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, 1, &buf, &zero, true));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    len = 8;
    try std.testing.expectEqual(c.k_ra8_err_no_data, c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, 1, &buf, &len, true));
    try std.testing.expectEqual(@as(u16, 0), len);
}

test "ra8_usb_queue_in covers FS and HS FIFO tail paths" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    const fs_odd = [_]u8{ k_t_fs_odd_b0, k_t_fs_odd_b1, k_t_fs_odd_b2 };
    const freg = soc.usb.ra8_usb_fs();
    freg.*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, 1, &fs_odd, 3));
    try std.testing.expectEqual(@as(u16, 0x2233), freg.*.CFIFO);
    const cfifo_lo: *volatile u8 = @ptrFromInt(@intFromPtr(&freg.*.CFIFO));
    try std.testing.expectEqual(@as(u8, 0x33), cfifo_lo.*);

    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_hs));
    const hreg = soc.usb.ra8_usb_hs();
    const hsel: u16 = @intCast(soc.usb.k_ra8_fifosel_mbw_32 | soc.usb.k_ra8_fifosel_isel | 1);

    const hs_head = [_]u8{ 0x10, 0x20, k_t_hs_head_b2, k_t_hs_head_b3 };
    hreg.*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_queue_in(c.k_ra8_usb_speed_hs, 1, &hs_head, 4));
    try std.testing.expectEqual(@as(u32, 0x40302010), usbCfifo32(hreg).*);
    try std.testing.expectEqual(hsel, hreg.*.CFIFOSEL);

    const hs_half_tail = [_]u8{ k_t_hs_tail2_b0, k_t_hs_tail2_b1 };
    hreg.*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_queue_in(c.k_ra8_usb_speed_hs, 1, &hs_half_tail, 2));
    try std.testing.expectEqual(@as(u16, 0x6655), usbCfifoh(hreg).*);
    try std.testing.expectEqual(hsel, hreg.*.CFIFOSEL);

    const hs_byte_tail = [_]u8{ k_t_hs_tail3_b0, k_t_hs_tail3_b1, k_t_hs_tail3_b2 };
    hreg.*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_queue_in(c.k_ra8_usb_speed_hs, 1, &hs_byte_tail, 3));
    try std.testing.expectEqual(@as(u8, 0x99), usbCfifohh(hreg).*);
    try std.testing.expectEqual(hsel, hreg.*.CFIFOSEL);
}

test "ra8_usb_queue_out covers FS and HS FIFO tail paths" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var out: [4]u8 = @splat(0);
    var len: u16 = 1;
    const freg = soc.usb.ra8_usb_fs();
    const pipe_bit: u16 = @as(u16, 1) << 1;
    freg.*.BRDYSTS = pipe_bit;
    freg.*.CFIFOCTR = @as(u16, soc.usb.k_ra8_fifoctr_frdy) | 1;
    freg.*.CFIFO = k_t_cfifo_word_a;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, 1, &out, &len, true));
    try std.testing.expectEqual(@as(u16, 1), len);
    try std.testing.expectEqual(@as(u8, 0xAA), out[0]);

    out[0] = 0;
    out[1] = 0;
    len = 2;
    freg.*.BRDYSTS = pipe_bit;
    freg.*.CFIFOCTR = @as(u16, soc.usb.k_ra8_fifoctr_frdy) | 2;
    freg.*.CFIFO = k_t_cfifo_word_b;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, 1, &out, &len, true));
    try std.testing.expectEqual(@as(u16, 2), len);
    try std.testing.expectEqual(@as(u8, 0xCC), out[0]);
    try std.testing.expectEqual(@as(u8, 0xDD), out[1]);

    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_hs));
    const hreg = soc.usb.ra8_usb_hs();
    try assertHsTailRead(hreg, pipe_bit, k_t_fifo_word_tail4, 4, &.{ 0x11, 0x22, 0x33, 0x44 });
    try assertHsTailRead(hreg, pipe_bit, k_t_fifo_word_tail2, 2, &.{ 0x55, 0x66 });
    try assertHsTailRead(hreg, pipe_bit, k_t_fifo_word_tail3, 3, &.{ 0x66, 0x77, 0x88 });
}

test "usb HS paths" {
    prepCb();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_deinit(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_hs));

    var mask: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_get_status(c.k_ra8_usb_speed_hs, &mask));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_clear_status(c.k_ra8_usb_speed_hs, 0x0002));

    c.ra8_usb_attach_handler(c.k_ra8_usb_speed_hs, stubUsbCb, null);
    soc.usb.ra8_usb_hs().*.INTSTS0 = k_t_intsts_hs;
    c.ra8_usb_dispatch(c.k_ra8_usb_speed_hs);
    try std.testing.expectEqual(@as(u32, 1), s_usb_cb_count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_enter_stop(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_exit_stop(c.k_ra8_usb_speed_hs));
}

test "usb dispatch rejects bogus speed" {
    prepCb();
    c.ra8_usb_attach_handler(c.k_ra8_usb_speed_fs, stubUsbCb, @ptrFromInt(0xAA));
    soc.usb.ra8_usb_fs().*.INTSTS0 = k_t_intsts_fs_b;

    c.ra8_usb_dispatch(@as(c.ra8_usb_speed_t, 9));
    try std.testing.expectEqual(@as(u32, 0), s_usb_cb_count);
    try std.testing.expectEqual(k_t_intsts_fs_b, soc.usb.ra8_usb_fs().*.INTSTS0);

    c.ra8_usb_dispatch(c.k_ra8_usb_speed_fs);
    try std.testing.expectEqual(@as(u32, 1), s_usb_cb_count);
    try std.testing.expectEqual(k_t_intsts_fs_b, s_usb_cb_last_mask);
}
