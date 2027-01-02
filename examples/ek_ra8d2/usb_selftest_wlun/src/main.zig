const core = @import("fw_core");
const example_helpers = @import("example_helpers");
const usb_rt = @import("ra8_usb_core_runtime");
const usb_dcd = @import("ra8_usb_dcd");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const usb_types = @import("usb_types");
const rtos_rt = @import("rtos_runtime");
const console = @import("usb_selftest_wlun_console.zig");
const host = @import("usb_selftest_wlun_host.zig");

comptime {
    _ = console;
    _ = host;
}

const wlun_thread_stack: u32 = 4096;
const wlun_host_stack: u32 = 8192;
const wlun_usb_pool_bytes: u32 = 32768;
const wlun_idle_ticks: u32 = 50;
const wlun_baud: u32 = 115200;
const wlun_dev_priority: u32 = 8;
const wlun_host_priority: u32 = 24;

const wlun_count: u32 = 1;
const wlun_sectors: u32 = 64;
const wlun_block_size: u32 = 512;

const wlun_dev_step_class: u32 = 2;
const wlun_dev_step_dcd: u32 = 3;
const wlun_dev_step_attach: u32 = 4;
const wlun_dev_step_parked: u32 = 5;

const usb_status_ok_val: u32 = 0;
const usb_status_error_val: u32 = 0xFF;
const usb_false_val: u32 = 0;
const usb_media_fat_disk_val: u32 = 0;
const usb_media_is_removable_val: u32 = 0x100;
const usb_sense_lba_oob: u32 = 0x2105;

const ra8_usb_speed_fs: u8 = 0;
const ra8_usb_device_port_fs: u8 = 0;
const ra8_usb_class_msc: u8 = 3;
const ra8_usb_desc_langid_en_us: u16 = 0x0409;
const ra8_usb_desc_framework_bytes_max: usize = 128;
const ra8_usb_desc_strings_bytes_max: usize = 204;
const ra8_usb_desc_langid_bytes: usize = 2;

const demo_usb_vid: u16 = 0x1209;
const demo_usb_pid: u16 = 0x0014;
const demo_usb_bcd_device: u16 = 0x0100;
const demo_usb_max_power_ma: u16 = 100;
const demo_usb_in_ep: u8 = 0x81;
const demo_usb_out_ep: u8 = 0x02;
const demo_usb_data_bytes: u16 = 64;
const demo_usb_functions: u8 = 1;

const ra8_board_usb_port_fs: u8 = 0;
const ra8_board_usb_role_device: u8 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_led2: u8 = 1;
const ra8_board_bringup_led1: u32 = 1;
const ra8_board_bringup_led2: u32 = 2;
const ra8_board_usbhs_pin_vbus: u16 = (4 << 8) | 8;
const ra8_psel_usb_hs: u8 = 0x14;

const Ra8BoardBringupCfg = board.bringup.Cfg;
const Ra8BoardBringupOut = board.bringup.Rates;

const Ra8UsbDescDevice = extern struct {
    vid: u16,
    pid: u16,
    bcd_device: u16,
    manufacturer: ?[*:0]const u8,
    product: ?[*:0]const u8,
    serial: ?[*:0]const u8,
    langid: u16,
    max_power_ma: u16,
    self_powered: bool,
    remote_wakeup: bool,
};

const Ra8UsbDescCdcAcm = extern struct {
    notify_ep: u8,
    notify_bytes: u16,
    notify_interval_ms: u8,
    out_ep: u8,
    in_ep: u8,
    data_bytes: u16,
    high_speed: bool,
};

const Ra8UsbDescMsc = extern struct {
    in_ep: u8,
    out_ep: u8,
    data_bytes: u16,
    high_speed: bool,
};

const Ra8UsbClassPayload = extern union {
    cdc_acm: Ra8UsbDescCdcAcm,
    msc: Ra8UsbDescMsc,
};

const Ra8UsbClass = extern struct {
    kind: u8,
    payload: Ra8UsbClassPayload,
};

const Ra8UsbDeviceCfg = extern struct {
    desc: *const Ra8UsbDescDevice,
    classes: [*]const Ra8UsbClass,
    class_count: u8,
};

const Ra8UsbDeviceFrameworks = extern struct {
    device: [*]u8,
    device_cap: u32,
    device_len: u32 = 0,
    strings: [*]u8,
    strings_cap: u32,
    strings_len: u32 = 0,
    langid: [*]u8,
    langid_cap: u32,
    langid_len: u32 = 0,
};

const Ra8UsbDeviceClassDriver = extern struct {
    name: [*:0]const u8,
    entry: ?*const fn (?*anyopaque) u32 = null,
};

const Ra8UsbDeviceOpenCfg = extern struct {
    port: u8,
    configuration: u8,
    interface: u8,
    pool_bytes: u32,
    pool: *anyopaque,
    device_cfg: ?*const Ra8UsbDeviceCfg,
    frameworks: *Ra8UsbDeviceFrameworks,
    hs_device_framework: ?[*]u8 = null,
    ops: *const anyopaque,
    class_driver: *const Ra8UsbDeviceClassDriver,
    class_param: *anyopaque,
    error_cb: ?*const anyopaque = null,
    hs_device_framework_len: u32 = 0,
};

const StorageLunConfig = usb_rt.types.StorageLunConfig;
const StorageConfig = usb_rt.types.StorageConfig;

const usbDcdIrqReenable = usb_dcd.ra8UsbDcdIrqReenable;

fn usbDevicePortStackOps() *const anyopaque {
    return @ptrCast(usb_dcd.portStackOps());
}
fn usbStorageClassEntry(command: ?*anyopaque) u32 {
    return usb_rt.msc.storageClassEntry(@ptrCast(@alignCast(command)));
}
const usbDcdInit = usb_dcd.ra8UsbDcdInit;

var tx_kernel_up: bool = false;
var device_thread: rtos_rt.Thread = .{};
var device_stack: [wlun_thread_stack]u8 align(8) = @splat(0);
var host_thread: rtos_rt.Thread = .{};
var host_stack: [wlun_host_stack]u8 align(8) = @splat(0);
var usb_pool: [wlun_usb_pool_bytes]u8 align(8) = @splat(0);

var msc_vendor_id: [8:0]u8 = "RA8D2   ".*;
var msc_product_id: [16:0]u8 = "WRITABLE-RAM RW ".*;
var msc_product_rev: [4:0]u8 = "0001".*;

export var s_dbg_read_calls: u32 = 0;
export var s_dbg_write_calls: u32 = 0;
export var s_dbg_write_blocks: u32 = 0;
export var s_dbg_dev_step: u32 = 0;
export var s_dbg_dev_err: u32 = 0;

var disk: [wlun_sectors * wlun_block_size]u8 align(4) = @splat(0);

const demo_usb_device: Ra8UsbDescDevice = .{
    .vid = demo_usb_vid,
    .pid = demo_usb_pid,
    .bcd_device = demo_usb_bcd_device,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 MULTILUN",
    .serial = "00000013",
    .langid = ra8_usb_desc_langid_en_us,
    .max_power_ma = demo_usb_max_power_ma,
    .self_powered = false,
    .remote_wakeup = false,
};

const demo_usb_msc: Ra8UsbDescMsc = .{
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

fn wlun_storage_entry(command: ?*anyopaque) u32 {
    return usbStorageClassEntry(command);
}

const wlun_msc_driver: Ra8UsbDeviceClassDriver = .{
    .name = "ra8_usb_class_storage",
    .entry = wlun_storage_entry,
};

pub export fn SysTick_Handler() callconv(.c) void {
    core.time.onTick();
    const kup: *const volatile bool = &tx_kernel_up;
    if (kup.*) {
        example_helpers.rtos_helpers.timerInterrupt();
        usbDcdIrqReenable();
    }
}

fn demoUsbBuildFrameworks() u16 {
    const function: [1]Ra8UsbClass = .{.{
        .kind = ra8_usb_class_msc,
        .payload = .{ .msc = demo_usb_msc },
    }};
    const cfg: Ra8UsbDeviceCfg = .{
        .desc = &demo_usb_device,
        .classes = &function,
        .class_count = demo_usb_functions,
    };
    var fw: Ra8UsbDeviceFrameworks = .{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    const composed = usb_pal.abi.ra8_usb_device_compose(&cfg, &fw);
    if (composed != core.err.ok) return composed;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return core.err.ok;
}

fn wlun_msc_read(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) u32 {
    _ = storage;
    _ = lun;
    const rc: *volatile u32 = &s_dbg_read_calls;
    rc.* += 1;
    if (lba > wlun_sectors or number_blocks > (wlun_sectors - lba)) {
        media_status.* = usb_sense_lba_oob;
        return usb_status_error_val;
    }
    const offset = lba * wlun_block_size;
    const len = number_blocks * wlun_block_size;
    @memcpy(data_pointer[0..len], disk[offset .. offset + len]);
    media_status.* = 0;
    _ = board.leds.toggle(ra8_board_led1);
    return usb_status_ok_val;
}

fn wlun_msc_write(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) u32 {
    _ = storage;
    _ = lun;
    const wc: *volatile u32 = &s_dbg_write_calls;
    wc.* += 1;
    if (lba > wlun_sectors or number_blocks > (wlun_sectors - lba)) {
        media_status.* = usb_sense_lba_oob;
        return usb_status_error_val;
    }
    const offset = lba * wlun_block_size;
    const len = number_blocks * wlun_block_size;
    @memcpy(disk[offset .. offset + len], data_pointer[0..len]);
    const wb: *volatile u32 = &s_dbg_write_blocks;
    wb.* += number_blocks;
    media_status.* = 0;
    _ = board.leds.toggle(ra8_board_led2);
    return usb_status_ok_val;
}

fn wlun_msc_status(
    storage: ?*anyopaque,
    lun: u32,
    media_id: u32,
    media_status: *u32,
) u32 {
    _ = storage;
    _ = lun;
    _ = media_id;
    media_status.* = 0;
    return usb_status_ok_val;
}

fn wlunFillLun(p: *StorageConfig, idx: u32) void {
    p.lun[idx].last_lba = wlun_sectors - 1;
    p.lun[idx].block_length = wlun_block_size;
    p.lun[idx].media_type = usb_media_fat_disk_val;
    p.lun[idx].removable_flag = usb_media_is_removable_val;
    p.lun[idx].read_only_flag = usb_false_val;
    p.lun[idx].media_read = wlun_msc_read;
    p.lun[idx].media_write = wlun_msc_write;
    p.lun[idx].media_status = wlun_msc_status;
}

fn wlunUsbOpen() u16 {
    const built = demoUsbBuildFrameworks();
    if (built != core.err.ok) return built;

    var msc_params: StorageConfig = .{};
    msc_params.number_lun = wlun_count;
    msc_params.vendor_id = &msc_vendor_id;
    msc_params.product_id = &msc_product_id;
    msc_params.product_rev = &msc_product_rev;
    var idx: u32 = 0;
    while (idx < wlun_count) : (idx += 1) {
        wlunFillLun(&msc_params, idx);
    }

    var fw: Ra8UsbDeviceFrameworks = .{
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
    const cfg: Ra8UsbDeviceOpenCfg = .{
        .port = ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = wlun_usb_pool_bytes,
        .pool = &usb_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .ops = usbDevicePortStackOps(),
        .class_driver = &wlun_msc_driver,
        .class_param = &msc_params,
    };
    return usb_pal.abi.ra8_usb_device_open(&cfg);
}

fn wlun_device_worker(arg: usize) void {
    _ = arg;
    var e = wlunUsbOpen();
    if (e != core.err.ok) {
        const ep: *volatile u32 = &s_dbg_dev_err;
        ep.* = e;
        return;
    }
    const ds: *volatile u32 = &s_dbg_dev_step;
    ds.* = wlun_dev_step_class;
    e = usbDcdInit(ra8_usb_speed_fs);
    if (e != core.err.ok) {
        const ep: *volatile u32 = &s_dbg_dev_err;
        ep.* = e;
        return;
    }
    ds.* = wlun_dev_step_dcd;
    e = hal.abi.ra8_usb_device_attach(ra8_usb_speed_fs, true);
    if (e != core.err.ok) {
        const ep: *volatile u32 = &s_dbg_dev_err;
        ep.* = e;
        return;
    }
    ds.* = wlun_dev_step_attach;
    while (true) {
        ds.* = wlun_dev_step_parked;
        _ = usb_types.threadSleep(wlun_idle_ticks);
    }
}

fn appDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    const kup: *volatile bool = &tx_kernel_up;
    kup.* = true;
    device_thread.spawn(.{
        .name = "wlun_dev",
        .entry = &wlun_device_worker,
        .stack = &device_stack,
        .priority = wlun_dev_priority,
    }) catch {};
    host_thread.spawn(.{
        .name = "wlun_host",
        .entry = &host.wlun_host_worker,
        .stack = &host_stack,
        .priority = wlun_host_priority,
    }) catch {};
}

fn wlunPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn wlunRouteUsbOrHalt() void {
    if (board.usb.portInit(ra8_board_usb_port_fs, ra8_board_usb_role_device) != core.err.ok) {
        wlunPanicHalt();
    }
    if (board.io_expander.setUsbhsHostMode() != core.err.ok) {
        wlunPanicHalt();
    }
    if (board.usb.hsPowerSet(true) != core.err.ok) {
        wlunPanicHalt();
    }
    if (hal.abi.ra8_pfs_route_peripheral(ra8_board_usbhs_pin_vbus, ra8_psel_usb_hs, "wlun.hs_vbus") != core.err.ok) {
        wlunPanicHalt();
    }
}

fn wlunSetupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .console_baud = wlun_baud,
        .leds_mask = ra8_board_bringup_led1 | ra8_board_bringup_led2,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) {
        wlunPanicHalt();
    }
    if (hal.abi.ra8_cgc_usbfs_clock_enable() != core.err.ok) {
        wlunPanicHalt();
    }
    if (hal.abi.ra8_cgc_usbhs_pll_enable() != core.err.ok) {
        wlunPanicHalt();
    }
    wlunRouteUsbOrHalt();
}

pub fn main() void {
    wlunSetupOrHalt();
    hal.isr.enableGlobals();
    rtos_rt.setAppDefine(&appDefine);
    rtos_rt.enterKernel();
    wlunPanicHalt();
}
