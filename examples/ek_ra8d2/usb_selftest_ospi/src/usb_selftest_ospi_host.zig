//! Host-side read-only OSPI verification ladder for usb_selftest_ospi.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");
const fmt = @import("usb_selftest_ospi_format.zig");

const phase_host_init: u32 = 1;
const phase_enum: u32 = 2;
const phase_mount: u32 = 3;
const phase_verify: u32 = 4;
const phase_wp: u32 = 5;
const phase_pass: u32 = 6;

var dbg_phase: u32 = 0;
var dbg_verified_bytes: u32 = 0;
var dbg_mismatch_off: u32 = abi.no_mismatch_val;
var dbg_verify_ms: u32 = 0;
var dbg_pass_count: u32 = 0;
var usb_dev: abi.BlockDev = .{};
var usb_state: abi.BlockDevUsbState = .{};
var burst: [abi.burst_bytes_val]u8 = @splat(0);
var expect: [abi.block_size_val]u8 = @splat(0);
var wp_buf: [abi.block_size_val]u8 = @splat(0);

fn fsTypeName(t: u8) []const u8 {
    return switch (t) {
        abi.fs_type_fat12_val => "fat12",
        abi.fs_type_fat16_val => "fat16",
        abi.fs_type_fat32 => "fat32",
        abi.fs_type_exfat => "exfat",
        else => "unknown",
    };
}

fn mountVolume(out_mount: *?*abi.FsMountHeader) u32 {
    var err = abi.ra8_io_blockdev_usbmsc_init(&usb_dev, &usb_state, abi.target_lun_val);
    if (err != abi.k_ra8_ok) {
        fmt.printFail("blockdev", err);
        return err;
    }
    var backend: abi.FsBackend = .{};
    err = abi.ra8_io_blockdev_as_fs_backend(&usb_dev, &backend);
    if (err != abi.k_ra8_ok) {
        fmt.printFail("backend", err);
        return err;
    }
    err = abi.ra8_fs_mount(&backend, out_mount);
    if (err != abi.k_ra8_ok) {
        fmt.printFail("mount", err);
        return err;
    }
    err = fmt.printStr("ra8d2 selftest: mounted fs=");
    if (err != abi.k_ra8_ok) return err;
    err = fmt.printStr(fsTypeName(out_mount.*.?.type));
    if (err != abi.k_ra8_ok) return err;
    return fmt.printStr("\r\n");
}

fn verifyOspiRaw() u32 {
    @as(*volatile u32, &dbg_verified_bytes).* = 0;
    @as(*volatile u32, &dbg_mismatch_off).* = abi.no_mismatch_val;
    const t0 = abi.ra8_time_ms();
    var blk: u32 = 0;
    while (blk < app_cfg.fat_data_clusters) : (blk += abi.burst_blocks_val) {
        const lba = abi.fat_data_lba_val + blk;
        const err = abi.ra8_usb_hmsc_read10(abi.target_lun_val, lba, abi.burst_blocks_val, &burst);
        if (err != abi.k_ra8_ok) {
            fmt.printFail("READ(10) burst", err);
            return err;
        }
        for (0..abi.burst_blocks_val) |s| {
            const win_sector = blk + @as(u32, @intCast(s));
            fmt.patternFill(win_sector, &expect);
            const boff = s * abi.block_size_val;
            for (burst[boff..][0..abi.block_size_val], expect) |g, w| {
                if (g != w) {
                    const moff = win_sector * abi.block_size_val;
                    @as(*volatile u32, &dbg_mismatch_off).* = moff;
                    fmt.printFail("OSPI pattern mismatch at 0x", moff);
                    return abi.k_ra8_err_invalid_state;
                }
            }
        }
        @as(*volatile u32, &dbg_verified_bytes).* = (blk + abi.burst_blocks_val) * abi.block_size_val;
    }
    @as(*volatile u32, &dbg_verify_ms).* = abi.ra8_time_ms() -% t0;
    return abi.k_ra8_ok;
}

fn printVerifyVerdict() u32 {
    var err = fmt.printStr("ra8d2 selftest: verified ");
    if (err != abi.k_ra8_ok) return err;
    err = fmt.printDec(@as(*volatile u32, &dbg_verified_bytes).*);
    if (err != abi.k_ra8_ok) return err;
    err = fmt.printStr(" bytes vs OSPI pattern in ");
    if (err != abi.k_ra8_ok) return err;
    const vms = @as(*volatile u32, &dbg_verify_ms).*;
    err = fmt.printDec(vms);
    if (err != abi.k_ra8_ok) return err;
    err = fmt.printStr(" ms (");
    if (err != abi.k_ra8_ok) return err;
    const ms: u64 = if (vms == 0) 1 else vms;
    const vbytes: u64 = @as(*volatile u32, &dbg_verified_bytes).*;
    const kib_per_s: u32 = @truncate((vbytes * 1000) / (ms * 1024));
    err = fmt.printDec(kib_per_s);
    if (err != abi.k_ra8_ok) return err;
    return fmt.printStr(" KiB/s)\r\n");
}

fn writeProtectProbe() u32 {
    var err = fmt.printStr("ra8d2 selftest: WRITE(10) into RO LUN must be rejected...\r\n");
    if (err != abi.k_ra8_ok) return err;
    const wr = abi.ra8_usb_hmsc_write10(abi.target_lun_val, abi.wp_probe_lba_val, 1, &wp_buf);
    if (wr == abi.k_ra8_ok) {
        fmt.printFail("write unexpectedly accepted", abi.k_ra8_err_invalid_state);
        return abi.k_ra8_err_invalid_state;
    }
    err = fmt.printStr("ra8d2 selftest: write rejected (code 0x");
    if (err != abi.k_ra8_ok) return err;
    err = fmt.printHex(wr, fmt.hex_chars_u32);
    if (err != abi.k_ra8_ok) return err;
    return fmt.printStr("), OSPI window read-only\r\n");
}

fn hostEnumerate(out_dev: *abi.HmscDevice) u32 {
    @as(*volatile u32, &dbg_phase).* = phase_host_init;
    var err = fmt.printStr("ra8d2 selftest: host up on USB-HS, probing the loop...\r\n");
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_usb_hmsc_init(abi.k_ra8_usb_speed_hs);
    if (err != abi.k_ra8_ok) {
        fmt.printFail("host init", err);
        return err;
    }
    @as(*volatile u32, &dbg_phase).* = phase_enum;
    err = abi.ra8_usb_hmsc_enumerate(out_dev);
    if (err != abi.k_ra8_ok) {
        fmt.printFail("enumerate", err);
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    err = fmt.printStr("ra8d2 selftest: enumerated vid=0x");
    if (err != abi.k_ra8_ok) return err;
    err = fmt.printHex(out_dev.vendor_id, fmt.hex_chars_u16);
    if (err != abi.k_ra8_ok) return err;
    err = fmt.printStr(" pid=0x");
    if (err != abi.k_ra8_ok) return err;
    err = fmt.printHex(out_dev.product_id, fmt.hex_chars_u16);
    if (err != abi.k_ra8_ok) return err;
    return fmt.printStr(" over the loop cable\r\n");
}

pub fn selftestHostPass() u32 {
    var device: abi.HmscDevice = .{};
    var err = hostEnumerate(&device);
    if (err != abi.k_ra8_ok) return err;
    @as(*volatile u32, &dbg_phase).* = phase_mount;
    var mount: ?*abi.FsMountHeader = null;
    err = mountVolume(&mount);
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    _ = abi.ra8_fs_unmount(mount);
    @as(*volatile u32, &dbg_phase).* = phase_verify;
    err = verifyOspiRaw();
    if (err == abi.k_ra8_ok) err = printVerifyVerdict();
    if (err == abi.k_ra8_ok) {
        @as(*volatile u32, &dbg_phase).* = phase_wp;
        err = writeProtectProbe();
    }
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    @as(*volatile u32, &dbg_phase).* = phase_pass;
    @as(*volatile u32, &dbg_pass_count).* += 1;
    err = fmt.printStr("ra8d2 selftest: USB SELFTEST OSPI PASS\r\n");
    if (err != abi.k_ra8_ok) return err;
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led2);
    return abi.k_ra8_ok;
}
