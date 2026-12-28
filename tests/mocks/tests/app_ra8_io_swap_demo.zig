// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit + integration test for the ra8_io_swap_demo capstone.
//! Mirrors examples/ek_ra8d2/ra8_io_swap_demo/src/main.

const std = @import("std");
const c = @import("mocks_part2_api");

const t_ram_blocks: u32 = 256;
const t_xspi_blocks: u32 = 256;
const t_payload: u32 = 96;
const t_log_cap: u32 = 512;
const t_pat_mul: u32 = 7;
const t_pat_add: u32 = 3;
const t_pat_xor: u32 = 0x5A;

var ram_disk: [t_ram_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
var pay: [t_payload]u8 = @splat(0);
var rb: [t_payload]u8 = @splat(0);
var log_buf: [t_log_cap]u8 = @splat(0);

fn swapPattern(i: u32) u8 {
    return @truncate(((i *% t_pat_mul) +% t_pat_add) ^ t_pat_xor);
}

fn swapVerdict(got: u32, len: u32, bytes_equal: bool) bool {
    return (got != len) or (!bytes_equal);
}

fn swapCaptureOk(rep_e: c.Ra8Err, captured: u32) bool {
    return (rep_e == c.k_ra8_ok) and (captured > 0);
}

fn swapPrepareVolume(
    bd: *c.Ra8IoBlockdev,
    name: [:0]const u8,
    label: [:0]const u8,
    mnt: *?*c.Ra8FsMount,
) c.Ra8Err {
    var be = std.mem.zeroes(c.Ra8FsBackend);
    var err = c.ra8_io_blockdev_as_fs_backend(bd, &be);
    if (err != c.k_ra8_ok) return err;

    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat12;
    opts.label = label.ptr;
    err = c.ra8_fs_format(&be, &opts);
    if (err != c.k_ra8_ok) return err;

    err = c.ra8_fs_mount(&be, mnt);
    if (err != c.k_ra8_ok) return err;

    err = c.ra8_io_vfs_mount(name.ptr, mnt.*);
    if (err != c.k_ra8_ok) return err;

    return c.k_ra8_ok;
}

fn swapWritePayload(file: [:0]const u8, len: u32) c.Ra8Err {
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        pay[i] = swapPattern(i);
    }
    var wf: ?*c.Ra8FsFile = null;
    var err = c.ra8_io_vfs_open(file.ptr, c.k_ra8_fs_mode_write, &wf);
    if (err != c.k_ra8_ok) return err;

    const we = c.ra8_fs_write(wf, @ptrCast(&pay[0]), len);
    err = c.ra8_fs_close(wf);
    if (err != c.k_ra8_ok) return err;
    if (we != c.k_ra8_ok) return we;
    return c.k_ra8_ok;
}

fn swapReadPayload(file: [:0]const u8, len: u32, got: *u32) c.Ra8Err {
    @memset(&rb, 0);
    var rf: ?*c.Ra8FsFile = null;
    var err = c.ra8_io_vfs_open(file.ptr, c.k_ra8_fs_mode_read, &rf);
    if (err != c.k_ra8_ok) return err;

    const re = c.ra8_fs_read(rf, @ptrCast(&rb[0]), len, got);
    err = c.ra8_fs_close(rf);
    if (err != c.k_ra8_ok) return err;
    if (re != c.k_ra8_ok) return re;
    return c.k_ra8_ok;
}

fn swapRoundtripFile(file: [:0]const u8, len: u32, match: *bool) c.Ra8Err {
    var err = swapWritePayload(file, len);
    if (err != c.k_ra8_ok) return err;

    var got: u32 = 0;
    err = swapReadPayload(file, len, &got);
    if (err != c.k_ra8_ok) return err;

    const equal = std.mem.eql(u8, pay[0..len], rb[0..len]);
    match.* = !swapVerdict(got, len, equal);
    return c.k_ra8_ok;
}

fn swapReleaseVolume(name: [:0]const u8, mnt: ?*c.Ra8FsMount) c.Ra8Err {
    var err = c.ra8_io_vfs_unmount(name.ptr);
    if (err != c.k_ra8_ok) return err;

    err = c.ra8_fs_unmount(mnt);
    if (err != c.k_ra8_ok) return err;

    return c.k_ra8_ok;
}

fn runBackend(
    bd: *c.Ra8IoBlockdev,
    name: [:0]const u8,
    label: [:0]const u8,
    file: [:0]const u8,
    len: u32,
    log: *c.Ra8IoStream,
) c.Ra8Err {
    var mnt: ?*c.Ra8FsMount = null;
    var err = swapPrepareVolume(bd, name, label, &mnt);
    if (err != c.k_ra8_ok) return err;

    _ = c.ra8_io_stream_puts(log, "swap[");
    _ = c.ra8_io_stream_puts(log, name.ptr);
    _ = c.ra8_io_stream_puts(log, "] ");

    var match = false;
    err = swapRoundtripFile(file, len, &match);
    if (err != c.k_ra8_ok) return err;
    if (!match) {
        return c.k_ra8_err_checksum_mismatch;
    }

    err = swapReleaseVolume(name, mnt);
    if (err != c.k_ra8_ok) return err;

    _ = c.ra8_io_stream_puts(log, "ok\r\n");
    return c.k_ra8_ok;
}

test "swap pattern deterministic" {
    var a: [t_payload]u8 = @splat(0);
    var b: [t_payload]u8 = @splat(0);
    var i: u32 = 0;
    while (i < t_payload) : (i += 1) {
        a[i] = swapPattern(i);
        b[i] = swapPattern(i);
    }
    try std.testing.expectEqualSlices(u8, &a, &b);
    var saw_diff = false;
    i = 1;
    while (i < t_payload) : (i += 1) {
        if (a[i] != a[0]) {
            saw_diff = true;
        }
    }
    try std.testing.expect(saw_diff);
}

// MC/DC: Decision `(got != len) || (!bytes_equal)` (2 conditions, N+1 = 3 vectors).
test "swap verdict MC/DC" {
    const len: u32 = t_payload;
    try std.testing.expect(!swapVerdict(len, len, true));
    try std.testing.expect(swapVerdict(len - 1, len, true));
    try std.testing.expect(swapVerdict(len, len, false));
}

// MC/DC: Decision `(rep_e == k_ra8_ok) && (captured > 0)` (2 conditions, N+1 = 3 vectors).
test "swap capture-ok MC/DC" {
    try std.testing.expect(swapCaptureOk(c.k_ra8_ok, 1));
    try std.testing.expect(!swapCaptureOk(c.k_ra8_err_invalid_arg, 1));
    try std.testing.expect(!swapCaptureOk(c.k_ra8_ok, 0));
}

test "swap RAM+xSPI integration" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_vfs_init());

    c.ra8_fake_mmio_reset();
    c.ra8_fake_xspi_flash_install();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_init(0, c.k_ra8_xspi_lio_1s1s1s));

    var ram_bd: c.Ra8IoBlockdev = .{};
    var ram_state: c.Ra8IoBlockdevRamState = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_ram_init(&ram_bd, &ram_state, @ptrCast(&ram_disk[0]), t_ram_blocks, false),
    );

    var xspi_bd: c.Ra8IoBlockdev = .{};
    var xspi_state: c.Ra8IoBlockdevXspiState = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_xspi_init(&xspi_bd, &xspi_state, 0, 0, t_xspi_blocks, false),
    );

    var log: c.Ra8IoStream = .{};
    var log_state: c.Ra8IoStreamRamState = .{};
    @memset(&log_buf, 0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_stream_ram_init(&log, &log_state, @ptrCast(&log_buf), t_log_cap),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        runBackend(&ram_bd, "ram", "RAIORAM", "ram:/DATA.BIN", t_payload, &log),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        runBackend(&xspi_bd, "xs", "RAIOXS", "xs:/DATA.BIN", t_payload, &log),
    );

    var ram_caps: c.Ra8IoBlockdevCaps = .{};
    var xspi_caps: c.Ra8IoBlockdevCaps = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&ram_bd, &ram_caps));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&xspi_bd, &xspi_caps));
    try std.testing.expect(!ram_caps.must_erase_before_write);
    try std.testing.expect(xspi_caps.must_erase_before_write);
    try std.testing.expectEqual(c.k_ra8_io_erase_value_zero, ram_caps.erase_value);
    try std.testing.expectEqual(c.k_ra8_io_erase_value_ones, xspi_caps.erase_value);

    var used: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_stream_ram_used(&log_state, &used));
    try std.testing.expect(used > 0);
    try std.testing.expect(used < t_log_cap);
    log_buf[used] = 0;
    try std.testing.expect(std.mem.indexOf(u8, log_buf[0..used], "swap[ram]") != null);
    try std.testing.expect(std.mem.indexOf(u8, log_buf[0..used], "swap[xs]") != null);
}
