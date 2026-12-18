// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig port of `apps/shared_libs/fw_compress/tests/src/test_ra8_vfs_compress.c`.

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

const k_t_disk_blocks: u32 = 16384;
const k_t_payload: u32 = 4096;
const k_t_blob_cap: u32 = 8192;
const k_t_seed_mul: u32 = 31;
const k_t_pattern_mod: u32 = 7;
const k_t_bad_channel: u8 = 200;

var s_payload: [k_t_payload]u8 = @splat(0);
var s_scratch: [fw_compress.k_ra8_compress_scratch_bytes]u8 align(8) = @splat(0);
var s_blob: [k_t_blob_cap]u8 = @splat(0);
var s_restored: [k_t_payload]u8 = @splat(0);

var s_disk: [@as(usize, k_t_disk_blocks) * @as(usize, ra8_io.block_bytes)]u8 = @splat(0);
var s_bstate: ra8_io.BlockdevRamState = .{};
var s_bd: ra8_io.Blockdev = std.mem.zeroes(ra8_io.Blockdev);
var s_be: fw_fs.Backend = .{};
var s_mnt: ?*fw_fs.Mount = null;

fn fillPayload() void {
    for (0..k_t_payload) |i| {
        s_payload[i] = @intCast((@as(u32, @intCast(i)) * k_t_seed_mul) % k_t_pattern_mod);
    }
}

fn setupRamMount() !void {
    if (s_mnt) |mnt| {
        _ = fs_abi.ra8_fs_unmount(mnt);
        s_mnt = null;
    }
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_vfs_init());
    _ = io_abi.ra8_io_blockdev_ram_init(&s_bd, &s_bstate, &s_disk, k_t_disk_blocks, false);
    _ = io_abi.ra8_io_blockdev_as_fs_backend(&s_bd, &s_be);
    const opts: fw_fs.FormatOpts = .{
        .type = fw_fs.fs_type_fat16,
        .label = "RBKZ",
    };
    try std.testing.expectEqual(err_code.k_ra8_ok, fs_abi.ra8_fs_format(&s_be, &opts));
    try std.testing.expectEqual(err_code.k_ra8_ok, fs_abi.ra8_fs_mount(&s_be, &s_mnt));
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_vfs_mount("ram", s_mnt));
}

fn vcWrite(
    path: ?[*:0]const u8,
    payload: ?[*]const u8,
    scratch: ?*anyopaque,
    scap: u32,
    blob: ?[*]u8,
    out: ?*u32,
) err_code.ra8_err_t {
    return io_abi.ra8_vfs_compress_write(
        path,
        payload,
        k_t_payload,
        scratch,
        scap,
        blob,
        s_blob.len,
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
            &s_payload,
            k_t_payload,
            &s_scratch,
            s_scratch.len,
            &s_blob,
            s_blob.len,
            &blob_len,
        ),
    );
    try std.testing.expect(blob_len > 0);
    try std.testing.expect(blob_len < k_t_payload);

    var st: ra8_io.VfsStat = .{};
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_vfs_stat("ram:/STORY.RBK", &st));
    try std.testing.expect(st.exists);
    try std.testing.expectEqual(blob_len, st.size_bytes);

    var out_len: u32 = 0;
    try std.testing.expectEqual(
        err_code.k_ra8_ok,
        io_abi.ra8_vfs_compress_read(
            "ram:/STORY.RBK",
            &s_blob,
            s_blob.len,
            &s_restored,
            s_restored.len,
            &out_len,
        ),
    );
    try std.testing.expectEqual(k_t_payload, out_len);
    try std.testing.expectEqualSlices(u8, &s_payload, &s_restored);
}

test "vfs compress write validation" {
    fillPayload();
    try setupRamMount();
    var blob_len: u32 = 0;
    const scap: u32 = s_scratch.len;

    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite(null, &s_payload, &s_scratch, scap, &s_blob, &blob_len));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite("ram:/X.RBK", null, &s_scratch, scap, &s_blob, &blob_len));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite("ram:/X.RBK", &s_payload, null, scap, &s_blob, &blob_len));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite("ram:/X.RBK", &s_payload, &s_scratch, scap, null, &blob_len));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, vcWrite("ram:/X.RBK", &s_payload, &s_scratch, scap, &s_blob, null));

    try std.testing.expectEqual(
        err_code.k_ra8_err_invalid_size,
        vcWrite("ram:/X.RBK", &s_payload, &s_scratch, fw_compress.k_ra8_compress_scratch_bytes - 1, &s_blob, &blob_len),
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
            &s_payload,
            k_t_payload,
            &s_scratch,
            s_scratch.len,
            &tiny,
            tiny.len,
            &blob_len,
        ),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_invalid_arg,
        io_abi.ra8_vfs_compress_write(
            "noprefix",
            &s_payload,
            k_t_payload,
            &s_scratch,
            s_scratch.len,
            &s_blob,
            s_blob.len,
            &blob_len,
        ),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_not_found,
        io_abi.ra8_vfs_compress_write(
            "nope:/X.RBK",
            &s_payload,
            k_t_payload,
            &s_scratch,
            s_scratch.len,
            &s_blob,
            s_blob.len,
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
        io_abi.ra8_vfs_compress_read(null, &s_blob, s_blob.len, &s_restored, s_restored.len, &out_len),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_null_ptr,
        io_abi.ra8_vfs_compress_read("ram:/X.RBK", null, s_blob.len, &s_restored, s_restored.len, &out_len),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_null_ptr,
        io_abi.ra8_vfs_compress_read("ram:/X.RBK", &s_blob, s_blob.len, null, s_restored.len, &out_len),
    );
    try std.testing.expectEqual(
        err_code.k_ra8_err_null_ptr,
        io_abi.ra8_vfs_compress_read("ram:/X.RBK", &s_blob, s_blob.len, &s_restored, s_restored.len, null),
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
            &s_payload,
            k_t_payload,
            &s_scratch,
            s_scratch.len,
            &s_blob,
            s_blob.len,
            &blob_len,
        ),
    );

    var out_len: u32 = 0;
    try std.testing.expectEqual(
        err_code.k_ra8_err_not_found,
        io_abi.ra8_vfs_compress_read("ram:/MISSING.RBK", &s_blob, s_blob.len, &s_restored, s_restored.len, &out_len),
    );

    var small_out: [8]u8 = @splat(0);
    try std.testing.expectEqual(
        err_code.k_ra8_err_no_mem,
        io_abi.ra8_vfs_compress_read("ram:/STORY.RBK", &s_blob, s_blob.len, &small_out, small_out.len, &out_len),
    );

    try std.testing.expectEqual(
        err_code.k_ra8_err_invalid_size,
        io_abi.ra8_vfs_compress_read("ram:/STORY.RBK", &s_blob, blob_len - 1, &s_restored, s_restored.len, &out_len),
    );
}

test "usbcdc sink write" {
    try std.testing.expectEqual(err_code.k_ra8_ok, usb_abi.ra8_usb_pal_init(ra8_usb_pal.speed_fs));
    try std.testing.expectEqual(
        err_code.k_ra8_ok,
        usb_abi.ra8_usb_pal_ep_open(1, ra8_usb_pal.ep_dir_in, ra8_usb_pal.ep_type_bulk, 64),
    );

    var s: ra8_io.Stream = std.mem.zeroes(ra8_io.Stream);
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

    var s: ra8_io.Stream = std.mem.zeroes(ra8_io.Stream);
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
    var s: ra8_io.Stream = std.mem.zeroes(ra8_io.Stream);
    var ust: ra8_io.StreamUartState = .{};
    try std.testing.expectEqual(err_code.k_ra8_ok, io_abi.ra8_io_stream_uart_init(&s, &ust, k_t_bad_channel));

    const msg = [_]u8{ 'h', 'i' };
    var written: u32 = 0;
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, io_abi.ra8_io_stream_write(null, &msg, 2, &written));
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, io_abi.ra8_io_stream_write(&s, null, 2, &written));
    try std.testing.expectEqual(err_code.k_ra8_err_invalid_arg, io_abi.ra8_io_stream_write(&s, &msg, msg.len, &written));
    try std.testing.expectEqual(err_code.k_ra8_err_invalid_arg, io_abi.ra8_io_stream_flush(&s));
}
