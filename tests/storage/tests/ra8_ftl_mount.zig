//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the FTL mount lifecycle.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_ftl = @import("fw_ftl");
const ra8_io = @import("ra8_io");

const mount_total: u32 = 12;
const mount_tail: u32 = 1;
const mount_phys: u32 = 11;
const mount_logical: u32 = 5;
const mount_block: u32 = 512;
const mount_erase_byte: u8 = 0xFF;
const mount_pattern: u32 = 17;
const mount_lbn_mul: u32 = 5;
const mount_tag: u32 = 40;

const MountFake = struct {
    store: [mount_total * mount_block]u8 = @splat(mount_erase_byte),
    block_count: u32 = 0,
};

const MountStorage = struct {
    ckbuf: [mount_tail * mount_block]u8 = @splat(0),
    map: [mount_logical]u16 = @splat(0),
    pb: [mount_phys]fw_ftl.core.Pblock = undefined,
    scratch: [mount_block]u8 = @splat(0),
};

var state_sto: MountStorage = .{};

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn mountRead(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) fw_core.err.Err {
    const st: *MountFake = @ptrCast(@alignCast(ctx));
    if (lba + count > st.block_count) {
        return fw_core.err.out_of_range;
    }
    const start: usize = @as(usize, lba) * mount_block;
    const n: usize = @as(usize, count) * mount_block;
    @memcpy(buf.?[0..n], st.store[start .. start + n]);
    return fw_core.err.ok;
}

fn mountWrite(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) fw_core.err.Err {
    const st: *MountFake = @ptrCast(@alignCast(ctx));
    if (lba + count > st.block_count) {
        return fw_core.err.out_of_range;
    }
    const base_off: usize = @as(usize, lba) * mount_block;
    const n: usize = @as(usize, count) * mount_block;
    for (0..n) |i| {
        if (st.store[base_off + i] != mount_erase_byte) {
            return fw_core.err.invalid_state;
        }
    }
    @memcpy(st.store[base_off .. base_off + n], buf.?[0..n]);
    return fw_core.err.ok;
}

fn mountErase(ctx: ?*anyopaque, lba: u32, count: u32) callconv(.c) fw_core.err.Err {
    const st: *MountFake = @ptrCast(@alignCast(ctx));
    if (lba + count > st.block_count) {
        return fw_core.err.out_of_range;
    }
    const base_off: usize = @as(usize, lba) * mount_block;
    const n: usize = @as(usize, count) * mount_block;
    @memset(st.store[base_off .. base_off + n], mount_erase_byte);
    return fw_core.err.ok;
}

fn mountGetCaps(ctx: ?*const anyopaque, out: ?*ra8_io.blockdev.Caps) callconv(.c) fw_core.err.Err {
    const st: *const MountFake = @ptrCast(@alignCast(ctx));
    out.?.*.block_count = st.block_count;
    out.?.*.erase_unit_blocks = 1;
    out.?.*.program_size_bytes = mount_block;
    out.?.*.logical_block_bytes = @intCast(mount_block);
    out.?.*.erase_value = mount_erase_byte;
    out.?.*.must_erase_before_write = true;
    out.?.*.read_only = false;
    return fw_core.err.ok;
}

const mount_iface: ra8_io.blockdev.Iface = .{
    .read = @ptrCast(&mountRead),
    .write = @ptrCast(&mountWrite),
    .erase = @ptrCast(&mountErase),
    .get_caps = @ptrCast(&mountGetCaps),
    .sync = null,
};

fn mountBind(bd: *ra8_io.blockdev.Device, st: *MountFake, blocks: u32) void {
    @memset(&st.store, mount_erase_byte);
    st.block_count = blocks;
    bd.iface = @ptrCast(&mount_iface);
    bd.ctx = st;
}

fn mountCfg(cfg: *fw_ftl.Cfg, raw: *const ra8_io.blockdev.Device, sto: *MountStorage) void {
    cfg.raw = @ptrCast(raw);
    cfg.map = &sto.map;
    cfg.pblocks = &sto.pb;
    cfg.scratch = &sto.scratch;
    cfg.checkpoint = &sto.ckbuf;
    cfg.checkpoint_bytes = sto.ckbuf.len;
    cfg.logical_blocks = mount_logical;
    cfg.reserved_tail_blocks = mount_tail;
}

fn mountPattern(blk: []u8, lbn: u32) void {
    for (0..mount_block) |i| {
        const val: u32 = (@as(u32, @intCast(i)) * mount_pattern) + (lbn * mount_lbn_mul) + mount_tag;
        blk[i] = @truncate(val);
    }
}

fn mountFill(bd: *ra8_io.blockdev.Device) !void {
    var blk: [mount_block]u8 = @splat(0);
    for (0..mount_logical) |lbn_usize| {
        const lbn: u32 = @intCast(lbn_usize);
        mountPattern(&blk, lbn);
        try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_write(bd, lbn, 1, &blk));
    }
}

fn mountExpectFill(bd: *ra8_io.blockdev.Device) !void {
    var want: [mount_block]u8 = @splat(0);
    var got: [mount_block]u8 = @splat(0);
    for (0..mount_logical) |lbn_usize| {
        const lbn: u32 = @intCast(lbn_usize);
        mountPattern(&want, lbn);
        try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(bd, lbn, 1, &got));
        try std.testing.expectEqualSlices(u8, &want, &got);
    }
}

test "ftl mount cold-start derives its own span" {
    fw_core.log.setByteSink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: ra8_io.blockdev.Device = .{};
    mountBind(&fake, &fake_st, mount_total);

    state_sto = .{};
    @memset(std.mem.asBytes(&state_sto.pb), 0);
    var cfg: fw_ftl.Cfg = .{};
    mountCfg(&cfg, &fake, &state_sto);

    var ftl: fw_ftl.Ftl = .{};
    var state: u8 = fw_ftl.mount_core.mount.state_resumed;
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_mount(&ftl, &cfg, &state));
    try std.testing.expectEqual(fw_ftl.mount_core.mount.state_cold, state);

    var bd: ra8_io.blockdev.Device = .{};
    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_as_blockdev(&ftl, @ptrCast(&bd)));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(mount_logical, caps.block_count);

    try mountFill(&bd);
    for (0..mount_logical) |lbn_usize| {
        var phys: u16 = 0;
        try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_phys_of(&ftl, @intCast(lbn_usize), &phys));
        try std.testing.expect(phys < mount_phys);
    }

    const tail_base: usize = @as(usize, mount_phys) * mount_block;
    for (0..mount_block) |i| {
        try std.testing.expectEqual(mount_erase_byte, fake_st.store[tail_base + i]);
    }
}

test "ftl mount/unmount power-cycle round trip" {
    fw_core.log.setByteSink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: ra8_io.blockdev.Device = .{};
    mountBind(&fake, &fake_st, mount_total);

    state_sto = .{};
    @memset(std.mem.asBytes(&state_sto.pb), 0);
    var cfg: fw_ftl.Cfg = .{};
    mountCfg(&cfg, &fake, &state_sto);

    var ftl: fw_ftl.Ftl = .{};
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_mount(&ftl, &cfg, null));
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_as_blockdev(&ftl, @ptrCast(&bd)));
    try mountFill(&bd);
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_unmount(&ftl));

    try std.testing.expectEqual(fw_core.err.not_initialized, fw_ftl.fw_ftl_as_blockdev(&ftl, @ptrCast(&bd)));

    ftl = .{};
    state_sto = .{};
    @memset(std.mem.asBytes(&state_sto.pb), 0);
    var state: u8 = fw_ftl.mount_core.mount.state_cold;
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_mount(&ftl, &cfg, &state));
    try std.testing.expectEqual(fw_ftl.mount_core.mount.state_resumed, state);
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_as_blockdev(&ftl, @ptrCast(&bd)));
    try mountExpectFill(&bd);

    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_sync(&ftl));
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_sync(&ftl));
    try mountExpectFill(&bd);
}

test "ftl mount refuses a tail it cannot load" {
    fw_core.log.setByteSink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: ra8_io.blockdev.Device = .{};
    mountBind(&fake, &fake_st, mount_total);

    state_sto = .{};
    @memset(std.mem.asBytes(&state_sto.pb), 0);
    var cfg: fw_ftl.Cfg = .{};
    mountCfg(&cfg, &fake, &state_sto);

    var ftl: fw_ftl.Ftl = .{};
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_mount(&ftl, &cfg, null));
    try std.testing.expectEqual(fw_core.err.ok, fw_ftl.fw_ftl_sync(&ftl));

    const tail_base: usize = @as(usize, mount_phys) * mount_block;
    fake_st.store[tail_base + 1] ^= 0xA5;

    var again: fw_ftl.Ftl = .{};
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expect(fw_ftl.fw_ftl_mount(&again, &cfg, null) != fw_core.err.ok);
    try std.testing.expectEqual(fw_core.err.not_initialized, fw_ftl.fw_ftl_as_blockdev(&again, @ptrCast(&bd)));
}

test "ftl mount configuration guards" {
    fw_core.log.setByteSink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: ra8_io.blockdev.Device = .{};
    mountBind(&fake, &fake_st, mount_total);

    state_sto = .{};
    @memset(std.mem.asBytes(&state_sto.pb), 0);
    var cfg: fw_ftl.Cfg = .{};
    mountCfg(&cfg, &fake, &state_sto);

    var ftl: fw_ftl.Ftl = .{};
    try std.testing.expectEqual(fw_core.err.null_ptr, fw_ftl.fw_ftl_mount(null, &cfg, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, fw_ftl.fw_ftl_mount(&ftl, null, null));

    var bad = cfg;
    bad.raw = null;
    try std.testing.expectEqual(fw_core.err.null_ptr, fw_ftl.fw_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.checkpoint = null;
    try std.testing.expectEqual(fw_core.err.null_ptr, fw_ftl.fw_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.logical_blocks = 0;
    try std.testing.expectEqual(fw_core.err.invalid_size, fw_ftl.fw_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.reserved_tail_blocks = 0;
    try std.testing.expectEqual(fw_core.err.invalid_size, fw_ftl.fw_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.checkpoint_bytes = mount_block - 1;
    try std.testing.expectEqual(fw_core.err.invalid_size, fw_ftl.fw_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.logical_blocks = mount_phys;
    try std.testing.expectEqual(fw_core.err.invalid_arg, fw_ftl.fw_ftl_mount(&ftl, &bad, null));

    bad = cfg;
    bad.reserved_tail_blocks = mount_total;
    bad.checkpoint_bytes = mount_total * mount_block;
    try std.testing.expectEqual(fw_core.err.invalid_arg, fw_ftl.fw_ftl_mount(&ftl, &bad, null));
}

test "ftl sync refuses an unmounted handle" {
    fw_core.log.setByteSink(logSink, null);
    var fake_st: MountFake = .{};
    var fake: ra8_io.blockdev.Device = .{};
    mountBind(&fake, &fake_st, mount_total);

    state_sto = .{};
    @memset(std.mem.asBytes(&state_sto.pb), 0);

    var init_only: fw_ftl.Ftl = .{};
    try std.testing.expectEqual(
        fw_core.err.ok,
        fw_ftl.fw_ftl_init(&init_only, @ptrCast(&fake), &state_sto.map, mount_logical, &state_sto.pb, mount_phys, &state_sto.scratch),
    );
    try std.testing.expectEqual(fw_core.err.invalid_state, fw_ftl.fw_ftl_sync(&init_only));
    try std.testing.expectEqual(fw_core.err.invalid_state, fw_ftl.fw_ftl_unmount(&init_only));

    var unbound: fw_ftl.Ftl = .{};
    try std.testing.expectEqual(fw_core.err.not_initialized, fw_ftl.fw_ftl_sync(&unbound));
    try std.testing.expectEqual(fw_core.err.null_ptr, fw_ftl.fw_ftl_sync(null));
    try std.testing.expectEqual(fw_core.err.null_ptr, fw_ftl.fw_ftl_unmount(null));
}
