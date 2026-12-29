//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_cache` (RA8FW-728): an LRU write-through
//! sector cache wrapped around another block device. Reads fill a victim
//! slot on a miss; writes go to the backend first, then refresh the cache.

const io_hooks = @import("io_hooks.zig");
const std = @import("std");
const sdhi = @import("ra8_io_types.zig").blockdev;
const io_blockdev = @import("ra8_io_blockdev.zig");

const tag = "ra8_io_blockdev_cache";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok = sdhi.ok;
pub const err_null_ptr = sdhi.err_null_ptr;
pub const err_invalid_size: u16 = 0x105;
pub const err_out_of_range: u16 = 0x208;

pub const Caps = sdhi.Caps;
pub const Iface = sdhi.Iface;
pub const Device = sdhi.Device;
const block_bytes: usize = sdhi.block_bytes;

/// Mirror of ra8_io_blockdev_cache_slot_t.
pub const Slot = extern struct {
    lba: u32,
    last_use: u32,
    valid: bool,
};

/// Mirror of ra8_io_blockdev_cache_state_t.
pub const State = extern struct {
    under: ?*const Device,
    data: ?[*]u8,
    slots: ?[*]Slot,
    n_slots: u32,
    clock: u32,
    hits: u32,
    misses: u32,
};

comptime {
    if (@sizeOf(Slot) != 12) @compileError("ra8_io_blockdev_cache_slot_t is 12 bytes");
    if (@offsetOf(State, "n_slots") != 3 * @sizeOf(usize)) @compileError("cache state layout drifted");
}

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn ra8_log_emit_error_val(t: [*:0]const u8, m: [*:0]const u8, v: u32) void {
    io_hooks.log.emit_error_val(t, m, v);
}

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

/// RA8_RETURN_ON_ERROR's logging: the message, then "Error" with the code.
fn logged(rc: u16, message: [*:0]const u8) u16 {
    if (rc != ok) {
        ra8_log_emit_error(tag, message);
        ra8_log_emit_error_val(tag, "Error", @as(u32, rc));
    }
    return rc;
}

fn slotsOf(st: *const State) []Slot {
    return st.slots.?[0..st.n_slots];
}

fn sector(st: *const State, idx: u32) []u8 {
    const at = @as(usize, idx) * block_bytes;
    return st.data.?[at .. at + block_bytes];
}

/// Index of the valid slot caching `lba`, or n_slots on a miss.
pub fn find(st: *const State, lba: u32) u32 {
    for (slotsOf(st), 0..) |s, i| {
        if (s.valid and s.lba == lba) return @intCast(i);
    }
    return st.n_slots;
}

fn rangeWraps(lba: u32, count: u32) bool {
    return count > 0 and lba > std.math.maxInt(u32) - (count - 1);
}

/// The first free slot, else the least recently used one (wrap-safe clock age).
pub fn pickVictim(st: *const State) u32 {
    const slots = slotsOf(st);
    var best: u32 = 0;
    for (slots, 0..) |s, i| {
        if (!s.valid) return @intCast(i);
        if ((st.clock -% s.last_use) > (st.clock -% slots[best].last_use)) best = @intCast(i);
    }
    return best;
}

fn claim(st: *State, idx: u32, lba: u32) void {
    st.slots.?[idx] = .{ .lba = lba, .valid = true, .last_use = st.clock };
}

fn readBlock(st: *State, lba: u32, dst: []u8) u16 {
    st.clock +%= 1;
    const hit = find(st, lba);
    if (hit != st.n_slots) {
        st.hits +%= 1;
        @memcpy(dst, sector(st, hit));
        st.slots.?[hit].last_use = st.clock;
        return ok;
    }
    st.misses +%= 1;
    const v = pickVictim(st);
    // Invalidate victim before the backend writes into its buffer so a partial
    // or failed read cannot leave stale validity paired with clobbered data.
    st.slots.?[v].valid = false;
    const rc = io_blockdev.ra8_io_blockdev_read(st.under, lba, 1, sector(st, v).ptr);
    if (logged(rc, "backend read") != ok) return rc;
    claim(st, v, lba);
    @memcpy(dst, sector(st, v));
    return ok;
}

fn writeBlock(st: *State, lba: u32, src: []const u8) u16 {
    const rc = io_blockdev.ra8_io_blockdev_write(st.under, lba, 1, src.ptr);
    if (logged(rc, "backend write") != ok) return rc;
    st.clock +%= 1;
    var idx = find(st, lba);
    if (idx == st.n_slots) idx = pickVictim(st);
    @memcpy(sector(st, idx), src);
    claim(st, idx, lba);
    return ok;
}

fn cacheRead(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) u16 {
    const st: *State = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx must not be nullptr")));
    const out = buf orelse return nullPtr("buf must not be nullptr");
    if (rangeWraps(lba, count)) return err_out_of_range;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const at = @as(usize, i) * block_bytes;
        const rc = readBlock(st, lba + i, out[at .. at + block_bytes]);
        if (logged(rc, "read block") != ok) return rc;
    }
    return ok;
}

fn cacheWrite(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) u16 {
    const st: *State = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx must not be nullptr")));
    const in = buf orelse return nullPtr("buf must not be nullptr");
    if (rangeWraps(lba, count)) return err_out_of_range;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const at = @as(usize, i) * block_bytes;
        const rc = writeBlock(st, lba + i, in[at .. at + block_bytes]);
        if (logged(rc, "write block") != ok) return rc;
    }
    return ok;
}

fn cacheErase(ctx: ?*anyopaque, lba: u32, count: u32) u16 {
    const st: *State = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx must not be nullptr")));
    if (rangeWraps(lba, count)) return err_out_of_range;
    const rc = io_blockdev.ra8_io_blockdev_erase(st.under, lba, count);
    if (logged(rc, "backend erase") != ok) return rc;
    for (slotsOf(st)) |*s| {
        if (s.valid and s.lba >= lba and (s.lba - lba) < count) s.valid = false;
    }
    return ok;
}

fn cacheGetCaps(ctx: ?*const anyopaque, out: ?*Caps) u16 {
    const st: *const State = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx must not be nullptr")));
    if (out == null) return nullPtr("out must not be nullptr");
    return io_blockdev.ra8_io_blockdev_get_caps(st.under, out);
}

fn cacheSync(ctx: ?*anyopaque) u16 {
    const st: *const State = @ptrCast(@alignCast(ctx orelse return nullPtr("ctx must not be nullptr")));
    return io_blockdev.ra8_io_blockdev_sync(st.under);
}

const cache_iface = Iface{
    .read = cacheRead,
    .write = cacheWrite,
    .erase = cacheErase,
    .get_caps = cacheGetCaps,
    .sync = cacheSync,
};

pub fn ra8_io_blockdev_cache_init(
    bd: ?*Device,
    state: ?*State,
    under: ?*const Device,
    data: ?[*]u8,
    slots: ?[*]Slot,
    n_slots: u32,
) u16 {
    const dev = bd orelse return nullPtr("bd must not be nullptr");
    const st = state orelse return nullPtr("state must not be nullptr");
    if (under == null) return nullPtr("under must not be nullptr");
    if (data == null) return nullPtr("data must not be nullptr");
    const sl = slots orelse return nullPtr("slots must not be nullptr");
    if (n_slots == 0) return err_invalid_size;
    st.* = .{ .under = under, .data = data, .slots = sl, .n_slots = n_slots, .clock = 0, .hits = 0, .misses = 0 };
    for (sl[0..n_slots]) |*s| s.* = .{ .lba = 0, .last_use = 0, .valid = false };
    dev.iface = &cache_iface;
    dev.ctx = st;
    return ok;
}

pub fn ra8_io_blockdev_cache_stats(state: ?*const State, out_hits: ?*u32, out_misses: ?*u32) u16 {
    const st = state orelse return nullPtr("state must not be nullptr");
    if (out_hits) |h| h.* = st.hits;
    if (out_misses) |m| m.* = st.misses;
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The LRU write-through block cache (RA8FW-728) wrapped around a RAM
    // backend that counts reads and can be told to fail.

    const io = @import("test_root.zig");
    const cache = io.blockdev_cache;
    const log = io.log;

    const err_io: u16 = 0x401;
    const blocks: u32 = 8;

    var errors_logged: u32 = 0;
    var backend_reads: u32 = 0;
    var backend_writes: u32 = 0;
    var backend_erases: u32 = 0;
    var syncs: u32 = 0;
    var fail: bool = false;
    var disk: [blocks * 512]u8 = undefined;
    var scribble_on_fail: bool = false;

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }
    fn ut_ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) void {}

    fn ramRead(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) u16 {
        backend_reads += 1;
        if (fail) {
            if (scribble_on_fail) @memset(buf.?[0 .. count * 512], 0xEE);
            return err_io;
        }
        const at = @as(usize, lba) * 512;
        @memcpy(buf.?[0 .. count * 512], disk[at .. at + count * 512]);
        return 0;
    }
    fn ramWrite(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) u16 {
        backend_writes += 1;
        if (fail) return err_io;
        const at = @as(usize, lba) * 512;
        @memcpy(disk[at .. at + count * 512], buf.?[0 .. count * 512]);
        return 0;
    }
    fn ramErase(_: ?*anyopaque, _: u32, _: u32) u16 {
        backend_erases += 1;
        return if (fail) err_io else 0;
    }
    fn ramCaps(_: ?*const anyopaque, out: ?*cache.Caps) u16 {
        out.?.* = cache.Caps{};
        out.?.block_count = blocks;
        out.?.logical_block_bytes = 512;
        return 0;
    }
    fn ramSync(_: ?*anyopaque) u16 {
        syncs += 1;
        return 0;
    }

    const ram_iface = cache.Iface{ .read = ramRead, .write = ramWrite, .erase = ramErase, .get_caps = ramCaps, .sync = ramSync };
    var under = cache.Device{ .iface = &ram_iface, .ctx = &disk };

    var dev: cache.Device = undefined;
    var state: cache.State = undefined;
    var data: [3 * 512]u8 = undefined;
    var slots: [3]cache.Slot = undefined;
    var io_buf: [2 * 512]u8 = undefined;

    fn setup() !void {
        errors_logged = 0;
        backend_reads = 0;
        backend_writes = 0;
        backend_erases = 0;
        syncs = 0;
        fail = false;
        scribble_on_fail = false;
        for (&disk, 0..) |*b, i| b.* = @truncate(i / 512 + 1);
        try std.testing.expectEqual(cache.ok, cache.ra8_io_blockdev_cache_init(&dev, &state, &under, &data, &slots, slots.len));
    }

    fn read(lba: u32, count: u32) u16 {
        return dev.iface.?.read.?(dev.ctx, lba, count, &io_buf);
    }

    test "slot and state match the C layout" {
        installTestHooks();
        try std.testing.expectEqual(@as(usize, 12), @sizeOf(cache.Slot));
        try std.testing.expectEqual(@as(usize, 4), @offsetOf(cache.Slot, "last_use"));
        try std.testing.expectEqual(@as(usize, 8), @offsetOf(cache.Slot, "valid"));
        try std.testing.expectEqual(3 * @sizeOf(usize) + 4, @offsetOf(cache.State, "clock"));
        try std.testing.expectEqual(3 * @sizeOf(usize) + 12, @offsetOf(cache.State, "misses"));
    }

    test "init rejects null arguments and zero slots" {
        installTestHooks();
        errors_logged = 0;
        try std.testing.expectEqual(cache.err_null_ptr, cache.ra8_io_blockdev_cache_init(null, &state, &under, &data, &slots, 3));
        try std.testing.expectEqual(cache.err_null_ptr, cache.ra8_io_blockdev_cache_init(&dev, null, &under, &data, &slots, 3));
        try std.testing.expectEqual(cache.err_null_ptr, cache.ra8_io_blockdev_cache_init(&dev, &state, null, &data, &slots, 3));
        try std.testing.expectEqual(cache.err_null_ptr, cache.ra8_io_blockdev_cache_init(&dev, &state, &under, null, &slots, 3));
        try std.testing.expectEqual(cache.err_null_ptr, cache.ra8_io_blockdev_cache_init(&dev, &state, &under, &data, null, 3));
        try std.testing.expectEqual(@as(u32, 5), errors_logged);
        try std.testing.expectEqual(cache.err_invalid_size, cache.ra8_io_blockdev_cache_init(&dev, &state, &under, &data, &slots, 0));
        try std.testing.expectEqual(@as(u32, 5), errors_logged);
    }

    test "init clears every slot and binds the vtable" {
        installTestHooks();
        for (&slots) |*s| s.* = .{ .lba = 9, .last_use = 9, .valid = true };
        try setup();
        for (slots) |s| try std.testing.expect(!s.valid and s.lba == 0 and s.last_use == 0);
        try std.testing.expectEqual(@as(?*anyopaque, &state), dev.ctx);
        try std.testing.expectEqual(@as(u32, 0), state.clock);
    }

    test "a repeated read hits the cache" {
        installTestHooks();
        try setup();
        try std.testing.expectEqual(cache.ok, read(2, 1));
        try std.testing.expectEqual(cache.ok, read(2, 1));
        try std.testing.expectEqual(@as(u8, 3), io_buf[0]);
        try std.testing.expectEqual(@as(u32, 1), backend_reads);
        var hits: u32 = 0;
        var misses: u32 = 0;
        try std.testing.expectEqual(cache.ok, cache.ra8_io_blockdev_cache_stats(&state, &hits, &misses));
        try std.testing.expectEqual(@as(u32, 1), hits);
        try std.testing.expectEqual(@as(u32, 1), misses);
        try std.testing.expectEqual(cache.ok, cache.ra8_io_blockdev_cache_stats(&state, null, null));
    }

    test "a miss evicts the least recently used slot" {
        installTestHooks();
        try setup();
        for ([_]u32{ 0, 1, 2 }) |lba| try std.testing.expectEqual(cache.ok, read(lba, 1));
        try std.testing.expectEqual(cache.ok, read(0, 1));
        try std.testing.expectEqual(cache.ok, read(3, 1));
        try std.testing.expectEqual(@as(u32, 3), cache.find(&state, 1));
        try std.testing.expect(cache.find(&state, 0) != 3);
        try std.testing.expectEqual(cache.ok, read(1, 1));
        try std.testing.expectEqual(@as(u32, 5), backend_reads);
    }

    test "multi-block reads fill each block" {
        installTestHooks();
        try setup();
        try std.testing.expectEqual(cache.ok, read(4, 2));
        try std.testing.expectEqual(@as(u8, 5), io_buf[0]);
        try std.testing.expectEqual(@as(u8, 6), io_buf[512]);
    }

    test "writes go through and refresh the cached copy" {
        installTestHooks();
        try setup();
        try std.testing.expectEqual(cache.ok, read(1, 1));
        @memset(io_buf[0..512], 0xAB);
        try std.testing.expectEqual(cache.ok, dev.iface.?.write.?(dev.ctx, 1, 1, &io_buf));
        try std.testing.expectEqual(@as(u32, 1), backend_writes);
        try std.testing.expectEqual(@as(u8, 0xAB), disk[512]);
        @memset(io_buf[0..512], 0);
        try std.testing.expectEqual(cache.ok, read(1, 1));
        try std.testing.expectEqual(@as(u8, 0xAB), io_buf[0]);
        try std.testing.expectEqual(@as(u32, 1), backend_reads);
    }

    test "erase invalidates only the erased range" {
        installTestHooks();
        try setup();
        for ([_]u32{ 1, 2, 5 }) |lba| try std.testing.expectEqual(cache.ok, read(lba, 1));
        try std.testing.expectEqual(cache.ok, dev.iface.?.erase.?(dev.ctx, 2, 3));
        try std.testing.expectEqual(@as(u32, 1), backend_erases);
        try std.testing.expect(cache.find(&state, 1) != 3);
        try std.testing.expectEqual(@as(u32, 3), cache.find(&state, 2));
        try std.testing.expect(cache.find(&state, 5) != 3);
    }

    test "backend failures pass through and leave the cache alone" {
        installTestHooks();
        try setup();
        fail = true;
        try std.testing.expectEqual(err_io, read(0, 1));
        try std.testing.expectEqual(@as(u32, 3), cache.find(&state, 0));
        try std.testing.expectEqual(err_io, dev.iface.?.write.?(dev.ctx, 0, 1, &io_buf));
        try std.testing.expectEqual(@as(u32, 3), cache.find(&state, 0));
        try std.testing.expectEqual(err_io, dev.iface.?.erase.?(dev.ctx, 0, 1));
        try std.testing.expect(errors_logged >= 5);
    }

    test "caps and sync forward, null arguments are rejected" {
        installTestHooks();
        try setup();
        var caps: cache.Caps = undefined;
        try std.testing.expectEqual(cache.ok, dev.iface.?.get_caps.?(dev.ctx, &caps));
        try std.testing.expectEqual(blocks, caps.block_count);
        try std.testing.expectEqual(cache.ok, dev.iface.?.sync.?(dev.ctx));
        try std.testing.expectEqual(@as(u32, 1), syncs);
        errors_logged = 0;
        try std.testing.expectEqual(cache.err_null_ptr, dev.iface.?.read.?(null, 0, 1, &io_buf));
        try std.testing.expectEqual(cache.err_null_ptr, dev.iface.?.write.?(dev.ctx, 0, 1, null));
        try std.testing.expectEqual(cache.err_null_ptr, dev.iface.?.get_caps.?(dev.ctx, null));
        try std.testing.expectEqual(cache.err_null_ptr, dev.iface.?.sync.?(null));
        try std.testing.expectEqual(cache.err_null_ptr, cache.ra8_io_blockdev_cache_stats(null, null, null));
        try std.testing.expectEqual(@as(u32, 5), errors_logged);
    }

    test "LBA wraparound ranges are rejected before touching backend or LBA 0" {
        installTestHooks();
        try setup();
        try std.testing.expectEqual(cache.ok, read(0, 1));
        backend_reads = 0;
        backend_writes = 0;
        backend_erases = 0;

        try std.testing.expectEqual(cache.err_out_of_range, dev.iface.?.read.?(dev.ctx, 0xFFFF_FFFF, 2, &io_buf));
        try std.testing.expectEqual(cache.err_out_of_range, dev.iface.?.write.?(dev.ctx, 0xFFFF_FFFF, 2, &io_buf));
        try std.testing.expectEqual(cache.err_out_of_range, dev.iface.?.erase.?(dev.ctx, 0xFFFF_FFFF, 2));
        try std.testing.expectEqual(@as(u32, 0), backend_reads);
        try std.testing.expectEqual(@as(u32, 0), backend_writes);
        try std.testing.expectEqual(@as(u32, 0), backend_erases);
        try std.testing.expect(cache.find(&state, 0) != 3);
    }

    test "a failed read that scribbles its victim buffer invalidates the victim instead of serving corrupt data" {
        installTestHooks();
        try setup();
        // Fill all 3 cache slots with LBAs 0, 1, 2 (LBA 0 is oldest / LRU victim).
        for ([_]u32{ 0, 1, 2 }) |lba| try std.testing.expectEqual(cache.ok, read(lba, 1));
        try std.testing.expectEqual(@as(u8, 1), disk[0]);

        // Trigger a miss on LBA 3 that scribbles 0xEE into the victim buffer and fails.
        fail = true;
        scribble_on_fail = true;
        try std.testing.expectEqual(err_io, read(3, 1));
        try std.testing.expectEqual(@as(u32, 3), cache.find(&state, 0));

        // Subsequent read of LBA 0 must miss and return clean disk data (1), not 0xEE.
        fail = false;
        scribble_on_fail = false;
        @memset(io_buf[0..512], 0);
        try std.testing.expectEqual(cache.ok, read(0, 1));
        try std.testing.expectEqual(@as(u8, 1), io_buf[0]);
    }

    test "LRU eviction remains accurate across u32 clock wraparound" {
        installTestHooks();
        try setup();
        state.clock = 0xFFFF_FFFD;
        // LBA 0 -> last_use 0xFFFF_FFFE, LBA 1 -> 0xFFFF_FFFF, LBA 2 -> 0 (wrapped).
        for ([_]u32{ 0, 1, 2 }) |lba| try std.testing.expectEqual(cache.ok, read(lba, 1));
        // Touch LBA 0 -> last_use = 1. Now LBA 1 (0xFFFF_FFFF) is the oldest!
        try std.testing.expectEqual(cache.ok, read(0, 1));
        // Miss on LBA 3 must evict LBA 1, keeping LBA 0 and LBA 2 cached.
        try std.testing.expectEqual(cache.ok, read(3, 1));
        try std.testing.expectEqual(@as(u32, 3), cache.find(&state, 1));
        try std.testing.expect(cache.find(&state, 0) != 3);
        try std.testing.expect(cache.find(&state, 2) != 3);
    }

    // The archive root also emits the log unit; satisfy its imports.
    fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.emit_error_val = ut_ra8_log_emit_error_val;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};
