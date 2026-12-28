//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_i3c (I3C Bus Interface driver).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const dynamic_addr: u8 = 0x11;
const payload_byte: u8 = 0xA5;
const ibi_id: u32 = 0x84;

const probe_inst_b: u32 = 0xBEEF;
const probe_inst_a: u32 = 0xCAFE;
const probe_half_word: u32 = 0x0000BEEF;

const probe_word: u32 = 0xDEADBEEF;
const probe_word_alt: u32 = 0xCAFEBABE;
const probe_ascending: u32 = 0x11223344;
const probe_descending: u32 = 0x44332211;

var i3c_cb_count: u32 = 0;
var i3c_cb_last_mask: u32 = 0;

const native_cfg: ht.Ra8I3cCfg = .{
    .mode = ht.ra8_i3c_mode_native,
    .bus_hz = 0,
    .pclka_hz = 0,
};

fn stubI3cCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    _ = ctx;
    i3c_cb_count += 1;
    i3c_cb_last_mask = mask;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    i3c_cb_count = 0;
    i3c_cb_last_mask = 0;
}

test "i3c init" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    try std.testing.expectEqual(@as(u32, 1), soc.i3c.ra8_i3c().*.CECTL & 0x1);
    try std.testing.expectEqual(@as(u32, 0), soc.i3c.ra8_i3c().*.RSTCTL);
}

test "i3c deinit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_deinit(0));
    try std.testing.expectEqual(@as(u32, 0), soc.i3c.ra8_i3c().*.CECTL & 0x1);
}

test "i3c status read + clear" {
    prep();
    soc.i3c.ra8_i3c().*.INST = probe_word;

    var mask: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_get_status(&mask));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), mask);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_clear_status(0xF0F0F0F0));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF & ~@as(u32, 0xF0F0F0F0)), soc.i3c.ra8_i3c().*.INST);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_get_status(null));
}

test "i3c attach + dispatch" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_i3c_attach_handler(0, stubI3cCb, @as(?*anyopaque, @ptrFromInt(0x13))),
    );
    soc.i3c.ra8_i3c().*.INST = probe_inst_a;
    hal.direct.ra8_i3c_dispatch(0);
    try std.testing.expectEqual(@as(u32, 1), i3c_cb_count);
    try std.testing.expectEqual(@as(u32, 0xCAFE), i3c_cb_last_mask);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_attach_handler(0, null, null));
    soc.i3c.ra8_i3c().*.INST = probe_inst_b;
    hal.direct.ra8_i3c_dispatch(0);
    try std.testing.expectEqual(@as(u32, 1), i3c_cb_count);
}

test "i3c set address" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_set_address(0x42));
    const expect: u32 = (@as(u32, 0x42) << 16) | 0x80000000;
    try std.testing.expectEqual(expect, soc.i3c.ra8_i3c().*.MSDVAD);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_set_address(0x80));
}

test "i3c bus enable" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_bus_enable(true));
    try std.testing.expectEqual(@as(u32, 1), (soc.i3c.ra8_i3c().*.BCTL >> 31) & 0x1);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_bus_enable(false));
    try std.testing.expectEqual(@as(u32, 0), (soc.i3c.ra8_i3c().*.BCTL >> 31) & 0x1);
}

test "i3c power transition" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_enter_stop());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_exit_stop());
}

test "i3c dynamic_address_assign (ENTDAA)" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));

    soc.i3c.ra8_i3c().*.NTDTBP0 = probe_descending;

    var targets = [_]ht.Ra8I3cDaaTarget{
        .{ .dynamic_address = 0x10 },
        .{ .dynamic_address = dynamic_addr },
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_dynamic_address_assign(&targets, 2));

    try std.testing.expectEqual(@as(u8, 0x11), targets[0].pid[0]);
    try std.testing.expectEqual(@as(u8, 0x22), targets[0].pid[1]);
    try std.testing.expectEqual(@as(u8, 0x33), targets[0].pid[2]);
    try std.testing.expectEqual(@as(u8, 0x44), targets[0].pid[3]);
    try std.testing.expectEqual(@as(u8, 0x10), targets[0].dynamic_address);
    try std.testing.expectEqual(@as(u8, 0x11), targets[1].dynamic_address);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_dynamic_address_assign(null, 1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_dynamic_address_assign(&targets, 0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_dynamic_address_assign(&targets, 99));
}

test "i3c set_dynamic_address (SETDASA)" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_set_dynamic_address(0x12, 0x34));
    try std.testing.expectEqual(@as(u32, 0x34), soc.i3c.ra8_i3c().*.NCMDQP);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_set_dynamic_address(0x80, 0x10));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_set_dynamic_address(0x10, 0x80));
}

test "i3c reset_dynamic_addresses (RSTDAA)" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    soc.i3c.ra8_i3c().*.NCMDQP = probe_word;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_reset_dynamic_addresses());
    try std.testing.expectEqual(@as(u32, 0), soc.i3c.ra8_i3c().*.NCMDQP);
}

test "i3c send_ccc broadcast" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    soc.i3c.ra8_i3c().*.NCMDQP = probe_word_alt;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_send_ccc(0x00, 0, null, 0));
    try std.testing.expectEqual(@as(u32, 0), soc.i3c.ra8_i3c().*.NCMDQP);
}

test "i3c send_ccc directed with payload" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    const payload = [_]u8{ 0xAA, 0xBB, 0xCC };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_send_ccc(0x80, 0x42, &payload, 3));
    const expect_data: u32 = 0x00CCBBAA;
    try std.testing.expectEqual(expect_data, soc.i3c.ra8_i3c().*.NCMDQP);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_send_ccc(0x80, 0x42, null, 3));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_send_ccc(0x80, 0x80, &payload, 3));
}

test "i3c recv_ccc directed" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    soc.i3c.ra8_i3c().*.NTDTBP0 = probe_ascending;

    var buf: [4]u8 = @splat(0);
    var got_len: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_recv_ccc(0x8D, 0x42, &buf, 4, &got_len));
    try std.testing.expectEqual(@as(u8, 4), got_len);
    try std.testing.expectEqual(@as(u8, 0x44), buf[0]);
    try std.testing.expectEqual(@as(u8, 0x33), buf[1]);
    try std.testing.expectEqual(@as(u8, 0x22), buf[2]);
    try std.testing.expectEqual(@as(u8, 0x11), buf[3]);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_recv_ccc(0x07, 0x42, &buf, 4, &got_len));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_recv_ccc(0x8D, 0x42, null, 4, &got_len));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_recv_ccc(0x8D, 0x42, &buf, 4, null));
}

test "i3c write (immediate-data)" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    const data = [_]u8{ 0xDE, 0xAD };
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_write(0, 0x55, &data, 2, false));
    try std.testing.expectEqual(@as(u32, 0x0000ADDE), soc.i3c.ra8_i3c().*.NCMDQP);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_write(0, 0x80, &data, 2, false));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i3c_write(0, 0x55, null, 2, false));
}

test "i3c write (regular FIFO)" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    const data = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_write(0, 0x55, &data, data.len, false));
    try std.testing.expectEqual(@as(u32, 0x08070605), soc.i3c.ra8_i3c().*.NTDTBP0);
}

test "i3c read (happy path)" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    soc.i3c.ra8_i3c().*.NTDTBP0 = probe_word_alt;
    var buf: [4]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_read(0, 0x12, &buf, 4, false));
    try std.testing.expectEqual(@as(u8, 0xBE), buf[0]);
    try std.testing.expectEqual(@as(u8, 0xBA), buf[1]);
    try std.testing.expectEqual(@as(u8, 0xFE), buf[2]);
    try std.testing.expectEqual(@as(u8, 0xCA), buf[3]);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i3c_read(0, 0x12, null, 4, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_read(0, 0x12, &buf, 0, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_read(0, 0x80, &buf, 4, false));
}

test "i3c ibi_read empty queue" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    var ibi: ht.Ra8I3cIbi = .{};
    try std.testing.expectEqual(fw_core.err.no_data, hal.direct.ra8_i3c_ibi_read(&ibi));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_ibi_read(null));
}

test "i3c ibi_read one IBI" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));

    soc.i3c.ra8_i3c().*.NTST = soc.i3c.ra8_i3c_ntst_ibiqeff_mask;
    const ibi_status: u32 = (@as(u32, 2) << 0) | (ibi_id << 8);
    soc.i3c.ra8_i3c().*.NIBIQP = ibi_status;
    soc.i3c.ra8_i3c().*.NTDTBP0 = probe_half_word;

    var ibi: ht.Ra8I3cIbi = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_ibi_read(&ibi));
    try std.testing.expectEqual(@as(u8, 0x42), ibi.address);
    try std.testing.expectEqual(ht.ra8_i3c_ibi_type_interrupt, ibi.type);
    try std.testing.expectEqual(@as(u8, 2), ibi.payload_len);
    try std.testing.expectEqual(@as(u8, 0xEF), ibi.payload[0]);
    try std.testing.expectEqual(@as(u8, 0xBE), ibi.payload[1]);
}

test "i3c set_hdr_mode DDR encodes [27:26]=01" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_set_hdr_mode(0x42, ht.ra8_i3c_hdr_mode_ddr));
    const ncmdqp = soc.i3c.ra8_i3c().*.NCMDQP;
    try std.testing.expectEqual(@as(u32, 1), (ncmdqp >> 26) & 0x3);
    try std.testing.expectEqual(@as(u32, 0x42), (ncmdqp >> 16) & 0x7F);
}

test "i3c set_hdr_mode TS + validation" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_set_hdr_mode(0x10, ht.ra8_i3c_hdr_mode_ts));
    try std.testing.expectEqual(@as(u32, 2), (soc.i3c.ra8_i3c().*.NCMDQP >> 26) & 0x3);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_set_hdr_mode(0x80, ht.ra8_i3c_hdr_mode_ddr));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_i3c_set_hdr_mode(0x10, @as(ht.Ra8I3cHdrMode, 9)),
    );
}

test "i3c ibi_enable writes NTIBIVCTL.VLCNT=1" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_ibi_enable(0x55));
    try std.testing.expectEqual(@as(u32, 1), soc.i3c.ra8_i3c().*.NTIBIVCTL & 0xFF);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_ibi_enable(0x80));
}

test "i3c ibi_drain mirrors ibi_read semantics" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));

    var ibi: ht.Ra8I3cIbi = .{};
    try std.testing.expectEqual(fw_core.err.no_data, hal.direct.ra8_i3c_ibi_drain(&ibi));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_ibi_drain(null));

    soc.i3c.ra8_i3c().*.NTST = soc.i3c.ra8_i3c_ntst_ibiqeff_mask;
    soc.i3c.ra8_i3c().*.NIBIQP = ibi_id << 8;
    soc.i3c.ra8_i3c().*.NTDTBP0 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_ibi_drain(&ibi));
    try std.testing.expectEqual(@as(u8, 0x42), ibi.address);
}

test "i3c target_open sets BCTL.SLVE and NSDVAD" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_target_open(0x33));
    try std.testing.expectEqual(@as(u32, 1), (soc.i3c.ra8_i3c().*.BCTL >> 16) & 0x1);
    try std.testing.expectEqual(@as(u32, 0), (soc.i3c.ra8_i3c().*.BCTL >> 31) & 0x1);
    const expect: u32 = (@as(u32, 0x33) << 16) | 0x80000000;
    try std.testing.expectEqual(expect, soc.i3c.ra8_i3c().*.NSDVAD);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_target_open(0x80));
}

test "i3c MC/DC: three 2-cond arg decisions" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));

    var one: ht.Ra8I3cDaaTarget = .{};
    var many: [9]ht.Ra8I3cDaaTarget = @splat(.{});
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_dynamic_address_assign(&one, 0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_dynamic_address_assign(&one, 1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_dynamic_address_assign(&many, 0xFF));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_set_dynamic_address(0x33, 0x44));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_set_dynamic_address(0x80, 0x44));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i3c_set_dynamic_address(0x33, 0x80));

    const payload = [_]u8{payload_byte};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_send_ccc(0x00, 0x33, null, 0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_send_ccc(0x00, 0x33, &payload, 1));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i3c_send_ccc(0x00, 0x33, null, 1));
}

test "i3c MC/DC: write+read len/ptr pairs" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i3c_init(0, &native_cfg));
    const data = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    var buf: [8]u8 = @splat(0);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_write(0, 0x55, &data, 4, false));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_write(0, 0x55, null, 0, false));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i3c_write(0, 0x55, null, 4, false));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_read(0, 0x55, &buf, 4, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_read(0, 0x55, &buf, 0, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_read(0, 0x55, &buf, 0x10000, false));
}

test "i3c MC/DC: recv_ccc_invalid OR" {
    try std.testing.expect(!hal.helpers.i3c.recvCccInvalid(0x7F, 0x10, 4));
    try std.testing.expect(hal.helpers.i3c.recvCccInvalid(0x7F, 0xFF, 4));
    try std.testing.expect(hal.helpers.i3c.recvCccInvalid(0x7F, 0x10, 0));
}

test "i3c MC/DC: hdr_mode_invalid AND" {
    try std.testing.expect(!hal.helpers.i3c.hdrModeInvalid(
        ht.ra8_i3c_hdr_mode_sdr,
        ht.ra8_i3c_hdr_mode_ddr,
        ht.ra8_i3c_hdr_mode_ts,
        ht.ra8_i3c_hdr_mode_sdr,
    ));
    try std.testing.expect(!hal.helpers.i3c.hdrModeInvalid(
        ht.ra8_i3c_hdr_mode_sdr,
        ht.ra8_i3c_hdr_mode_ddr,
        ht.ra8_i3c_hdr_mode_ts,
        ht.ra8_i3c_hdr_mode_ddr,
    ));
    try std.testing.expect(!hal.helpers.i3c.hdrModeInvalid(
        ht.ra8_i3c_hdr_mode_sdr,
        ht.ra8_i3c_hdr_mode_ddr,
        ht.ra8_i3c_hdr_mode_ts,
        ht.ra8_i3c_hdr_mode_ts,
    ));
    try std.testing.expect(hal.helpers.i3c.hdrModeInvalid(
        ht.ra8_i3c_hdr_mode_sdr,
        ht.ra8_i3c_hdr_mode_ddr,
        ht.ra8_i3c_hdr_mode_ts,
        99,
    ));
}
