// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_eth_gwca.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_gwca_desc_type_max: u8 = 0xF;
const k_gwca_slot_bytes_valid: u32 = 128;
const k_gwca_slot_bytes_small: u32 = 64;
const k_gwca_chain_len: usize = 5;
const k_gwca_frame_bytes: usize = 64;

const k_gwca_probe_sts_a: u32 = 0x4321;
const k_gwca_probe_sts_b: u32 = 0x8765;
const k_gwca_out_bytes: usize = 256;
const k_gwca_probe_sts_wide: u32 = 0x9ABCDEF0;

const GwcaBasicDesc = extern struct {
    ds_l: u8 = 0,
    b1: u8 = 0,
    b2: u8 = 0,
    ptr_h: u8 = 0,
    ptr_l: u32 = 0,

    fn getDt(self: *const @This()) u8 {
        return self.b2 >> 4;
    }

    fn setDt(self: *@This(), dt: u8) void {
        self.b2 = (self.b2 & 0x0F) | (dt << 4);
    }

    fn getDs(self: *const @This()) u32 {
        return @as(u32, self.ds_l) | (@as(u32, self.b1 & 0x0F) << 8);
    }
};

comptime {
    if (@sizeOf(GwcaBasicDesc) != 8) @compileError("GwcaBasicDesc must be 8 bytes");
}

var s_gwca_cb_count: u32 = 0;
var s_gwca_cb_last_mask: u32 = 0;

fn stubGwcaCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    _ = ctx;
    s_gwca_cb_count += 1;
    s_gwca_cb_last_mask = mask;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    s_gwca_cb_count = 0;
    s_gwca_cb_last_mask = 0;
}

fn gwmsPtr() *volatile u32 {
    return @ptrFromInt(soc.ether.k_ra8_gwca0_base_addr + @as(usize, soc.ether.k_ra8_gwca_off_gwms));
}

fn gwarirmPtr() *volatile u32 {
    return @ptrFromInt(soc.ether.k_ra8_gwca0_base_addr + @as(usize, soc.ether.k_ra8_gwca_off_gwarirm));
}

test "gwca init" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init());
}

test "gwca deinit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_deinit());
}

test "gwca status read + clear" {
    prep();
    soc.ether.ra8_gwca().*.GWCA_STS = k_gwca_probe_sts_wide;
    var mask: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_get_status(&mask));
    try std.testing.expectEqual(@as(u32, 0x9ABCDEF0), mask);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_clear_status(0xFF00FF00));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_get_status(null));
}

test "gwca attach + dispatch" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.eth_gwca.ra8_eth_gwca_attach_handler(stubGwcaCb, @ptrFromInt(0xB0)),
    );
    soc.ether.ra8_gwca().*.GWCA_STS = k_gwca_probe_sts_a;
    hal.eth_gwca.ra8_eth_gwca_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_gwca_cb_count);
    try std.testing.expectEqual(@as(u32, 0x4321), s_gwca_cb_last_mask);

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_attach_handler(null, null));
    soc.ether.ra8_gwca().*.GWCA_STS = k_gwca_probe_sts_b;
    hal.eth_gwca.ra8_eth_gwca_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_gwca_cb_count);
}

test "gwca power transition" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_exit_stop());
}

test "gwca set_operation_mode" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_set_operation_mode(0xFF));

    const gwms = gwmsPtr();
    gwms.* = soc.ether.k_ra8_gwmc_opc_reset;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_set_operation_mode(soc.ether.k_ra8_gwmc_opc_reset));
    gwms.* = soc.ether.k_ra8_gwmc_opc_config;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_set_operation_mode(soc.ether.k_ra8_gwmc_opc_config));
    gwms.* = soc.ether.k_ra8_gwmc_opc_operation;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_set_operation_mode(soc.ether.k_ra8_gwmc_opc_operation));
}

test "gwca axi_init" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(gwarirmPtr(), 2));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_axi_init());
}

test "gwca install_linkfix" {
    prep();
    var s_table: [8]GwcaBasicDesc align(16) = @splat(.{});
    const tbl: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_table);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_install_linkfix(null, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_install_linkfix(tbl, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_install_linkfix(tbl, 33));

    for (&s_table) |*entry| {
        entry.setDt(k_gwca_desc_type_max);
    }
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_install_linkfix(tbl, 8));
    for (&s_table) |*entry| {
        try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_lempty, entry.getDt());
    }
}

test "gwca bring_up full sequence" {
    prep();
    var s_table: [4]GwcaBasicDesc align(16) = @splat(.{});
    const tbl: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_table);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(gwmsPtr(), 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(gwarirmPtr(), 2));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_bring_up(null, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_bring_up(tbl, 33));

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_bring_up(tbl, 4));
    for (&s_table) |*entry| {
        try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_lempty, entry.getDt());
    }
}

test "gwca timeout + bring_up failure legs" {
    var s_table: [4]GwcaBasicDesc align(16) = @splat(.{});
    const tbl: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_table);

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(gwmsPtr()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth_gwca.ra8_eth_gwca_set_operation_mode(soc.ether.k_ra8_gwmc_opc_config));

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(gwarirmPtr()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth_gwca.ra8_eth_gwca_axi_init());

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(gwmsPtr()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth_gwca.ra8_eth_gwca_bring_up(tbl, 4));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_1, hal.eth_gwca.g_ra8_eth_gwca_bring_up_step);

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(gwmsPtr(), 1));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth_gwca.ra8_eth_gwca_bring_up(tbl, 4));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_2, hal.eth_gwca.g_ra8_eth_gwca_bring_up_step);

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(gwarirmPtr()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth_gwca.ra8_eth_gwca_bring_up(tbl, 4));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_3, hal.eth_gwca.g_ra8_eth_gwca_bring_up_step);

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(gwmsPtr(), 2));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth_gwca.ra8_eth_gwca_bring_up(tbl, 4));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_5, hal.eth_gwca.g_ra8_eth_gwca_bring_up_step);

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(gwmsPtr(), 3));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth_gwca.ra8_eth_gwca_bring_up(tbl, 4));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_6, hal.eth_gwca.g_ra8_eth_gwca_bring_up_step);
}

test "gwca configure_queue" {
    prep();
    var s_table: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_chain: [2]GwcaBasicDesc align(16) = @splat(.{});
    const tbl: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_table);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_install_linkfix(tbl, 4));

    const cfg: hal.eth_gwca.QueueCfg = .{
        .priority = 4,
        .is_tx = true,
        .stop_on_last = false,
        .extended = false,
        .chain_head = &s_chain,
    };

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_configure_queue(null, 0, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_configure_queue(tbl, 0, null));
    var bad_head = cfg;
    bad_head.chain_head = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_configure_queue(tbl, 0, &bad_head));

    var bad_prio = cfg;
    bad_prio.priority = 8;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_configure_queue(tbl, 0, &bad_prio));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_configure_queue(tbl, 99, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_configure_queue(tbl, 0, &cfg));
    try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_linkfix, s_table[0].getDt());
}

test "gwca reload_queue" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_reload_queue(99));
    const gwdcc0 = soc.ether.ra8_gwca_gwdcc(0);
    try std.testing.expect(gwdcc0 != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(gwdcc0, 2));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_reload_queue(0));
}

test "gwca init_ring" {
    prep();
    var s_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_chain);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_init_ring(null, 4, 1500));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 1, 1500));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 4096));

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 1500));
    for (0..3) |i| {
        try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_fempty, s_chain[i].getDt());
        try std.testing.expectEqual(@as(u32, 1500), s_chain[i].getDs());
    }
    try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_link, s_chain[3].getDt());
}

test "gwca set_descriptor_buffer" {
    prep();
    var desc: GwcaBasicDesc = .{};
    const dp: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&desc);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_set_descriptor_buffer(null, @ptrFromInt(0x1000)));
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_set_descriptor_buffer(dp, &buf));
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&buf))), desc.ptr_l);
}

test "gwca attach_buffers" {
    prep();
    var s_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_chain);
    var s_pool: [3 * k_gwca_slot_bytes_small]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_attach_buffers(null, 4, 64, &s_pool));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 4, 64, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 1, 64, &s_pool));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 4, 0, &s_pool));

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 64));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 4, 64, &s_pool));
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&s_pool[0]))), s_chain[0].ptr_l);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&s_pool[64]))), s_chain[1].ptr_l);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&s_pool[128]))), s_chain[2].ptr_l);
}

test "gwca kick_tx" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_kick_tx(64));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_kick_tx(0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_kick_tx(31));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_kick_tx(32));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_kick_tx(63));

    const gwtrc0: *volatile u32 = @ptrFromInt(soc.ether.k_ra8_gwca0_base_addr + @as(usize, soc.ether.k_ra8_gwca_off_gwtrc0));
    const gwtrc1: *volatile u32 = @ptrFromInt(soc.ether.k_ra8_gwca0_base_addr + @as(usize, soc.ether.k_ra8_gwca_off_gwtrc1));
    try std.testing.expectEqual(@as(u32, 1), gwtrc0.* & 0x1);
    try std.testing.expectEqual(@as(u32, 1) << 31, gwtrc0.* & (@as(u32, 1) << 31));
    try std.testing.expectEqual(@as(u32, 1), gwtrc1.* & 0x1);
    try std.testing.expectEqual(@as(u32, 1) << 31, gwtrc1.* & (@as(u32, 1) << 31));
}

test "gwca find_slot" {
    prep();
    var chain: [k_gwca_chain_len]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&chain);
    const ch_const: ?*const soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&chain);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 5, 64));

    var found: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_find_slot(null, 5, soc.ether.k_ra8_gwdcc_dt_fempty, 0, &found));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_find_slot(ch_const, 5, soc.ether.k_ra8_gwdcc_dt_fempty, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_find_slot(ch_const, 1, soc.ether.k_ra8_gwdcc_dt_fempty, 0, &found));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_find_slot(ch_const, 5, soc.ether.k_ra8_gwdcc_dt_fempty, 4, &found));

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_find_slot(ch_const, 5, soc.ether.k_ra8_gwdcc_dt_fempty, 0, &found));
    try std.testing.expectEqual(@as(u32, 0), found);

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_find_slot(ch_const, 5, soc.ether.k_ra8_gwdcc_dt_fempty, 2, &found));
    try std.testing.expectEqual(@as(u32, 2), found);

    chain[1].setDt(soc.ether.k_ra8_gwdcc_dt_fsingle);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_find_slot(ch_const, 5, soc.ether.k_ra8_gwdcc_dt_fsingle, 0, &found));
    try std.testing.expectEqual(@as(u32, 1), found);

    try std.testing.expectEqual(c.k_ra8_err_no_data, hal.eth_gwca.ra8_eth_gwca_find_slot(ch_const, 5, soc.ether.k_ra8_gwdcc_dt_fend, 0, &found));
}

test "gwca tx_frame" {
    prep();
    var chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&chain);
    var s_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    const s_frame: [k_gwca_frame_bytes]u8 = @splat(0);
    var tail: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 128));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 4, 128, &s_pool));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_tx_frame(null, 4, &tail, &s_frame, 64, 128));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_tx_frame(ch, 4, &tail, &s_frame, 0, 128));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_tx_frame(ch, 4, &tail, &s_frame, 99, 64));
}

test "gwca rx_frame" {
    prep();
    var chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&chain);
    var s_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_out: [k_gwca_out_bytes]u8 = @splat(0);
    var head: u32 = 0;
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 128));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 4, 128, &s_pool));

    try std.testing.expectEqual(c.k_ra8_err_no_data, hal.eth_gwca.ra8_eth_gwca_rx_frame(ch, 4, &head, &s_out, s_out.len, 128, &got_len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_rx_frame(null, 4, &head, &s_out, s_out.len, 128, &got_len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_rx_frame(ch, 4, &head, &s_out, 0, 128, &got_len));
}
