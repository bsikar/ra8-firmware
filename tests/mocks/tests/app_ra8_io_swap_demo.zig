// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit + integration test for the ra8_io_swap_demo capstone.
//! Mirrors examples/ek_ra8d2/ra8_io_swap_demo/src/main.

const std = @import("std");
const fw_err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const fw_fs = @import("fw_fs");
const ra8_io = @import("ra8_io");

const t_ram_blocks: u32 = 256;
const t_xspi_blocks: u32 = 256;
const t_payload: u32 = 96;
const t_log_cap: u32 = 512;
const t_pat_mul: u32 = 7;
const t_pat_add: u32 = 3;
const t_pat_xor: u32 = 0x5A;

var ram_disk: [t_ram_blocks * @as(u32, 512)]u8 = @splat(0);
var pay: [t_payload]u8 = @splat(0);
var rb: [t_payload]u8 = @splat(0);
var log_buf: [t_log_cap]u8 = @splat(0);

fn swapPattern(i: u32) u8 {
    return @truncate(((i *% t_pat_mul) +% t_pat_add) ^ t_pat_xor);
}

fn swapVerdict(got: u32, len: u32, bytes_equal: bool) bool {
    return (got != len) or (!bytes_equal);
}

fn swapCaptureOk(rep_e: fw_err.Err, captured: u32) bool {
    return (rep_e == fw_err.ok) and (captured > 0);
}

fn swapPrepareVolume(
    bd: *ra8_io.Blockdev,
    name: [:0]const u8,
    label: [:0]const u8,
    mnt: *?*fw_fs.Mount,
) fw_err.Err {
    var be: fw_fs.Backend = .{};
    var err = ra8_io.abi.ra8_io_blockdev_as_fs_backend(bd, &be);
    if (err != fw_err.ok) return err;

    var opts: fw_fs.FormatOpts = .{};
    opts.type = fw_fs.fs_type_fat12;
    opts.label = label.ptr;
    err = fw_fs.abi.ra8_fs_format(&be, &opts);
    if (err != fw_err.ok) return err;

    err = fw_fs.abi.ra8_fs_mount(&be, mnt);
    if (err != fw_err.ok) return err;

    err = ra8_io.abi.ra8_io_vfs_mount(name.ptr, mnt.*);
    if (err != fw_err.ok) return err;

    return fw_err.ok;
}

fn swapWritePayload(file: [:0]const u8, len: u32) fw_err.Err {
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        pay[i] = swapPattern(i);
    }
    var wf: ?*fw_fs.File = null;
    var err = ra8_io.abi.ra8_io_vfs_open(file.ptr, fw_fs.mode_write, @ptrCast(&wf));
    if (err != fw_err.ok) return err;

    const we = fw_fs.abi.ra8_fs_write(wf, @ptrCast(&pay[0]), len);
    err = fw_fs.abi.ra8_fs_close(wf);
    if (err != fw_err.ok) return err;
    if (we != fw_err.ok) return we;
    return fw_err.ok;
}

fn swapReadPayload(file: [:0]const u8, len: u32, got: *u32) fw_err.Err {
    @memset(&rb, 0);
    var rf: ?*fw_fs.File = null;
    var err = ra8_io.abi.ra8_io_vfs_open(file.ptr, fw_fs.mode_read, @ptrCast(&rf));
    if (err != fw_err.ok) return err;

    const re = fw_fs.abi.ra8_fs_read(rf, @ptrCast(&rb[0]), len, got);
    err = fw_fs.abi.ra8_fs_close(rf);
    if (err != fw_err.ok) return err;
    if (re != fw_err.ok) return re;
    return fw_err.ok;
}

fn swapRoundtripFile(file: [:0]const u8, len: u32, match: *bool) fw_err.Err {
    var err = swapWritePayload(file, len);
    if (err != fw_err.ok) return err;

    var got: u32 = 0;
    err = swapReadPayload(file, len, &got);
    if (err != fw_err.ok) return err;

    const equal = std.mem.eql(u8, pay[0..len], rb[0..len]);
    match.* = !swapVerdict(got, len, equal);
    return fw_err.ok;
}

fn swapReleaseVolume(name: [:0]const u8, mnt: ?*fw_fs.Mount) fw_err.Err {
    var err = ra8_io.abi.ra8_io_vfs_unmount(name.ptr);
    if (err != fw_err.ok) return err;

    err = fw_fs.abi.ra8_fs_unmount(mnt);
    if (err != fw_err.ok) return err;

    return fw_err.ok;
}

fn runBackend(
    bd: *ra8_io.Blockdev,
    name: [:0]const u8,
    label: [:0]const u8,
    file: [:0]const u8,
    len: u32,
    log: *ra8_io.Stream,
) fw_err.Err {
    var mnt: ?*fw_fs.Mount = null;
    var err = swapPrepareVolume(bd, name, label, &mnt);
    if (err != fw_err.ok) return err;

    _ = ra8_io.abi.ra8_io_stream_puts(log, "swap[");
    _ = ra8_io.abi.ra8_io_stream_puts(log, name.ptr);
    _ = ra8_io.abi.ra8_io_stream_puts(log, "] ");

    var match = false;
    err = swapRoundtripFile(file, len, &match);
    if (err != fw_err.ok) return err;
    if (!match) {
        return fw_err.checksum_mismatch;
    }

    err = swapReleaseVolume(name, mnt);
    if (err != fw_err.ok) return err;

    _ = ra8_io.abi.ra8_io_stream_puts(log, "ok\r\n");
    return fw_err.ok;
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
    try std.testing.expect(swapCaptureOk(fw_err.ok, 1));
    try std.testing.expect(!swapCaptureOk(fw_err.invalid_arg, 1));
    try std.testing.expect(!swapCaptureOk(fw_err.ok, 0));
}

test "swap RAM+xSPI integration" {
    try std.testing.expectEqual(fw_err.ok, ra8_io.abi.ra8_io_vfs_init());

    mocks.ra8_fake_mmio_reset();
    mocks.ra8_fake_xspi_flash_install();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_xspi_init(0, soc.ospi.ra8_xspi_lio_1s1s1s));

    var ram_bd: ra8_io.Blockdev = .{};
    var ram_state: ra8_io.BlockdevRamState = .{};
    try std.testing.expectEqual(
        fw_err.ok,
        ra8_io.abi.ra8_io_blockdev_ram_init(&ram_bd, &ram_state, @ptrCast(&ram_disk[0]), t_ram_blocks, false),
    );

    var xspi_bd: ra8_io.Blockdev = .{};
    var xspi_state: ra8_io.blockdev_xspi_mod.State = .{ .instance = 0, .base_off = 0, .block_count = 0, .read_only = false };
    try std.testing.expectEqual(
        fw_err.ok,
        ra8_io.abi.ra8_io_blockdev_xspi_init(&xspi_bd, &xspi_state, 0, 0, t_xspi_blocks, false),
    );

    var log: ra8_io.Stream = .{};
    var log_state: ra8_io.stream_ram_mod.State = .{ .buf = null, .cap = 0, .len = 0 };
    @memset(&log_buf, 0);
    try std.testing.expectEqual(
        fw_err.ok,
        ra8_io.abi.ra8_io_stream_ram_init(&log, &log_state, @ptrCast(&log_buf), t_log_cap),
    );

    try std.testing.expectEqual(
        fw_err.ok,
        runBackend(&ram_bd, "ram", "RAIORAM", "ram:/DATA.BIN", t_payload, &log),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        runBackend(&xspi_bd, "xs", "RAIOXS", "xs:/DATA.BIN", t_payload, &log),
    );

    var ram_caps: ra8_io.BlockdevCaps = .{};
    var xspi_caps: ra8_io.BlockdevCaps = .{};
    try std.testing.expectEqual(fw_err.ok, ra8_io.abi.ra8_io_blockdev_get_caps(&ram_bd, &ram_caps));
    try std.testing.expectEqual(fw_err.ok, ra8_io.abi.ra8_io_blockdev_get_caps(&xspi_bd, &xspi_caps));
    try std.testing.expect(!ram_caps.must_erase_before_write);
    try std.testing.expect(xspi_caps.must_erase_before_write);
    try std.testing.expectEqual(@as(u8, 0x00), ram_caps.erase_value);
    try std.testing.expectEqual(@as(u8, 0xFF), xspi_caps.erase_value);

    var used: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, ra8_io.abi.ra8_io_stream_ram_used(&log_state, &used));
    try std.testing.expect(used > 0);
    try std.testing.expect(used < t_log_cap);
    log_buf[used] = 0;
    try std.testing.expect(std.mem.indexOf(u8, log_buf[0..used], "swap[ram]") != null);
    try std.testing.expect(std.mem.indexOf(u8, log_buf[0..used], "swap[xs]") != null);
}
