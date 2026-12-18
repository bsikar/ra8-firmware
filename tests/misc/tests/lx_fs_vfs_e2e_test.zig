// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_lx_fs_vfs_e2e.c`.

const std = @import("std");
const c = @import("special_host_test_compat");

const k_e2e_sector_bytes: u32 = 512;
const k_e2e_book_bytes: u32 = 8192;
const k_e2e_stage_bytes: u32 = 4096;
const k_e2e_chunk: u32 = 512;
const k_e2e_ws_bytes: usize = 16384;
const k_e2e_list_cap: usize = 8;
const k_e2e_name_cap: usize = 64;

const E2eWorkspace = extern union {
    alignment: c.max_align_t,
    bytes: [k_e2e_ws_bytes]u8,
};

const E2eExpect = struct {
    bytes: [*]const u8,
    length: u32,
};

const E2eListing = struct {
    names: [k_e2e_list_cap][k_e2e_name_cap]u8 = @splat(@splat(0)),
    count: u32 = 0,
};

var s_nor_flash: c.LX_NOR_FLASH = std.mem.zeroes(c.LX_NOR_FLASH);
var s_backend: c.ra8_fs_backend_t = std.mem.zeroes(c.ra8_fs_backend_t);
var s_mount: [*c]c.ra8_fs_mount_t = null;
var s_book: [k_e2e_book_bytes]u8 = @splat(0);
var s_stage: [k_e2e_stage_bytes]u8 = @splat(0);
var s_file_ws: E2eWorkspace = .{ .bytes = @splat(0) };
var s_dir_ws: E2eWorkspace = .{ .bytes = @splat(0) };
var s_txn_ws: E2eWorkspace = .{ .bytes = @splat(0) };

fn internalSeedPayloads() void {
    for (&s_book, 0..) |*dst, i| {
        dst.* = @truncate((i * 31) + 7);
    }
    for (&s_stage, 0..) |*dst, i| {
        dst.* = @truncate((i * 17) + 91);
    }
}

fn internalBringUp(out_fs: *c.fw_fs_t, out_state: *c.fw_fs_ra8_vfs_state_t) !void {
    internalSeedPayloads();
    try std.testing.expectEqual(
        @as(c.UINT, c.LX_SUCCESS),
        c.lx_nor_flash_format(&s_nor_flash, @constCast("fake_nor"), c.lx_nor_fake_ram_init, null),
    );
    try std.testing.expectEqual(
        @as(c.UINT, c.LX_SUCCESS),
        c.lx_nor_flash_open(&s_nor_flash, @constCast("fake_nor"), c.lx_nor_fake_ram_init),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.lx_fs_backend_bind(&s_nor_flash, &s_backend));
    const format: c.ra8_fs_format_opts_t = .{
        .type = c.k_ra8_fs_type_fat12,
        .label = "E2E",
        .sectors_per_cluster = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &format));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &s_mount));
    try std.testing.expect(s_mount != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount("flash", s_mount));
    out_fs.* = std.mem.zeroes(c.fw_fs_t);
    out_state.* = std.mem.zeroes(c.fw_fs_ra8_vfs_state_t);
    const cfg: c.fw_fs_ra8_vfs_cfg_t = .{
        .mount_name = "flash",
        .mount = s_mount,
        .removable_media = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_ra8_vfs_init(out_fs, out_state, &cfg));
    try std.testing.expect(out_fs.caps.file_workspace_bytes <= s_file_ws.bytes.len);
    try std.testing.expect(out_fs.caps.directory_workspace_bytes <= s_dir_ws.bytes.len);
    try std.testing.expect(out_fs.caps.transaction_workspace_bytes <= s_txn_ws.bytes.len);
}

fn internalTearDown() !void {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unmount("flash"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(s_mount));
    s_mount = null;
    try std.testing.expectEqual(@as(c.UINT, c.LX_SUCCESS), c.lx_nor_flash_close(&s_nor_flash));
}

fn internalWriteBook(fs: *c.fw_fs_t) !void {
    var file = std.mem.zeroes(c.fw_fs_file_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            "/books/demo.cbz",
            c.k_fw_fs_open_create_new,
            &file,
            &s_file_ws.bytes,
            s_file_ws.bytes.len,
        ),
    );
    var off: u32 = 0;
    while (off < k_e2e_book_bytes) : (off += k_e2e_chunk) {
        var written: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_write(&file, &s_book[off], k_e2e_chunk, &written));
        try std.testing.expectEqual(k_e2e_chunk, written);
    }
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_file_size(&file, &size));
    try std.testing.expectEqual(@as(u64, k_e2e_book_bytes), size);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));
}

fn internalValidateStage(ctx: ?*anyopaque, staged: [*c]c.fw_fs_file_t) callconv(.c) c.ra8_err_t {
    const want: *const E2eExpect = @ptrCast(@alignCast(ctx.?));
    var buf: [k_e2e_chunk]u8 = undefined;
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

fn internalCaptureEntry(
    ctx: ?*anyopaque,
    entry: [*c]const c.fw_fs_dirent_t,
    out_continue: [*c]bool,
) callconv(.c) c.ra8_err_t {
    const listing: *E2eListing = @ptrCast(@alignCast(ctx.?));
    const name_len: usize = entry.*.name_bytes;
    if ((listing.count < k_e2e_list_cap) and (name_len < k_e2e_name_cap)) {
        @memcpy(listing.names[listing.count][0..name_len], entry.*.name[0..name_len]);
        listing.names[listing.count][name_len] = 0;
        listing.count += 1;
    }
    out_continue.* = true;
    return c.k_ra8_ok;
}

fn internalListingHas(listing: *const E2eListing, name: []const u8) bool {
    for (0..listing.count) |i| {
        if (std.mem.eql(u8, std.mem.sliceTo(&listing.names[i], 0), name)) {
            return true;
        }
    }
    return false;
}

test "lx_fs_vfs_e2e: FAT12 mounts over LevelX NOR" {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_ra8_vfs_state_t);
    try internalBringUp(&fs, &state);
    var block_count: u64 = 0;
    var block_size: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, s_backend.get_capacity.?(s_backend.ctx, &block_count, &block_size));
    try std.testing.expect(block_count > 0);
    try std.testing.expectEqual(k_e2e_sector_bytes, block_size);
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books", &stat));
    try std.testing.expect(!stat.exists);
    try internalTearDown();
}

test "lx_fs_vfs_e2e: reader write/read roundtrip" {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_ra8_vfs_state_t);
    try internalBringUp(&fs, &state);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books"));
    try internalWriteBook(&fs);
    var file = std.mem.zeroes(c.fw_fs_file_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            "/books/demo.cbz",
            c.k_fw_fs_open_read,
            &file,
            &s_file_ws.bytes,
            s_file_ws.bytes.len,
        ),
    );
    var buf: [k_e2e_chunk]u8 = undefined;
    var total: u32 = 0;
    while (true) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_read(&file, &buf, buf.len, &got));
        if (got == 0) {
            break;
        }
        try std.testing.expect((total + got) <= k_e2e_book_bytes);
        try std.testing.expectEqualSlices(u8, s_book[total .. total + got], buf[0..got]);
        total += got;
    }
    try std.testing.expectEqual(k_e2e_book_bytes, total);
    var tell: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_tell(&file, &tell));
    try std.testing.expectEqual(@as(u64, k_e2e_book_bytes), tell);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));
    var again = std.mem.zeroes(c.fw_fs_file_t);
    try std.testing.expectEqual(
        c.k_ra8_err_exists,
        c.fw_fs_open(
            &fs.streams,
            "/books/demo.cbz",
            c.k_fw_fs_open_create_new,
            &again,
            &s_file_ws.bytes,
            s_file_ws.bytes.len,
        ),
    );
    try internalTearDown();
}

test "lx_fs_vfs_e2e: stat, listdir, cursor, space" {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_ra8_vfs_state_t);
    try internalBringUp(&fs, &state);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books"));
    try internalWriteBook(&fs);
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books/demo.cbz", &stat));
    try std.testing.expect(stat.exists);
    try std.testing.expectEqual(c.k_fw_fs_node_file, stat.type);
    try std.testing.expectEqual(@as(u64, k_e2e_book_bytes), stat.size_bytes);

    var listing: E2eListing = .{};
    var count: u32 = 0;
    var done: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_listdir(
            &fs.names,
            "/books",
            k_e2e_list_cap,
            internalCaptureEntry,
            &listing,
            &count,
            &done,
        ),
    );
    try std.testing.expectEqual(@as(u32, 1), count);
    try std.testing.expect(done);
    try std.testing.expect(internalListingHas(&listing, "demo.cbz"));

    var dir = std.mem.zeroes(c.fw_fs_dir_t);
    var ent = std.mem.zeroes(c.fw_fs_dirent_value_t);
    var have: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_dir_open(&fs.names, "/", &dir, &s_dir_ws.bytes, s_dir_ws.bytes.len),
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

    var space = std.mem.zeroes(c.fw_fs_space_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_space(&fs.names, &space));
    try std.testing.expect(space.total_bytes > 0);
    try std.testing.expect(space.used_bytes > 0);
    try std.testing.expect(space.free_bytes < space.total_bytes);
    try internalTearDown();
}

test "lx_fs_vfs_e2e: staged transaction publishes" {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_ra8_vfs_state_t);
    try internalBringUp(&fs, &state);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books"));

    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    const expect: E2eExpect = .{ .bytes = &s_stage, .length = k_e2e_stage_bytes };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/books/demo2.cbz",
            c.k_fw_fs_txn_create_new,
            &txn,
            &s_txn_ws.bytes,
            s_txn_ws.bytes.len,
        ),
    );
    try std.testing.expect(txn.active);
    var off: u32 = 0;
    while (off < k_e2e_stage_bytes) : (off += k_e2e_chunk) {
        var written: u32 = 0;
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.fw_fs_transaction_write(&txn, &s_stage[off], k_e2e_chunk, &written),
        );
        try std.testing.expectEqual(k_e2e_chunk, written);
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_validate(&txn, internalValidateStage, @constCast(&expect)),
    );
    var published: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_commit(&txn, &published));
    try std.testing.expect(published);

    var file = std.mem.zeroes(c.fw_fs_file_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            "/books/demo2.cbz",
            c.k_fw_fs_open_read,
            &file,
            &s_file_ws.bytes,
            s_file_ws.bytes.len,
        ),
    );
    var buf: [k_e2e_chunk]u8 = undefined;
    var total: u32 = 0;
    while (true) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_read(&file, &buf, buf.len, &got));
        if (got == 0) {
            break;
        }
        try std.testing.expect((total + got) <= k_e2e_stage_bytes);
        try std.testing.expectEqualSlices(u8, s_stage[total .. total + got], buf[0..got]);
        total += got;
    }
    try std.testing.expectEqual(k_e2e_stage_bytes, total);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));

    var dropped = std.mem.zeroes(c.fw_fs_transaction_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/books/demo3.cbz",
            c.k_fw_fs_txn_create_new,
            &dropped,
            &s_txn_ws.bytes,
            s_txn_ws.bytes.len,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_abort(&dropped));
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books/demo3.cbz", &stat));
    try std.testing.expect(!stat.exists);
    try internalTearDown();
}

test "lx_fs_vfs_e2e: unlink, rmdir, clean unmount" {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_ra8_vfs_state_t);
    try internalBringUp(&fs, &state);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, "/books"));
    try internalWriteBook(&fs);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/books/demo.cbz"));
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books/demo.cbz", &stat));
    try std.testing.expect(!stat.exists);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_rmdir(&fs.names, "/books"));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/books", &stat));
    try std.testing.expect(!stat.exists);
    try internalTearDown();
}
