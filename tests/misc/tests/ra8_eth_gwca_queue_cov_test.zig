// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_eth_gwca_queue_cov.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_gwca_frame_fill_len: usize = 64;
const k_gwca_frame_seed: u8 = 0xA5;
const k_gwca_frame_bytes: usize = 64;
const k_sram_tx_pool_addr: usize = 0x22080000;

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

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "compose stop_on_last -> SL" {
    internalPrep();
    var s_table: [4]GwcaBasicDesc align(16) = @splat(.{});
    var s_chain: [2]GwcaBasicDesc align(16) = @splat(.{});
    const tbl: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_table);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_install_linkfix(tbl, 4));

    const cfg: hal.eth_gwca.QueueCfg = .{
        .priority = 3,
        .is_tx = true,
        .stop_on_last = true,
        .extended = false,
        .chain_head = &s_chain,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_configure_queue(tbl, 0, &cfg));

    const gwdcc0 = soc.ether.ra8_gwca_gwdcc(0).?.*;
    try std.testing.expectEqual(@as(u32, soc.ether.k_ra8_gwdcc_sl), gwdcc0 & @as(u32, soc.ether.k_ra8_gwdcc_sl));
    try std.testing.expectEqual(@as(u32, soc.ether.k_ra8_gwdcc_dqt), gwdcc0 & @as(u32, soc.ether.k_ra8_gwdcc_dqt));
    try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_linkfix, s_table[0].getDt());
}

test "decode_ptr null guard" {
    internalPrep();
    try std.testing.expect(hal.eth_gwca.priv_ra8_eth_gwca_decode_ptr(null) == null);
}

test "tx_frame happy path" {
    internalPrep();
    var s_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_chain);
    const pool: [*]u8 = @ptrFromInt(k_sram_tx_pool_addr);
    var s_frame: [k_gwca_frame_bytes]u8 = undefined;
    var tail: u32 = 0;

    for (0..k_gwca_frame_fill_len) |i| {
        s_frame[i] = k_gwca_frame_seed ^ @as(u8, @truncate(i));
    }

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 128));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 4, 128, pool));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_tx_frame(ch, 4, &tail, &s_frame, 64, 128));

    try std.testing.expectEqualSlices(u8, s_frame[0..k_gwca_frame_fill_len], pool[0..k_gwca_frame_fill_len]);
    try std.testing.expectEqual(@as(u32, 64), s_chain[0].getDs());
    try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_fsingle, s_chain[0].getDt());
    try std.testing.expectEqual(@as(u32, 1), tail);
}

test "tx_frame queue full" {
    internalPrep();
    var s_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_chain);
    const pool: [*]u8 = @ptrFromInt(k_sram_tx_pool_addr);
    const s_frame: [k_gwca_frame_bytes]u8 = @splat(0);
    var tail: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 128));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 4, 128, pool));

    s_chain[0].setDt(soc.ether.k_ra8_gwdcc_dt_fsingle);
    s_chain[1].setDt(soc.ether.k_ra8_gwdcc_dt_fsingle);
    s_chain[2].setDt(soc.ether.k_ra8_gwdcc_dt_fsingle);

    try std.testing.expectEqual(c.k_ra8_err_no_data, hal.eth_gwca.ra8_eth_gwca_tx_frame(ch, 4, &tail, &s_frame, 64, 128));
}

test "tx_frame unbacked slot" {
    internalPrep();
    var s_chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&s_chain);
    const s_frame: [k_gwca_frame_bytes]u8 = @splat(0);
    var tail: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 128));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_tx_frame(ch, 4, &tail, &s_frame, 64, 128));
}
