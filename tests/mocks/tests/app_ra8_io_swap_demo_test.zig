// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit + integration test for the ra8_io_swap_demo capstone.
//! Mirrors examples/ek_ra8d2/hw_pending/ra8_io_swap_demo/src/main.c.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_t_ram_blocks: u32 = 256;
const k_t_xspi_blocks: u32 = 256;
const k_t_payload: u32 = 96;
const k_t_log_cap: u32 = 512;
const k_t_pat_mul: u32 = 7;
const k_t_pat_add: u32 = 3;
const k_t_pat_xor: u32 = 0x5A;

var s_ram_disk: [k_t_ram_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_pay: [k_t_payload]u8 = @splat(0);
var s_rb: [k_t_payload]u8 = @splat(0);
var s_log_buf: [k_t_log_cap]u8 = @splat(0);

fn swapPattern(i: u32) u8 {
    return @truncate(((i *% k_t_pat_mul) +% k_t_pat_add) ^ k_t_pat_xor);
}

fn swapVerdict(got: u32, len: u32, bytes_equal: bool) bool {
    return (got != len) or (!bytes_equal);
}

fn swapCaptureOk(rep_e: c.ra8_err_t, captured: u32) bool {
    return (rep_e == c.k_ra8_ok) and (captured > 0);
}

fn swapPrepareVolume(
    bd: *c.ra8_io_blockdev_t,
    name: [*:0]const u8,
    label: [*:0]const u8,
    mnt: *?*c.ra8_fs_mount_t,
) c.ra8_err_t {
    var be = std.mem.zeroes(c.ra8_fs_backend_t);
    var err = c.ra8_io_blockdev_as_fs_backend(bd, &be);
    if (err != c.k_ra8_ok) return err;

    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat12;
    opts.label = label;
    err = c.ra8_fs_format(&be, &opts);
    if (err != c.k_ra8_ok) return err;

    err = c.ra8_fs_mount(&be, mnt);
    if (err != c.k_ra8_ok) return err;

    err = c.ra8_io_vfs_mount(name, mnt.*);
    if (err != c.k_ra8_ok) return err;

    return c.k_ra8_ok;
}

fn swapWritePayload(file: [*:0]const u8, len: u32) c.ra8_err_t {
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        s_pay[i] = swapPattern(i);
    }
    var wf: ?*c.ra8_fs_file_t = null;
    var err = c.ra8_io_vfs_open(file, c.k_ra8_fs_mode_write, &wf);
    if (err != c.k_ra8_ok) return err;

    const we = c.ra8_fs_write(wf, &s_pay[0], len);
    err = c.ra8_fs_close(wf);
    if (err != c.k_ra8_ok) return err;
    if (we != c.k_ra8_ok) return we;
    return c.k_ra8_ok;
}

fn swapReadPayload(file: [*:0]const u8, len: u32, got: *u32) c.ra8_err_t {
    @memset(&s_rb, 0);
    var rf: ?*c.ra8_fs_file_t = null;
    var err = c.ra8_io_vfs_open(file, c.k_ra8_fs_mode_read, &rf);
    if (err != c.k_ra8_ok) return err;

    const re = c.ra8_fs_read(rf, &s_rb[0], len, got);
    err = c.ra8_fs_close(rf);
    if (err != c.k_ra8_ok) return err;
    if (re != c.k_ra8_ok) return re;
    return c.k_ra8_ok;
}

fn swapRoundtripFile(file: [*:0]const u8, len: u32, match: *bool) c.ra8_err_t {
    var err = swapWritePayload(file, len);
    if (err != c.k_ra8_ok) return err;

    var got: u32 = 0;
    err = swapReadPayload(file, len, &got);
    if (err != c.k_ra8_ok) return err;

    const equal = std.mem.eql(u8, s_pay[0..len], s_rb[0..len]);
    match.* = !swapVerdict(got, len, equal);
    return c.k_ra8_ok;
}

fn swapReleaseVolume(name: [*:0]const u8, mnt: ?*c.ra8_fs_mount_t) c.ra8_err_t {
    var err = c.ra8_io_vfs_unmount(name);
    if (err != c.k_ra8_ok) return err;

    err = c.ra8_fs_unmount(mnt);
    if (err != c.k_ra8_ok) return err;

    return c.k_ra8_ok;
}

fn runBackend(
    bd: *c.ra8_io_blockdev_t,
    name: [*:0]const u8,
    label: [*:0]const u8,
    file: [*:0]const u8,
    len: u32,
    log: *c.ra8_io_stream_t,
) c.ra8_err_t {
    var mnt: ?*c.ra8_fs_mount_t = null;
    var err = swapPrepareVolume(bd, name, label, &mnt);
    if (err != c.k_ra8_ok) return err;

    _ = c.ra8_io_stream_puts(log, "swap[");
    _ = c.ra8_io_stream_puts(log, name);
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
    var a: [k_t_payload]u8 = @splat(0);
    var b: [k_t_payload]u8 = @splat(0);
    var i: u32 = 0;
    while (i < k_t_payload) : (i += 1) {
        a[i] = swapPattern(i);
        b[i] = swapPattern(i);
    }
    try std.testing.expectEqualSlices(u8, &a, &b);
    var saw_diff = false;
    i = 1;
    while (i < k_t_payload) : (i += 1) {
        if (a[i] != a[0]) {
            saw_diff = true;
        }
    }
    try std.testing.expect(saw_diff);
}

// MC/DC: Decision `(got != len) || (!bytes_equal)` (2 conditions, N+1 = 3 vectors).
test "swap verdict MC/DC" {
    const len: u32 = k_t_payload;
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

    var ram_bd = std.mem.zeroes(c.ra8_io_blockdev_t);
    var ram_state = std.mem.zeroes(c.ra8_io_blockdev_ram_state_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_ram_init(&ram_bd, &ram_state, &s_ram_disk[0], k_t_ram_blocks, false),
    );

    var xspi_bd = std.mem.zeroes(c.ra8_io_blockdev_t);
    var xspi_state = std.mem.zeroes(c.ra8_io_blockdev_xspi_state_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_xspi_init(&xspi_bd, &xspi_state, 0, 0, k_t_xspi_blocks, false),
    );

    var log = std.mem.zeroes(c.ra8_io_stream_t);
    var log_state = std.mem.zeroes(c.ra8_io_stream_ram_state_t);
    @memset(&s_log_buf, 0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_stream_ram_init(&log, &log_state, &s_log_buf[0], k_t_log_cap),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        runBackend(&ram_bd, "ram", "RAIORAM", "ram:/DATA.BIN", k_t_payload, &log),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        runBackend(&xspi_bd, "xs", "RAIOXS", "xs:/DATA.BIN", k_t_payload, &log),
    );

    var ram_caps = std.mem.zeroes(c.ra8_io_blockdev_caps_t);
    var xspi_caps = std.mem.zeroes(c.ra8_io_blockdev_caps_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&ram_bd, &ram_caps));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&xspi_bd, &xspi_caps));
    try std.testing.expect(!ram_caps.must_erase_before_write);
    try std.testing.expect(xspi_caps.must_erase_before_write);
    try std.testing.expectEqual(c.k_ra8_io_erase_value_zero, ram_caps.erase_value);
    try std.testing.expectEqual(c.k_ra8_io_erase_value_ones, xspi_caps.erase_value);

    var used: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_stream_ram_used(&log_state, &used));
    try std.testing.expect(used > 0);
    try std.testing.expect(used < k_t_log_cap);
    s_log_buf[used] = 0;
    try std.testing.expect(std.mem.indexOf(u8, s_log_buf[0..used], "swap[ram]") != null);
    try std.testing.expect(std.mem.indexOf(u8, s_log_buf[0..used], "swap[xs]") != null);
}
