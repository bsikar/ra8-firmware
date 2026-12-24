//! Host-side self-test ladder (USB-FS HMSC + FAT16 verify + RO check) for usb_selftest_fs_host.

const abi = @import("example_helpers").usb_api;

const k_hex_chars_u16: u8 = 4;
const k_hex_chars_u32: u8 = 8;
const k_dec_chars_u32: usize = 10;

const k_phase_host_init: u32 = 1;
const k_phase_enum: u32 = 2;
const k_phase_mount: u32 = 3;
const k_phase_verify: u32 = 4;
const k_phase_wp: u32 = 5;
const k_phase_pass: u32 = 6;

var s_dbg_phase: u32 = 0;
var s_dbg_verified_bytes: u32 = 0;
var s_dbg_mismatch_off: u32 = abi.k_no_mismatch;
var s_dbg_verify_ms: u32 = 0;
var s_dbg_pass_count: u32 = 0;
var s_usb_dev: abi.BlockDev = .{};
var s_usb_state: abi.BlockDevUsbState = .{};
var s_burst: [abi.k_burst_bytes]u8 = @splat(0);
var s_wp_buf: [abi.k_block_size]u8 = @splat(0);

fn nibbleToHex(nibble: u32) u8 {
    return if (nibble < 10) @intCast('0' + nibble) else @intCast('A' + nibble - 10);
}

fn cStrSlice(text: [*:0]const u8) []const u8 {
    var len: usize = 0;
    while (len < abi.k_print_cap and text[len] != 0) : (len += 1) {}
    return text[0..len];
}

fn printStr(text: []const u8) u32 {
    return abi.ra8_board_uart_console_write(text.ptr, text.len);
}

fn printDec(value: u32) u32 {
    var scratch: [k_dec_chars_u32]u8 = @splat(0);
    var out: [k_dec_chars_u32]u8 = @splat(0);
    var v = value;
    if (v == 0) {
        out[0] = '0';
        return abi.ra8_board_uart_console_write(&out, 1);
    }
    var count: usize = 0;
    while (v != 0 and count < k_dec_chars_u32) : (count += 1) {
        scratch[count] = @intCast('0' + (v % 10));
        v /= 10;
    }
    for (0..count) |i| {
        out[i] = scratch[count - 1 - i];
    }
    return abi.ra8_board_uart_console_write(&out, count);
}

fn printHex(value: u32, digits: u8) u32 {
    var out: [k_hex_chars_u32]u8 = @splat(0);
    const width: u8 = if (digits > k_hex_chars_u32) k_hex_chars_u32 else digits;
    for (0..width) |i| {
        const shift: u5 = @intCast((width - 1 - @as(u8, @intCast(i))) * 4);
        out[i] = nibbleToHex((value >> shift) & 0xF);
    }
    return abi.ra8_board_uart_console_write(&out, width);
}

fn printFail(what: [*:0]const u8, err: u32) void {
    _ = printStr("ra8d2 selftest: FAIL ");
    _ = printStr(cStrSlice(what));
    _ = printStr(" err=0x");
    _ = printHex(err, k_hex_chars_u32);
    _ = printStr("\r\n");
}

fn fsTypeName(t: u8) []const u8 {
    return switch (t) {
        abi.k_fs_type_fat12 => "fat12",
        abi.k_fs_type_fat16 => "fat16",
        abi.k_fs_type_fat32 => "fat32",
        abi.k_fs_type_exfat => "exfat",
        else => "unknown",
    };
}

fn mountVolume(out_mount: *?*abi.FsMountHeader) u32 {
    var err = abi.ra8_io_blockdev_usbmsc_init(&s_usb_dev, &s_usb_state, abi.k_target_lun);
    if (err != abi.k_ra8_ok) {
        printFail("blockdev", err);
        return err;
    }
    var backend: abi.FsBackend = .{};
    err = abi.ra8_io_blockdev_as_fs_backend(&s_usb_dev, &backend);
    if (err != abi.k_ra8_ok) {
        printFail("backend", err);
        return err;
    }
    err = abi.ra8_fs_mount(&backend, out_mount);
    if (err != abi.k_ra8_ok) {
        printFail("mount", err);
        return err;
    }
    err = printStr("ra8d2 selftest: mounted fs=");
    if (err != abi.k_ra8_ok) return err;
    err = printStr(fsTypeName(out_mount.*.?.type));
    if (err != abi.k_ra8_ok) return err;
    return printStr("\r\n");
}

fn verifyMramRaw() u32 {
    @as(*volatile u32, &s_dbg_verified_bytes).* = 0;
    @as(*volatile u32, &s_dbg_mismatch_off).* = abi.k_no_mismatch;
    const t0 = abi.ra8_time_ms();
    var blk: u32 = 0;
    while (blk < abi.k_fat_mram_clusters) : (blk += abi.k_burst_blocks) {
        const lba = abi.k_fat_data_lba + blk;
        const err = abi.ra8_usb_hmsc_read10(abi.k_target_lun, lba, abi.k_burst_blocks, &s_burst);
        if (err != abi.k_ra8_ok) {
            printFail("READ(10) burst", err);
            return err;
        }
        const offset = blk * abi.k_block_size;
        const mram: [*]const u8 = @ptrFromInt(abi.k_mram_base_addr + offset);
        for (s_burst, mram[0..abi.k_burst_bytes]) |g, w| {
            if (g != w) {
                @as(*volatile u32, &s_dbg_mismatch_off).* = offset;
                printFail("content mismatch at 0x", offset);
                return abi.k_ra8_err_invalid_state;
            }
        }
        @as(*volatile u32, &s_dbg_verified_bytes).* = offset + abi.k_burst_bytes;
    }
    @as(*volatile u32, &s_dbg_verify_ms).* = abi.ra8_time_ms() -% t0;
    return abi.k_ra8_ok;
}

fn printVerifyVerdict() u32 {
    var err = printStr("ra8d2 selftest: verified ");
    if (err != abi.k_ra8_ok) return err;
    err = printDec(@as(*volatile u32, &s_dbg_verified_bytes).*);
    if (err != abi.k_ra8_ok) return err;
    err = printStr(" bytes vs MRAM in ");
    if (err != abi.k_ra8_ok) return err;
    const vms = @as(*volatile u32, &s_dbg_verify_ms).*;
    err = printDec(vms);
    if (err != abi.k_ra8_ok) return err;
    err = printStr(" ms (");
    if (err != abi.k_ra8_ok) return err;
    const ms: u64 = if (vms == 0) 1 else vms;
    const vbytes: u64 = @as(*volatile u32, &s_dbg_verified_bytes).*;
    const kib_per_s: u32 = @truncate((vbytes * 1000) / (ms * 1024));
    err = printDec(kib_per_s);
    if (err != abi.k_ra8_ok) return err;
    return printStr(" KiB/s)\r\n");
}

fn writeProtectProbe() u32 {
    var err = printStr("ra8d2 selftest: WRITE(10) into RO LUN must be rejected...\r\n");
    if (err != abi.k_ra8_ok) return err;
    const wr = abi.ra8_usb_hmsc_write10(abi.k_target_lun, abi.k_wp_probe_lba, 1, &s_wp_buf);
    if (wr == abi.k_ra8_ok) {
        printFail("write unexpectedly accepted", abi.k_ra8_err_invalid_state);
        return abi.k_ra8_err_invalid_state;
    }
    err = printStr("ra8d2 selftest: write rejected (code 0x");
    if (err != abi.k_ra8_ok) return err;
    err = printHex(wr, k_hex_chars_u32);
    if (err != abi.k_ra8_ok) return err;
    return printStr("), MRAM protected\r\n");
}

fn hostEnumerate(out_dev: *abi.HmscDevice) u32 {
    @as(*volatile u32, &s_dbg_phase).* = k_phase_host_init;
    var err = printStr("ra8d2 selftest: host up on USB-FS, probing the loop...\r\n");
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_usb_hmsc_init(abi.k_ra8_usb_speed_fs);
    if (err != abi.k_ra8_ok) {
        printFail("host init", err);
        return err;
    }
    @as(*volatile u32, &s_dbg_phase).* = k_phase_enum;
    err = abi.ra8_usb_hmsc_enumerate(out_dev);
    if (err != abi.k_ra8_ok) {
        printFail("enumerate", err);
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    err = printStr("ra8d2 selftest: enumerated vid=0x");
    if (err != abi.k_ra8_ok) return err;
    err = printHex(out_dev.vendor_id, k_hex_chars_u16);
    if (err != abi.k_ra8_ok) return err;
    err = printStr(" pid=0x");
    if (err != abi.k_ra8_ok) return err;
    err = printHex(out_dev.product_id, k_hex_chars_u16);
    if (err != abi.k_ra8_ok) return err;
    return printStr(" over the loop cable\r\n");
}

fn hostPass() u32 {
    var device: abi.HmscDevice = .{};
    var err = hostEnumerate(&device);
    if (err != abi.k_ra8_ok) return err;
    @as(*volatile u32, &s_dbg_phase).* = k_phase_mount;
    var mount: ?*abi.FsMountHeader = null;
    err = mountVolume(&mount);
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    _ = abi.ra8_fs_unmount(mount);
    @as(*volatile u32, &s_dbg_phase).* = k_phase_verify;
    err = verifyMramRaw();
    if (err == abi.k_ra8_ok) err = printVerifyVerdict();
    if (err == abi.k_ra8_ok) {
        @as(*volatile u32, &s_dbg_phase).* = k_phase_wp;
        err = writeProtectProbe();
    }
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    @as(*volatile u32, &s_dbg_phase).* = k_phase_pass;
    @as(*volatile u32, &s_dbg_pass_count).* += 1;
    err = printStr("ra8d2 selftest: USB SELFTEST CONFIG B PASS\r\n");
    if (err != abi.k_ra8_ok) return err;
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led2);
    return abi.k_ra8_ok;
}

pub fn selftestHostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(abi.k_boot_wait_ticks);
    while (true) {
        if (hostPass() == abi.k_ra8_ok) break;
        _ = abi._tx_thread_sleep(abi.k_retry_ticks);
    }
    while (true) _ = abi._tx_thread_sleep(abi.k_idle_ticks);
}
