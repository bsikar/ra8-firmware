const core = @import("fw_core");
const example_helpers = @import("example_helpers");
const usb_rt = @import("ra8_usb_core_runtime");
const ux_dcd = @import("ux_dcd_ra8_usb");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const usb_types = @import("usb_types");
const net_types = @import("net_types");
const console = @import("usb_selftest_wlun_console.zig");
const host = @import("usb_selftest_wlun_host.zig");

comptime {
    _ = console;
    _ = host;
}

const k_ra8_ok: u16 = core.err.ok;

const wlun_thread_stack: u32 = 4096;
const wlun_host_stack: u32 = 8192;
const wlun_usbx_pool_bytes: u32 = 32768;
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

const tx_no_time_slice_val: u32 = 0;
const tx_auto_start_val: u32 = 1;
const tx_thread_size: u32 = 176;

const ux_success_val: u32 = 0;
const ux_error_val: u32 = 0xFF;
const ux_false_val: u32 = 0;
const ux_media_fat_disk_val: u32 = 0;
const ux_media_is_removable_val: u32 = 0x100;
const ux_sense_lba_oob: u32 = 0x2105;

const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_device_port_fs: u8 = 0;
const k_ra8_usb_class_msc: u8 = 3;
const k_ra8_usb_desc_langid_en_us: u16 = 0x0409;
const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;

const demo_usb_vid: u16 = 0x1209;
const demo_usb_pid: u16 = 0x0014;
const demo_usb_bcd_device: u16 = 0x0100;
const demo_usb_max_power_ma: u16 = 100;
const demo_usb_in_ep: u8 = 0x81;
const demo_usb_out_ep: u8 = 0x02;
const demo_usb_data_bytes: u16 = 64;
const demo_usb_functions: u8 = 1;

const k_ra8_board_usb_port_fs: u8 = 0;
const k_ra8_board_usb_role_device: u8 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led2: u32 = 2;
const k_ra8_board_usbhs_pin_vbus: u16 = (4 << 8) | 8;
const k_ra8_psel_usb_hs: u8 = 0x14;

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
    entry: *const fn (?*anyopaque) callconv(.c) u32,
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

const UxStorageLun = extern struct {
    last_lba: u32 = 0,
    block_length: u32 = 0,
    media_type: u32 = 0,
    removable_flag: u32 = 0,
    read_only_flag: u32 = 0,
    _pad14: [24]u8 = @splat(0),
    media_read: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) callconv(.c) u32 = null,
    media_write: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) callconv(.c) u32 = null,
    _pad34: [4]u8 = @splat(0),
    media_status: ?*const fn (?*anyopaque, u32, u32, *u32) callconv(.c) u32 = null,
    _pad3c: [8]u8 = @splat(0),
};

const UxSlaveClassStorageParameter = extern struct {
    _pad0: [8]u8 = @splat(0),
    number_lun: u32 = 0,
    lun: [2]UxStorageLun = .{ .{}, .{} },
    vendor_id: ?[*]u8 = null,
    product_id: ?[*]u8 = null,
    product_rev: ?[*]u8 = null,
    _pad_end: [4]u8 = @splat(0),
};

comptime {
    if (@sizeOf(Ra8UsbDescDevice) != 28) @compileError("Ra8UsbDescDevice size");
    if (@sizeOf(Ra8UsbDescMsc) != 6) @compileError("Ra8UsbDescMsc size");
    if (@sizeOf(Ra8UsbClass) != 14) @compileError("Ra8UsbClass size");
    if (@sizeOf(Ra8UsbDeviceCfg) != 12) @compileError("Ra8UsbDeviceCfg size");
    if (@sizeOf(Ra8UsbDeviceFrameworks) != 36) @compileError("Ra8UsbDeviceFrameworks size");
    if (@sizeOf(Ra8UsbDeviceOpenCfg) != 44) @compileError("Ra8UsbDeviceOpenCfg size");
    if (@sizeOf(UxStorageLun) != 68) @compileError("UxStorageLun size");
    if (@offsetOf(UxStorageLun, "media_read") != 44) @compileError("media_read offset");
    if (@offsetOf(UxStorageLun, "media_write") != 48) @compileError("media_write offset");
    if (@offsetOf(UxStorageLun, "media_status") != 56) @compileError("media_status offset");
    if (@sizeOf(UxSlaveClassStorageParameter) != 164) @compileError("StorageParam size");
    if (@offsetOf(UxSlaveClassStorageParameter, "number_lun") != 8) @compileError("number_lun offset");
    if (@offsetOf(UxSlaveClassStorageParameter, "lun") != 12) @compileError("lun offset");
    if (@offsetOf(UxSlaveClassStorageParameter, "vendor_id") != 148) @compileError("vendor_id offset");
    if (@offsetOf(UxSlaveClassStorageParameter, "product_id") != 152) @compileError("product_id offset");
    if (@offsetOf(UxSlaveClassStorageParameter, "product_rev") != 156) @compileError("product_rev offset");
}

const ux_dcd_ra8_usb_irq_reenable = ux_dcd.ux_dcd_ra8_usb_irq_reenable;
inline fn _txe_thread_create(
    thread_ptr: *anyopaque,
    name_ptr: [*:0]u8,
    entry_function: *const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: *anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    tcb_size: u32,
) u32 {
    return net_types._txe_thread_create(@ptrCast(@alignCast(thread_ptr)), name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, tcb_size);
}

fn ux_device_port_stack_ops() *const anyopaque {
    return @ptrCast(ux_dcd.ux_device_port_stack_ops());
}
fn _ux_device_class_storage_entry(command: ?*anyopaque) callconv(.c) u32 {
    return usb_rt.msc._ux_device_class_storage_entry(@ptrCast(@alignCast(command)));
}
const ux_dcd_ra8_usb_initialize = ux_dcd.ux_dcd_ra8_usb_initialize;

var tx_kernel_up: bool = false;
var device_thread: [tx_thread_size]u8 align(4) = @splat(0);
var device_stack: [wlun_thread_stack]u8 align(8) = @splat(0);
var host_thread: [tx_thread_size]u8 align(4) = @splat(0);
var host_stack: [wlun_host_stack]u8 align(8) = @splat(0);
var usbx_pool: [wlun_usbx_pool_bytes]u8 align(8) = @splat(0);

var msc_vendor_id: [8:0]u8 = "RA8D2   ".*;
var msc_product_id: [16:0]u8 = "WRITABLE-RAM RW ".*;
var msc_product_rev: [4:0]u8 = "0001".*;
var device_thread_name: [11:0]u8 = "wlun_device".*;
var host_thread_name: [9:0]u8 = "wlun_host".*;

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
    .langid = k_ra8_usb_desc_langid_en_us,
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

var device_framework_fs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var device_framework_len: u32 = 0;
var string_framework_len: u32 = 0;
var language_id_framework_len: u32 = 0;

fn wlun_storage_entry(command: ?*anyopaque) callconv(.c) u32 {
    return _ux_device_class_storage_entry(command);
}

const wlun_msc_driver: Ra8UsbDeviceClassDriver = .{
    .name = "ux_slave_class_storage",
    .entry = wlun_storage_entry,
};

pub export fn SysTick_Handler() callconv(.c) void {
    core.time.onTick();
    const kup: *const volatile bool = &tx_kernel_up;
    if (kup.*) {
        example_helpers.usb_api._tx_timer_interrupt();
        ux_dcd_ra8_usb_irq_reenable();
    }
}

fn demoUsbBuildFrameworks() u16 {
    const function: [1]Ra8UsbClass = .{.{
        .kind = k_ra8_usb_class_msc,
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
    if (composed != k_ra8_ok) return composed;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

fn wlun_msc_read(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) callconv(.c) u32 {
    _ = storage;
    _ = lun;
    const rc: *volatile u32 = &s_dbg_read_calls;
    rc.* += 1;
    if (lba > wlun_sectors or number_blocks > (wlun_sectors - lba)) {
        media_status.* = ux_sense_lba_oob;
        return ux_error_val;
    }
    const offset = lba * wlun_block_size;
    const len = number_blocks * wlun_block_size;
    @memcpy(data_pointer[0..len], disk[offset .. offset + len]);
    media_status.* = 0;
    _ = board.leds.toggle(k_ra8_board_led1);
    return ux_success_val;
}

fn wlun_msc_write(
    storage: ?*anyopaque,
    lun: u32,
    data_pointer: [*]u8,
    number_blocks: u32,
    lba: u32,
    media_status: *u32,
) callconv(.c) u32 {
    _ = storage;
    _ = lun;
    const wc: *volatile u32 = &s_dbg_write_calls;
    wc.* += 1;
    if (lba > wlun_sectors or number_blocks > (wlun_sectors - lba)) {
        media_status.* = ux_sense_lba_oob;
        return ux_error_val;
    }
    const offset = lba * wlun_block_size;
    const len = number_blocks * wlun_block_size;
    @memcpy(disk[offset .. offset + len], data_pointer[0..len]);
    const wb: *volatile u32 = &s_dbg_write_blocks;
    wb.* += number_blocks;
    media_status.* = 0;
    _ = board.leds.toggle(k_ra8_board_led2);
    return ux_success_val;
}

fn wlun_msc_status(
    storage: ?*anyopaque,
    lun: u32,
    media_id: u32,
    media_status: *u32,
) callconv(.c) u32 {
    _ = storage;
    _ = lun;
    _ = media_id;
    media_status.* = 0;
    return ux_success_val;
}

fn wlunFillLun(p: *UxSlaveClassStorageParameter, idx: u32) void {
    p.lun[idx].last_lba = wlun_sectors - 1;
    p.lun[idx].block_length = wlun_block_size;
    p.lun[idx].media_type = ux_media_fat_disk_val;
    p.lun[idx].removable_flag = ux_media_is_removable_val;
    p.lun[idx].read_only_flag = ux_false_val;
    p.lun[idx].media_read = wlun_msc_read;
    p.lun[idx].media_write = wlun_msc_write;
    p.lun[idx].media_status = wlun_msc_status;
}

fn wlunUsbOpen() u16 {
    const built = demoUsbBuildFrameworks();
    if (built != k_ra8_ok) return built;

    var msc_params: UxSlaveClassStorageParameter = .{};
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
        .port = k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = wlun_usbx_pool_bytes,
        .pool = &usbx_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .ops = ux_device_port_stack_ops(),
        .class_driver = &wlun_msc_driver,
        .class_param = &msc_params,
    };
    return usb_pal.abi.ra8_usb_device_open(&cfg);
}

fn wlun_device_worker(arg: u32) callconv(.c) void {
    _ = arg;
    var e = wlunUsbOpen();
    if (e != k_ra8_ok) {
        const ep: *volatile u32 = &s_dbg_dev_err;
        ep.* = e;
        return;
    }
    const ds: *volatile u32 = &s_dbg_dev_step;
    ds.* = wlun_dev_step_class;
    e = ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_fs);
    if (e != k_ra8_ok) {
        const ep: *volatile u32 = &s_dbg_dev_err;
        ep.* = e;
        return;
    }
    ds.* = wlun_dev_step_dcd;
    e = hal.abi.ra8_usb_device_attach(k_ra8_usb_speed_fs, true);
    if (e != k_ra8_ok) {
        const ep: *volatile u32 = &s_dbg_dev_err;
        ep.* = e;
        return;
    }
    ds.* = wlun_dev_step_attach;
    while (true) {
        ds.* = wlun_dev_step_parked;
        _ = usb_types._tx_thread_sleep(wlun_idle_ticks);
    }
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    const kup: *volatile bool = &tx_kernel_up;
    kup.* = true;
    _ = _txe_thread_create(
        &device_thread,
        @ptrCast(&device_thread_name),
        wlun_device_worker,
        0,
        &device_stack,
        wlun_thread_stack,
        wlun_dev_priority,
        wlun_dev_priority,
        tx_no_time_slice_val,
        tx_auto_start_val,
        tx_thread_size,
    );
    _ = _txe_thread_create(
        &host_thread,
        @ptrCast(&host_thread_name),
        host.wlun_host_worker,
        0,
        &host_stack,
        wlun_host_stack,
        wlun_host_priority,
        wlun_host_priority,
        tx_no_time_slice_val,
        tx_auto_start_val,
        tx_thread_size,
    );
}

fn wlunPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn wlunRouteUsbOrHalt() void {
    if (board.usb.portInit(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (board.io_expander.setUsbhsHostMode() != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (board.usb.hsPowerSet(true) != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (hal.abi.ra8_pfs_route_peripheral(k_ra8_board_usbhs_pin_vbus, k_ra8_psel_usb_hs, "wlun.hs_vbus") != k_ra8_ok) {
        wlunPanicHalt();
    }
}

fn wlunSetupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .console_baud = wlun_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (hal.abi.ra8_cgc_usbfs_clock_enable() != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (hal.abi.ra8_cgc_usbhs_pll_enable() != k_ra8_ok) {
        wlunPanicHalt();
    }
    wlunRouteUsbOrHalt();
}

pub fn main() void {
    wlunSetupOrHalt();
    hal.isr.enableGlobals();
    net_types._tx_initialize_kernel_enter();
    wlunPanicHalt();
}
