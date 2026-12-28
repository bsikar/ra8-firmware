// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `lx_fs_vfs_e2e`.

const std = @import("std");
const c = @import("special_host_api");

const e2e_sector_bytes: u32 = 512;
const e2e_book_bytes: u32 = 8192;
const e2e_stage_bytes: u32 = 4096;
const e2e_chunk: u32 = 512;
const e2e_ws_bytes: usize = 16384;
const e2e_list_cap: usize = 8;
const e2e_name_cap: usize = 64;

const E2eWorkspace = extern union {
    alignment: c.MaxAlign,
    bytes: [e2e_ws_bytes]u8,
};

const E2eExpect = struct {
    bytes: [*]const u8,
    length: u32,
};

const E2eListing = struct {
    names: [e2e_list_cap][e2e_name_cap]u8 = @splat(@splat(0)),
    count: u32 = 0,
};

var nor_flash: c.LX_NOR_FLASH = .{};
var backend: c.Ra8FsBackend = std.mem.zeroes(c.Ra8FsBackend);
var state_mount: ?*c.Ra8FsMount = null;
var book: [e2e_book_bytes]u8 = @splat(0);
var stage: [e2e_stage_bytes]u8 = @splat(0);
var file_ws: E2eWorkspace = .{ .bytes = @splat(0) };
var dir_ws: E2eWorkspace = .{ .bytes = @splat(0) };
var txn_ws: E2eWorkspace = .{ .bytes = @splat(0) };

fn seedPayloads() void {
    for (&book, 0..) |*dst, i| {
        dst.* = @truncate((i * 31) + 7);
    }
    for (&stage, 0..) |*dst, i| {
        dst.* = @truncate((i * 17) + 91);
    }
}

fn bringUp(out_fs: *c.FwFs, out_state: *c.FwFsRa8VfsState) !void {
    seedPayloads();
    try std.testing.expectEqual(
        @as(c.UINT, c.LX_SUCCESS),
        c.lx_nor_flash_format(&nor_flash, @constCast("fake_nor"), c.lx_nor_fake_ram_init, null),
    );
    try std.testing.expectEqual(
        @as(c.UINT, c.LX_SUCCESS),
        c.lx_nor_flash_open(&nor_flash, @constCast("fake_nor"), c.lx_nor_fake_ram_init),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.lx_fs_backend_bind(&nor_flash, &backend));
    const format: c.Ra8FsFormatOpts = .{
        .type = c.k_ra8_fs_type_fat12,
        .label = "E2E",
        .sectors_per_cluster = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &format));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &state_mount));
    try std.testing.expect(state_mount != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("flash", state_mount));
    out_fs.* = .{};
    out_state.* = .{};
    const cfg: c.FwFsRa8VfsCfg = .{
        .mount_name = "flash",
        .mount = state_mount,
        .removable_media = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_ra8_vfs_init(out_fs, out_state, &cfg));
    try std.testing.expect(out_fs.caps.file_workspace_bytes <= file_ws.bytes.len);
    try std.testing.expect(out_fs.caps.directory_workspace_bytes <= dir_ws.bytes.len);
    try std.testing.expect(out_fs.caps.transaction_workspace_bytes <= txn_ws.bytes.len);
}

fn tearDown() !void {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unmount("flash"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(state_mount));
    state_mount = null;
    try std.testing.expectEqual(@as(c.UINT, c.LX_SUCCESS), c.lx_nor_flash_close(&nor_flash));
}

fn writeBook(fs: *c.FwFs) !void {
    var file: c.FwFsFile = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            "/books/demo.cbz",
            c.k_fw_fs_open_create_new,
            &file,
            &file_ws.bytes,
            file_ws.bytes.len,
        ),
    );
    var off: u32 = 0;
    while (off < e2e_book_bytes) : (off += e2e_chunk) {
        var written: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_write(&file, @ptrCast(&book[off]), e2e_chunk, &written));
        try std.testing.expectEqual(e2e_chunk, written);
    }
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_file_size(&file, &size));
    try std.testing.expectEqual(@as(u64, e2e_book_bytes), size);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));
}

fn validateStage(ctx: ?*anyopaque, staged: ?*c.FwFsFile) callconv(.c) c.Ra8Err {
    const want: *const E2eExpect = @ptrCast(@alignCast(ctx.?));
    var buf: [e2e_chunk]u8 = undefined;
    var off: u32 = 0;
    while (true) {
        var got: u32 = 0;
        if (c.fw_fs_read(staged, &buf, buf.len, &got) != c.k_ra8_ok) {
            return c.k_ra8_err_invalid_arg;
        }
        if (got == 0) {
            break;
        }
        if ((off + got) > want.length) {
            return c.k_ra8_err_invalid_arg;
        }
        if (!std.mem.eql(u8, buf[0..got], want.bytes[off .. off + got])) {
            return c.k_ra8_err_invalid_arg;
        }
        off += got;
    }
    return if (off == want.length) c.k_ra8_ok else c.k_ra8_err_invalid_arg;
}

fn captureEntry(
    ctx: ?*anyopaque,
    entry: ?*const c.FwFsDirent,
    out_continue: ?*bool,
) callconv(.c) c.Ra8Err {
    const listing: *E2eListing = @ptrCast(@alignCast(ctx.?));
    const name_len: usize = entry.?.*.name_bytes;
    if ((listing.count < e2e_list_cap) and (name_len < e2e_name_cap)) {
        @memcpy(listing.names[listing.count][0..name_len], entry.?.*.name.?[0..name_len]);
        listing.names[listing.count][name_len] = 0;
        listing.count += 1;
    }
    out_continue.?.* = true;
    return c.k_ra8_ok;
}

fn listingHas(listing: *const E2eListing, name: []const u8) bool {
    for (0..listing.count) |i| {
        if (std.mem.eql(u8, std.mem.sliceTo(&listing.names[i], 0), name)) {
            return true;
        }
    }
    return false;
}

test "lx_fs_vfs_e2e: FAT12 mounts over LevelX NOR" {
    var fs: c.FwFs = .{};
    var state: c.FwFsRa8VfsState = .{};
    try bringUp(&fs, &state);
    var block_count: u64 = 0;
    var block_size: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, backend.get_capacity.?(backend.ctx, &block_count, &block_size));
    try std.testing.expect(block_count > 0);
    try std.testing.expectEqual(e2e_sector_bytes, block_size);
    var stat: c.FwFsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books", &stat));
    try std.testing.expect(!stat.exists);
    try tearDown();
}

test "lx_fs_vfs_e2e: reader write/read roundtrip" {
    var fs: c.FwFs = .{};
    var state: c.FwFsRa8VfsState = .{};
    try bringUp(&fs, &state);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books"));
    try writeBook(&fs);
    var file: c.FwFsFile = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            "/books/demo.cbz",
            c.k_fw_fs_open_read,
            &file,
            &file_ws.bytes,
            file_ws.bytes.len,
        ),
    );
    var buf: [e2e_chunk]u8 = undefined;
    var total: u32 = 0;
    while (true) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_read(&file, &buf, buf.len, &got));
        if (got == 0) {
            break;
        }
        try std.testing.expect((total + got) <= e2e_book_bytes);
        try std.testing.expectEqualSlices(u8, book[total .. total + got], buf[0..got]);
        total += got;
    }
    try std.testing.expectEqual(e2e_book_bytes, total);
    var tell: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_tell(&file, &tell));
    try std.testing.expectEqual(@as(u64, e2e_book_bytes), tell);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));
    var again: c.FwFsFile = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_exists,
        c.fw_fs_open(
            &fs.streams,
            "/books/demo.cbz",
            c.k_fw_fs_open_create_new,
            &again,
            &file_ws.bytes,
            file_ws.bytes.len,
        ),
    );
    try tearDown();
}

test "lx_fs_vfs_e2e: stat, listdir, cursor, space" {
    var fs: c.FwFs = .{};
    var state: c.FwFsRa8VfsState = .{};
    try bringUp(&fs, &state);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books"));
    try writeBook(&fs);
    var stat: c.FwFsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books/demo.cbz", &stat));
    try std.testing.expect(stat.exists);
    try std.testing.expectEqual(c.k_fw_fs_node_file, stat.type);
    try std.testing.expectEqual(@as(u64, e2e_book_bytes), stat.size_bytes);

    var listing: E2eListing = .{};
    var count: u32 = 0;
    var done: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_listdir(
            &fs.names,
            "/books",
            e2e_list_cap,
            captureEntry,
            &listing,
            &count,
            &done,
        ),
    );
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expect(done);
    try std.testing.expect(listingHas(&listing, "demo.cbz"));

    var dir: c.FwFsDir = .{};
    var ent: c.FwFsDirentValue = .{};
    var have: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_dir_open(&fs.names, "/", &dir, &dir_ws.bytes, dir_ws.bytes.len),
    );
    var saw_books = false;
    while (true) {
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_dir_next(&dir, &ent, &have));
        if (!have) {
            break;
        }
        if (std.mem.eql(u8, std.mem.sliceTo(&ent.name, 0), "books") and
            (ent.type == c.k_fw_fs_node_directory))
        {
            saw_books = true;
        }
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_dir_close(&dir));
    try std.testing.expect(saw_books);

    var space: c.FwFsSpace = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_space(&fs.names, &space));
    try std.testing.expect(space.total_bytes > 0);
    try std.testing.expect(space.used_bytes > 0);
    try std.testing.expect(space.free_bytes < space.total_bytes);
    try tearDown();
}

test "lx_fs_vfs_e2e: staged transaction publishes" {
    var fs: c.FwFs = .{};
    var state: c.FwFsRa8VfsState = .{};
    try bringUp(&fs, &state);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books"));

    var txn: c.FwFsTransaction = .{};
    const expect: E2eExpect = .{ .bytes = &stage, .length = e2e_stage_bytes };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/books/demo2.cbz",
            c.k_fw_fs_txn_create_new,
            &txn,
            &txn_ws.bytes,
            txn_ws.bytes.len,
        ),
    );
    try std.testing.expect(txn.active);
    var off: u32 = 0;
    while (off < e2e_stage_bytes) : (off += e2e_chunk) {
        var written: u32 = 0;
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.fw_fs_transaction_write(&txn, @ptrCast(&stage[off]), e2e_chunk, &written),
        );
        try std.testing.expectEqual(e2e_chunk, written);
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_validate(&txn, validateStage, @constCast(&expect)),
    );
    var published: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_commit(&txn, &published));
    try std.testing.expect(published);

    var file: c.FwFsFile = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            "/books/demo2.cbz",
            c.k_fw_fs_open_read,
            &file,
            &file_ws.bytes,
            file_ws.bytes.len,
        ),
    );
    var buf: [e2e_chunk]u8 = undefined;
    var total: u32 = 0;
    while (true) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_read(&file, &buf, buf.len, &got));
        if (got == 0) {
            break;
        }
        try std.testing.expect((total + got) <= e2e_stage_bytes);
        try std.testing.expectEqualSlices(u8, stage[total .. total + got], buf[0..got]);
        total += got;
    }
    try std.testing.expectEqual(e2e_stage_bytes, total);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));

    var dropped: c.FwFsTransaction = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/books/demo3.cbz",
            c.k_fw_fs_txn_create_new,
            &dropped,
            &txn_ws.bytes,
            txn_ws.bytes.len,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_abort(&dropped));
    var stat: c.FwFsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books/demo3.cbz", &stat));
    try std.testing.expect(!stat.exists);
    try tearDown();
}

test "lx_fs_vfs_e2e: unlink, rmdir, clean unmount" {
    var fs: c.FwFs = .{};
    var state: c.FwFsRa8VfsState = .{};
    try bringUp(&fs, &state);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books"));
    try writeBook(&fs);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/books/demo.cbz"));
    var stat: c.FwFsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books/demo.cbz", &stat));
    try std.testing.expect(!stat.exists);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_rmdir(&fs.names, "/books"));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books", &stat));
    try std.testing.expect(!stat.exists);
    try tearDown();
}
