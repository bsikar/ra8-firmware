const std = @import("std");
const c = @import("storage_api");

const bpb_off_bytes_per_sec: usize = 11;
const bpb_off_sec_per_clus: usize = 13;
const bpb_off_rsvd_sec_cnt: usize = 14;
const bpb_off_num_fats: usize = 16;
const bpb_off_root_ent_cnt: usize = 17;
const bpb_off_tot_sec16: usize = 19;
const bpb_off_fat_sz16: usize = 22;
const bpb_off_sig_lo: usize = 510;
const bpb_off_sig_hi: usize = 511;

const bpb_sig_lo: u8 = 0x55;
const bpb_sig_hi: u8 = 0xAA;
const disk_block_size: u32 = 512;
const disk_blocks: u32 = 8 * 1024;
const fat_sectors: u16 = 32;
const root_entries: u16 = 16;
const num_fats: u8 = 2;
const payload_bytes: usize = 48;
const payload_seed: u32 = 0x3C;
const payload_stride: u32 = 7;
const expected_brackets: u32 = 1;

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
};

var disk: MemDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    const bytes = d.bytes orelse return c.k_ra8_err_null_ptr;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * disk_block_size;
    const len: usize = @as(usize, count) * disk_block_size;
    @memcpy(buf.?[0..len], bytes[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    const bytes = d.bytes orelse return c.k_ra8_err_null_ptr;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * disk_block_size;
    const len: usize = @as(usize, count) * disk_block_size;
    @memcpy(bytes[off .. off + len], buf.?[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    block_count.?.* = d.block_count;
    block_size.?.* = disk_block_size;
    return c.k_ra8_ok;
}

const backend = c.Ra8FsBackend{
    .read_block = memRead,
    .write_block = memWrite,
    .erase_blocks = null,
    .get_capacity = memCapacity,
    .ctx = &disk,
};

fn put16(p: []u8, off: usize, v: u16) void {
    p[off] = @truncate(v);
    p[off + 1] = @truncate(v >> 8);
}

fn freeVolume() void {
    if (disk.bytes) |b| {
        std.testing.allocator.free(b);
        disk.bytes = null;
    }
    disk.block_count = 0;
}

fn buildVolume() !void {
    freeVolume();
    const byte_count: usize = disk_blocks * disk_block_size;
    const bytes = try std.testing.allocator.alloc(u8, byte_count);
    @memset(bytes, 0);
    disk.bytes = bytes;
    disk.block_count = disk_blocks;

    put16(bytes, bpb_off_bytes_per_sec, disk_block_size);
    bytes[bpb_off_sec_per_clus] = 1;
    put16(bytes, bpb_off_rsvd_sec_cnt, 1);
    bytes[bpb_off_num_fats] = num_fats;
    put16(bytes, bpb_off_root_ent_cnt, root_entries);
    put16(bytes, bpb_off_tot_sec16, @truncate(disk_blocks));
    put16(bytes, bpb_off_fat_sz16, fat_sectors);
    bytes[bpb_off_sig_lo] = bpb_sig_lo;
    bytes[bpb_off_sig_hi] = bpb_sig_hi;
}

const FakeLock = struct {
    acquired: u32 = 0,
    released: u32 = 0,
    depth: i32 = 0,
    max_depth: i32 = 0,
    wrong_ctx: u32 = 0,
};

var fake: FakeLock = .{};

fn fakeAcquire(ctx: ?*anyopaque) callconv(.c) void {
    if (ctx != @as(?*anyopaque, &fake)) {
        fake.wrong_ctx += 1;
        return;
    }
    fake.acquired += 1;
    fake.depth += 1;
    if (fake.depth > fake.max_depth) {
        fake.max_depth = fake.depth;
    }
}

fn fakeRelease(ctx: ?*anyopaque) callconv(.c) void {
    if (ctx != @as(?*anyopaque, &fake)) {
        fake.wrong_ctx += 1;
        return;
    }
    fake.released += 1;
    fake.depth -= 1;
}

const lock_binding = c.Ra8FsLock{
    .acquire = fakeAcquire,
    .release = fakeRelease,
    .ctx = &fake,
};

fn resetCounts() void {
    fake.acquired = 0;
    fake.released = 0;
    fake.depth = 0;
    fake.max_depth = 0;
}

fn expectBrackets(want: u32) !void {
    try std.testing.expectEqual(want, fake.acquired);
    try std.testing.expectEqual(fake.acquired, fake.released);
    try std.testing.expectEqual(@as(i32, 0), fake.depth);
    try std.testing.expect(fake.max_depth <= 1);
    try std.testing.expectEqual(@as(u32, 0), fake.wrong_ctx);
    resetCounts();
}

fn fill(buf: []u8) void {
    for (buf, 0..) |*b, i| {
        const v: u32 = @as(u32, @intCast(i)) *% payload_stride +% payload_seed;
        b.* = @truncate(v);
    }
}

fn countCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = name;
    _ = attr;
    _ = size;
    const cnt: *u32 = @ptrCast(@alignCast(ctx orelse return));
    cnt.* += 1;
}

test "ra8_fs_set_lock MC/DC: a half-filled binding is refused" {
    defer {
        _ = c.ra8_fs_set_lock(null);
        resetCounts();
        fake.wrong_ctx = 0;
    }
    fake.wrong_ctx = 0;

    const no_acquire = c.Ra8FsLock{
        .acquire = null,
        .release = fakeRelease,
        .ctx = &fake,
    };
    const no_release = c.Ra8FsLock{
        .acquire = fakeAcquire,
        .release = null,
        .ctx = &fake,
    };

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_set_lock(&no_acquire));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_set_lock(&no_release));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(&lock_binding));

    resetCounts();
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_stat(null, "/", &st));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(null));
}

test "no binding installed -> no callback" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(null));
    resetCounts();
    fake.wrong_ctx = 0;

    try buildVolume();
    defer freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));

    try std.testing.expectEqual(@as(u32, 0), fake.acquired);
    try std.testing.expectEqual(@as(u32, 0), fake.released);
}

test "volume + directory calls are bracketed exactly once" {
    defer {
        _ = c.ra8_fs_set_lock(null);
        resetCounts();
    }
    fake.wrong_ctx = 0;

    try buildVolume();
    defer freeVolume();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(&lock_binding));
    resetCounts();

    const opts = c.Ra8FsFormatOpts{ .type = c.k_ra8_fs_type_fat16, .label = "LOCKED" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));
    try expectBrackets(expected_brackets);

    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    try expectBrackets(expected_brackets);
    const mount = h.?;
    errdefer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/DIR"));
    try expectBrackets(expected_brackets);

    var payload: [payload_bytes]u8 = @splat(0);
    fill(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/A.BIN", &payload, payload_bytes));
    resetCounts();

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/A.BIN", &st));
    try expectBrackets(expected_brackets);

    var entries: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", countCb, &entries));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(mount, "/A.BIN", "/B.BIN"));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/B.BIN"));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
    h = null;
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(null));
}

test "file calls are bracketed exactly once" {
    defer {
        _ = c.ra8_fs_set_lock(null);
        resetCounts();
    }
    fake.wrong_ctx = 0;

    try buildVolume();
    defer freeVolume();
    const opts = c.Ra8FsFormatOpts{ .type = c.k_ra8_fs_type_fat16, .label = "LOCKED" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(&lock_binding));
    resetCounts();

    var payload: [payload_bytes]u8 = @splat(0);
    fill(&payload);
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/A.BIN", c.k_ra8_fs_mode_write, &f));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, payload_bytes));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, 0));
    try expectBrackets(expected_brackets);

    var at: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &at));
    try expectBrackets(expected_brackets);

    var sz: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try expectBrackets(expected_brackets);

    var back: [payload_bytes]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &back, payload_bytes, &got));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(null));
}

test "write_file is one bracket, not four" {
    defer {
        _ = c.ra8_fs_set_lock(null);
        resetCounts();
    }
    fake.wrong_ctx = 0;

    try buildVolume();
    defer freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(&lock_binding));
    resetCounts();

    var payload: [payload_bytes]u8 = @splat(0);
    fill(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/WHOLE.BIN", &payload, payload_bytes));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(null));
}

test "volume-call error returns release the lock" {
    defer {
        _ = c.ra8_fs_set_lock(null);
        resetCounts();
    }
    fake.wrong_ctx = 0;

    try buildVolume();
    defer freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(&lock_binding));
    resetCounts();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_format(null, null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_mount(null, null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_unmount(null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_write_file(null, null, null, 0));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_listdir(null, null, null, null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_mkdir(null, null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_unlink(null, null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_rename(null, null, null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_stat(mount, null, null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(null));
}

test "file-call error returns release the lock" {
    defer {
        _ = c.ra8_fs_set_lock(null);
        resetCounts();
    }
    fake.wrong_ctx = 0;

    try buildVolume();
    defer freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(&lock_binding));
    resetCounts();

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(mount, "/MISSING.BIN", c.k_ra8_fs_mode_read, &f));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_close(null));
    try expectBrackets(expected_brackets);

    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_read(null, null, 0, &got));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_write(null, null, 0));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_seek(null, 0));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_tell(null, null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_size(null, null));
    try expectBrackets(expected_brackets);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(null));
}

test "set_lock(nullptr) removes the binding" {
    defer {
        _ = c.ra8_fs_set_lock(null);
        resetCounts();
    }
    fake.wrong_ctx = 0;

    try buildVolume();
    defer freeVolume();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(&lock_binding));
    resetCounts();

    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    try std.testing.expectEqual(expected_brackets, fake.acquired);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_lock(null));
    resetCounts();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));
    try std.testing.expectEqual(@as(u32, 0), fake.acquired);
    try std.testing.expectEqual(@as(u32, 0), fake.released);
}
