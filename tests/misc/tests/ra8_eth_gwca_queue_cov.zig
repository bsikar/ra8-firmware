// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_eth_gwca_queue_cov`.

const std = @import("std");
const c = @import("misc_eth_api");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const gwca_frame_fill_len: usize = 64;
const gwca_frame_seed: u8 = 0xA5;
const gwca_frame_bytes: usize = 64;
const sram_tx_pool_addr: usize = 0x22080000;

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

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "compose stop_on_last -> SL" {
    prep();
    var table: [4]GwcaBasicDesc align(16) = @splat(.{});
    var chain: [2]GwcaBasicDesc align(16) = @splat(.{});
    const tbl: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&table);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_install_linkfix(tbl, 4));

    const cfg: hal.eth_gwca.QueueCfg = .{
        .priority = 3,
        .is_tx = true,
        .stop_on_last = true,
        .extended = false,
        .chain_head = &chain,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_configure_queue(tbl, 0, &cfg));

    const gwdcc0 = soc.ether.ra8_gwca_gwdcc(0).?.*;
    try std.testing.expectEqual(@as(u32, soc.ether.k_ra8_gwdcc_sl), gwdcc0 & @as(u32, soc.ether.k_ra8_gwdcc_sl));
    try std.testing.expectEqual(@as(u32, soc.ether.k_ra8_gwdcc_dqt), gwdcc0 & @as(u32, soc.ether.k_ra8_gwdcc_dqt));
    try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_linkfix, table[0].getDt());
}

test "decode_ptr null guard" {
    prep();
    try std.testing.expect(hal.eth_gwca.priv_ra8_eth_gwca_decode_ptr(null) == null);
}

test "tx_frame happy path" {
    prep();
    var chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&chain);
    const pool: [*]u8 = @ptrFromInt(sram_tx_pool_addr);
    var frame: [gwca_frame_bytes]u8 = undefined;
    var tail: u32 = 0;

    for (0..gwca_frame_fill_len) |i| {
        frame[i] = gwca_frame_seed ^ @as(u8, @truncate(i));
    }

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 128));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 4, 128, pool));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_tx_frame(ch, 4, &tail, &frame, 64, 128));

    try std.testing.expectEqualSlices(u8, frame[0..gwca_frame_fill_len], pool[0..gwca_frame_fill_len]);
    try std.testing.expectEqual(@as(u32, 64), chain[0].getDs());
    try std.testing.expectEqual(soc.ether.k_ra8_gwdcc_dt_fsingle, chain[0].getDt());
    try std.testing.expectEqual(@as(u32, 1), tail);
}

test "tx_frame queue full" {
    prep();
    var chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&chain);
    const pool: [*]u8 = @ptrFromInt(sram_tx_pool_addr);
    const frame: [gwca_frame_bytes]u8 = @splat(0);
    var tail: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 128));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_attach_buffers(ch, 4, 128, pool));

    chain[0].setDt(soc.ether.k_ra8_gwdcc_dt_fsingle);
    chain[1].setDt(soc.ether.k_ra8_gwdcc_dt_fsingle);
    chain[2].setDt(soc.ether.k_ra8_gwdcc_dt_fsingle);

    try std.testing.expectEqual(c.k_ra8_err_no_data, hal.eth_gwca.ra8_eth_gwca_tx_frame(ch, 4, &tail, &frame, 64, 128));
}

test "tx_frame unbacked slot" {
    prep();
    var chain: [4]GwcaBasicDesc align(16) = @splat(.{});
    const ch: ?*soc.ether.ra8_gwca_basic_descriptor_t = @ptrCast(&chain);
    const frame: [gwca_frame_bytes]u8 = @splat(0);
    var tail: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth_gwca.ra8_eth_gwca_init_ring(ch, 4, 128));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth_gwca.ra8_eth_gwca_tx_frame(ch, 4, &tail, &frame, 64, 128));
}
