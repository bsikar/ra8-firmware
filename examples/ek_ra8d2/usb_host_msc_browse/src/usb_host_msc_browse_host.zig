//! Console formatters + host-side fw_fs browse/verify ladder.

const std = @import("std");
const abi = @import("example_helpers").usb_api;

const burst_blocks: u32 = 8;
const burst_bytes: usize = 4096;
const target_lun: u8 = 0;
const wp_probe_lba: u32 = 50;
const no_mismatch: u32 = 0xFFFFFFFF;

var dbg_phase: u32 = 0;
var dbg_verified_bytes: u32 = 0;
var dbg_mismatch_off: u32 = no_mismatch;
var dbg_verify_ms: u32 = 0;
var dbg_pass_count: u32 = 0;

var usb_dev: abi.BlockDev = .{};
var usb_state: abi.BlockDevUsbState = .{};
var burst: [burst_bytes]u8 = @splat(0);
var wp_buf: [abi.block_size_val]u8 = @splat(0);
var dir: [abi.block_size_val]u8 = @splat(0);

fn print(msg: []const u8) u32 {
    return abi.ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn printDec(value: u32) u32 {
    var scratch: [10]u8 = undefined;
    var out: [10]u8 = undefined;
    var v = value;
    if (v == 0) {
        out[0] = '0';
        return print(out[0..1]);
    }
    var count: usize = 0;
    while (v != 0 and count < 10) : (count += 1) {
        scratch[count] = @intCast('0' + (v % 10));
        v /= 10;
    }
    for (0..count) |i| out[i] = scratch[count - 1 - i];
    return print(out[0..count]);
}

fn printHex(value: u32, digits: u8) u32 {
    var out: [8]u8 = undefined;
    const width: usize = @min(digits, 8);
    for (0..width) |i| {
        const shift: u5 = @intCast((width - 1 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        out[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    return print(out[0..width]);
}

fn printFail(what: []const u8, err: u32) u32 {
    var e = print("ra8d2 selftest: FAIL ");
    if (e != abi.k_ra8_ok) return e;
    e = print(what);
    if (e != abi.k_ra8_ok) return e;
    e = print(" err=0x");
    if (e != abi.k_ra8_ok) return e;
    e = printHex(err, 8);
    if (e != abi.k_ra8_ok) return e;
    return print("\r\n");
}

fn fsTypeName(fs_type: u8) []const u8 {
    return switch (fs_type) {
        abi.fs_type_fat12_val => "fat12",
        abi.fs_type_fat16_val => "fat16",
        abi.fs_type_fat32 => "fat32",
        abi.fs_type_exfat => "exfat",
        else => "unknown",
    };
}

fn mountVolume(out_mount: *?*abi.FsMountHeader) u32 {
    var err = abi.ra8_io_blockdev_usbmsc_init(&usb_dev, &usb_state, target_lun);
    if (err != abi.k_ra8_ok) {
        _ = printFail("blockdev", err);
        return err;
    }
    var backend: abi.FsBackend = .{};
    err = abi.ra8_io_blockdev_as_fs_backend(&usb_dev, &backend);
    if (err != abi.k_ra8_ok) {
        _ = printFail("backend", err);
        return err;
    }
    err = abi.ra8_fs_mount(&backend, out_mount);
    if (err != abi.k_ra8_ok) {
        _ = printFail("mount", err);
        return err;
    }
    _ = print("ra8d2 selftest: mounted fs=");
    const m = out_mount.* orelse return abi.k_ra8_err_invalid_state;
    _ = print(fsTypeName(m.type));
    return print("\r\n");
}

fn verifyMramRaw() u32 {
    const ver_ptr: *volatile u32 = &dbg_verified_bytes;
    const mm_ptr: *volatile u32 = &dbg_mismatch_off;
    ver_ptr.* = 0;
    mm_ptr.* = no_mismatch;
    const t0 = abi.ra8_time_ms();
    var blk: u32 = 0;
    while (blk < abi.fat_mram_clusters) : (blk += burst_blocks) {
        const lba = abi.fat_data_lba_val + blk;
        const err = abi.ra8_usb_hmsc_read10(target_lun, lba, @intCast(burst_blocks), &burst);
        if (err != abi.k_ra8_ok) {
            _ = printFail("READ(10) burst", err);
            return err;
        }
        const off = blk * abi.block_size_val;
        const mram: [*]const u8 = @ptrFromInt(abi.mram_base_addr_val + off);
        if (!std.mem.eql(u8, &burst, mram[0..burst_bytes])) {
            mm_ptr.* = off;
            _ = printFail("content mismatch at 0x", off);
            return abi.k_ra8_err_invalid_state;
        }
        ver_ptr.* = off + burst_bytes;
    }
    const ms_ptr: *volatile u32 = &dbg_verify_ms;
    ms_ptr.* = abi.ra8_time_ms() - t0;
    return abi.k_ra8_ok;
}

fn printVerifyVerdict() u32 {
    const ver_ptr: *const volatile u32 = &dbg_verified_bytes;
    const ms_ptr: *const volatile u32 = &dbg_verify_ms;
    _ = print("ra8d2 selftest: verified ");
    _ = printDec(ver_ptr.*);
    _ = print(" bytes vs MRAM in ");
    const ms_raw = ms_ptr.*;
    _ = printDec(ms_raw);
    _ = print(" ms (");
    const ms: u64 = if (ms_raw == 0) 1 else ms_raw;
    const kib_s: u32 = @intCast((@as(u64, ver_ptr.*) * 1000) / (ms * 1024));
    _ = printDec(kib_s);
    return print(" KiB/s)\r\n");
}

fn writeProtectProbe() u32 {
    const err = print("ra8d2 selftest: WRITE(10) into RO LUN must be rejected...\r\n");
    if (err != abi.k_ra8_ok) return err;
    const wr = abi.ra8_usb_hmsc_write10(target_lun, wp_probe_lba, 1, &wp_buf);
    if (wr == abi.k_ra8_ok) {
        _ = printFail("write unexpectedly accepted", abi.k_ra8_err_invalid_state);
        return abi.k_ra8_err_invalid_state;
    }
    _ = print("ra8d2 selftest: write rejected (code 0x");
    _ = printHex(wr, 8);
    return print("), MRAM protected\r\n");
}

fn hostEnumerate(out_dev: *abi.HmscDevice) u32 {
    const phase_ptr: *volatile u32 = &dbg_phase;
    phase_ptr.* = 1;
    var err = print("ra8d2 selftest: host up on USB-HS, probing the loop...\r\n");
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_usb_hmsc_init(abi.k_ra8_usb_speed_hs);
    if (err != abi.k_ra8_ok) {
        _ = printFail("host init", err);
        return err;
    }
    phase_ptr.* = 2;
    err = abi.ra8_usb_hmsc_enumerate(out_dev);
    if (err != abi.k_ra8_ok) {
        _ = printFail("enumerate", err);
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    _ = print("ra8d2 selftest: enumerated vid=0x");
    _ = printHex(out_dev.vendor_id, 4);
    _ = print(" pid=0x");
    _ = printHex(out_dev.product_id, 4);
    return print(" over the loop cable\r\n");
}

fn browseRoot() u32 {
    const err = abi.ra8_usb_hmsc_read10(target_lun, abi.fat_root_lba_val, 1, &dir);
    if (err != abi.k_ra8_ok) {
        _ = printFail("READ(10) root dir", err);
        return err;
    }
    const ent = dir[32..];
    var name: [12]u8 = @splat(0);
    @memcpy(name[0..11], ent[0..11]);
    var size: u32 = 0;
    for (0..4) |i| size |= @as(u32, ent[28 + i]) << @intCast(i * 8);
    _ = print("ra8d2 host: browsed root, file=");
    _ = print(std.mem.sliceTo(&name, 0));
    _ = print(" size=");
    _ = printDec(size);
    return print(" bytes\r\n");
}

pub fn hostPass() u32 {
    var dev: abi.HmscDevice = .{};
    var err = hostEnumerate(&dev);
    if (err != abi.k_ra8_ok) return err;
    const phase_ptr: *volatile u32 = &dbg_phase;
    phase_ptr.* = 3;
    var mount: ?*abi.FsMountHeader = null;
    err = mountVolume(&mount);
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    _ = abi.ra8_fs_unmount(mount);

    err = browseRoot();
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    phase_ptr.* = 4;
    err = verifyMramRaw();
    if (err == abi.k_ra8_ok) err = printVerifyVerdict();
    if (err == abi.k_ra8_ok) {
        phase_ptr.* = 5;
        err = writeProtectProbe();
    }
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    phase_ptr.* = 6;
    const pass_ptr: *volatile u32 = &dbg_pass_count;
    pass_ptr.* += 1;
    err = print("ra8d2 host: USB HOST MSC BROWSE PASS\r\n");
    if (err != abi.k_ra8_ok) return err;
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led2);
    return abi.k_ra8_ok;
}
