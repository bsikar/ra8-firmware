//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure logic, constants, and layout structs for the RA8D2 Ethernet Switch
//! Module (ESWM) NIC facade (RA8FW-1528).

pub const eswm_base: usize = 0x403C_8000;
pub const mstp_eswm: u16 = (2 << 8) | 30;

pub const num_tx_desc: u16 = 8;
pub const num_rx_desc: u16 = 8;
pub const buf_size: u16 = 1536;
pub const mac_len: usize = 6;
pub const min_frame: u32 = 60;
pub const max_frame: u32 = 1514;

pub const linkfix_count: u32 = 4;
pub const def_rx_q_idx: u32 = 0;
pub const def_tx_q_idx: u32 = 1;
pub const rx_ring_depth: u32 = num_rx_desc + 1;
pub const tx_ring_depth: u32 = num_tx_desc + 1;
/// Cortex-M85 L1 D-cache line size (bytes); all GWCA DMA rings and pools are
/// aligned and padded to multiples of this width to prevent false sharing.
pub const dcache_line_bytes: usize = 32;

pub const host_rx_pool_addr: usize = 0x2210_0000;
pub const host_tx_pool_addr: usize = 0x2218_0000;

pub const fwpbfc_mask: u8 = 0x7F;
pub const etha_op_settle_ms: u32 = 1;

pub const etha_opc_disable: u8 = 1;
pub const etha_opc_config: u8 = 2;
pub const etha_opc_operation: u8 = 3;
pub const gwmc_opc_disable: u32 = 1;

pub const gwdcc_dt_fsingle: u8 = 8;

pub const step_ok_1: u32 = 1;
pub const step_ok_2: u32 = 2;
pub const step_ok_3: u32 = 3;
pub const step_ok_4: u32 = 4;
pub const step_fail_1: u32 = 0x11;
pub const step_fail_3: u32 = 0x13;
pub const step_fail_4: u32 = 0x14;

pub const k_ra8_ok: u16 = 0;
pub const k_ra8_err_invalid_arg: u16 = 0x103;

/// Mirrors `r_eswm_regs_t`.
pub const EswmRegs = extern struct {
    ESWM_CTRL: u32,
    ESWM_STS: u32,
    ESWM_IE: u32,
    ESWM_ICLR: u32,
};

/// Mirrors `ra8_eth_cfg_t`.
pub const Cfg = extern struct {
    mac_address: [6]u8 = @splat(0),
    channel: u8 = 0,
    num_tx_descriptors: u16 = 0,
    num_rx_descriptors: u16 = 0,
    buffer_size: u16 = 0,
};

/// Mirrors `ra8_eth_link_t`.
pub const Link = extern struct {
    link_up: u8 = 0,
    speed_mbps: u16 = 0,
    full_duplex: u8 = 0,
    bmsr: u16 = 0,
};

/// Mirrors `ra8_eth_stats_t`.
pub const Stats = extern struct {
    tx_ok: u32 = 0,
    rx_ok: u32 = 0,
    tx_err: u32 = 0,
    rx_err: u32 = 0,
};

/// Mirrors `ra8_eth_state_t`.
pub const State = extern struct {
    opened: u8 = 0,
    cfg: Cfg = .{},
    stats: Stats = .{},
};

/// Mirrors `ra8_gwca_basic_descriptor_t` (8 bytes).
pub const BasicDesc = extern struct {
    ds_l: u8 = 0,
    ds_h_info0: u8 = 0,
    err_die_dt: u8 = 0,
    ptr_h: u8 = 0,
    ptr_l: u32 = 0,
};

/// Mirrors `ra8_gwca_ext_descriptor_t` (16 bytes).
pub const ExtDesc = extern struct {
    ds_l: u8 = 0,
    ds_h_info0: u8 = 0,
    err_die_dt: u8 = 0,
    ptr_h: u8 = 0,
    ptr_l: u32 = 0,
    info1_lo: u32 = 0,
    info1_hi: u32 = 0,
};

/// Mirrors `ra8_eth_gwca_default_state_t`.
pub const GwcaDefaultState = extern struct {
    linkfix_table: ?[*]BasicDesc = null,
    linkfix_count: u32 = 0,
    rx_chain: ?[*]BasicDesc = null,
    rx_depth: u32 = 0,
    rx_pool: ?[*]u8 = null,
    rx_slot_bytes: u32 = 0,
    rx_queue_index: u32 = 0,
    rx_head: u32 = 0,
    tx_chain: ?[*]ExtDesc = null,
    tx_depth: u32 = 0,
    tx_pool: ?[*]u8 = null,
    tx_slot_bytes: u32 = 0,
    tx_queue_index: u32 = 0,
    tx_tail: u32 = 0,
    mac_port: u8 = 0,
};

comptime {
    if (@sizeOf(Cfg) != 14 or @offsetOf(Cfg, "num_tx_descriptors") != 8 or @offsetOf(Cfg, "buffer_size") != 12) {
        @compileError("ra8_eth_cfg_t layout");
    }
    if (@sizeOf(State) != 32 or @offsetOf(State, "cfg") != 2 or @offsetOf(State, "stats") != 16) {
        @compileError("ra8_eth_state_t layout");
    }
    if (@sizeOf(BasicDesc) != 8 or @sizeOf(ExtDesc) != 16) {
        @compileError("GWCA descriptor size");
    }
    if ((buf_size % dcache_line_bytes) != 0) {
        @compileError("GWCA buffer slot must be a multiple of D-cache line size");
    }
}

/// Cache-line-isolated LINKFIX table storage (32 bytes, 32-byte aligned).
pub const LinkfixStorage = extern struct {
    items: [linkfix_count]BasicDesc align(dcache_line_bytes) = @splat(.{}),
};

/// Cache-line-isolated RX descriptor ring storage (72 + 24 = 96 bytes, 32-byte aligned).
pub const RxChainStorage = extern struct {
    items: [rx_ring_depth]BasicDesc align(dcache_line_bytes) = @splat(.{}),
    _pad: [dcache_line_bytes - ((rx_ring_depth * @sizeOf(BasicDesc)) % dcache_line_bytes)]u8 = @splat(0),
};

/// Cache-line-isolated TX extended descriptor ring storage (144 + 16 = 160 bytes, 32-byte aligned).
pub const TxChainStorage = extern struct {
    items: [tx_ring_depth]ExtDesc align(dcache_line_bytes) = @splat(.{}),
    _pad: [dcache_line_bytes - ((tx_ring_depth * @sizeOf(ExtDesc)) % dcache_line_bytes)]u8 = @splat(0),
};

comptime {
    if (@alignOf(LinkfixStorage) != dcache_line_bytes or (@sizeOf(LinkfixStorage) % dcache_line_bytes) != 0) {
        @compileError("LinkfixStorage must be cache-line aligned and padded");
    }
    if (@alignOf(RxChainStorage) != dcache_line_bytes or (@sizeOf(RxChainStorage) % dcache_line_bytes) != 0) {
        @compileError("RxChainStorage must be cache-line aligned and padded");
    }
    if (@alignOf(TxChainStorage) != dcache_line_bytes or (@sizeOf(TxChainStorage) % dcache_line_bytes) != 0) {
        @compileError("TxChainStorage must be cache-line aligned and padded");
    }
}

pub fn channelToPort(channel: u8) u8 {
    return if (channel == 0) 0 else 1;
}

pub fn resolveSizes(cfg: *const Cfg) ?struct { tx: u16, rx: u16, bs: u16 } {
    const tx = if (cfg.num_tx_descriptors == 0) num_tx_desc else cfg.num_tx_descriptors;
    const rx = if (cfg.num_rx_descriptors == 0) num_rx_desc else cfg.num_rx_descriptors;
    const bs = if (cfg.buffer_size == 0) buf_size else cfg.buffer_size;
    if (tx > num_tx_desc or rx > num_rx_desc) return null;
    if (bs < min_frame or bs > buf_size) return null;
    return .{ .tx = tx, .rx = rx, .bs = bs };
}

pub fn statInc(counter: *u32) void {
    if (counter.* != 0xFFFF_FFFF) counter.* += 1;
}

pub fn testRxSlot(rx_head: u32, rx_depth: u32) u32 {
    const data_slots = rx_depth - 1;
    return rx_head % data_slots;
}

pub fn stampBasicDescFsingle(desc: *BasicDesc, copy_len: u32) void {
    desc.ds_l = @truncate(copy_len & 0xFF);
    desc.ds_h_info0 = (desc.ds_h_info0 & 0xF0) | @as(u8, @truncate((copy_len >> 8) & 0x0F));
    desc.err_die_dt = (desc.err_die_dt & 0x0F) | (gwdcc_dt_fsingle << 4);
}

const std = @import("std");
const eth = @This();

test "channelToPort and statInc" {
    try std.testing.expectEqual(@as(u8, 0), eth.channelToPort(0));
    try std.testing.expectEqual(@as(u8, 1), eth.channelToPort(1));

    var c: u32 = 41;
    eth.statInc(&c);
    try std.testing.expectEqual(@as(u32, 42), c);
    c = 0xFFFF_FFFF;
    eth.statInc(&c);
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), c);
}

test "resolveSizes defaults and validation" {
    const def = eth.resolveSizes(&.{}) orelse return error.ExpectedValid;
    try std.testing.expectEqual(eth.num_tx_desc, def.tx);
    try std.testing.expectEqual(eth.num_rx_desc, def.rx);
    try std.testing.expectEqual(eth.buf_size, def.bs);

    try std.testing.expectEqual(null, eth.resolveSizes(&.{ .num_tx_descriptors = 9 }));
    try std.testing.expectEqual(null, eth.resolveSizes(&.{ .num_rx_descriptors = 9 }));
    try std.testing.expectEqual(null, eth.resolveSizes(&.{ .buffer_size = 32 }));
    try std.testing.expectEqual(null, eth.resolveSizes(&.{ .buffer_size = 2000 }));
}

test "rx slot and basic descriptor stamp" {
    try std.testing.expectEqual(@as(u32, 3), eth.testRxSlot(11, 9));
    var d: eth.BasicDesc = .{ .ds_h_info0 = 0xA0, .err_die_dt = 0x05 };
    eth.stampBasicDescFsingle(&d, 0x5AA);
    try std.testing.expectEqual(@as(u8, 0xAA), d.ds_l);
    try std.testing.expectEqual(@as(u8, 0xA5), d.ds_h_info0);
    try std.testing.expectEqual(@as(u8, 0x85), d.err_die_dt);
}

test "DMA descriptor ring storage is 32-byte cache-line aligned and padded" {
    try std.testing.expectEqual(@as(usize, 32), @alignOf(eth.LinkfixStorage));
    try std.testing.expectEqual(@as(usize, 32), @sizeOf(eth.LinkfixStorage));
    try std.testing.expectEqual(@as(usize, 32), @alignOf(eth.RxChainStorage));
    try std.testing.expectEqual(@as(usize, 96), @sizeOf(eth.RxChainStorage));
    try std.testing.expectEqual(@as(usize, 32), @alignOf(eth.TxChainStorage));
    try std.testing.expectEqual(@as(usize, 160), @sizeOf(eth.TxChainStorage));
    try std.testing.expectEqual(@as(usize, 0), eth.buf_size % eth.dcache_line_bytes);
}
