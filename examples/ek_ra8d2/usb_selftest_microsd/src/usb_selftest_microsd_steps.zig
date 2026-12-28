//! Device MSC worker (over SD snapshot) & host verification ladder for usb_selftest_microsd.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");
const con = @import("usb_selftest_microsd_console.zig");

const phase_init: u32 = 1;
const phase_enum: u32 = 2;
const phase_verify: u32 = 3;
const phase_pass: u32 = 4;

const dev_step_class: u32 = 2;
const dev_step_dcd: u32 = 3;
const dev_step_attach: u32 = 4;
const dev_step_parked: u32 = 5;

pub export var s_usb_selftest_microsd_sd_snapshot: [app_cfg.microsd_snap_bytes]u8 = @splat(0);
pub export var s_usb_selftest_microsd_dbg_bootsig: u32 = 0;

var usbx_pool: [app_cfg.microsd_usbx_pool_bytes]u8 align(8) = @splat(0);
var msc_vendor_id = "RA8D2   ".*;
var msc_product_id = "MICROSD CARD RO ".*;
var msc_product_rev = "0001".*;
var dbg_phase: u32 = 0;
var dbg_luns_ok: u32 = 0;
var dbg_max_lun: u32 = 0;
var dbg_mismatch: u32 = app_cfg.microsd_no_mismatch;
var dbg_pass_count: u32 = 0;
var dbg_read_calls: u32 = 0;
var dbg_dev_step: u32 = 0;
var dbg_dev_err: u32 = 0;
var burst: [app_cfg.microsd_burst_bytes]u8 = @splat(0);

const usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0015,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 MULTILUN",
    .serial = "00000013",
    .langid = abi.k_ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
};
const usb_msc: abi.DescMsc = .{ .in_ep = 0x81, .out_ep = 0x02, .data_bytes = 64, .high_speed = false };
var device_framework_fs: [256]u8 = @splat(0);
var string_framework: [256]u8 = @splat(0);
var language_id_framework: [4]u8 = @splat(0);
var device_framework_len: u32 = 0;
var string_framework_len: u32 = 0;
var language_id_framework_len: u32 = 0;

fn buildFrameworks() u32 {
    const funcs = [_]abi.UsbClass{.{ .kind = abi.k_ra8_usb_class_msc, .payload = .{ .msc = usb_msc } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &usb_dev, .classes = &funcs, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    const err = abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != abi.k_ra8_ok) return err;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return abi.k_ra8_ok;
}

fn mscRead(_: ?*anyopaque, _: u32, data_pointer: [*]u8, number_blocks: u32, lba: u32, media_status: *u32) callconv(.c) u32 {
    @as(*volatile u32, &dbg_read_calls).* += 1;
    if ((lba + number_blocks) > app_cfg.microsd_sectors) {
        media_status.* = abi.senseStatus(0x05, 0x21, 0x00);
        return abi.k_ux_error;
    }
    const off = lba * app_cfg.microsd_block_size;
    const bytes = number_blocks * app_cfg.microsd_block_size;
    @memcpy(data_pointer[0..bytes], s_usb_selftest_microsd_sd_snapshot[off..][0..bytes]);
    media_status.* = 0;
    _ = abi.ra8_board_led_toggle(abi.k_ra8_board_led1);
    return abi.k_ux_success;
}

fn mscWrite(_: ?*anyopaque, _: u32, _: [*]u8, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = abi.senseStatus(0x07, 0x27, 0x00);
    return abi.k_ux_error;
}

fn mscStatus(_: ?*anyopaque, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0;
    return abi.k_ux_success;
}

fn usbOpen() u32 {
    const built = buildFrameworks();
    if (built != abi.k_ra8_ok) return built;
    var msc_params: abi.StorageParam = .{
        .number_lun = app_cfg.microsd_count,
        .vendor_id = &msc_vendor_id,
        .product_id = &msc_product_id,
        .product_rev = &msc_product_rev,
    };
    for (0..app_cfg.microsd_count) |idx| {
        msc_params.lun[idx] = .{
            .last_lba = app_cfg.microsd_sectors - 1,
            .block_length = app_cfg.microsd_block_size,
            .media_type = abi.k_ux_media_fat_disk,
            .removable_flag = abi.k_ux_media_is_removable,
            .read_only_flag = abi.k_ux_true,
            .media_read = mscRead,
            .media_write = mscWrite,
            .media_status = mscStatus,
        };
    }
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .device_len = device_framework_len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .strings_len = string_framework_len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
        .langid_len = language_id_framework_len,
    };
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = app_cfg.microsd_usbx_pool_bytes,
        .pool = &usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops(),
        .class_driver = &abi.k_msc_driver,
        .class_param = &msc_params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

pub fn microsdDeviceWorker(_: u32) callconv(.c) void {
    var e = usbOpen();
    if (e != abi.k_ra8_ok) {
        @as(*volatile u32, &dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = dev_step_class;
    e = abi.ux_dcd_ra8_usb_initialize(abi.k_ra8_usb_speed_fs);
    if (e != abi.k_ra8_ok) {
        @as(*volatile u32, &dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = dev_step_dcd;
    e = abi.ra8_usb_device_attach(abi.k_ra8_usb_speed_fs, true);
    if (e != abi.k_ra8_ok) {
        @as(*volatile u32, &dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = dev_step_attach;
    while (true) {
        @as(*volatile u32, &dbg_dev_step).* = dev_step_parked;
        _ = abi._tx_thread_sleep(app_cfg.microsd_idle_ticks);
    }
}

fn verifyOne(lun: u32) u32 {
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var err = abi.ra8_usb_hmsc_read_capacity(@intCast(lun), &block_count, &block_size);
    if (err != abi.k_ra8_ok) {
        con.printFail("read_capacity", err);
        return err;
    }
    if (block_count != app_cfg.microsd_sectors) {
        con.printFail("capacity mismatch", abi.k_ra8_err_invalid_size);
        return abi.k_ra8_err_invalid_size;
    }
    if (@as(*volatile u32, &s_usb_selftest_microsd_dbg_bootsig).* == 0) {
        con.printFail("no 0x55AA boot sig on SD LBA0", abi.k_ra8_err_invalid_state);
        return abi.k_ra8_err_invalid_state;
    }
    var blk: u32 = 0;
    while (blk < app_cfg.microsd_sectors) : (blk += app_cfg.microsd_burst_blocks) {
        err = abi.ra8_usb_hmsc_read10(@intCast(lun), blk, app_cfg.microsd_burst_blocks, &burst);
        if (err != abi.k_ra8_ok) {
            con.printFail("READ(10)", err);
            return err;
        }
        const off = blk * app_cfg.microsd_block_size;
        for (burst, s_usb_selftest_microsd_sd_snapshot[off..][0..app_cfg.microsd_burst_bytes]) |g, w| {
            if (g != w) {
                @as(*volatile u32, &dbg_mismatch).* = blk;
                con.printFail("SD data mismatch vs snapshot", abi.k_ra8_err_invalid_state);
                return abi.k_ra8_err_invalid_state;
            }
        }
    }
    return abi.k_ra8_ok;
}

fn printLunOk(lun: u32) u32 {
    var err = con.printStr("ra8d2 microsd: LUN ");
    if (err != abi.k_ra8_ok) return err;
    err = con.printDec(lun);
    if (err != abi.k_ra8_ok) return err;
    return con.printStr(" OK (64 sectors, SD vs snapshot)\r\n");
}

fn hostEnumerate(device: *abi.HmscDevice) u32 {
    @as(*volatile u32, &dbg_phase).* = phase_enum;
    var err: u32 = abi.ra8_usb_hmsc_enumerate(device);
    if (err != abi.k_ra8_ok) {
        con.printFail("enumerate", err);
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    @as(*volatile u32, &dbg_max_lun).* = device.max_lun;
    err = con.printStr("ra8d2 microsd: enumerated pid=0x");
    if (err != abi.k_ra8_ok) return err;
    err = con.printHex(device.product_id, con.hex_chars_u16);
    if (err != abi.k_ra8_ok) return err;
    err = con.printStr(", GET_MAX_LUN=");
    if (err != abi.k_ra8_ok) return err;
    err = con.printDec(device.max_lun);
    if (err != abi.k_ra8_ok) return err;
    return con.printStr("\r\n");
}

fn hostPass() u32 {
    @as(*volatile u32, &dbg_phase).* = phase_init;
    var err = con.printStr("ra8d2 microsd: host up on USB-HS, probing the loop...\r\n");
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_usb_hmsc_init(abi.k_ra8_usb_speed_hs);
    if (err != abi.k_ra8_ok) {
        con.printFail("host init", err);
        return err;
    }
    var device: abi.HmscDevice = .{};
    err = hostEnumerate(&device);
    if (err != abi.k_ra8_ok) return err;
    @as(*volatile u32, &dbg_phase).* = phase_verify;
    @as(*volatile u32, &dbg_luns_ok).* = 0;
    for (0..app_cfg.microsd_count) |lun| {
        const l: u32 = @intCast(lun);
        err = verifyOne(l);
        if (err != abi.k_ra8_ok) {
            _ = abi.ra8_usb_hmsc_close();
            return err;
        }
        @as(*volatile u32, &dbg_luns_ok).* += 1;
        err = printLunOk(l);
        if (err != abi.k_ra8_ok) return err;
    }
    @as(*volatile u32, &dbg_phase).* = phase_pass;
    @as(*volatile u32, &dbg_pass_count).* += 1;
    err = con.printStr("ra8d2 microsd: USB SELFTEST MICROSD PASS\r\n");
    if (err != abi.k_ra8_ok) return err;
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led2);
    return abi.k_ra8_ok;
}

pub fn microsdHostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(app_cfg.microsd_boot_wait_ticks);
    while (true) {
        if (hostPass() == abi.k_ra8_ok) break;
        _ = abi._tx_thread_sleep(app_cfg.microsd_retry_ticks);
    }
    while (true) _ = abi._tx_thread_sleep(app_cfg.microsd_idle_ticks);
}
