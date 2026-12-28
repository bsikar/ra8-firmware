// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `vfs_port_demo_consumer`.

const std = @import("std");
const c = @import("special_host_api");

const consumer_disk_blocks: u32 = 512;
const consumer_file_work: usize = 64;
const consumer_txn_work: usize = 2048;
const consumer_dir_work: usize = 1024;

const consumer_payload = [_]u8{ 0x52, 0x41, 0x38, 0x44, 0x32, 0x21 };
const consumer_staged = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };

const consumer_dir: [:0]const u8 = "/books";
const consumer_file: [:0]const u8 = "/books/a.bin";
const consumer_leaf: []const u8 = "a.bin";
const consumer_published: [:0]const u8 = "/books/staged.bin";
const consumer_escape: [:0]const u8 = "/../escape";
const consumer_mount_name: [:0]const u8 = "ram";

var disk: [consumer_disk_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);

var file_work: [consumer_file_work]u8 align(16) = @splat(0);
var dir_work: [consumer_dir_work]u8 align(16) = @splat(0);
var txn_work: [consumer_txn_work]u8 align(16) = @splat(0);

var blockdev: c.Ra8IoBlockdev = .{};
var ram_state: c.Ra8IoBlockdevRamState = .{};
var backend: c.Ra8FsBackend = std.mem.zeroes(c.Ra8FsBackend);
var state_mount: ?*c.Ra8FsMount = null;
var fs: c.FwFs = .{};
var adapter: c.FwFsRa8VfsState = .{};

fn bind() !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_ram_init(&blockdev, &ram_state, &disk, consumer_disk_blocks, false),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_as_fs_backend(&blockdev, &backend));

    const format: c.Ra8FsFormatOpts = .{
        .type = c.k_ra8_fs_type_fat12,
        .label = "PORT",
        .sectors_per_cluster = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &format));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &state_mount));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount(consumer_mount_name.ptr, state_mount));

    const cfg: c.FwFsRa8VfsCfg = .{
        .mount_name = consumer_mount_name.ptr,
        .mount = state_mount,
        .removable_media = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_ra8_vfs_init(&fs, &adapter, &cfg));
}

fn validateStage(ctx: ?*anyopaque, staged: ?*c.FwFsFile) callconv(.c) c.Ra8Err {
    _ = ctx;
    var actual: [consumer_staged.len]u8 = @splat(0);
    var got: u32 = 0;
    const err = c.fw_fs_read(staged, &actual, @intCast(actual.len), &got);
    if (err != c.k_ra8_ok) {
        return err;
    }
    const exact = (got == consumer_staged.len) and std.mem.eql(u8, &actual, &consumer_staged);
    return if (exact) c.k_ra8_ok else c.k_ra8_err_invalid_arg;
}

test "vfs_port_demo consumer: caps honest, workspaces fit and aligned" {
    try bind();

    var caps: c.FwFsCaps = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_get_caps(&fs, &caps));

    const required: u32 = @as(u32, c.k_fw_fs_cap_namespace) |
        @as(u32, c.k_fw_fs_cap_stream) |
        @as(u32, c.k_fw_fs_cap_transactions);
    const refused: u32 = @as(u32, c.k_fw_fs_cap_durable_file_sync) |
        @as(u32, c.k_fw_fs_cap_durable_directory_sync) |
        @as(u32, c.k_fw_fs_cap_atomic_replace) |
        @as(u32, c.k_fw_fs_cap_symlinks);

    try std.testing.expectEqual(required, caps.flags & required);
    try std.testing.expectEqual(@as(u32, 0), caps.flags & refused);
    try std.testing.expect(caps.file_workspace_bytes <= consumer_file_work);
    try std.testing.expect(caps.transaction_workspace_bytes <= consumer_txn_work);
    try std.testing.expect(caps.directory_workspace_bytes <= consumer_dir_work);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(&file_work) % caps.file_workspace_align);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(&txn_work) % caps.transaction_workspace_align);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(&dir_work) % caps.directory_workspace_align);
}

test "vfs_port_demo consumer: write/read round trip byte-exact" {
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, consumer_dir.ptr));

    var file: c.FwFsFile = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            consumer_file.ptr,
            c.k_fw_fs_open_write_truncate,
            &file,
            &file_work,
            @intCast(file_work.len),
        ),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_write(&file, &consumer_payload, @intCast(consumer_payload.len), &written),
    );
    try std.testing.expectEqual(@as(u32, consumer_payload.len), written);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &fs.streams,
            consumer_file.ptr,
            c.k_fw_fs_open_read,
            &file,
            &file_work,
            @intCast(file_work.len),
        ),
    );
    var actual: [consumer_payload.len]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_read(&file, &actual, @intCast(actual.len), &got),
    );
    try std.testing.expectEqual(@as(u32, consumer_payload.len), got);
    try std.testing.expectEqualSlices(u8, &consumer_payload, &actual);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));

    var stat: c.FwFsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, consumer_file.ptr, &stat));
    try std.testing.expect(stat.exists);
    try std.testing.expectEqual(c.k_fw_fs_node_file, stat.type);
    try std.testing.expectEqual(@as(u64, consumer_payload.len), stat.size_bytes);
}

test "vfs_port_demo consumer: directory cursor finds the leaf once" {
    var cursor: c.FwFsDir = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_dir_open(&fs.names, consumer_dir.ptr, &cursor, &dir_work, @intCast(dir_work.len)),
    );

    var matched: u32 = 0;
    var seen: u32 = 0;
    while (true) {
        var entry: c.FwFsDirentValue = .{};
        var present = false;
        const err = c.fw_fs_dir_next(&cursor, &entry, &present);
        try std.testing.expectEqual(c.k_ra8_ok, err);
        if (!present) {
            break;
        }
        seen += 1;
        if (std.mem.eql(u8, std.mem.sliceTo(&entry.name, 0), consumer_leaf)) {
            matched += 1;
        }
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_dir_close(&cursor));
    try std.testing.expectEqual(@as(u32, 1), matched);
    try std.testing.expect(seen >= 1);
}

test "vfs_port_demo consumer: staged publish, second create_new refused" {
    var txn: c.FwFsTransaction = .{};
    @memset(&txn_work, 0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            consumer_published.ptr,
            c.k_fw_fs_txn_create_new,
            &txn,
            &txn_work,
            @intCast(txn_work.len),
        ),
    );

    var written: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_write(&txn, &consumer_staged, @intCast(consumer_staged.len), &written),
    );
    try std.testing.expectEqual(@as(u32, consumer_staged.len), written);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_validate(&txn, validateStage, null),
    );

    var published = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_commit(&txn, &published));
    try std.testing.expect(published);

    var again: c.FwFsTransaction = .{};
    const denied = c.fw_fs_transaction_begin(
        &fs.transactions,
        consumer_published.ptr,
        c.k_fw_fs_txn_create_new,
        &again,
        &txn_work,
        @intCast(txn_work.len),
    );
    try std.testing.expect(c.k_ra8_ok != denied);
    if (c.k_ra8_ok == denied) {
        _ = c.fw_fs_transaction_abort(&again);
    }

    var stat: c.FwFsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, consumer_published.ptr, &stat));
    try std.testing.expect(stat.exists);
    try std.testing.expectEqual(@as(u64, consumer_staged.len), stat.size_bytes);
}

test "vfs_port_demo consumer: /../escape refused access-denied" {
    var stat: c.FwFsStat = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_access_denied,
        c.fw_fs_stat(&fs.names, consumer_escape.ptr, &stat),
    );
}

test "vfs_port_demo consumer: unlink, release mount, unmount volume" {
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, consumer_file.ptr));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, consumer_published.ptr));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unmount(consumer_mount_name.ptr));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(state_mount));
    state_mount = null;
}
