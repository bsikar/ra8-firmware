//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX device worker and read/write MSC media callbacks for the live SD card.

const console = @import("usb_msc_sdcard_console.zig");
const usb_rt = @import("ra8_usb_core_runtime");
const ux_dcd = @import("ux_dcd_ra8_usb");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const sdmmc_spi = @import("ra8_sdmmc_spi");
const usb_pal = @import("ra8_usb_pal");
const usb_types = @import("usb_types");

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_state: u16 = 260;

const k_sdmsc_usbx_pool_bytes: u32 = 32768;
const k_sdmsc_idle_ticks: u32 = 50;
const k_sdmsc_block_size: u32 = 512;

const k_sdmsc_dev_step_class: u32 = 2;
const k_sdmsc_dev_step_dcd: u32 = 3;
const k_sdmsc_dev_step_attach: u32 = 4;
const k_sdmsc_dev_step_parked: u32 = 5;

const k_scsi_sense_illegal_request: u8 = 0x05;
const k_scsi_asc_lba_out_of_range: u8 = 0x21;
const k_scsi_sense_medium_error: u8 = 0x03;
const k_scsi_asc_unrecovered_read: u8 = 0x11;
const k_scsi_asc_write_fault: u8 = 0x03;
const k_scsi_ascq_none: u8 = 0x00;

const k_demo_usb_vid: u16 = 0x1209;
const k_demo_usb_pid: u16 = 0x0019;
const k_demo_usb_bcd_device: u16 = 0x0100;
const k_demo_usb_max_power_ma: u16 = 100;
const k_demo_usb_in_ep: u8 = 0x81;
const k_demo_usb_out_ep: u8 = 0x02;
const k_demo_usb_data_bytes: u16 = 64;
const k_demo_usb_functions: u8 = 1;

const k_ra8_usb_desc_langid_en_us: u16 = 1033;
const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;

const k_ra8_usb_class_msc: u8 = 3;
const k_ra8_usb_device_port_fs: u8 = 0;
const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const UX_SUCCESS: u32 = 0;
const UX_ERROR: u32 = 0xFF;
const UX_FALSE: u32 = 0;
const UX_SLAVE_CLASS_STORAGE_MEDIA_FAT_DISK: u32 = 0;
const UX_SLAVE_CLASS_STORAGE_MEDIA_IS_REMOVABLE: u32 = 0x80;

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
    entry: ?*const fn (?*anyopaque) callconv(.c) u32 = null,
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

const UxSlaveClassStorageLun = extern struct {
    ux_slave_class_storage_media_last_lba: u32 = 0,
    ux_slave_class_storage_media_block_length: u32 = 0,
    ux_slave_class_storage_media_type: u32 = 0,
    ux_slave_class_storage_media_removable_flag: u32 = 0,
    ux_slave_class_storage_media_read_only_flag: u32 = 0,
    ux_slave_class_storage_media_id: u32 = 0,
    ux_slave_class_storage_request_sense_status: u32 = 0,
    ux_slave_class_storage_disk_status: u32 = 0,
    ux_slave_class_storage_last_session_state: u32 = 0,
    ux_slave_class_storage_prevent_medium_removal: u32 = 0,
    ux_slave_class_storage_medium_loaded_status: u32 = 0,
    ux_slave_class_storage_media_read: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) callconv(.c) u32 = null,
    ux_slave_class_storage_media_write: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) callconv(.c) u32 = null,
    ux_slave_class_storage_media_flush: ?*const fn (?*anyopaque, u32, u32, u32, *u32) callconv(.c) u32 = null,
    ux_slave_class_storage_media_status: ?*const fn (?*anyopaque, u32, u32, *u32) callconv(.c) u32 = null,
    ux_slave_class_storage_media_notification: ?*const anyopaque = null,
    ux_slave_class_storage_media_start_stop: ?*const anyopaque = null,
};

const UxSlaveClassStorageParameter = extern struct {
    ux_slave_class_storage_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_storage_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_storage_parameter_number_lun: u32 = 0,
    ux_slave_class_storage_parameter_lun: [1]UxSlaveClassStorageLun = .{.{}},
    ux_slave_class_storage_parameter_vendor_id: ?[*:0]const u8 = null,
    ux_slave_class_storage_parameter_product_id: ?[*:0]const u8 = null,
    ux_slave_class_storage_parameter_product_rev: ?[*:0]const u8 = null,
    ux_slave_class_storage_parameter_product_serial: ?[*:0]const u8 = null,
};

extern var s_usb_msc_sdcard_blocks: u32;

inline fn ra8_board_led_toggle(led: u8) u16 {
    return board.leds.toggle(led);
}
const ra8_usb_device_compose = usb_pal.abi.ra8_usb_device_compose;
const ra8_usb_device_open = usb_pal.abi.ra8_usb_device_open;
const ra8_usb_device_attach = hal.abi.ra8_usb_device_attach;
const ux_dcd_ra8_usb_initialize = ux_dcd.ux_dcd_ra8_usb_initialize;
fn ux_device_port_stack_ops() *const anyopaque {
    return @ptrCast(ux_dcd.ux_device_port_stack_ops());
}
fn _ux_device_class_storage_entry(command: ?*anyopaque) callconv(.c) u32 {
    return usb_rt.msc._ux_device_class_storage_entry(@ptrCast(@alignCast(command)));
}
inline fn _tx_thread_sleep(timer_ticks: u32) u32 {
    return usb_types._tx_thread_sleep(timer_ticks);
}

var s_usbx_pool: [k_sdmsc_usbx_pool_bytes]u8 = @splat(0);

const k_msc_vendor_id = "RA8D2   ";
const k_msc_product_id = "SDCARD LIVE RW  ";
const k_msc_product_rev = "0001";

var s_dbg_dev_step: u32 = 0;
var s_dbg_dev_err: u32 = 0;
var s_dbg_read_calls: u32 = 0;
var s_dbg_write_calls: u32 = 0;
var s_dbg_read_blocks: u32 = 0;
var s_dbg_write_blocks: u32 = 0;
var s_dbg_media_err: u32 = 0;

const k_demo_usb_device = Ra8UsbDescDevice{
    .vid = k_demo_usb_vid,
    .pid = k_demo_usb_pid,
    .bcd_device = k_demo_usb_bcd_device,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 SDCARD RW",
    .serial = "00000019",
    .langid = k_ra8_usb_desc_langid_en_us,
    .max_power_ma = k_demo_usb_max_power_ma,
    .self_powered = false,
    .remote_wakeup = false,
};

const k_demo_usb_msc = Ra8UsbDescMsc{
    .in_ep = k_demo_usb_in_ep,
    .out_ep = k_demo_usb_out_ep,
    .data_bytes = k_demo_usb_data_bytes,
    .high_speed = false,
};

var s_device_framework_fs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var s_language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var s_device_framework_len: u32 = 0;
var s_string_framework_len: u32 = 0;
var s_language_id_framework_len: u32 = 0;

fn senseStatus(key: u8, asc: u8, ascq: u8) u32 {
    return @as(u32, key) | (@as(u32, asc) << 8) | (@as(u32, ascq) << 16);
}

fn uxDevicePortStorageEntry(command: ?*anyopaque) callconv(.c) u32 {
    return _ux_device_class_storage_entry(command);
}

const k_msc_class_driver = Ra8UsbDeviceClassDriver{
    .name = "ux_slave_class_storage",
    .entry = uxDevicePortStorageEntry,
};

fn buildFrameworks() u16 {
    const function = Ra8UsbClass{
        .kind = k_ra8_usb_class_msc,
        .payload = .{ .msc = k_demo_usb_msc },
    };
    const cfg = Ra8UsbDeviceCfg{
        .desc = &k_demo_usb_device,
        .classes = &function,
        .class_count = k_demo_usb_functions,
    };
    var fw = Ra8UsbDeviceFrameworks{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    const composed = ra8_usb_device_compose(&cfg, &fw);
    if (composed != k_ra8_ok) return composed;
    s_device_framework_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

fn sdmscMscRead(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) callconv(.c) u32 {
    _ = .{ storage, lun };
    s_dbg_read_calls +%= 1;
    const total: *volatile u32 = &s_usb_msc_sdcard_blocks;
    if (@as(u64, lba) + @as(u64, number_blocks) > total.*) {
        media_status.* = senseStatus(k_scsi_sense_illegal_request, k_scsi_asc_lba_out_of_range, k_scsi_ascq_none);
        return UX_ERROR;
    }
    const err = sdmmc_spi.readBlocks(lba, data_pointer, number_blocks);
    if (err != k_ra8_ok) {
        s_dbg_media_err = err;
        media_status.* = senseStatus(k_scsi_sense_medium_error, k_scsi_asc_unrecovered_read, k_scsi_ascq_none);
        return UX_ERROR;
    }
    s_dbg_read_blocks +%= number_blocks;
    media_status.* = 0;
    _ = ra8_board_led_toggle(k_ra8_board_led1);
    return UX_SUCCESS;
}

fn sdmscMscWrite(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) callconv(.c) u32 {
    _ = .{ storage, lun };
    s_dbg_write_calls +%= 1;
    const total: *volatile u32 = &s_usb_msc_sdcard_blocks;
    if (@as(u64, lba) + @as(u64, number_blocks) > total.*) {
        media_status.* = senseStatus(k_scsi_sense_illegal_request, k_scsi_asc_lba_out_of_range, k_scsi_ascq_none);
        return UX_ERROR;
    }
    const err = sdmmc_spi.writeBlocks(lba, data_pointer, number_blocks);
    if (err != k_ra8_ok) {
        s_dbg_media_err = err;
        media_status.* = senseStatus(k_scsi_sense_medium_error, k_scsi_asc_write_fault, k_scsi_ascq_none);
        return UX_ERROR;
    }
    s_dbg_write_blocks +%= number_blocks;
    media_status.* = 0;
    _ = ra8_board_led_toggle(k_ra8_board_led2);
    return UX_SUCCESS;
}

fn sdmscMscStatus(
    storage: ?*anyopaque,
    lun: u32,
    media_id: u32,
    media_status: *u32,
) callconv(.c) u32 {
    _ = .{ storage, lun, media_id };
    media_status.* = 0;
    return UX_SUCCESS;
}

fn sdmscUsbOpen() u16 {
    const built = buildFrameworks();
    if (built != k_ra8_ok) return built;
    const total: *const volatile u32 = &s_usb_msc_sdcard_blocks;
    var msc_params = UxSlaveClassStorageParameter{
        .ux_slave_class_storage_parameter_number_lun = 1,
        .ux_slave_class_storage_parameter_vendor_id = k_msc_vendor_id,
        .ux_slave_class_storage_parameter_product_id = k_msc_product_id,
        .ux_slave_class_storage_parameter_product_rev = k_msc_product_rev,
    };
    msc_params.ux_slave_class_storage_parameter_lun[0] = .{
        .ux_slave_class_storage_media_last_lba = total.* - 1,
        .ux_slave_class_storage_media_block_length = k_sdmsc_block_size,
        .ux_slave_class_storage_media_type = UX_SLAVE_CLASS_STORAGE_MEDIA_FAT_DISK,
        .ux_slave_class_storage_media_removable_flag = UX_SLAVE_CLASS_STORAGE_MEDIA_IS_REMOVABLE,
        .ux_slave_class_storage_media_read_only_flag = UX_FALSE,
        .ux_slave_class_storage_media_read = sdmscMscRead,
        .ux_slave_class_storage_media_write = sdmscMscWrite,
        .ux_slave_class_storage_media_status = sdmscMscStatus,
    };
    var fw = Ra8UsbDeviceFrameworks{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .device_len = s_device_framework_len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .strings_len = s_string_framework_len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
        .langid_len = s_language_id_framework_len,
    };
    const cfg = Ra8UsbDeviceOpenCfg{
        .port = k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = k_sdmsc_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .frameworks = &fw,
        .ops = ux_device_port_stack_ops(),
        .class_driver = &k_msc_class_driver,
        .class_param = &msc_params,
    };
    return ra8_usb_device_open(&cfg);
}

fn sdmscPrintReady() u16 {
    var err = console.sdmsc_print("usb_msc_sdcard: USB MSC SDCARD READY (RW, ");
    if (err != k_ra8_ok) return err;
    const total: *const volatile u32 = &s_usb_msc_sdcard_blocks;
    err = console.sdmsc_print_dec(total.*);
    if (err != k_ra8_ok) return err;
    return console.sdmsc_print(" blocks)\r\n");
}

pub fn sdmsc_device_worker(arg: u32) callconv(.c) void {
    _ = arg;
    const total: *const volatile u32 = &s_usb_msc_sdcard_blocks;
    if (total.* == 0) {
        _ = console.sdmsc_print_fail("no card -- not attaching USB", k_ra8_err_invalid_state);
        return;
    }
    var err = sdmscUsbOpen();
    if (err != k_ra8_ok) {
        @as(*volatile u32, &s_dbg_dev_err).* = err;
        _ = console.sdmsc_print_fail("usbx open", err);
        return;
    }
    @as(*volatile u32, &s_dbg_dev_step).* = k_sdmsc_dev_step_class;
    err = ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_fs);
    if (err != k_ra8_ok) {
        @as(*volatile u32, &s_dbg_dev_err).* = err;
        _ = console.sdmsc_print_fail("dcd init", err);
        return;
    }
    @as(*volatile u32, &s_dbg_dev_step).* = k_sdmsc_dev_step_dcd;
    err = ra8_usb_device_attach(k_ra8_usb_speed_fs, true);
    if (err != k_ra8_ok) {
        @as(*volatile u32, &s_dbg_dev_err).* = err;
        _ = console.sdmsc_print_fail("device attach", err);
        return;
    }
    @as(*volatile u32, &s_dbg_dev_step).* = k_sdmsc_dev_step_attach;
    _ = sdmscPrintReady();
    while (true) {
        @as(*volatile u32, &s_dbg_dev_step).* = k_sdmsc_dev_step_parked;
        _ = _tx_thread_sleep(k_sdmsc_idle_ticks);
    }
}
