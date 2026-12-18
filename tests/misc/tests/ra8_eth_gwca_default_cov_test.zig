// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_eth_gwca_default_cov.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_gwca_desc_size_hi: u8 = 0xF;
const k_gwca_desc_size_lo: u8 = 0xFF;
const k_gwca_drain_attempts: u32 = 255;
const k_gwca_linkfix_over_max: u32 = 33;
const k_gwca_slot_bytes_valid: u32 = 128;
const k_gwca_queue_index_over_max: u32 = 40;
const k_gwca_slot_bytes_small: u32 = 64;
const k_gwca_tx_pool_bytes: usize = 128;
const k_gwca_frame_bytes: usize = 64;

const k_gwca_desc_ptr_lo: u32 = 0x100;
const k_gwca_slot_bytes_over_max: u32 = 4096;
const k_gwca_out_bytes: usize = 256;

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

    fn setDsH(self: *@This(), v: u8) void {
        self.b1 = (self.b1 & 0xF0) | (v & 0x0F);
    }
};

const GwcaExtDesc = extern struct {
    base: GwcaBasicDesc = .{},
    info1_lo: u32 = 0,
    info1_hi: u32 = 0,
};

comptime {
    if (@sizeOf(GwcaBasicDesc) != 8) @compileError("GwcaBasicDesc must be 8 bytes");
    if (@sizeOf(GwcaExtDesc) != 16) @compileError("GwcaExtDesc must be 16 bytes");
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn makeValidState(
    linkfix: []GwcaBasicDesc,
    rx_chain: []GwcaBasicDesc,
    rx_pool: []u8,
    tx_chain: []GwcaExtDesc,
    tx_pool: []u8,
) hal.eth_gwca.DefaultState {
    var st = std.mem.zeroes(hal.eth_gwca.DefaultState);
    st.linkfix_table = @ptrCast(linkfix.ptr);
    st.linkfix_count = 8;
    st.rx_chain = @ptrCast(rx_chain.ptr);
    st.rx_depth = 4;
    st.rx_pool = rx_pool.ptr;
    st.rx_slot_bytes = k_gwca_slot_bytes_valid;
    st.rx_queue_index = 0;
    st.tx_chain = @ptrCast(tx_chain.ptr);
    st.tx_depth = 4;
    st.tx_pool = tx_pool.ptr;
    st.tx_slot_bytes = k_gwca_slot_bytes_valid;
    st.tx_queue_index = 1;
    st.mac_port = 0;
    return st;
}

test "default_send guards + rearm" {
    prep();
    var s_tx_chain: [2]GwcaExtDesc align(16) = @splat(.{});
    var s_tx_pool: [k_gwca_tx_pool_bytes]u8 = @splat(0);
    const s_frame: [k_gwca_frame_bytes]u8 = @splat(0);

    var st = std.mem.zeroes(hal.eth_gwca.DefaultState);
    st.tx_chain = @ptrCast(&s_tx_chain);
    st.tx_depth = 2;
    st.tx_pool = &s_tx_pool;
    st.tx_slot_bytes = k_gwca_slot_bytes_small;
    st.tx_queue_index = 0;
    st.mac_port = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_default_send(null, &s_frame, 64));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_default_send(&st, null, 64));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_send(&st, &s_frame, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_send(&st, &s_frame, 65));

    s_tx_chain[1].base.setDt(soc.ether.k_ra8_gwdcc_dt_lempty);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_default_send(&st, &s_frame, 64));
    try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_link, s_tx_chain[1].base.getDt());
    try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_fsingle, s_tx_chain[0].base.getDt());
}

test "default_send reload failure" {
    prep();
    var s_tx_chain: [2]GwcaExtDesc align(16) = @splat(.{});
    var s_tx_pool: [k_gwca_tx_pool_bytes]u8 = @splat(0);
    const s_frame: [k_gwca_frame_bytes]u8 = @splat(0);

    s_tx_chain[1].base.setDt(soc.ether.k_ra8_gwdcc_dt_link);
    var st = std.mem.zeroes(hal.eth_gwca.DefaultState);
    st.tx_chain = @ptrCast(&s_tx_chain);
    st.tx_depth = 2;
    st.tx_pool = &s_tx_pool;
    st.tx_slot_bytes = k_gwca_slot_bytes_small;
    st.tx_queue_index = k_gwca_queue_index_over_max;
    st.mac_port = 0;

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_send(&st, &s_frame, 64));
}

test "default_recv rearm disabled" {
    prep();
    var s_rx_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_out: [k_gwca_out_bytes]u8 = @splat(0);
    var got_len: u32 = 0;

    var st = std.mem.zeroes(hal.eth_gwca.DefaultState);
    st.rx_chain = @ptrCast(&s_rx_chain);
    st.rx_depth = 4;
    st.rx_pool = &s_rx_pool;
    st.rx_slot_bytes = k_gwca_slot_bytes_valid;
    st.rx_queue_index = 0;
    st.rx_head = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(st.rx_chain, 4, 128));

    s_rx_chain[3].setDt(soc.ether.k_ra8_gwdcc_dt_lempty);
    try std.testing.expectEqual(c.k_ra8_err_no_data, hal.eth_gwca.ra8_eth_gwca_default_recv(&st, &s_out, s_out.len, &got_len));
    try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_link, s_rx_chain[3].getDt());
    try std.testing.expectEqual(@as(u32, 0), st.rx_head);
}

test "rx_frame drain reject" {
    prep();
    var s_rx_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_out: [k_gwca_out_bytes]u8 = @splat(0);
    var got_len: u32 = 0;

    var st = std.mem.zeroes(hal.eth_gwca.DefaultState);
    st.rx_chain = @ptrCast(&s_rx_chain);
    st.rx_depth = 4;
    st.rx_pool = &s_rx_pool;
    st.rx_slot_bytes = k_gwca_slot_bytes_valid;
    st.rx_queue_index = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(st.rx_chain, 4, 128));
    s_rx_chain[0].setDt(soc.ether.k_ra8_gwdcc_dt_fsingle);
    s_rx_chain[0].ptr_h = 0;
    s_rx_chain[0].ptr_l = 0;
    s_rx_chain[0].ds_l = @truncate(k_gwca_slot_bytes_valid);
    s_rx_chain[0].setDsH(0);
    st.rx_head = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_recv(&st, &s_out, s_out.len, &got_len));

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(st.rx_chain, 4, 128));
    s_rx_chain[0].setDt(soc.ether.k_ra8_gwdcc_dt_fsingle);
    s_rx_chain[0].ptr_h = 0;
    s_rx_chain[0].ptr_l = k_gwca_desc_ptr_lo;
    s_rx_chain[0].ds_l = k_gwca_desc_size_lo;
    s_rx_chain[0].setDsH(k_gwca_desc_size_hi);
    st.rx_head = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_recv(&st, &s_out, 1, &got_len));
}

test "default_open propagates RX ring input failures" {
    var s_linkfix: [8]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_tx_chain: [4]GwcaExtDesc align(16) = @splat(.{});
    var s_tx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);

    prep();
    var st = makeValidState(&s_linkfix, &s_rx_chain, &s_rx_pool, &s_tx_chain, &s_tx_pool);
    st.rx_depth = 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_open(&st));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_2, hal.eth_gwca.g_ra8_eth_gwca_pre_step);
    try std.testing.expectEqual(hal.eth_gwca.step_fail_1, hal.eth_gwca.g_ra8_eth_gwca_open_step);

    prep();
    st = makeValidState(&s_linkfix, &s_rx_chain, &s_rx_pool, &s_tx_chain, &s_tx_pool);
    st.rx_pool = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth_gwca.ra8_eth_gwca_default_open(&st));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_2, hal.eth_gwca.g_ra8_eth_gwca_pre_step);
    try std.testing.expectEqual(hal.eth_gwca.step_fail_1, hal.eth_gwca.g_ra8_eth_gwca_open_step);
}

test "default_open bad tx_depth" {
    prep();
    var s_linkfix: [8]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_tx_chain: [2]GwcaExtDesc align(16) = @splat(.{});
    var s_tx_pool: [k_gwca_tx_pool_bytes]u8 = @splat(0);

    var st = makeValidState(&s_linkfix, &s_rx_chain, &s_rx_pool, &s_tx_chain, &s_tx_pool);
    st.tx_depth = 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_open(&st));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_2, hal.eth_gwca.g_ra8_eth_gwca_pre_step);
    try std.testing.expectEqual(hal.eth_gwca.step_fail_1, hal.eth_gwca.g_ra8_eth_gwca_open_step);
}

test "default_open bad tx_slot_bytes" {
    prep();
    var s_linkfix: [8]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_tx_chain: [4]GwcaExtDesc align(16) = @splat(.{});
    var s_tx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);

    var st = makeValidState(&s_linkfix, &s_rx_chain, &s_rx_pool, &s_tx_chain, &s_tx_pool);
    st.tx_slot_bytes = k_gwca_slot_bytes_over_max;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_open(&st));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_2, hal.eth_gwca.g_ra8_eth_gwca_pre_step);
    try std.testing.expectEqual(hal.eth_gwca.step_fail_1, hal.eth_gwca.g_ra8_eth_gwca_open_step);
}

test "default_open bad linkfix_count" {
    prep();
    var s_linkfix: [8]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_tx_chain: [4]GwcaExtDesc align(16) = @splat(.{});
    var s_tx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);

    var st = makeValidState(&s_linkfix, &s_rx_chain, &s_rx_pool, &s_tx_chain, &s_tx_pool);
    st.linkfix_count = k_gwca_linkfix_over_max;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_open(&st));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_3, hal.eth_gwca.g_ra8_eth_gwca_pre_step);
    try std.testing.expectEqual(hal.eth_gwca.step_fail_1, hal.eth_gwca.g_ra8_eth_gwca_open_step);
}

test "default_open bad rx_queue_index" {
    prep();
    var s_linkfix: [8]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_tx_chain: [4]GwcaExtDesc align(16) = @splat(.{});
    var s_tx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);

    var st = makeValidState(&s_linkfix, &s_rx_chain, &s_rx_pool, &s_tx_chain, &s_tx_pool);
    st.rx_queue_index = k_gwca_queue_index_over_max;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_default_open(&st));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_2, hal.eth_gwca.g_ra8_eth_gwca_open_step);
}

test "default_open happy path" {
    prep();
    var s_linkfix: [8]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_tx_chain: [4]GwcaExtDesc align(16) = @splat(.{});
    var s_tx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);

    var st = makeValidState(&s_linkfix, &s_rx_chain, &s_rx_pool, &s_tx_chain, &s_tx_pool);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_default_open(&st));
    try std.testing.expectEqual(hal.eth_gwca.step_ok_3, hal.eth_gwca.g_ra8_eth_gwca_open_step);
    try std.testing.expectEqual(@as(u32, 0), st.rx_head);
    try std.testing.expectEqual(@as(u32, 0), st.tx_tail);
}

test "default_open init saturation" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    for (0..k_gwca_drain_attempts) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init());
    }

    var s_linkfix: [8]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_rx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);
    var s_tx_chain: [4]GwcaExtDesc align(16) = @splat(.{});
    var s_tx_pool: [3 * k_gwca_slot_bytes_valid]u8 = @splat(0);

    var st = makeValidState(&s_linkfix, &s_rx_chain, &s_rx_pool, &s_tx_chain, &s_tx_pool);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.eth_gwca.ra8_eth_gwca_default_open(&st));
    try std.testing.expectEqual(hal.eth_gwca.step_fail_1, hal.eth_gwca.g_ra8_eth_gwca_pre_step);
    try std.testing.expectEqual(hal.eth_gwca.step_fail_1, hal.eth_gwca.g_ra8_eth_gwca_open_step);
}
