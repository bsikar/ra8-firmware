// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_vfs_port_demo_consumer.c`.

const std = @import("std");
const c = @import("special_host_test_compat");

const k_consumer_disk_blocks: u32 = 512;
const k_consumer_file_work: usize = 64;
const k_consumer_txn_work: usize = 2048;
const k_consumer_dir_work: usize = 1024;

const k_consumer_payload = [_]u8{ 0x52, 0x41, 0x38, 0x44, 0x32, 0x21 };
const k_consumer_staged = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };

const k_consumer_dir: [*c]const u8 = "/books";
const k_consumer_file: [*c]const u8 = "/books/a.bin";
const k_consumer_leaf: []const u8 = "a.bin";
const k_consumer_published: [*c]const u8 = "/books/staged.bin";
const k_consumer_escape: [*c]const u8 = "/../escape";
const k_consumer_mount_name: [*c]const u8 = "ram";

var s_disk: [k_consumer_disk_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);

var s_file_work: [k_consumer_file_work]u8 align(16) = @splat(0);
var s_dir_work: [k_consumer_dir_work]u8 align(16) = @splat(0);
var s_txn_work: [k_consumer_txn_work]u8 align(16) = @splat(0);

var s_blockdev: c.ra8_io_blockdev_t = std.mem.zeroes(c.ra8_io_blockdev_t);
var s_ram_state: c.ra8_io_blockdev_ram_state_t = std.mem.zeroes(c.ra8_io_blockdev_ram_state_t);
var s_backend: c.ra8_fs_backend_t = std.mem.zeroes(c.ra8_fs_backend_t);
var s_mount: ?*c.ra8_fs_mount_t = null;
var s_fs: c.fw_fs_t = std.mem.zeroes(c.fw_fs_t);
var s_adapter: c.fw_fs_ra8_vfs_state_t = std.mem.zeroes(c.fw_fs_ra8_vfs_state_t);

fn internalBind() !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_ram_init(&s_blockdev, &s_ram_state, &s_disk, k_consumer_disk_blocks, false),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_as_fs_backend(&s_blockdev, &s_backend));

    const format: c.ra8_fs_format_opts_t = .{
        .type = c.k_ra8_fs_type_fat12,
        .label = "PORT",
        .sectors_per_cluster = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &format));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &s_mount));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_mount(k_consumer_mount_name, s_mount));

    const cfg: c.fw_fs_ra8_vfs_cfg_t = .{
        .mount_name = k_consumer_mount_name,
        .mount = s_mount,
        .removable_media = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_ra8_vfs_init(&s_fs, &s_adapter, &cfg));
}

fn internalValidateStage(ctx: ?*anyopaque, staged: ?*c.fw_fs_file_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    var actual: [k_consumer_staged.len]u8 = @splat(0);
    var got: u32 = 0;
    const err = c.fw_fs_read(staged, &actual, @intCast(actual.len), &got);
    if (err != c.k_ra8_ok) {
        return err;
    }
    const exact = (got == k_consumer_staged.len) and std.mem.eql(u8, &actual, &k_consumer_staged);
    return if (exact) c.k_ra8_ok else c.k_ra8_err_invalid_arg;
}

test "vfs_port_demo consumer: caps honest, workspaces fit and aligned" {
    try internalBind();

    var caps: c.fw_fs_caps_t = std.mem.zeroes(c.fw_fs_caps_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_get_caps(&s_fs, &caps));

    const required: u32 = @as(u32, c.k_fw_fs_cap_namespace) |
        @as(u32, c.k_fw_fs_cap_stream) |
        @as(u32, c.k_fw_fs_cap_transactions);
    const refused: u32 = @as(u32, c.k_fw_fs_cap_durable_file_sync) |
        @as(u32, c.k_fw_fs_cap_durable_directory_sync) |
        @as(u32, c.k_fw_fs_cap_atomic_replace) |
        @as(u32, c.k_fw_fs_cap_symlinks);

    try std.testing.expectEqual(required, caps.flags & required);
    try std.testing.expectEqual(@as(u32, 0), caps.flags & refused);
    try std.testing.expect(caps.file_workspace_bytes <= k_consumer_file_work);
    try std.testing.expect(caps.transaction_workspace_bytes <= k_consumer_txn_work);
    try std.testing.expect(caps.directory_workspace_bytes <= k_consumer_dir_work);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(&s_file_work) % caps.file_workspace_align);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(&s_txn_work) % caps.transaction_workspace_align);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(&s_dir_work) % caps.directory_workspace_align);
}

test "vfs_port_demo consumer: write/read round trip byte-exact" {
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&s_fs.names, k_consumer_dir));

    var file: c.fw_fs_file_t = std.mem.zeroes(c.fw_fs_file_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &s_fs.streams,
            k_consumer_file,
            c.k_fw_fs_open_write_truncate,
            &file,
            &s_file_work,
            @intCast(s_file_work.len),
        ),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_write(&file, &k_consumer_payload, @intCast(k_consumer_payload.len), &written),
    );
    try std.testing.expectEqual(@as(u32, k_consumer_payload.len), written);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(
            &s_fs.streams,
            k_consumer_file,
            c.k_fw_fs_open_read,
            &file,
            &s_file_work,
            @intCast(s_file_work.len),
        ),
    );
    var actual: [k_consumer_payload.len]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_read(&file, &actual, @intCast(actual.len), &got),
    );
    try std.testing.expectEqual(@as(u32, k_consumer_payload.len), got);
    try std.testing.expectEqualSlices(u8, &k_consumer_payload, &actual);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));

    var stat: c.fw_fs_stat_t = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&s_fs.names, k_consumer_file, &stat));
    try std.testing.expect(stat.exists);
    try std.testing.expectEqual(c.k_fw_fs_node_file, stat.type);
    try std.testing.expectEqual(@as(u64, k_consumer_payload.len), stat.size_bytes);
}

test "vfs_port_demo consumer: directory cursor finds the leaf once" {
    var cursor: c.fw_fs_dir_t = std.mem.zeroes(c.fw_fs_dir_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_dir_open(&s_fs.names, k_consumer_dir, &cursor, &s_dir_work, @intCast(s_dir_work.len)),
    );

    var matched: u32 = 0;
    var seen: u32 = 0;
    while (true) {
        var entry: c.fw_fs_dirent_value_t = std.mem.zeroes(c.fw_fs_dirent_value_t);
        var present = false;
        const err = c.fw_fs_dir_next(&cursor, &entry, &present);
        try std.testing.expectEqual(c.k_ra8_ok, err);
        if (!present) {
            break;
        }
        seen += 1;
        if (std.mem.eql(u8, std.mem.sliceTo(&entry.name, 0), k_consumer_leaf)) {
            matched += 1;
        }
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_dir_close(&cursor));
    try std.testing.expectEqual(@as(u32, 1), matched);
    try std.testing.expect(seen >= 1);
}

test "vfs_port_demo consumer: staged publish, second create_new refused" {
    var txn: c.fw_fs_transaction_t = std.mem.zeroes(c.fw_fs_transaction_t);
    @memset(&s_txn_work, 0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &s_fs.transactions,
            k_consumer_published,
            c.k_fw_fs_txn_create_new,
            &txn,
            &s_txn_work,
            @intCast(s_txn_work.len),
        ),
    );

    var written: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_write(&txn, &k_consumer_staged, @intCast(k_consumer_staged.len), &written),
    );
    try std.testing.expectEqual(@as(u32, k_consumer_staged.len), written);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_validate(&txn, internalValidateStage, null),
    );

    var published = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_commit(&txn, &published));
    try std.testing.expect(published);

    var again: c.fw_fs_transaction_t = std.mem.zeroes(c.fw_fs_transaction_t);
    const denied = c.fw_fs_transaction_begin(
        &s_fs.transactions,
        k_consumer_published,
        c.k_fw_fs_txn_create_new,
        &again,
        &s_txn_work,
        @intCast(s_txn_work.len),
    );
    try std.testing.expect(c.k_ra8_ok != denied);
    if (c.k_ra8_ok == denied) {
        _ = c.fw_fs_transaction_abort(&again);
    }

    var stat: c.fw_fs_stat_t = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&s_fs.names, k_consumer_published, &stat));
    try std.testing.expect(stat.exists);
    try std.testing.expectEqual(@as(u64, k_consumer_staged.len), stat.size_bytes);
}

test "vfs_port_demo consumer: /../escape refused access-denied" {
    var stat: c.fw_fs_stat_t = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(
        c.k_ra8_err_access_denied,
        c.fw_fs_stat(&s_fs.names, k_consumer_escape, &stat),
    );
}

test "vfs_port_demo consumer: unlink, release mount, unmount volume" {
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&s_fs.names, k_consumer_file));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&s_fs.names, k_consumer_published));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_unmount(k_consumer_mount_name));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(s_mount));
    s_mount = null;
}
