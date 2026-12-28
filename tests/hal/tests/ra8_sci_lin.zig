//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the LIN commander + responder driver.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_id_unset: u8 = 0xFF;
const lin_test_channel: u8 = 2;
const lin_test_channel_bad: u8 = 99;

const lin_test_break_len: u16 = 0x00A0;
const lin_test_xcr2_image: u32 = 0x00A00000;
const lin_test_tcss_div16: u32 = 0x2;
const lin_test_ccr0_te_re: u32 = 0x00000011;
const lin_test_xcr1_responder: u32 = 0x00000030;
const lin_test_bad_break: u16 = 0xFFFF;
const lin_test_bad_clk_lo: u8 = 0;
const lin_test_bad_clk_hi: u8 = 4;
const lin_test_bad_role: u8 = 2;

const lin_resp_len: u8 = 4;
const lin_resp_rx_byte: u8 = 0xAB;
const lin_resp_bad_len0: u8 = 0;
const lin_resp_bad_len9: u8 = 9;
const lin_hdr_sync_good: u8 = 0x55;
const lin_hdr_sync_bad: u8 = 0x00;
const lin_hdr_pid_bad: u8 = 0x00;

const lin_id_00: u8 = 0x00;
const lin_pid_00: u8 = 0x80;
const lin_id_01: u8 = 0x01;
const lin_pid_01: u8 = 0xC1;
const lin_id_02: u8 = 0x02;
const lin_pid_02: u8 = 0x42;
const lin_id_03: u8 = 0x03;
const lin_pid_03: u8 = 0x03;
const lin_id_3c: u8 = 0x3C;
const lin_pid_3c: u8 = 0x3C;
const lin_id_3d: u8 = 0x3D;
const lin_pid_3d: u8 = 0x7D;
const lin_id_masked: u8 = 0xBC;
const lin_id_bad: u8 = 0x40;

const lin_csum_pid: u8 = 0x4A;
const lin_csum_classic_a: u8 = 0x31;
const lin_csum_enhanced: u8 = 0xE6;
const lin_csum_classic_b: u8 = 0xF5;
const lin_csum_empty: u8 = 0xFF;

const csum_data_a = [_]u8{ 0x55, 0x93, 0xE5 };
const csum_data_b = [_]u8{ 0x01, 0x02, 0x03, 0x04 };

const lin_cfg: ht.Ra8SciLinCfg = .{
    .uart = .{
        .baud = 19200,
        .data_bits = ht.ra8_sci_data_8,
        .parity = ht.ra8_sci_parity_none,
        .stop_bits = ht.ra8_sci_stop_1,
        .pclk_hz = 60000000,
    },
    .role = ht.ra8_sci_lin_role_commander,
    .timer_clk = ht.ra8_sci_lin_clk_div16,
    .break_field_len = lin_test_break_len,
};

const lin_cfg_responder: ht.Ra8SciLinCfg = .{
    .uart = .{
        .baud = 19200,
        .data_bits = ht.ra8_sci_data_8,
        .parity = ht.ra8_sci_parity_none,
        .stop_bits = ht.ra8_sci_stop_1,
        .pclk_hz = 60000000,
    },
    .role = ht.ra8_sci_lin_role_responder,
    .timer_clk = ht.ra8_sci_lin_clk_div16,
    .break_field_len = lin_test_break_len,
};

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

test "ra8_sci_lin_init: Simple-LIN register image" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg));
    const reg = soc.sci.ra8_sci(lin_test_channel);
    try std.testing.expect(reg != null);

    const mod = (reg.?.*.CCR3 & @as(u32, soc.sci.ra8_sci_ccr3_mask_mod)) >> @intCast(soc.sci.ra8_sci_ccr3_shift_mod);
    try std.testing.expectEqual(@as(u32, soc.sci.ra8_sci_ccr3_mod_simple_lin), mod);
    try std.testing.expect((reg.?.*.CCR3 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr3_bit_lsbf))) != 0);
    try std.testing.expect((reg.?.*.CCR3 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_ccr3_bit_bpen))) != 0);

    try std.testing.expect((reg.?.*.XCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_xcr0_bit_bfe))) != 0);
    try std.testing.expectEqual(
        lin_test_tcss_div16,
        reg.?.*.XCR0 & (@as(u32, soc.sci.ra8_sci_xcr0_tcss_div64) << @intCast(soc.sci.ra8_sci_xcr0_shift_tcss)),
    );
    try std.testing.expectEqual(lin_test_xcr2_image, reg.?.*.XCR2);
    try std.testing.expectEqual(lin_test_ccr0_te_re, reg.?.*.CCR0);
}

test "ra8_sci_lin_init: validation guards" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_init(lin_test_channel, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_init(lin_test_channel_bad, &lin_cfg));

    var bad_break = lin_cfg;
    bad_break.break_field_len = lin_test_bad_break;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_lin_init(lin_test_channel, &bad_break));

    var bad_clk_lo = lin_cfg;
    bad_clk_lo.timer_clk = @as(ht.Ra8SciLinTimerClk, lin_test_bad_clk_lo);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_lin_init(lin_test_channel, &bad_clk_lo));

    var bad_clk_hi = lin_cfg;
    bad_clk_hi.timer_clk = @as(ht.Ra8SciLinTimerClk, lin_test_bad_clk_hi);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_lin_init(lin_test_channel, &bad_clk_hi));

    var bad_role = lin_cfg;
    bad_role.role = @as(ht.Ra8SciLinRole, lin_test_bad_role);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_lin_init(lin_test_channel, &bad_role));
}

test "ra8_sci_lin_init: responder register image" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg_responder));
    const reg = soc.sci.ra8_sci(lin_test_channel);
    try std.testing.expect(reg != null);

    const mod = (reg.?.*.CCR3 & @as(u32, soc.sci.ra8_sci_ccr3_mask_mod)) >> @intCast(soc.sci.ra8_sci_ccr3_shift_mod);
    try std.testing.expectEqual(@as(u32, soc.sci.ra8_sci_ccr3_mod_simple_lin), mod);
    try std.testing.expect((reg.?.*.XCR0 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_xcr0_bit_bfe))) != 0);

    try std.testing.expectEqual(lin_test_xcr1_responder, reg.?.*.XCR1);
    try std.testing.expect((reg.?.*.XCR1 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_xcr1_bit_sdst))) != 0);
    try std.testing.expect((reg.?.*.XCR1 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_xcr1_bit_bmen))) != 0);
}

test "ra8_sci_lin_send_break: XCR1.TCST trigger" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_send_break(lin_test_channel));
    const reg = soc.sci.ra8_sci(lin_test_channel);
    try std.testing.expect((reg.?.*.XCR1 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_xcr1_bit_tcst))) != 0);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_send_break(lin_test_channel_bad));
}

test "ra8_sci_lin_send_header: break + sync + PID" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg));
    const reg = soc.sci.ra8_sci(lin_test_channel);
    reg.?.*.CSR = @as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_send_header(lin_test_channel, lin_id_3d));
    try std.testing.expect((reg.?.*.XCR1 & (@as(u32, 1) << @intCast(soc.sci.ra8_sci_xcr1_bit_tcst))) != 0);
    try std.testing.expectEqual(@as(u32, lin_pid_3d), reg.?.*.TDR & @as(u32, soc.sci.ra8_sci_tdr_mask_data8));
}

test "ra8_sci_lin_send_header: guards + timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_send_header(lin_test_channel_bad, lin_id_00));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_lin_send_header(lin_test_channel, lin_id_bad));

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(lin_test_channel).?.*.CSR));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sci_lin_send_header(lin_test_channel, lin_id_00));
}

test "ra8_sci_lin_break_detected: XSR0.BFDF read" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg_responder));
    const reg = soc.sci.ra8_sci(lin_test_channel);

    var detected: bool = true;
    reg.?.*.XSR0 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_break_detected(lin_test_channel, &detected));
    try std.testing.expect(!detected);

    reg.?.*.XSR0 = @as(u32, 1) << @intCast(soc.sci.ra8_sci_xsr0_bit_bfdf);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_break_detected(lin_test_channel, &detected));
    try std.testing.expect(detected);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_break_detected(lin_test_channel, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_break_detected(lin_test_channel_bad, &detected));
}

test "ra8_sci_lin_wait_break: poll XSR0.BFDF" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg_responder));
    const reg = soc.sci.ra8_sci(lin_test_channel);

    reg.?.*.XSR0 = @as(u32, 1) << @intCast(soc.sci.ra8_sci_xsr0_bit_bfdf);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_wait_break(lin_test_channel));

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(lin_test_channel).?.*.XSR0));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sci_lin_wait_break(lin_test_channel));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_wait_break(lin_test_channel_bad));
}

test "ra8_sci_lin_clear_status: XFCLR clear-all" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg_responder));
    const reg = soc.sci.ra8_sci(lin_test_channel);

    reg.?.*.XFCLR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_clear_status(lin_test_channel));
    try std.testing.expectEqual(@as(u32, soc.sci.ra8_sci_xfclr_default), reg.?.*.XFCLR);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_clear_status(lin_test_channel_bad));
}

test "ra8_sci_lin_pid: known LIN vectors" {
    prep();
    try std.testing.expectEqual(lin_pid_00, hal.direct.ra8_sci_lin_pid(lin_id_00));
    try std.testing.expectEqual(lin_pid_01, hal.direct.ra8_sci_lin_pid(lin_id_01));
    try std.testing.expectEqual(lin_pid_02, hal.direct.ra8_sci_lin_pid(lin_id_02));
    try std.testing.expectEqual(lin_pid_03, hal.direct.ra8_sci_lin_pid(lin_id_03));
    try std.testing.expectEqual(lin_pid_3c, hal.direct.ra8_sci_lin_pid(lin_id_3c));
    try std.testing.expectEqual(lin_pid_3d, hal.direct.ra8_sci_lin_pid(lin_id_3d));
    try std.testing.expectEqual(lin_pid_3c, hal.direct.ra8_sci_lin_pid(lin_id_masked));
}

test "ra8_sci_lin_checksum: classic + enhanced vectors" {
    prep();
    var cs: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_lin_checksum(ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_a, csum_data_a.len, &cs),
    );
    try std.testing.expectEqual(lin_csum_classic_a, cs);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_lin_checksum(ht.ra8_sci_lin_checksum_enhanced, lin_csum_pid, &csum_data_a, csum_data_a.len, &cs),
    );
    try std.testing.expectEqual(lin_csum_enhanced, cs);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_lin_checksum(ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_b, csum_data_b.len, &cs),
    );
    try std.testing.expectEqual(lin_csum_classic_b, cs);
}

test "ra8_sci_lin_checksum: validation guards" {
    prep();
    var cs: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_sci_lin_checksum(ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_a, csum_data_a.len, null),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_sci_lin_checksum(ht.ra8_sci_lin_checksum_classic, lin_csum_pid, null, csum_data_a.len, &cs),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_lin_checksum(ht.ra8_sci_lin_checksum_classic, lin_csum_pid, null, 0, &cs),
    );
    try std.testing.expectEqual(lin_csum_empty, cs);

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_lin_checksum(@as(ht.Ra8SciLinChecksumMode, lin_test_bad_clk_hi), lin_csum_pid, &csum_data_a, csum_data_a.len, &cs),
    );
}

test "ra8_sci_lin_check_header: SYNC + PID MC/DC" {
    prep();
    var id: u8 = t_id_unset;
    var valid: bool = false;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_check_header(lin_hdr_sync_good, lin_pid_00, &id, &valid));
    try std.testing.expect(valid);
    try std.testing.expectEqual(lin_id_00, id);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_check_header(lin_hdr_sync_bad, lin_pid_00, &id, &valid));
    try std.testing.expect(!valid);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_check_header(lin_hdr_sync_good, lin_hdr_pid_bad, &id, &valid));
    try std.testing.expect(!valid);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_check_header(lin_hdr_sync_good, lin_pid_00, null, &valid));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_check_header(lin_hdr_sync_good, lin_pid_00, &id, null));
}

test "ra8_sci_lin_send_response: data + checksum" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg));
    const reg = soc.sci.ra8_sci(lin_test_channel);

    reg.?.*.CSR = @as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_tdre);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_lin_send_response(lin_test_channel, ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_b, lin_resp_len),
    );
    try std.testing.expectEqual(@as(u32, lin_csum_classic_b), reg.?.*.TDR & @as(u32, soc.sci.ra8_sci_tdr_mask_data8));

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_sci_lin_send_response(lin_test_channel_bad, ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_b, lin_resp_len),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_lin_send_response(lin_test_channel, ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_b, lin_resp_bad_len0),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_lin_send_response(lin_test_channel, ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_b, lin_resp_bad_len9),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_sci_lin_send_response(lin_test_channel, ht.ra8_sci_lin_checksum_classic, lin_csum_pid, null, lin_resp_len),
    );

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(lin_test_channel).?.*.CSR));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.direct.ra8_sci_lin_send_response(lin_test_channel, ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_b, lin_resp_len),
    );
}

test "ra8_sci_lin_read_response: data + checksum" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_init(lin_test_channel, &lin_cfg_responder));
    const reg = soc.sci.ra8_sci(lin_test_channel);

    reg.?.*.CSR = @as(u32, 1) << @intCast(soc.sci.ra8_sci_csr_bit_rdrf);
    reg.?.*.RDR = lin_resp_rx_byte;
    var data: [lin_resp_len]u8 = @splat(0);
    var checksum: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sci_lin_read_response(lin_test_channel, &data, lin_resp_len, &checksum));
    for (data) |b| {
        try std.testing.expectEqual(lin_resp_rx_byte, b);
    }
    try std.testing.expectEqual(lin_resp_rx_byte, checksum);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_read_response(lin_test_channel_bad, &data, lin_resp_len, &checksum));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_read_response(lin_test_channel, null, lin_resp_len, &checksum));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sci_lin_read_response(lin_test_channel, &data, lin_resp_len, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_lin_read_response(lin_test_channel, &data, lin_resp_bad_len0, &checksum));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sci_lin_read_response(lin_test_channel, &data, lin_resp_bad_len9, &checksum));

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.sci.ra8_sci(lin_test_channel).?.*.CSR));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sci_lin_read_response(lin_test_channel, &data, lin_resp_len, &checksum));
}

test "ra8_sci_lin_check_response: verify checksum" {
    prep();
    var valid: bool = false;

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_lin_check_response(ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_b, lin_resp_len, lin_csum_classic_b, &valid),
    );
    try std.testing.expect(valid);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_sci_lin_check_response(ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_b, lin_resp_len, lin_hdr_pid_bad, &valid),
    );
    try std.testing.expect(!valid);

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_sci_lin_check_response(ht.ra8_sci_lin_checksum_classic, lin_csum_pid, &csum_data_b, lin_resp_len, lin_csum_classic_b, null),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sci_lin_check_response(@as(ht.Ra8SciLinChecksumMode, lin_test_bad_clk_hi), lin_csum_pid, &csum_data_b, lin_resp_len, lin_csum_classic_b, &valid),
    );
}
