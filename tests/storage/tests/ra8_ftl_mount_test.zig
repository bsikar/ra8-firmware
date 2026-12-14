//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the FTL mount lifecycle.

const std = @import("std");
const c = @import("c");
const ra8_io = @import("ra8_io");

const k_mount_total: u32 = 12;
const k_mount_tail: u32 = 1;
const k_mount_phys: u32 = 11;
const k_mount_logical: u32 = 5;
const k_mount_block: u32 = 512;
const k_mount_erase_byte: u8 = 0xFF;
const k_mount_pattern: u32 = 17;
const k_mount_lbn_mul: u32 = 5;
const k_mount_tag: u32 = 40;

const MountFake = struct {
    store: [k_mount_total * k_mount_block]u8 = @splat(k_mount_erase_byte),
    block_count: u32 = 0,
};

const MountStorage = struct {
    ckbuf: [k_mount_tail * k_mount_block]u8 = @splat(0),
    map: [k_mount_logical]u16 = @splat(0),
    pb: [k_mount_phys]c.ra8_ftl_pblock_t = undefined,
    scratch: [k_mount_block]u8 = @splat(0),
};

var s_sto: MountStorage = .{};

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn mountRead(ctx: ?*anyopaque, lba: u32, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const st: *MountFake = @ptrCast(@alignCast(ctx));
    if (lba + count > st.block_count) {
        return c.k_ra8_err_out_of_range;
    }
    const start: usize = @as(usize, lba) * k_mount_block;
    const n: usize = @as(usize, count) * k_mount_block;
    @memcpy(buf[0..n], st.store[start .. start + n]);
    return c.k_ra8_ok;
}

fn mountWrite(ctx: ?*anyopaque, lba: u32, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const st: *MountFake = @ptrCast(@alignCast(ctx));
    if (lba + count > st.block_count) {
        return c.k_ra8_err_out_of_range;
    }
    const base_off: usize = @as(usize, lba) * k_mount_block;
    const n: usize = @as(usize, count) * k_mount_block;
    for (0..n) |i| {
        if (st.store[base_off + i] != k_mount_erase_byte) {
            return c.k_ra8_err_invalid_state;
        }
    }
    @memcpy(st.store[base_off .. base_off + n], buf[0..n]);
    return c.k_ra8_ok;
}

fn mountErase(ctx: ?*anyopaque, lba: u32, count: u32) callconv(.c) c.ra8_err_t {
    const st: *MountFake = @ptrCast(@alignCast(ctx));
    if (lba + count > st.block_count) {
        return c.k_ra8_err_out_of_range;
    }
    const base_off: usize = @as(usize, lba) * k_mount_block;
    const n: usize = @as(usize, count) * k_mount_block;
    @memset(st.store[base_off .. base_off + n], k_mount_erase_byte);
    return c.k_ra8_ok;
}

fn mountGetCaps(ctx: ?*const anyopaque, out: [*c]c.ra8_io_blockdev_caps_t) callconv(.c) c.ra8_err_t {
    const st: *const MountFake = @ptrCast(@alignCast(ctx));
    out.*.block_count = st.block_count;
    out.*.erase_unit_blocks = 1;
    out.*.program_size_bytes = k_mount_block;
    out.*.logical_block_bytes = @intCast(k_mount_block);
    out.*.erase_value = k_mount_erase_byte;
    out.*.must_erase_before_write = true;
    out.*.read_only = false;
    return c.k_ra8_ok;
}

const k_mount_iface: ra8_io.blockdev.Iface = .{
    .read = @ptrCast(&mountRead),
    .write = @ptrCast(&mountWrite),
    .erase = @ptrCast(&mountErase),
    .get_caps = @ptrCast(&mountGetCaps),
    .sync = null,
};

fn mountBind(bd: *c.ra8_io_blockdev_t, st: *MountFake, blocks: u32) void {
    @memset(&st.store, k_mount_erase_byte);
    st.block_count = blocks;
    bd.iface = @ptrCast(&k_mount_iface);
    bd.ctx = st;
}

fn mountCfg(cfg: *c.ra8_ftl_cfg_t, raw: *const c.ra8_io_blockdev_t, sto: *MountStorage) void {
    cfg.raw = raw;
    cfg.map = &sto.map;
    cfg.pblocks = &sto.pb;
    cfg.scratch = &sto.scratch;
    cfg.checkpoint = &sto.ckbuf;
    cfg.checkpoint_bytes = sto.ckbuf.len;
    cfg.logical_blocks = k_mount_logical;
    cfg.reserved_tail_blocks = k_mount_tail;
}

fn mountPattern(blk: []u8, lbn: u32) void {
    for (0..k_mount_block) |i| {
        const val: u32 = (@as(u32, @intCast(i)) * k_mount_pattern) + (lbn * k_mount_lbn_mul) + k_mount_tag;
        blk[i] = @truncate(val);
    }
}

fn mountFill(bd: *c.ra8_io_blockdev_t) !void {
    var blk: [k_mount_block]u8 = @splat(0);
    for (0..k_mount_logical) |lbn_usize| {
        const lbn: u32 = @intCast(lbn_usize);
        mountPattern(&blk, lbn);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(bd, lbn, 1, &blk));
    }
}

fn mountExpectFill(bd: *c.ra8_io_blockdev_t) !void {
    var want: [k_mount_block]u8 = @splat(0);
    var got: [k_mount_block]u8 = @splat(0);
    for (0..k_mount_logical) |lbn_usize| {
        const lbn: u32 = @intCast(lbn_usize);
        mountPattern(&want, lbn);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(bd, lbn, 1, &got));
        try std.testing.expectEqualSlices(u8, &want, &got);
    }
}

test "ftl mount cold-start derives its own span" {
    c.ra8_log_set_byte_sink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: c.ra8_io_blockdev_t = .{};
    mountBind(&fake, &fake_st, k_mount_total);

    s_sto = .{};
    @memset(std.mem.asBytes(&s_sto.pb), 0);
    var cfg: c.ra8_ftl_cfg_t = .{};
    mountCfg(&cfg, &fake, &s_sto);

    var ftl: c.ra8_ftl_t = .{};
    var state: c.ra8_ftl_mount_state_t = c.k_ra8_ftl_mount_resumed;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_mount(&ftl, &cfg, &state));
    try std.testing.expectEqual(c.k_ra8_ftl_mount_cold, state);

    var bd: c.ra8_io_blockdev_t = .{};
    var caps: c.ra8_io_blockdev_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_as_blockdev(&ftl, &bd));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(k_mount_logical, caps.block_count);

    try mountFill(&bd);
    for (0..k_mount_logical) |lbn_usize| {
        var phys: u16 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_phys_of(&ftl, @intCast(lbn_usize), &phys));
        try std.testing.expect(phys < k_mount_phys);
    }

    const tail_base: usize = @as(usize, k_mount_phys) * k_mount_block;
    for (0..k_mount_block) |i| {
        try std.testing.expectEqual(k_mount_erase_byte, fake_st.store[tail_base + i]);
    }
}

test "ftl mount/unmount power-cycle round trip" {
    c.ra8_log_set_byte_sink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: c.ra8_io_blockdev_t = .{};
    mountBind(&fake, &fake_st, k_mount_total);

    s_sto = .{};
    @memset(std.mem.asBytes(&s_sto.pb), 0);
    var cfg: c.ra8_ftl_cfg_t = .{};
    mountCfg(&cfg, &fake, &s_sto);

    var ftl: c.ra8_ftl_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_mount(&ftl, &cfg, null));
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_as_blockdev(&ftl, &bd));
    try mountFill(&bd);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_unmount(&ftl));

    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ftl_as_blockdev(&ftl, &bd));

    ftl = .{};
    s_sto = .{};
    @memset(std.mem.asBytes(&s_sto.pb), 0);
    var state: c.ra8_ftl_mount_state_t = c.k_ra8_ftl_mount_cold;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_mount(&ftl, &cfg, &state));
    try std.testing.expectEqual(c.k_ra8_ftl_mount_resumed, state);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_as_blockdev(&ftl, &bd));
    try mountExpectFill(&bd);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_sync(&ftl));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_sync(&ftl));
    try mountExpectFill(&bd);
}

test "ftl mount refuses a tail it cannot load" {
    c.ra8_log_set_byte_sink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: c.ra8_io_blockdev_t = .{};
    mountBind(&fake, &fake_st, k_mount_total);

    s_sto = .{};
    @memset(std.mem.asBytes(&s_sto.pb), 0);
    var cfg: c.ra8_ftl_cfg_t = .{};
    mountCfg(&cfg, &fake, &s_sto);

    var ftl: c.ra8_ftl_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_mount(&ftl, &cfg, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ftl_sync(&ftl));

    const tail_base: usize = @as(usize, k_mount_phys) * k_mount_block;
    fake_st.store[tail_base + 1] ^= 0xA5;

    var again: c.ra8_ftl_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expect(c.ra8_ftl_mount(&again, &cfg, null) != c.k_ra8_ok);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ftl_as_blockdev(&again, &bd));
}

test "ftl mount configuration guards" {
    c.ra8_log_set_byte_sink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: c.ra8_io_blockdev_t = .{};
    mountBind(&fake, &fake_st, k_mount_total);

    s_sto = .{};
    @memset(std.mem.asBytes(&s_sto.pb), 0);
    var cfg: c.ra8_ftl_cfg_t = .{};
    mountCfg(&cfg, &fake, &s_sto);

    var ftl: c.ra8_ftl_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ftl_mount(null, &cfg, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ftl_mount(&ftl, null, null));

    var bad = cfg;
    bad.raw = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.checkpoint = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.logical_blocks = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.reserved_tail_blocks = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.checkpoint_bytes = k_mount_block - 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.logical_blocks = k_mount_phys;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.reserved_tail_blocks = k_mount_total;
    bad.checkpoint_bytes = k_mount_total * k_mount_block;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ftl_mount(&ftl, &bad, null));
}

test "ftl sync refuses an unmounted handle" {
    c.ra8_log_set_byte_sink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: c.ra8_io_blockdev_t = .{};
    mountBind(&fake, &fake_st, k_mount_total);

    s_sto = .{};
    @memset(std.mem.asBytes(&s_sto.pb), 0);

    var init_only: c.ra8_ftl_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ftl_init(&init_only, &fake, &s_sto.map, k_mount_logical, &s_sto.pb, k_mount_phys, &s_sto.scratch),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_ftl_sync(&init_only));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_ftl_unmount(&init_only));

    var unbound: c.ra8_ftl_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ftl_sync(&unbound));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ftl_sync(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ftl_unmount(null));
}
