//! Console formatters + host-side fw_fs browse/verify ladder.

const std = @import("std");
const abi = @import("example_helpers").usb_api;

const k_burst_blocks: u32 = 8;
const k_burst_bytes: usize = 4096;
const k_target_lun: u8 = 0;
const k_wp_probe_lba: u32 = 50;
const k_no_mismatch: u32 = 0xFFFFFFFF;

var s_dbg_phase: u32 = 0;
var s_dbg_verified_bytes: u32 = 0;
var s_dbg_mismatch_off: u32 = k_no_mismatch;
var s_dbg_verify_ms: u32 = 0;
var s_dbg_pass_count: u32 = 0;

var s_usb_dev: abi.BlockDev = .{};
var s_usb_state: abi.BlockDevUsbState = .{};
var s_burst: [k_burst_bytes]u8 = @splat(0);
var s_wp_buf: [abi.k_block_size]u8 = @splat(0);
var s_dir: [abi.k_block_size]u8 = @splat(0);

fn print(msg: []const u8) u32 {
    return abi.ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn printCstr(text: [*:0]const u8) u32 {
    var len: usize = 0;
    while (len < 160 and text[len] != 0) : (len += 1) {}
    return abi.ra8_board_uart_console_write(text, len);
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
        abi.k_fs_type_fat12 => "fat12",
        abi.k_fs_type_fat16 => "fat16",
        abi.k_fs_type_fat32 => "fat32",
        abi.k_fs_type_exfat => "exfat",
        else => "unknown",
    };
}

fn mountVolume(out_mount: *?*abi.FsMountHeader) u32 {
    var err = abi.ra8_io_blockdev_usbmsc_init(&s_usb_dev, &s_usb_state, k_target_lun);
    if (err != abi.k_ra8_ok) {
        _ = printFail("blockdev", err);
        return err;
    }
    var backend: abi.FsBackend = .{};
    err = abi.ra8_io_blockdev_as_fs_backend(&s_usb_dev, &backend);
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
    const p_ver: *volatile u32 = &s_dbg_verified_bytes;
    const p_mm: *volatile u32 = &s_dbg_mismatch_off;
    p_ver.* = 0;
    p_mm.* = k_no_mismatch;
    const t0 = abi.ra8_time_ms();
    var blk: u32 = 0;
    while (blk < abi.k_fat_mram_clusters) : (blk += k_burst_blocks) {
        const lba = abi.k_fat_data_lba + blk;
        const err = abi.ra8_usb_hmsc_read10(k_target_lun, lba, @intCast(k_burst_blocks), &s_burst);
        if (err != abi.k_ra8_ok) {
            _ = printFail("READ(10) burst", err);
            return err;
        }
        const off = blk * abi.k_block_size;
        const mram: [*]const u8 = @ptrFromInt(abi.k_mram_base_addr + off);
        if (!std.mem.eql(u8, &s_burst, mram[0..k_burst_bytes])) {
            p_mm.* = off;
            _ = printFail("content mismatch at 0x", off);
            return abi.k_ra8_err_invalid_state;
        }
        p_ver.* = off + k_burst_bytes;
    }
    const p_ms: *volatile u32 = &s_dbg_verify_ms;
    p_ms.* = abi.ra8_time_ms() - t0;
    return abi.k_ra8_ok;
}

fn printVerifyVerdict() u32 {
    const p_ver: *const volatile u32 = &s_dbg_verified_bytes;
    const p_ms: *const volatile u32 = &s_dbg_verify_ms;
    _ = print("ra8d2 selftest: verified ");
    _ = printDec(p_ver.*);
    _ = print(" bytes vs MRAM in ");
    const ms_raw = p_ms.*;
    _ = printDec(ms_raw);
    _ = print(" ms (");
    const ms: u64 = if (ms_raw == 0) 1 else ms_raw;
    const kib_s: u32 = @intCast((@as(u64, p_ver.*) * 1000) / (ms * 1024));
    _ = printDec(kib_s);
    return print(" KiB/s)\r\n");
}

fn writeProtectProbe() u32 {
    const err = print("ra8d2 selftest: WRITE(10) into RO LUN must be rejected...\r\n");
    if (err != abi.k_ra8_ok) return err;
    const wr = abi.ra8_usb_hmsc_write10(k_target_lun, k_wp_probe_lba, 1, &s_wp_buf);
    if (wr == abi.k_ra8_ok) {
        _ = printFail("write unexpectedly accepted", abi.k_ra8_err_invalid_state);
        return abi.k_ra8_err_invalid_state;
    }
    _ = print("ra8d2 selftest: write rejected (code 0x");
    _ = printHex(wr, 8);
    return print("), MRAM protected\r\n");
}

fn hostEnumerate(out_dev: *abi.HmscDevice) u32 {
    const p_phase: *volatile u32 = &s_dbg_phase;
    p_phase.* = 1;
    var err = print("ra8d2 selftest: host up on USB-HS, probing the loop...\r\n");
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_usb_hmsc_init(abi.k_ra8_usb_speed_hs);
    if (err != abi.k_ra8_ok) {
        _ = printFail("host init", err);
        return err;
    }
    p_phase.* = 2;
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
    const err = abi.ra8_usb_hmsc_read10(k_target_lun, abi.k_fat_root_lba, 1, &s_dir);
    if (err != abi.k_ra8_ok) {
        _ = printFail("READ(10) root dir", err);
        return err;
    }
    const ent = s_dir[32..];
    var name: [12]u8 = @splat(0);
    @memcpy(name[0..11], ent[0..11]);
    var size: u32 = 0;
    for (0..4) |i| size |= @as(u32, ent[28 + i]) << @intCast(i * 8);
    _ = print("ra8d2 host: browsed root, file=");
    _ = printCstr(@ptrCast(&name));
    _ = print(" size=");
    _ = printDec(size);
    return print(" bytes\r\n");
}

pub fn hostPass() u32 {
    var dev: abi.HmscDevice = .{};
    var err = hostEnumerate(&dev);
    if (err != abi.k_ra8_ok) return err;
    const p_phase: *volatile u32 = &s_dbg_phase;
    p_phase.* = 3;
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
    p_phase.* = 4;
    err = verifyMramRaw();
    if (err == abi.k_ra8_ok) err = printVerifyVerdict();
    if (err == abi.k_ra8_ok) {
        p_phase.* = 5;
        err = writeProtectProbe();
    }
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    p_phase.* = 6;
    const p_pass: *volatile u32 = &s_dbg_pass_count;
    p_pass.* += 1;
    err = print("ra8d2 host: USB HOST MSC BROWSE PASS\r\n");
    if (err != abi.k_ra8_ok) return err;
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led2);
    return abi.k_ra8_ok;
}
