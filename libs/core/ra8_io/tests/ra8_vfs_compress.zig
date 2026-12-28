// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const fw_core = @import("fw_core");
const fw_compress = @import("fw_compress");
const fw_fs = @import("fw_fs");
const ra8_io = @import("ra8_io");
const ra8_usb_pal = @import("ra8_usb_pal");

const err_code = fw_core.err;
const fs_abi = fw_fs.abi;
const io_abi = ra8_io.abi;
const usb_abi = ra8_usb_pal.abi;

const test_disk_blocks: u32 = 16384;
const test_payload_bytes: u32 = 4096;
const test_blob_cap: u32 = 8192;
const test_seed_mul: u32 = 31;
const test_pattern_mod: u32 = 7;
const test_bad_channel: u8 = 200;

var payload_buf: [test_payload_bytes]u8 = @splat(0);
var scratch_buf: [fw_compress.k_ra8_compress_scratch_bytes]u8 align(8) = @splat(0);
var blob_buf: [test_blob_cap]u8 = @splat(0);
var restored_buf: [test_payload_bytes]u8 = @splat(0);

var ram_disk: [@as(usize, test_disk_blocks) * @as(usize, ra8_io.block_bytes)]u8 = @splat(0);
var ram_state: ra8_io.BlockdevRamState = .{};
var block_dev: ra8_io.Blockdev = ra8_io.Blockdev{};
var fs_backend: fw_fs.Backend = .{};
var mount_handle: ?*fw_fs.Mount = null;

fn fillPayload() void {
    for (0..k_t_payload) |i| {
        payload_buf[i] = @intCast((@as(u32, @intCast(i)) * test_seed_mul) % test_pattern_mod);
    }
}

fn setupRamMount() !void {
    if (mount_handle) |mnt| {
        _ = fs_abi.ra8_fs_unmount(mnt);
        mount_handle = null;
    }
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_vfs_init());
    _ = io_abi.ra8_io_blockdev_ram_init(&block_dev, &ram_state, &ram_disk, test_disk_blocks, false);
    _ = io_abi.ra8_io_blockdev_as_fs_backend(&block_dev, &fs_backend);
    const opts: fw_fs.FormatOpts = .{
        .type = fw_fs.fs_type_fat16,
        .label = "RBKZ",
    };
    try std.testing.expectEqual(err_code.k_ra8_ok, fs_abi.ra8_fs_format(&fs_backend, &opts));
    try std.testing.expectEqual(err_code.k_ra8_ok, fs_abi.ra8_fs_mount(&fs_backend, &mount_handle));
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_vfs_mount("ram", mount_handle));
}

fn vcWrite(
    path: ?[*:0]const u8,
    payload: ?[*]const u8,
    scratch: ?*anyopaque,
    scap: u32,
    blob: ?[*]u8,
    out: ?*u32,
) err_code.Err {
    return io_abi.ra8_vfs_compress_write(
        path,
        payload,
        test_payload_bytes,
        scratch,
        scap,
        blob,
        blob_buf.len,
        out,
    );
}

test "vfs compress round-trip" {
    fillPayload();
    try setupRamMount();

    var blob_len: u32 = 0;
    try std.testing.expectEqual(
        err_code.k_ra8_ok,
        io_abi.ra8_vfs_compress_write(
            "ram:/STORY.RBK",
            &payload_buf,
            test_payload_bytes,
            &scratch_buf,
            scratch_buf.len,
            &blob_buf,
            blob_buf.len,
            &blob_len,
        ),
    );
    try std.testing.expect(blob_len > 0);
    try std.testing.expect(blob_len < test_payload_bytes);

    var st: ra8_io.VfsStat = .{};
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_vfs_stat("ram:/STORY.RBK", &st));
    try std.testing.expect(st.exists);
    try std.testing.expectEqual(blob_len, st.size_bytes);

    var out_len: u32 = 0;
    try std.testing.expectEqual(
        err_code.k_ra8_ok,
        io_abi.ra8_vfs_compress_read(
            "ram:/STORY.RBK",
            &blob_buf,
            blob_buf.len,
            &restored_buf,
            restored_buf.len,
            &out_len,
        ),
    );
    try std.testing.expectEqual(test_payload_bytes, out_len);
    try std.testing.expectEqualSlices(u8, &payload_buf, &restored_buf);
}

test "vfs compress write validation" {
    fillPayload();
    try setupRamMount();
    var blob_len: u32 = 0;
    const scap: u32 = scratch_buf.len;

    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite(null, &payload_buf, &scratch_buf, scap, &blob_buf, &blob_len));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite("ram:/X.RBK", null, &scratch_buf, scap, &blob_buf, &blob_len));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite("ram:/X.RBK", &payload_buf, null, scap, &blob_buf, &blob_len));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite("ram:/X.RBK", &payload_buf, &scratch_buf, scap, null, &blob_len));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite("ram:/X.RBK", &payload_buf, &scratch_buf, scap, &blob_buf, null));

    try std.testing.expectEqual(
        err_code.k_ra8_err_invalid_size,
        vcWrite("ram:/X.RBK", &payload_buf, &scratch_buf, fw_compress.k_ra8_compress_scratch_bytes - 1, &blob_buf, &blob_len),
    );
}

test "vfs compress write errors" {
    fillPayload();
    try setupRamMount();
    var blob_len: u32 = 0;
    var tiny: [4]u8 = @splat(0);

    try std.testing.expectEqual(
        err_code.k_ra8_err_no_mem,
        io_abi.ra8_vfs_compress_write(
            "ram:/X.RBK",
            &payload_buf,
            test_payload_bytes,
            &scratch_buf,
            scratch_buf.len,
            &tiny,
            tiny.len,
            &blob_len,
        ),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_invalid_arg,
        io_abi.ra8_vfs_compress_write(
            "noprefix",
            &payload_buf,
            test_payload_bytes,
            &scratch_buf,
            scratch_buf.len,
            &blob_buf,
            blob_buf.len,
            &blob_len,
        ),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_not_found,
        io_abi.ra8_vfs_compress_write(
            "nope:/X.RBK",
            &payload_buf,
            test_payload_bytes,
            &scratch_buf,
            scratch_buf.len,
            &blob_buf,
            blob_buf.len,
            &blob_len,
        ),
    );
}

test "vfs compress read validation" {
    fillPayload();
    try setupRamMount();
    var out_len: u32 = 0;

    try std.testing.expectEqual(
        err_code.k_ra8_err_null_ptr,
        io_abi.ra8_vfs_compress_read(null, &blob_buf, blob_buf.len, &restored_buf, restored_buf.len, &out_len),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_null_ptr,
        io_abi.ra8_vfs_compress_read("ram:/X.RBK", null, blob_buf.len, &restored_buf, restored_buf.len, &out_len),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_null_ptr,
        io_abi.ra8_vfs_compress_read("ram:/X.RBK", &blob_buf, blob_buf.len, null, restored_buf.len, &out_len),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_null_ptr,
        io_abi.ra8_vfs_compress_read("ram:/X.RBK", &blob_buf, blob_buf.len, &restored_buf, restored_buf.len, null),
    );
}

test "vfs compress read errors" {
    fillPayload();
    try setupRamMount();

    var blob_len: u32 = 0;
    try std.testing.expectEqual(
        err_code.k_ra8_ok,
        io_abi.ra8_vfs_compress_write(
            "ram:/STORY.RBK",
            &payload_buf,
            test_payload_bytes,
            &scratch_buf,
            scratch_buf.len,
            &blob_buf,
            blob_buf.len,
            &blob_len,
        ),
    );

    var out_len: u32 = 0;
    try std.testing.expectEqual(
        err_code.k_ra8_err_not_found,
        io_abi.ra8_vfs_compress_read("ram:/MISSING.RBK", &blob_buf, blob_buf.len, &restored_buf, restored_buf.len, &out_len),
    );

    var small_out: [8]u8 = @splat(0);
    try std.testing.expectEqual(
        err_code.k_ra8_err_no_mem,
        io_abi.ra8_vfs_compress_read("ram:/STORY.RBK", &blob_buf, blob_buf.len, &small_out, small_out.len, &out_len),
    );

    try std.testing.expectEqual(
        err_code.k_ra8_err_invalid_size,
        io_abi.ra8_vfs_compress_read("ram:/STORY.RBK", &blob_buf, blob_len - 1, &restored_buf, restored_buf.len, &out_len),
    );
}

test "usbcdc sink write" {
    try std.testing.expectEqual(err_code.k_ra8_ok, usb_abi.ra8_usb_pal_init(ra8_usb_pal.speed_fs));
    try std.testing.expectEqual(
        err_code.k_ra8_ok,
        usb_abi.ra8_usb_pal_ep_open(1, ra8_usb_pal.ep_dir_in, ra8_usb_pal.ep_type_bulk, 64),
    );

    var s: ra8_io.Stream = ra8_io.Stream{};
    var cst: ra8_io.StreamUsbcdcState = .{};
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_stream_usbcdc_init(&s, &cst, 0x81));

    const msg = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x10 };
    var written: u32 = 0;
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_stream_write(&s, &msg, msg.len, &written));
    try std.testing.expectEqual(@as(u32, msg.len), written);

    var rx: [16]u8 = @splat(0);
    var rx_len: u16 = rx.len;
    try std.testing.expectEqual(err_code.k_ra8_ok, usb_abi.ra8_usb_pal_ep_recv(1, &rx, &rx_len));
    try std.testing.expectEqual(@as(u16, msg.len), rx_len);
    try std.testing.expectEqualSlices(u8, &msg, rx[0..rx_len]);
}

test "usbcdc sink errors" {
    try std.testing.expectEqual(err_code.k_ra8_ok, usb_abi.ra8_usb_pal_init(ra8_usb_pal.speed_fs));

    var s: ra8_io.Stream = ra8_io.Stream{};
    var cst: ra8_io.StreamUsbcdcState = .{};
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_stream_usbcdc_init(&s, &cst, 2));

    const msg = [_]u8{ 1, 2, 3 };
    var written: u32 = 0;
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, io_abi.ra8_io_stream_write(null, &msg, 3, &written));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, io_abi.ra8_io_stream_write(&s, null, 3, &written));
    const e = io_abi.ra8_io_stream_write(&s, &msg, msg.len, &written);
    try std.testing.expectEqual(err_code.k_ra8_err_invalid_state, e);
}

test "uart sink errors" {
    var s: ra8_io.Stream = ra8_io.Stream{};
    var ust: ra8_io.StreamUartState = .{};
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_stream_uart_init(&s, &ust, test_bad_channel));

    const msg = [_]u8{ 'h', 'i' };
    var written: u32 = 0;
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, io_abi.ra8_io_stream_write(null, &msg, 2, &written));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, io_abi.ra8_io_stream_write(&s, null, 2, &written));
    try std.testing.expectEqual(err_code.k_ra8_err_invalid_arg, io_abi.ra8_io_stream_write(&s, &msg, msg.len, &written));
    try std.testing.expectEqual(err_code.k_ra8_err_invalid_arg, io_abi.ra8_io_stream_flush(&s));
}
