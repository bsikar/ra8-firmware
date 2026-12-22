//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ThreadX + USBX Mass-Storage view of the onboard MRAM (USB-HS).

const steps = @import("usb_msc_mram_hs_steps.zig");

const TxThread = extern struct {
    words: [44]u32 = @splat(0),
};

const Ra8UsbDescDevice = extern struct {
    vid: u16 = 0,
    pid: u16 = 0,
    bcd_device: u16 = 0,
    manufacturer: [*:0]const u8,
    product: [*:0]const u8,
    serial: [*:0]const u8,
    langid: u16 = 0,
    max_power_ma: u16 = 0,
    self_powered: bool = false,
    remote_wakeup: bool = false,
};

const Ra8UsbDescCdcAcm = extern struct {
    notify_ep: u8 = 0,
    notify_bytes: u16 = 0,
    notify_interval_ms: u8 = 0,
    out_ep: u8 = 0,
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

const Ra8UsbDescHid = extern struct {
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    poll_interval_ms: u8 = 0,
    report_bytes: u16 = 0,
    boot_interface: bool = false,
    protocol: u8 = 0,
};

const Ra8UsbDescMsc = extern struct {
    in_ep: u8 = 0,
    out_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

const Ra8UsbDescDfu = extern struct {
    can_download: bool = false,
    can_upload: bool = false,
    manifestation_tolerant: bool = false,
    will_detach: bool = false,
    dfu_mode: bool = false,
    detach_timeout_ms: u16 = 0,
    transfer_bytes: u16 = 0,
    bcd_dfu: u16 = 0,
};

const Ra8UsbClass = extern struct {
    kind: u8 = 0,
    payload: extern union {
        cdc_acm: Ra8UsbDescCdcAcm,
        hid: Ra8UsbDescHid,
        msc: Ra8UsbDescMsc,
        dfu: Ra8UsbDescDfu,
    },
};

const Ra8UsbDeviceCfg = extern struct {
    desc: *const Ra8UsbDescDevice,
    classes: [*]const Ra8UsbClass,
    class_count: u8 = 0,
};

const Ra8UsbDeviceFrameworks = extern struct {
    device: [*]u8,
    device_cap: u32 = 0,
    device_len: u32 = 0,
    strings: [*]u8,
    strings_cap: u32 = 0,
    strings_len: u32 = 0,
    langid: [*]u8,
    langid_cap: u32 = 0,
    langid_len: u32 = 0,
};

const Ra8UsbDeviceClassDriver = extern struct {
    name: [*:0]const u8,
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
    error_cb: ?*const fn (u32, u32, u32) callconv(.c) void = null,
    hs_device_framework_len: u32 = 0,
};

const UxSlaveClassStorageLun = extern struct {
    last_lba: u32 = 0,
    block_length: u32 = 0,
    media_type: u32 = 0,
    removable_flag: u32 = 0,
    read_only_flag: u32 = 0,
    media_id: u32 = 0,
    request_sense_status: u32 = 0,
    disk_status: u32 = 0,
    last_session_state: u32 = 0,
    prevent_medium_removal: u32 = 0,
    medium_loaded_status: u32 = 0,
    media_read: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) callconv(.c) u32 = null,
    media_write: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) callconv(.c) u32 = null,
    media_flush: ?*const fn (?*anyopaque, u32, u32, u32, *u32) callconv(.c) u32 = null,
    media_status: ?*const fn (?*anyopaque, u32, u32, *u32) callconv(.c) u32 = null,
    media_notification: ?*const fn (?*anyopaque, u32, u32, u32, [*][*]u8, *u32) callconv(.c) u32 = null,
    media_start_stop: ?*const fn (?*anyopaque, u32, u32, u32, u32) callconv(.c) u32 = null,
};

const UxSlaveClassStorageParameter = extern struct {
    activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    number_lun: u32 = 0,
    lun: [2]UxSlaveClassStorageLun = .{ .{}, .{} },
    vendor_id: ?[*]u8 = null,
    product_id: ?[*]u8 = null,
    product_rev: ?[*]u8 = null,
    product_serial: ?[*]u8 = null,
};

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const k_ra8_ok: u16 = 0;

const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_usbhs_pin_vbus: u16 = 0x0408;
const k_ra8_psel_usb_hs: u8 = 20;
const k_ra8_usb_speed_hs: u8 = 1;
const k_ra8_usb_device_port_hs: u8 = 1;
const k_ra8_usb_class_msc: u8 = 3;
const k_ra8_usb_desc_langid_en_us: u16 = 0x0409;
const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;

const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;
const TX_SUSPENDED: u32 = 3;
const UX_SUCCESS: u32 = 0;
const UX_ERROR: u32 = 0xFF;
const UX_TRUE: u32 = 1;
const UX_DEVICE_CONFIGURED: u32 = 3;
const UX_SLAVE_CLASS_STORAGE_MEDIA_FAT_DISK: u32 = 0;
const UX_SLAVE_CLASS_STORAGE_MEDIA_IS_REMOVABLE: u32 = 256;

const k_scsi_sense_illegal_request: u32 = 0x05;
const k_scsi_asc_lba_out_of_range: u32 = 0x21;
const k_scsi_sense_data_protect: u32 = 0x07;
const k_scsi_asc_write_protected: u32 = 0x27;
const k_scsi_ascq_none: u32 = 0x00;

const k_demo_thread_stack: u32 = 4096;
const k_demo_usbx_pool_bytes: u32 = 32768;

extern var _ux_system_slave: ?[*]u8;
inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
inline fn ra8_board_usbhs_pwr_set(on: bool) u16 {
    const Abi = struct {
        extern fn ra8_board_usbhs_pwr_set(on: bool) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usbhs_pwr_set(on));
}
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
extern fn ra8_cgc_usbhs_pll_enable() callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_time_on_tick() callconv(.c) void;
extern fn _tx_timer_interrupt() callconv(.c) void;
extern fn ux_dcd_ra8_usb_irq_reenable() callconv(.c) void;
extern fn ra8_usb_device_compose(cfg: *const Ra8UsbDeviceCfg, fw: *Ra8UsbDeviceFrameworks) callconv(.c) u16;
extern fn ra8_usb_device_open(cfg: *const Ra8UsbDeviceOpenCfg) callconv(.c) u16;
extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) u16;
extern fn ux_device_port_stack_ops_with_dcd() callconv(.c) ?*const anyopaque;
extern fn _ux_device_class_storage_entry(command: ?*anyopaque) callconv(.c) u32;
inline fn _tx_initialize_kernel_enter() noreturn {
    const Abi = struct {
        extern fn _tx_initialize_kernel_enter() callconv(.c) void;
    };
    Abi._tx_initialize_kernel_enter();
    while (true) {}
}
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_thread_resume(thread_ptr: *TxThread) callconv(.c) u32;
extern fn _txe_thread_create(
    thread_ptr: *TxThread,
    name_ptr: [*:0]u8,
    entry_function: ?*const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: ?*anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    thread_control_block_size: u32,
) callconv(.c) u32;

pub export fn SysTick_Handler() callconv(.c) void {
    ra8_time_on_tick();
    _tx_timer_interrupt();
    ux_dcd_ra8_usb_irq_reenable();
}

const s_msc_driver = Ra8UsbDeviceClassDriver{
    .name = "ux_slave_class_storage",
    .entry = _ux_device_class_storage_entry,
};

var s_demo_thread = TxThread{};
var s_demo_stack: [k_demo_thread_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [k_demo_usbx_pool_bytes]u8 align(8) = @splat(0);

var s_msc_vendor_id = "RA8D2   ".*;
var s_msc_product_id = "MRAM 1MiB (RO)  ".*;
var s_msc_product_rev = "0001".*;

var s_device_framework_hs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_device_framework_fs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var s_language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var s_device_framework_hs_len: u32 = 0;
var s_device_framework_fs_len: u32 = 0;
var s_string_framework_len: u32 = 0;
var s_language_id_framework_len: u32 = 0;

var s_dbg_activates: u32 = 0;
var s_dbg_deactivates: u32 = 0;
var s_dbg_read_calls: u32 = 0;
var s_dbg_read_last_lba: u32 = 0;
var s_dbg_read_last_n: u32 = 0;
var s_dbg_dev_state: u32 = 0;
var s_dbg_ux_speed: u32 = 0;
var s_dbg_class_inst: u32 = 0;
var s_dbg_framework: u32 = 0;
var s_dbg_fw_len: u32 = 0;
var s_dbg_thr_state: u32 = 0;
var s_dbg_thr_runs: u32 = 0;
var s_dbg_state3_seen: u32 = 0;
var s_dbg_kicks: u32 = 0;

const k_demo_usb_device = Ra8UsbDescDevice{
    .vid = 0x1209,
    .pid = 0x000D,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "EK-RA8D2 MRAM HS",
    .serial = "00000003",
    .langid = k_ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
    .self_powered = false,
    .remote_wakeup = false,
};

const k_demo_usb_msc_hs = Ra8UsbDescMsc{
    .in_ep = 0x81,
    .out_ep = 0x02,
    .data_bytes = 512,
    .high_speed = true,
};

const k_demo_usb_msc_fs = Ra8UsbDescMsc{
    .in_ep = 0x81,
    .out_ep = 0x02,
    .data_bytes = 64,
    .high_speed = false,
};

fn senseStatus(key: u32, asc: u32, ascq: u32) u32 {
    return (key & 0xFF) | ((asc & 0xFF) << 8) | ((ascq & 0xFF) << 16);
}

fn demoUsbBuildFrameworks() u16 {
    const msc_hs = [_]Ra8UsbClass{.{ .kind = k_ra8_usb_class_msc, .payload = .{ .msc = k_demo_usb_msc_hs } }};
    const msc_fs = [_]Ra8UsbClass{.{ .kind = k_ra8_usb_class_msc, .payload = .{ .msc = k_demo_usb_msc_fs } }};
    var cfg = Ra8UsbDeviceCfg{
        .desc = &k_demo_usb_device,
        .classes = &msc_hs,
        .class_count = 1,
    };
    var fw = Ra8UsbDeviceFrameworks{
        .device = &s_device_framework_hs,
        .device_cap = s_device_framework_hs.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    var err = ra8_usb_device_compose(&cfg, &fw);
    if (err != k_ra8_ok) return err;
    s_device_framework_hs_len = fw.device_len;

    cfg.classes = &msc_fs;
    fw.device = &s_device_framework_fs;
    fw.device_cap = s_device_framework_fs.len;
    err = ra8_usb_device_compose(&cfg, &fw);
    if (err != k_ra8_ok) return err;
    s_device_framework_fs_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

fn demoMscActivate(inst: ?*anyopaque) callconv(.c) void {
    _ = inst;
    @as(*volatile u32, &s_dbg_activates).* +%= 1;
}

fn demoMscDeactivate(inst: ?*anyopaque) callconv(.c) void {
    _ = inst;
    @as(*volatile u32, &s_dbg_deactivates).* +%= 1;
}

fn demoMscRead(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) callconv(.c) u32 {
    _ = storage;
    _ = lun;
    @as(*volatile u32, &s_dbg_read_calls).* +%= 1;
    @as(*volatile u32, &s_dbg_read_last_lba).* = lba;
    @as(*volatile u32, &s_dbg_read_last_n).* = number_blocks;
    if (@as(u64, lba) + @as(u64, number_blocks) > steps.k_fat_total_sectors) {
        media_status.* = senseStatus(k_scsi_sense_illegal_request, k_scsi_asc_lba_out_of_range, k_scsi_ascq_none);
        return UX_ERROR;
    }
    var i: u32 = 0;
    while (i < number_blocks) : (i += 1) {
        const dst: *[steps.k_demo_block_size]u8 = @ptrCast(&data_pointer[@as(usize, i) * steps.k_demo_block_size]);
        steps.demoFatFillSector(lba + i, dst);
    }
    media_status.* = 0;
    _ = ra8_board_led_toggle(k_ra8_board_led1);
    return UX_SUCCESS;
}

fn demoMscWrite(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) callconv(.c) u32 {
    _ = storage;
    _ = lun;
    _ = data_pointer;
    _ = number_blocks;
    _ = lba;
    media_status.* = senseStatus(k_scsi_sense_data_protect, k_scsi_asc_write_protected, k_scsi_ascq_none);
    return UX_ERROR;
}

fn demoMscStatus(storage: ?*anyopaque, lun: u32, media_id: u32, media_status: *u32) callconv(.c) u32 {
    _ = storage;
    _ = lun;
    _ = media_id;
    media_status.* = 0;
    return UX_SUCCESS;
}

fn demoUsbOpen() u16 {
    const built = demoUsbBuildFrameworks();
    if (built != k_ra8_ok) return built;
    var msc_params = UxSlaveClassStorageParameter{
        .activate = demoMscActivate,
        .deactivate = demoMscDeactivate,
        .number_lun = 1,
        .lun = .{ .{
            .last_lba = steps.k_fat_total_sectors - 1,
            .block_length = steps.k_demo_block_size,
            .media_type = UX_SLAVE_CLASS_STORAGE_MEDIA_FAT_DISK,
            .removable_flag = UX_SLAVE_CLASS_STORAGE_MEDIA_IS_REMOVABLE,
            .read_only_flag = UX_TRUE,
            .media_read = demoMscRead,
            .media_write = demoMscWrite,
            .media_status = demoMscStatus,
        }, .{} },
        .vendor_id = &s_msc_vendor_id,
        .product_id = &s_msc_product_id,
        .product_rev = &s_msc_product_rev,
    };
    var fw = Ra8UsbDeviceFrameworks{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .device_len = s_device_framework_fs_len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .strings_len = s_string_framework_len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
        .langid_len = s_language_id_framework_len,
    };
    const cfg = Ra8UsbDeviceOpenCfg{
        .port = k_ra8_usb_device_port_hs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = k_demo_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .hs_device_framework = &s_device_framework_hs,
        .ops = ux_device_port_stack_ops_with_dcd(),
        .class_driver = &s_msc_driver,
        .class_param = &msc_params,
        .hs_device_framework_len = s_device_framework_hs_len,
    };
    return ra8_usb_device_open(&cfg);
}

fn readU32(bytes: [*]const u8, off: usize) u32 {
    return @as(*const volatile u32, @ptrCast(@alignCast(&bytes[off]))).*;
}

fn demoWorker(arg: u32) callconv(.c) void {
    _ = arg;
    if (demoUsbOpen() != k_ra8_ok) return;
    if (ra8_usb_device_attach(k_ra8_usb_speed_hs, true) != k_ra8_ok) return;
    while (true) {
        if (_ux_system_slave) |slave| {
            @as(*volatile u32, &s_dbg_dev_state).* = readU32(slave, 32);
            @as(*volatile u32, &s_dbg_ux_speed).* = readU32(slave, 344);
            @as(*volatile u32, &s_dbg_framework).* = readU32(slave, 224);
            @as(*volatile u32, &s_dbg_fw_len).* = readU32(slave, 228);
            const cls_ptr_val = readU32(slave, 276);
            if (cls_ptr_val != 0) {
                const cls: [*]u8 = @ptrFromInt(cls_ptr_val);
                @as(*volatile u32, &s_dbg_class_inst).* = readU32(cls, 72);
                const thr_state = readU32(cls, 80 + 48);
                @as(*volatile u32, &s_dbg_thr_state).* = thr_state;
                @as(*volatile u32, &s_dbg_thr_runs).* = readU32(cls, 80 + 4);
                if (@as(*const volatile u32, &s_dbg_dev_state).* == UX_DEVICE_CONFIGURED) {
                    @as(*volatile u32, &s_dbg_state3_seen).* +%= 1;
                    if (thr_state == TX_SUSPENDED) {
                        const thr_ptr: *TxThread = @ptrCast(@alignCast(&cls[80]));
                        _ = _txe_thread_resume(thr_ptr);
                        @as(*volatile u32, &s_dbg_kicks).* +%= 1;
                    }
                }
            }
        }
        _ = _tx_thread_sleep(1);
    }
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    var thread_name = "usb_msc_mram_hs".*;
    _ = first_unused_memory;
    _ = _txe_thread_create(
        &s_demo_thread,
        &thread_name,
        demoWorker,
        0,
        &s_demo_stack,
        k_demo_thread_stack,
        8,
        8,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    );
}

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn demoPinsInit() u16 {
    const err = ra8_pfs_route_peripheral(k_ra8_board_usbhs_pin_vbus, k_ra8_psel_usb_hs, "usb_msc_mram_hs.vbus");
    if (err != k_ra8_ok) return err;
    return ra8_board_usbhs_pwr_set(false);
}

pub fn main() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) demoPanicHalt();
    if (ra8_cgc_usbhs_pll_enable() != k_ra8_ok) demoPanicHalt();
    if (demoPinsInit() != k_ra8_ok) demoPanicHalt();
    ra8_isr_globals_enable();
    _tx_initialize_kernel_enter();
}
