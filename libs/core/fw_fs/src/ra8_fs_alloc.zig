//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Where the free space is: next-free hint, FAT sector cache, FSInfo.
//!
//! Two shapes are load-bearing, as in the C:
//! the allocator state is keyed by mount pointer, one slot per mount slot,
//! and one FAT sector cache is shared by every mount, because the adapter is
//! single-threaded by contract and a second buffer would cost 512 bytes of
//! `.bss` to serve a case that cannot arise. The scan itself stays in
//! sibling modules, called via direct Zig module imports.
//!
//! Bounded loops: the only loops are over the two allocator slots.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;

const first_data: u32 = @intCast(c.cluster_first_data);
const free_unknown: u32 = @intCast(c.fs_free_unknown);
const fsinfo_absent: u32 = @intCast(c.fs_fsinfo_absent);
const cache_empty: u64 = @intCast(c.fs_cache_empty);
const bitmap_unknown: u64 = @intCast(c.fs_bitmap_unknown);
const alloc_slots: usize = @intCast(c.fs_alloc_slots);
const sector_max: usize = @intCast(c.ra8_fs_sector_max);

comptime {
    std.debug.assert(alloc_slots == @as(usize, @intCast(c.ra8_fs_max_mounts)));
}

const off_f32_fsinfo: usize = @intCast(c.fmt_off_f32_fsinfo);
const fsi_off_lead: usize = @intCast(c.fmt_fsi_off_lead);
const fsi_off_struct: usize = @intCast(c.fmt_fsi_off_struct);
const fsi_off_trail: usize = @intCast(c.fmt_fsi_off_trail);
const fsi_off_free: usize = @intCast(c.fmt_fsi_off_free);
const fsi_off_nxtfree: usize = @intCast(c.fmt_fsi_off_nxtfree);
const fsi_lead_sig: u32 = @intCast(c.fmt_fsi_lead_sig);
const fsi_struct_sig: u32 = @intCast(c.fmt_fsi_struct_sig);
const fsi_trail_sig: u32 = @intCast(c.fmt_fsi_trail_sig);

/// One mounted volume's answer to "where is the free space". `owner == null`
/// exactly when the slot is free.
const State = struct {
    owner: ?*const Mount = null,
    next_free: u32 = 0,
    free_count: u32 = 0,
    fsinfo_lba: u32 = 0,
    bitmap_lba: u64 = 0,
    dirty: bool = false,
};

var alloc_states: [alloc_slots]State = .{ .{}, .{} };
var fat_cache: [sector_max]u8 = @splat(0);
var fat_cache_lba: u64 = cache_empty;
var fat_cache_owner: ?*const Mount = null;

/// Find the allocator state slot bound to `m`; null means unbound.
fn stateFor(m: ?*const Mount) ?*State {
    var i: usize = 0;
    while (i < alloc_slots) : (i += 1) {
        if (alloc_states[i].owner == m) return &alloc_states[i];
    }
    return null;
}

pub fn alloc_state_bind(m: ?*const Mount) void {
    var st = stateFor(m);
    if (st == null) {
        st = stateFor(null);
    }
    if (st == null) {
        return;
    }
    st.?.* = .{
        .owner = m,
        .next_free = first_data,
        .free_count = free_unknown,
        .fsinfo_lba = fsinfo_absent,
        .bitmap_lba = bitmap_unknown,
        .dirty = false,
    };
}

/// Test support and mount teardown: return every slot to unowned, so a
/// fresh bind never inherits a previous owner's hint, free count or bitmap
/// cache. Mirrors `fat_cache_reset`, for the same reason: the state is
/// keyed by mount pointer, and a recycled mount address must not read the
/// previous owner's answer.
pub fn alloc_state_reset() void {
    if (!@import("builtin").is_test) @compileError("alloc_state_reset is test-only");
    for (&alloc_states) |*st| {
        st.* = .{};
    }
}

pub fn exfat_bitmap_lba(m: ?*const Mount, out_lba: *u64) u16 {
    // Nested rather than joined, as in the C: a mount with no bound slot is
    // not a mount with a cold cache, and no input can produce the first.
    const st = stateFor(m);
    if (st != null) {
        if (st.?.bitmap_lba != bitmap_unknown) {
            out_lba.* = st.?.bitmap_lba;
            return ok;
        }
    }
    var clus: u32 = 0;
    var len: u32 = 0;
    const e = fs_exfat_write.exfat_find_bitmap(m, &clus, &len);
    if (e != ok) {
        return e;
    }
    if (clus < first_data or (clus - first_data) >= m.?.count_of_clusters) return c.ra8_err_protocol_error;
    const lba = fs_fat_entry.cluster_to_lba(m.?, clus);
    if (st != null) {
        st.?.bitmap_lba = lba;
    }
    out_lba.* = lba;
    return ok;
}

pub fn alloc_state_release(m: ?*const Mount) void {
    const st = stateFor(m);
    if (st != null) {
        st.?.* = .{};
    }
    if (fat_cache_owner == m) {
        fat_cache_lba = cache_empty;
        fat_cache_owner = null;
    }
}

/// True when `lba` lies inside the first FAT copy of `m`. The subtraction is
/// unsigned, so an LBA below the first FAT copy wraps far above any FAT
/// length and the same test rejects it.
fn lbaIsCacheable(m: *const Mount, lba: u64) bool {
    return (lba -% m.first_fat_lba) < m.fat_size_sectors;
}

pub fn fat_sector_read(m: ?*const Mount, lba: u64, buf: [*]u8) u16 {
    if (!lbaIsCacheable(m.?, lba)) {
        return fs_prim.read_sector(m.?, lba, buf);
    }
    if ((fat_cache_owner == m) and (fat_cache_lba == lba)) {
        fs_prim.byte_copy(buf, &fat_cache, @intCast(fs_prim.bps(m.?)));
        return ok;
    }
    const err = fs_prim.read_sector(m.?, lba, buf);
    if (err != ok) {
        return err;
    }
    fs_prim.byte_copy(&fat_cache, buf, @intCast(fs_prim.bps(m.?)));
    fat_cache_lba = lba;
    fat_cache_owner = m;
    return ok;
}

pub fn fat_sector_wrote(m: ?*const Mount, buf: [*]const u8, lba: u64) void {
    if (!lbaIsCacheable(m.?, lba)) {
        return;
    }
    fs_prim.byte_copy(&fat_cache, buf, @intCast(fs_prim.bps(m.?)));
    fat_cache_lba = lba;
    fat_cache_owner = m;
}

/// Drop the shared FAT sector cache. Test support and mount teardown: the
/// cache is keyed by mount pointer, so a recycled mount address must not
/// inherit the previous owner's sectors.
pub fn fat_cache_reset() void {
    if (!@import("builtin").is_test) @compileError("fat_cache_reset is test-only");
    fat_cache_lba = cache_empty;
    fat_cache_owner = null;
}

pub fn alloc_hint_get(m: ?*const Mount) u32 {
    const st = stateFor(m);
    if (st == null) {
        return first_data;
    }
    return st.?.next_free;
}

pub fn alloc_hint_set(m: ?*const Mount, cluster: u32) void {
    const st = stateFor(m);
    if (st == null) {
        return;
    }
    st.?.next_free = cluster;
}

pub fn alloc_hint_lower(m: ?*const Mount, cluster: u32) void {
    const st = stateFor(m);
    if (st == null) {
        return;
    }
    if (cluster < st.?.next_free) {
        st.?.next_free = cluster;
    }
}

pub fn free_count_took(m: ?*const Mount, n: u32) void {
    const st = stateFor(m);
    if (st == null) {
        return;
    }
    st.?.dirty = true;
    if (st.?.free_count == free_unknown) {
        return;
    }
    st.?.free_count = st.?.free_count -| n;
}

pub fn free_count_gave(m: ?*const Mount, n: u32) void {
    const st = stateFor(m);
    if (st == null) {
        return;
    }
    st.?.dirty = true;
    if (st.?.free_count == free_unknown) {
        return;
    }
    const raised = st.?.free_count +% n;
    st.?.free_count = if (raised > m.?.count_of_clusters) m.?.count_of_clusters else raised;
}

pub fn free_count_peek(m: ?*const Mount) u32 {
    const st = stateFor(m);
    if (st == null) {
        return free_unknown;
    }
    return st.?.free_count;
}

pub fn free_count_cache(m: ?*const Mount, n: u32) void {
    const st = stateFor(m);
    if (st == null) {
        return;
    }
    st.?.free_count = if (n > m.?.count_of_clusters) m.?.count_of_clusters else n;
}

fn rd16(p: []const u8, off: usize) u32 {
    return std.mem.readInt(u16, p[off..][0..2], .little);
}

fn rd32(p: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, p[off..][0..4], .little);
}

fn wr32(p: []u8, off: usize, v: u32) void {
    std.mem.writeInt(u32, p[off..][0..4], v, .little);
}

/// Report the FSInfo sector number this volume declares, or absent. The
/// declared sector must lie inside the volume's own reserved region.
fn fsinfoLocate(m: *const Mount, out_lba: *u32) u16 {
    const boot = fs_fat_bytes.sec_walk();
    const err = fs_prim.read_sector(m, 0, boot);
    if (err != ok) {
        return err;
    }
    const lba = rd16(boot[0..sector_max], off_f32_fsinfo);
    out_lba.* = fsinfo_absent;
    if (lba == fsinfo_absent) {
        return ok;
    }
    if (lba >= m.reserved_sectors) {
        return ok;
    }
    out_lba.* = lba;
    return ok;
}

/// Check the three FSInfo signatures in a candidate sector (MS FAT spec sec
/// 5). All three must match before any field is believed.
fn fsinfoSignaturesOk(sec: []const u8) bool {
    if (rd32(sec, fsi_off_lead) != fsi_lead_sig) {
        return false;
    }
    if (rd32(sec, fsi_off_struct) != fsi_struct_sig) {
        return false;
    }
    return rd32(sec, fsi_off_trail) == fsi_trail_sig;
}

pub fn fsinfo_seed(m: ?*const Mount) u16 {
    const st = stateFor(m);
    if (st == null) {
        return ok;
    }
    if (m.?.type != c.ra8_fs_type_fat32) {
        return ok;
    }
    var lba: u32 = fsinfo_absent;
    var err = fsinfoLocate(m.?, &lba);
    if (err != ok) {
        return err;
    }
    if (lba == fsinfo_absent) {
        return ok;
    }
    const sec = fs_fat_bytes.sec_walk();
    err = fs_prim.read_sector(m.?, lba, sec);
    if (err != ok) {
        return err;
    }
    if (!fsinfoSignaturesOk(sec[0..sector_max])) {
        return ok;
    }
    st.?.fsinfo_lba = lba;
    const nxt = rd32(sec[0..sector_max], fsi_off_nxtfree);
    const free = rd32(sec[0..sector_max], fsi_off_free);
    if (nxt >= first_data) {
        if ((nxt - first_data) < m.?.count_of_clusters) {
            st.?.next_free = nxt;
        }
    }
    if (free <= m.?.count_of_clusters) {
        st.?.free_count = free;
    }
    return ok;
}

pub fn fsinfo_flush(m: ?*const Mount) u16 {
    const st = stateFor(m);
    if (st == null) {
        return ok;
    }
    if (st.?.fsinfo_lba == fsinfo_absent) {
        return ok;
    }
    if (!st.?.dirty) {
        return ok;
    }
    const sec = fs_fat_bytes.sec_walk();
    var err = fs_prim.read_sector(m.?, st.?.fsinfo_lba, sec);
    if (err != ok) {
        return err;
    }
    wr32(sec[0..sector_max], fsi_off_free, st.?.free_count);
    wr32(sec[0..sector_max], fsi_off_nxtfree, st.?.next_free);
    err = fs_prim.write_sector(m.?, st.?.fsinfo_lba, sec);
    if (err != ok) {
        return err;
    }
    st.?.dirty = false;
    return ok;
}

test "alloc_state_reset clears all cached allocator slots" {
    const std_test = @import("std");
    alloc_states[0].next_free = 42;
    alloc_states[0].dirty = true;
    alloc_state_reset();
    try std_test.testing.expect(alloc_states[0].owner == null);
    try std_test.testing.expectEqual(@as(u32, 0), alloc_states[0].next_free);
    try std_test.testing.expect(!alloc_states[0].dirty);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const fs = @import("root.zig");
    const ex = fs.exfat_read;
    const al = fs.alloc;
    const upcase = fs.upcase;
    const st = fs.fat_state;

    const bps: u32 = 512;
    const spc: u32 = 1;
    const cluster_bytes: u32 = bps * spc;
    const per_cluster: u32 = cluster_bytes / 32;
    const data_lba: u64 = 0;
    const eoc: u32 = 0x0FFFFFF8;
    const disk_sectors: usize = 256;

    const ut_ok: u16 = c.ra8_ok;
    const err_not_supported: u16 = c.ra8_err_not_supported;
    const err_not_found: u16 = c.ra8_err_not_found;
    const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
    const err_no_mem: u16 = c.ra8_err_no_mem;

    // fakes

    var fs_scratch: [c.ra8_fs_sector_max]u8 = @splat(0);

    var disk: [disk_sectors][bps]u8 = @splat(@splat(0));
    var read_calls: u32 = 0;
    var write_calls: u32 = 0;
    var write_err: u16 = 0;
    var read_err: u16 = 0;
    var fat: [8]u32 = @splat(0);
    var fat_read_err: u16 = 0;
    var bpb_result: u16 = 0xAAAA;
    var lookup_err: u16 = 0;
    var lookup_strm: [32]u8 = @splat(0);
    var lookup_attr: u8 = 0;

    fn reset() void {
        al.fat_cache_reset();
        for (&disk) |*s| s.* = @splat(0);
        for (&fat) |*f| f.* = 0;
        read_err = 0;
        fat_read_err = 0;
        st.filesReset();
        bpb_result = 0xAAAA;
        lookup_err = 0;
        lookup_strm = @splat(0);
        lookup_attr = 0;
        write_err = 0;
        read_calls = 0;
        write_calls = 0;
        @memset(&fs_scratch, 0);
    }
    var sec_buf: *[c.ra8_fs_sector_max]u8 = fs.fat_bytes.io_sector;

    fn read_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) u16 {
        _ = .{ ctx, count };
        if (read_err != 0) return read_err;
        read_calls += 1;
        const i: usize = @intCast(lba - data_lba);
        @memcpy(buf[0..bps], &disk[i]);
        return ut_ok;
    }

    var resolve_err: u16 = 0;

    // helpers

    fn mount() c.FsMount {
        var m: c.FsMount = .{};
        m.type = c.ra8_fs_type_exfat;
        m.bytes_per_sector = bps;
        m.backend.read_block = read_block_backend;
        m.backend.write_block = write_block_backend;
        m.sectors_per_cluster = spc;
        m.first_data_lba = data_lba;
        m.root_cluster = 2;
        return m;
    }

    fn ut_wr32(sector: [*]u8, off: usize, v: u32) void {
        sector[off] = @truncate(v);
        sector[off + 1] = @truncate(v >> 8);
        sector[off + 2] = @truncate(v >> 16);
        sector[off + 3] = @truncate(v >> 24);
    }

    fn wr64(sector: [*]u8, off: usize, v: u64) void {
        ut_wr32(sector, off, @truncate(v));
        ut_wr32(sector, off + 4, @truncate(v >> 32));
    }

    fn strEntry(sector: *[bps]u8, idx: usize, cluster: u32, flags: u8, dlen: u64, valid: u64) void {
        const base = idx * 32;
        sector[base] = 0xC0;
        sector[base + 1] = flags;
        sector[base + 3] = 9; // NameLength
        wr64(sector, base + 8, valid);
        ut_wr32(sector, base + 0x14, cluster);
        wr64(sector, base + 0x18, dlen);
    }

    fn nameEntry(sector: *[bps]u8, idx: usize, name: []const u8) void {
        const base = idx * 32;
        sector[base] = 0xC1;
        for (name, 0..) |ch, i| sector[base + 2 + i * 2] = ch;
    }

    fn needleFor(comptime name: []const u8) [c.exfat_name_cap]u16 {
        var units: [c.exfat_name_cap]u16 = @splat(0);
        for (name, 0..) |ch, i| units[i] = ch;
        return units;
    }

    // tests
    // Link stubs for the other root units this binary analyzes (never exercised
    // here): the shared root pulls every abi module into every test root.
    var walk_sector: *[512]u8 = fs.fat_bytes.walk_sector[0..512];

    fn path_to_83(path: ?[*:0]const u8, out11: ?[*]u8) u8 {
        _ = path;
        _ = out11;
        return 0;
    }

    fn write_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
        _ = .{ ctx, count };
        if (write_err != 0) return write_err;
        const i: usize = @intCast(lba - data_lba);
        @memcpy(disk[i][0..bps], buf[0..bps]);
        write_calls += 1;
        return 0;
    }

    // alloc tests

    fn mkFat32() c.FsMount {
        var m: c.FsMount = .{};
        m.type = c.ra8_fs_type_fat32;
        m.bytes_per_sector = bps;
        m.backend.read_block = read_block_backend;
        m.backend.write_block = write_block_backend;
        m.sectors_per_cluster = spc;
        m.first_fat_lba = 100;
        m.fat_size_sectors = 10;
        m.num_fats = 1;
        m.reserved_sectors = 4;
        m.count_of_clusters = 100;
        m.first_data_lba = 20;
        return m;
    }

    fn put16(sector: *[bps]u8, off: usize, v: u16) void {
        std.mem.writeInt(u16, sector[off..][0..2], v, .little);
    }

    fn put32(sector: *[bps]u8, off: usize, v: u32) void {
        std.mem.writeInt(u32, sector[off..][0..4], v, .little);
    }

    test "bind seeds the allocator state and rebind resets it" {
        reset();
        var m = mkFat32();
        defer _ = al.alloc_state_release(&m);
        al.alloc_state_bind(&m);
        try std.testing.expectEqual(@as(u32, 2), al.alloc_hint_get(&m));
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), al.free_count_peek(&m));
        al.alloc_hint_set(&m, 50);
        try std.testing.expectEqual(@as(u32, 50), al.alloc_hint_get(&m));
        al.alloc_state_bind(&m);
        try std.testing.expectEqual(@as(u32, 2), al.alloc_hint_get(&m));
    }

    test "an unbound mount falls back to the defaults" {
        reset();
        var m = mkFat32();
        al.alloc_hint_set(&m, 9);
        try std.testing.expectEqual(@as(u32, 2), al.alloc_hint_get(&m));
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), al.free_count_peek(&m));
        al.free_count_took(&m, 1);
        al.free_count_gave(&m, 1);
        al.alloc_hint_lower(&m, 1);
        try std.testing.expectEqual(@as(u32, 2), al.alloc_hint_get(&m));
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_seed(&m));
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_flush(&m));
    }

    test "bind reuses a freed slot and a third mount finds none" {
        reset();
        var m1 = mkFat32();
        var m2 = mkFat32();
        var m3 = mkFat32();
        defer _ = al.alloc_state_release(&m1);
        defer _ = al.alloc_state_release(&m2);
        defer _ = al.alloc_state_release(&m3);
        al.alloc_state_bind(&m1);
        al.alloc_state_bind(&m2);
        al.alloc_hint_set(&m1, 10);
        al.alloc_hint_set(&m2, 20);
        _ = al.alloc_state_release(&m1);
        var m4 = mkFat32();
        defer _ = al.alloc_state_release(&m4);
        al.alloc_state_bind(&m4);
        al.alloc_hint_set(&m4, 77);
        try std.testing.expectEqual(@as(u32, 77), al.alloc_hint_get(&m4));
        try std.testing.expectEqual(@as(u32, 20), al.alloc_hint_get(&m2));
        // No free slot left: binding a fifth mount is a silent no-op.
        var m5 = mkFat32();
        defer _ = al.alloc_state_release(&m5);
        al.alloc_state_bind(&m5);
        al.alloc_hint_set(&m5, 9);
        try std.testing.expectEqual(@as(u32, 2), al.alloc_hint_get(&m5));
    }

    test "the FAT sector cache serves the first copy and misses mirrors" {
        reset();
        var m = mkFat32();
        defer _ = al.alloc_state_release(&m);
        al.alloc_state_bind(&m);
        @memset(&disk[105], 0xAA);
        var buf: [bps]u8 = @splat(0);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fat_sector_read(&m, 105, &buf));
        try std.testing.expectEqual(@as(u8, 0xAA), buf[0]);
        try std.testing.expectEqual(@as(u32, 1), read_calls);
        _ = al.fat_sector_read(&m, 105, &buf);
        try std.testing.expectEqual(@as(u32, 1), read_calls);
        // Beyond the first FAT copy: every read goes to the backend.
        _ = al.fat_sector_read(&m, 120, &buf);
        try std.testing.expectEqual(@as(u32, 2), read_calls);
        _ = al.fat_sector_read(&m, 120, &buf);
        try std.testing.expectEqual(@as(u32, 3), read_calls);
        // Below the first FAT copy: the unsigned wrap rejects it too.
        _ = al.fat_sector_read(&m, 50, &buf);
        try std.testing.expectEqual(@as(u32, 4), read_calls);
        // A mirror-write notice for a non-cacheable sector leaves the cache alone.
        @memset(&buf, 0xBB);
        al.fat_sector_wrote(&m, &buf, 120);
        try std.testing.expectEqual(@as(u32, 4), read_calls);
        // A mirror-write notice inside the first copy updates the cache.
        al.fat_sector_wrote(&m, &buf, 101);
        _ = al.fat_sector_read(&m, 101, &buf);
        try std.testing.expectEqual(@as(u8, 0xBB), buf[0]);
        try std.testing.expectEqual(@as(u32, 4), read_calls);
    }

    test "release clears the cache only for the releasing mount" {
        reset();
        var m1 = mkFat32();
        var m2 = mkFat32();
        defer _ = al.alloc_state_release(&m1);
        defer _ = al.alloc_state_release(&m2);
        al.alloc_state_bind(&m1);
        al.alloc_state_bind(&m2);
        var buf: [bps]u8 = @splat(0);
        _ = al.fat_sector_read(&m1, 100, &buf);
        try std.testing.expectEqual(@as(u32, 1), read_calls);
        // Releasing a mount that does not own the cache keeps it warm.
        _ = al.alloc_state_release(&m2);
        _ = al.fat_sector_read(&m1, 100, &buf);
        try std.testing.expectEqual(@as(u32, 1), read_calls);
        _ = al.alloc_state_release(&m1);
        _ = al.fat_sector_read(&m1, 100, &buf);
        try std.testing.expectEqual(@as(u32, 2), read_calls);
    }

    test "the exFAT bitmap LBA is cached per bound slot" {
        reset();
        var m = mkFat32();
        var m2 = mkFat32();
        // The real $Bitmap scan roots on the mount's root cluster; cluster 3
        // maps to disk[21], where the staged 0x81 entry carries FirstCluster 3
        // (-> LBA 21) and a 1024-byte DataLength.
        m.root_cluster = 3;
        m2.root_cluster = 3;
        disk[21][0] = 0x81;
        ut_wr32(&disk[21], 0x14, 3);
        ut_wr32(&disk[21], 0x18, 1024);
        defer _ = al.alloc_state_release(&m);
        defer _ = al.alloc_state_release(&m2);
        al.alloc_state_bind(&m);
        var lba: u64 = 0;
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.exfat_bitmap_lba(&m, &lba));
        try std.testing.expectEqual(@as(u64, 21), lba);
        // A bound mount answers the repeat call from its cached LBA.
        var again: u64 = 0;
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.exfat_bitmap_lba(&m, &again));
        try std.testing.expectEqual(lba, again);
        // An unbound mount has no cache to consult; it rescans the root.
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.exfat_bitmap_lba(&m2, &lba));
        try std.testing.expectEqual(@as(u64, 21), lba);
        // Release drops the cache with the slot; a rebind recomputes the same LBA.
        _ = al.alloc_state_release(&m);
        al.alloc_state_bind(&m);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.exfat_bitmap_lba(&m, &lba));
        try std.testing.expectEqual(@as(u64, 21), lba);
    }

    test "free counts clamp and the dirty flag follows" {
        reset();
        var m = mkFat32();
        defer _ = al.alloc_state_release(&m);
        al.alloc_state_bind(&m);
        // Unknown stays unknown; the take still marks the state dirty.
        al.free_count_took(&m, 1);
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), al.free_count_peek(&m));
        al.free_count_cache(&m, 200);
        try std.testing.expectEqual(@as(u32, 100), al.free_count_peek(&m));
        al.free_count_took(&m, 30);
        try std.testing.expectEqual(@as(u32, 70), al.free_count_peek(&m));
        al.free_count_took(&m, 100);
        try std.testing.expectEqual(@as(u32, 0), al.free_count_peek(&m));
        al.free_count_gave(&m, 25);
        try std.testing.expectEqual(@as(u32, 25), al.free_count_peek(&m));
        al.free_count_gave(&m, 500);
        try std.testing.expectEqual(@as(u32, 100), al.free_count_peek(&m));
    }

    test "fsinfo seeds the hint and free count from a valid sector" {
        reset();
        var m = mkFat32();
        defer _ = al.alloc_state_release(&m);
        put16(&disk[0], 48, 1);
        put32(&disk[1], 0, 0x41615252);
        put32(&disk[1], 484, 0x61417272);
        put32(&disk[1], 508, 0xAA550000);
        put32(&disk[1], 488, 60);
        put32(&disk[1], 492, 40);
        al.alloc_state_bind(&m);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_seed(&m));
        try std.testing.expectEqual(@as(u32, 60), al.free_count_peek(&m));
        try std.testing.expectEqual(@as(u32, 40), al.alloc_hint_get(&m));
    }

    test "fsinfo seed ignores an out-of-band hint or count" {
        reset();
        var m = mkFat32();
        defer _ = al.alloc_state_release(&m);
        put16(&disk[0], 48, 1);
        put32(&disk[1], 0, 0x41615252);
        put32(&disk[1], 484, 0x61417272);
        put32(&disk[1], 508, 0xAA550000);
        put32(&disk[1], 488, 200);
        put32(&disk[1], 492, 500);
        al.alloc_state_bind(&m);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_seed(&m));
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), al.free_count_peek(&m));
        try std.testing.expectEqual(@as(u32, 2), al.alloc_hint_get(&m));
    }

    test "fsinfo seed skips a non-FAT32 mount without reading" {
        reset();
        var m = mkFat32();
        defer _ = al.alloc_state_release(&m);
        m.type = c.ra8_fs_type_fat16;
        al.alloc_state_bind(&m);
        put16(&disk[0], 48, 1);
        put32(&disk[1], 0, 0x41615252);
        put32(&disk[1], 484, 0x61417272);
        put32(&disk[1], 508, 0xAA550000);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_seed(&m));
        try std.testing.expectEqual(@as(u32, 0), read_calls);
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), al.free_count_peek(&m));
    }

    test "fsinfo seed skips bad signatures and an out-of-reserved sector" {
        reset();
        var m = mkFat32();
        defer _ = al.alloc_state_release(&m);
        // Sector pointer inside the reserved region but with wrong signatures.
        put16(&disk[0], 48, 1);
        put32(&disk[1], 0, 0xDEAD_BEEF);
        al.alloc_state_bind(&m);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_seed(&m));
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), al.free_count_peek(&m));
        // A declared sector at or past the reserved region is treated as absent.
        reset();
        put16(&disk[0], 48, 10);
        put32(&disk[1], 0, 0x41615252);
        put32(&disk[1], 484, 0x61417272);
        put32(&disk[1], 508, 0xAA550000);
        al.alloc_state_bind(&m);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_seed(&m));
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), al.free_count_peek(&m));
        // An absent pointer reads only the boot sector.
        reset();
        al.alloc_state_bind(&m);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_seed(&m));
        try std.testing.expectEqual(@as(u32, 1), read_calls);
    }

    test "flush writes the counts back and clears the dirty flag" {
        reset();
        var m = mkFat32();
        defer _ = al.alloc_state_release(&m);
        put16(&disk[0], 48, 1);
        put32(&disk[1], 0, 0x41615252);
        put32(&disk[1], 484, 0x61417272);
        put32(&disk[1], 508, 0xAA550000);
        put32(&disk[1], 488, 60);
        put32(&disk[1], 492, 40);
        al.alloc_state_bind(&m);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_seed(&m));
        // Not dirty yet: a flush is a no-op.
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_flush(&m));
        try std.testing.expectEqual(@as(u32, 0), write_calls);
        al.free_count_took(&m, 10);
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_flush(&m));
        try std.testing.expectEqual(@as(u32, 1), write_calls);
        try std.testing.expectEqual(@as(u32, 50), std.mem.readInt(u32, disk[1][488..][0..4], .little));
        try std.testing.expectEqual(@as(u32, 40), std.mem.readInt(u32, disk[1][492..][0..4], .little));
        // The write cleared the flag: the next flush stays quiet.
        try std.testing.expectEqual(@as(u16, c.ra8_ok), al.fsinfo_flush(&m));
        try std.testing.expectEqual(@as(u32, 1), write_calls);
    }

    // ---- stand-ins for the five C helpers the open/close port (RA8FW-1092) added;
    // the open/create path is not exercised here, so they only satisfy the linker

    fn dir_reserve(m: *const c.FsMount, loc: *const c.DirLoc, leaf: [*:0]const u8, plan: *c.DirInsert) u16 {
        _ = m;
        _ = loc;
        _ = leaf;
        _ = plan;
        return 0;
    }

    fn dir_commit(m: *const c.FsMount, plan: *const c.DirInsert, tmpl: [*]const u8, out_lba: *u64, out_off: *u32) u16 {
        _ = m;
        _ = plan;
        _ = tmpl;
        out_lba.* = 0;
        out_off.* = 0;
        return 0;
    }

    fn lfn_alias_basis(leaf: [*]const u16, n: u32, tail: u32, out11: [*]u8) void {
        _ = .{ leaf, n };
        out11[0] = 'A';
        out11[1] = 'L';
        out11[2] = 'R';
        var v = tail;
        var i: usize = 3;
        while (i < 7) : (i += 1) {
            out11[i] = '0' + @as(u8, @intCast(v % 10));
            v /= 10;
        }
        out11[7] = '~';
        out11[8] = 'X';
        out11[9] = 'T';
        out11[10] = '0';
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
