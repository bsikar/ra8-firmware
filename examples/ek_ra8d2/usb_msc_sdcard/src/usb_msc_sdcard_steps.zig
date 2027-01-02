//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_usb_core device worker and read/write MSC media callbacks for the live SD card.

const console = @import("usb_msc_sdcard_console.zig");
const usb_rt = @import("ra8_usb_core_runtime");
const usb_dcd = @import("ra8_usb_dcd");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const sdmmc_spi = @import("ra8_sdmmc_spi");
const usb_pal = @import("ra8_usb_pal");
const usb_types = @import("usb_types");

const ok: u16 = 0;
const invalid_state: u16 = 260;

const sdmsc_usb_pool_bytes: u32 = 32768;
const sdmsc_idle_ticks: u32 = 50;
const sdmsc_block_size: u32 = 512;

const sdmsc_dev_step_class: u32 = 2;
const sdmsc_dev_step_dcd: u32 = 3;
const sdmsc_dev_step_attach: u32 = 4;
const sdmsc_dev_step_parked: u32 = 5;

const scsi_sense_illegal_request: u8 = 0x05;
const scsi_asc_lba_out_of_range: u8 = 0x21;
const scsi_sense_medium_error: u8 = 0x03;
const scsi_asc_unrecovered_read: u8 = 0x11;
const scsi_asc_write_fault: u8 = 0x03;
const scsi_ascq_none: u8 = 0x00;

const demo_usb_vid: u16 = 0x1209;
const demo_usb_pid: u16 = 0x0019;
const demo_usb_bcd_device: u16 = 0x0100;
const demo_usb_max_power_ma: u16 = 100;
const demo_usb_in_ep: u8 = 0x81;
const demo_usb_out_ep: u8 = 0x02;
const demo_usb_data_bytes: u16 = 64;
const demo_usb_functions: u8 = 1;

const ra8_usb_desc_langid_en_us: u16 = 1033;
const ra8_usb_desc_framework_bytes_max: usize = 128;
const ra8_usb_desc_strings_bytes_max: usize = 204;
const ra8_usb_desc_langid_bytes: usize = 2;

const ra8_usb_class_msc: u8 = 3;
const ra8_usb_device_port_fs: u8 = 0;
const ra8_usb_speed_fs: u8 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_led2: u8 = 1;

const usb_status_ok: u32 = 0;
const usb_status_error: u32 = 0xFF;
const usb_false: u32 = 0;
const usb_media_fat_disk: u32 = 0;
const usb_media_is_removable: u32 = 0x80;

const Ra8UsbDescDevice = extern struct {
    vid: u16 = 0,
    pid: u16 = 0,
    bcd_device: u16 = 0,
    manufacturer: ?[*:0]const u8 = null,
    product: ?[*:0]const u8 = null,
    serial: ?[*:0]const u8 = null,
    langid: u16 = 0,
    max_power_ma: u16 = 0,
    self_powered: bool = false,
    remote_wakeup: bool = false,
};

const Ra8UsbDescMsc = extern struct {
    in_ep: u8 = 0,
    out_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

const Ra8UsbClassPayload = extern union {
    cdc_acm: [8]u8,
    hid: [16]u8,
    msc: Ra8UsbDescMsc,
    dfu: [8]u8,
};

const Ra8UsbClass = extern struct {
    kind: u8 = 0,
    payload: Ra8UsbClassPayload = .{ .msc = .{} },
};

const Ra8UsbDeviceCfg = extern struct {
    desc: ?*const Ra8UsbDescDevice = null,
    classes: ?*const Ra8UsbClass = null,
    class_count: u8 = 0,
};

const Ra8UsbDeviceFrameworks = extern struct {
    device: ?[*]u8 = null,
    device_cap: u32 = 0,
    device_len: u32 = 0,
    strings: ?[*]u8 = null,
    strings_cap: u32 = 0,
    strings_len: u32 = 0,
    langid: ?[*]u8 = null,
    langid_cap: u32 = 0,
    langid_len: u32 = 0,
};

const Ra8UsbDeviceClassDriver = extern struct {
    name: ?[*:0]const u8 = null,
    entry: ?*const fn (?*anyopaque) u32 = null,
};

const Ra8UsbDeviceOpenCfg = extern struct {
    port: u8 = 0,
    configuration: u8 = 0,
    interface: u8 = 0,
    pool_bytes: u32 = 0,
    pool: ?*anyopaque = null,
    device_cfg: ?*const Ra8UsbDeviceCfg = null,
    frameworks: ?*Ra8UsbDeviceFrameworks = null,
    hs_device_framework: ?[*]u8 = null,
    ops: ?*const anyopaque = null,
    class_driver: ?*const Ra8UsbDeviceClassDriver = null,
    class_param: ?*anyopaque = null,
    error_cb: ?*const anyopaque = null,
    hs_device_framework_len: u32 = 0,
};

const StorageLunConfig = usb_rt.types.StorageLunConfig;
const StorageConfig = usb_rt.types.StorageConfig;

extern var s_usb_msc_sdcard_blocks: u32;

const ra8_usb_device_compose = usb_pal.abi.ra8_usb_device_compose;
const ra8_usb_device_open = usb_pal.abi.ra8_usb_device_open;
const ra8_usb_device_attach = hal.abi.ra8_usb_device_attach;
const usbDcdInit = usb_dcd.ra8UsbDcdInit;
fn usbDevicePortStackOps() *const anyopaque {
    return @ptrCast(usb_dcd.portStackOps());
}
fn usbStorageClassEntry(command: ?*anyopaque) u32 {
    return usb_rt.msc.storageClassEntry(@ptrCast(@alignCast(command)));
}

var usb_pool: [sdmsc_usb_pool_bytes]u8 = @splat(0);

const msc_vendor_id = "RA8D2   ";
const msc_product_id = "SDCARD LIVE RW  ";
const msc_product_rev = "0001";

var dbg_dev_step: u32 = 0;
var dbg_dev_err: u32 = 0;
var dbg_read_calls: u32 = 0;
var dbg_write_calls: u32 = 0;
var dbg_read_blocks: u32 = 0;
var dbg_write_blocks: u32 = 0;
var dbg_media_err: u32 = 0;

const demo_usb_device = Ra8UsbDescDevice{
    .vid = demo_usb_vid,
    .pid = demo_usb_pid,
    .bcd_device = demo_usb_bcd_device,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 SDCARD RW",
    .serial = "00000019",
    .langid = ra8_usb_desc_langid_en_us,
    .max_power_ma = demo_usb_max_power_ma,
    .self_powered = false,
    .remote_wakeup = false,
};

const demo_usb_msc = Ra8UsbDescMsc{
    .in_ep = demo_usb_in_ep,
    .out_ep = demo_usb_out_ep,
    .data_bytes = demo_usb_data_bytes,
    .high_speed = false,
};

var device_framework_fs: [ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var string_framework: [ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var language_id_framework: [ra8_usb_desc_langid_bytes]u8 = @splat(0);
var device_framework_len: u32 = 0;
var string_framework_len: u32 = 0;
var language_id_framework_len: u32 = 0;

fn senseStatus(key: u8, asc: u8, ascq: u8) u32 {
    return @as(u32, key) | (@as(u32, asc) << 8) | (@as(u32, ascq) << 16);
}

fn usbDevicePortStorageEntry(command: ?*anyopaque) u32 {
    return usbStorageClassEntry(command);
}

const msc_class_driver = Ra8UsbDeviceClassDriver{
    .name = "ra8_usb_class_storage",
    .entry = usbDevicePortStorageEntry,
};

fn buildFrameworks() u16 {
    const function = Ra8UsbClass{
        .kind = ra8_usb_class_msc,
        .payload = .{ .msc = demo_usb_msc },
    };
    const cfg = Ra8UsbDeviceCfg{
        .desc = &demo_usb_device,
        .classes = &function,
        .class_count = demo_usb_functions,
    };
    var fw = Ra8UsbDeviceFrameworks{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    const composed = ra8_usb_device_compose(&cfg, &fw);
    if (composed != ok) return composed;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return ok;
}

fn sdmscMscRead(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) u32 {
    _ = .{ storage, lun };
    dbg_read_calls +%= 1;
    const total: *volatile u32 = &s_usb_msc_sdcard_blocks;
    if (@as(u64, lba) + @as(u64, number_blocks) > total.*) {
        media_status.* = senseStatus(scsi_sense_illegal_request, scsi_asc_lba_out_of_range, scsi_ascq_none);
        return usb_status_error;
    }
    const err = sdmmc_spi.readBlocks(lba, data_pointer, number_blocks);
    if (err != ok) {
        dbg_media_err = err;
        media_status.* = senseStatus(scsi_sense_medium_error, scsi_asc_unrecovered_read, scsi_ascq_none);
        return usb_status_error;
    }
    dbg_read_blocks +%= number_blocks;
    media_status.* = 0;
    _ = board.leds.toggle(ra8_board_led1);
    return usb_status_ok;
}

fn sdmscMscWrite(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) u32 {
    _ = .{ storage, lun };
    dbg_write_calls +%= 1;
    const total: *volatile u32 = &s_usb_msc_sdcard_blocks;
    if (@as(u64, lba) + @as(u64, number_blocks) > total.*) {
        media_status.* = senseStatus(scsi_sense_illegal_request, scsi_asc_lba_out_of_range, scsi_ascq_none);
        return usb_status_error;
    }
    const err = sdmmc_spi.writeBlocks(lba, data_pointer, number_blocks);
    if (err != ok) {
        dbg_media_err = err;
        media_status.* = senseStatus(scsi_sense_medium_error, scsi_asc_write_fault, scsi_ascq_none);
        return usb_status_error;
    }
    dbg_write_blocks +%= number_blocks;
    media_status.* = 0;
    _ = board.leds.toggle(ra8_board_led2);
    return usb_status_ok;
}

fn sdmscMscStatus(
    storage: ?*anyopaque,
    lun: u32,
    media_id: u32,
    media_status: *u32,
) u32 {
    _ = .{ storage, lun, media_id };
    media_status.* = 0;
    return usb_status_ok;
}

fn sdmscUsbOpen() u16 {
    const built = buildFrameworks();
    if (built != ok) return built;
    const total: *const volatile u32 = &s_usb_msc_sdcard_blocks;
    var msc_params = StorageConfig{
        .number_lun = 1,
        .vendor_id = msc_vendor_id,
        .product_id = msc_product_id,
        .product_rev = msc_product_rev,
    };
    msc_params.lun[0] = .{
        .last_lba = total.* - 1,
        .block_length = sdmsc_block_size,
        .media_type = usb_media_fat_disk,
        .removable_flag = usb_media_is_removable,
        .read_only_flag = usb_false,
        .media_read = sdmscMscRead,
        .media_write = sdmscMscWrite,
        .media_status = sdmscMscStatus,
    };
    var fw = Ra8UsbDeviceFrameworks{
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
    const cfg = Ra8UsbDeviceOpenCfg{
        .port = ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = sdmsc_usb_pool_bytes,
        .pool = &usb_pool,
        .frameworks = &fw,
        .ops = usbDevicePortStackOps(),
        .class_driver = &msc_class_driver,
        .class_param = &msc_params,
    };
    return ra8_usb_device_open(&cfg);
}

fn sdmscPrintReady() u16 {
    var err = console.sdmsc_print("usb_msc_sdcard: USB MSC SDCARD READY (RW, ");
    if (err != ok) return err;
    const total: *const volatile u32 = &s_usb_msc_sdcard_blocks;
    err = console.sdmsc_print_dec(total.*);
    if (err != ok) return err;
    return console.sdmsc_print(" blocks)\r\n");
}

pub fn sdmsc_device_worker(arg: usize) void {
    _ = arg;
    const total: *const volatile u32 = &s_usb_msc_sdcard_blocks;
    if (total.* == 0) {
        _ = console.sdmsc_print_fail("no card -- not attaching USB", invalid_state);
        return;
    }
    var err = sdmscUsbOpen();
    if (err != ok) {
        @as(*volatile u32, &dbg_dev_err).* = err;
        _ = console.sdmsc_print_fail("ra8_usb_core open", err);
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = sdmsc_dev_step_class;
    err = usbDcdInit(ra8_usb_speed_fs);
    if (err != ok) {
        @as(*volatile u32, &dbg_dev_err).* = err;
        _ = console.sdmsc_print_fail("dcd init", err);
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = sdmsc_dev_step_dcd;
    err = ra8_usb_device_attach(ra8_usb_speed_fs, true);
    if (err != ok) {
        @as(*volatile u32, &dbg_dev_err).* = err;
        _ = console.sdmsc_print_fail("device attach", err);
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = sdmsc_dev_step_attach;
    _ = sdmscPrintReady();
    while (true) {
        @as(*volatile u32, &dbg_dev_step).* = sdmsc_dev_step_parked;
        _ = usb_types.threadSleep(sdmsc_idle_ticks);
    }
}
