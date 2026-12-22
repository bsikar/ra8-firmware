const console = @import("usb_selftest_wlun_console.zig");
const host = @import("usb_selftest_wlun_host.zig");

comptime {
    _ = console;
    _ = host;
}

const k_ra8_ok: u16 = 0;

const k_wlun_thread_stack: u32 = 4096;
const k_wlun_host_stack: u32 = 8192;
const k_wlun_usbx_pool_bytes: u32 = 32768;
const k_wlun_idle_ticks: u32 = 50;
const k_wlun_baud: u32 = 115200;
const k_wlun_dev_priority: u32 = 8;
const k_wlun_host_priority: u32 = 24;

const k_wlun_count: u32 = 1;
const k_wlun_sectors: u32 = 64;
const k_wlun_block_size: u32 = 512;

const k_wlun_dev_step_class: u32 = 2;
const k_wlun_dev_step_dcd: u32 = 3;
const k_wlun_dev_step_attach: u32 = 4;
const k_wlun_dev_step_parked: u32 = 5;

const k_tx_no_time_slice: u32 = 0;
const k_tx_auto_start: u32 = 1;
const k_tx_thread_size: u32 = 176;

const k_ux_success: u32 = 0;
const k_ux_error: u32 = 0xFF;
const k_ux_false: u32 = 0;
const k_ux_media_fat_disk: u32 = 0;
const k_ux_media_is_removable: u32 = 0x100;
const k_ux_sense_lba_oob: u32 = 0x2105;

const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_device_port_fs: u8 = 0;
const k_ra8_usb_class_msc: u8 = 3;
const k_ra8_usb_desc_langid_en_us: u16 = 0x0409;
const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;

const k_demo_usb_vid: u16 = 0x1209;
const k_demo_usb_pid: u16 = 0x0014;
const k_demo_usb_bcd_device: u16 = 0x0100;
const k_demo_usb_max_power_ma: u16 = 100;
const k_demo_usb_in_ep: u8 = 0x81;
const k_demo_usb_out_ep: u8 = 0x02;
const k_demo_usb_data_bytes: u16 = 64;
const k_demo_usb_functions: u8 = 1;

const k_ra8_board_usb_port_fs: u8 = 0;
const k_ra8_board_usb_role_device: u8 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led2: u32 = 2;
const k_ra8_board_usbhs_pin_vbus: u16 = (4 << 8) | 8;
const k_ra8_psel_usb_hs: u8 = 0x14;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32,
    leds_mask: u32,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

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

extern fn ra8_time_on_tick() callconv(.c) void;
extern fn _tx_timer_interrupt() callconv(.c) void;
extern fn ux_dcd_ra8_usb_irq_reenable() callconv(.c) void;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _txe_thread_create(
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
) callconv(.c) u32;
extern fn _tx_thread_sleep(timer_input: u32) callconv(.c) u32;

extern fn ra8_usb_device_compose(cfg: *const Ra8UsbDeviceCfg, out: *Ra8UsbDeviceFrameworks) callconv(.c) u16;
extern fn ra8_usb_device_open(cfg: *const Ra8UsbDeviceOpenCfg) callconv(.c) u16;
extern fn ux_device_port_stack_ops() callconv(.c) *const anyopaque;
extern fn _ux_device_class_storage_entry(command: ?*anyopaque) callconv(.c) u32;
extern fn ux_dcd_ra8_usb_initialize(speed: u8) callconv(.c) u16;
extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) u16;

inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
inline fn ra8_board_usb_port_init(port: u8, role: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_usb_port_init(port: u8, role: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usb_port_init(port, role));
}
extern fn ra8_board_io_expander_set_usbhs_host_mode() callconv(.c) u16;
inline fn ra8_board_usbhs_pwr_set(on: bool) u16 {
    const Abi = struct {
        extern fn ra8_board_usbhs_pwr_set(on: bool) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usbhs_pwr_set(on));
}
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) u16;
extern fn ra8_cgc_usbhs_pll_enable() callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;

var s_tx_kernel_up: bool = false;
var s_device_thread: [k_tx_thread_size]u8 align(4) = @splat(0);
var s_device_stack: [k_wlun_thread_stack]u8 align(8) = @splat(0);
var s_host_thread: [k_tx_thread_size]u8 align(4) = @splat(0);
var s_host_stack: [k_wlun_host_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [k_wlun_usbx_pool_bytes]u8 align(8) = @splat(0);

var s_msc_vendor_id: [8:0]u8 = "RA8D2   ".*;
var s_msc_product_id: [16:0]u8 = "WRITABLE-RAM RW ".*;
var s_msc_product_rev: [4:0]u8 = "0001".*;
var s_device_thread_name: [11:0]u8 = "wlun_device".*;
var s_host_thread_name: [9:0]u8 = "wlun_host".*;

export var s_dbg_read_calls: u32 = 0;
export var s_dbg_write_calls: u32 = 0;
export var s_dbg_write_blocks: u32 = 0;
export var s_dbg_dev_step: u32 = 0;
export var s_dbg_dev_err: u32 = 0;

var s_disk: [k_wlun_sectors * k_wlun_block_size]u8 align(4) = @splat(0);

const k_demo_usb_device: Ra8UsbDescDevice = .{
    .vid = k_demo_usb_vid,
    .pid = k_demo_usb_pid,
    .bcd_device = k_demo_usb_bcd_device,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 MULTILUN",
    .serial = "00000013",
    .langid = k_ra8_usb_desc_langid_en_us,
    .max_power_ma = k_demo_usb_max_power_ma,
    .self_powered = false,
    .remote_wakeup = false,
};

const k_demo_usb_msc: Ra8UsbDescMsc = .{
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

export fn wlun_storage_entry(command: ?*anyopaque) callconv(.c) u32 {
    return _ux_device_class_storage_entry(command);
}

const s_wlun_msc_driver: Ra8UsbDeviceClassDriver = .{
    .name = "ux_slave_class_storage",
    .entry = wlun_storage_entry,
};

pub export fn SysTick_Handler() callconv(.c) void {
    ra8_time_on_tick();
    const kup: *const volatile bool = &s_tx_kernel_up;
    if (kup.*) {
        _tx_timer_interrupt();
        ux_dcd_ra8_usb_irq_reenable();
    }
}

fn demoUsbBuildFrameworks() u16 {
    const function: [1]Ra8UsbClass = .{.{
        .kind = k_ra8_usb_class_msc,
        .payload = .{ .msc = k_demo_usb_msc },
    }};
    const cfg: Ra8UsbDeviceCfg = .{
        .desc = &k_demo_usb_device,
        .classes = &function,
        .class_count = k_demo_usb_functions,
    };
    var fw: Ra8UsbDeviceFrameworks = .{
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

export fn wlun_msc_read(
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
    if ((lba + number_blocks) > k_wlun_sectors) {
        media_status.* = k_ux_sense_lba_oob;
        return k_ux_error;
    }
    const offset = lba * k_wlun_block_size;
    const len = number_blocks * k_wlun_block_size;
    @memcpy(data_pointer[0..len], s_disk[offset .. offset + len]);
    media_status.* = 0;
    _ = ra8_board_led_toggle(k_ra8_board_led1);
    return k_ux_success;
}

export fn wlun_msc_write(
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
    if ((lba + number_blocks) > k_wlun_sectors) {
        media_status.* = k_ux_sense_lba_oob;
        return k_ux_error;
    }
    const offset = lba * k_wlun_block_size;
    const len = number_blocks * k_wlun_block_size;
    @memcpy(s_disk[offset .. offset + len], data_pointer[0..len]);
    const wb: *volatile u32 = &s_dbg_write_blocks;
    wb.* += number_blocks;
    media_status.* = 0;
    _ = ra8_board_led_toggle(k_ra8_board_led2);
    return k_ux_success;
}

export fn wlun_msc_status(
    storage: ?*anyopaque,
    lun: u32,
    media_id: u32,
    media_status: *u32,
) callconv(.c) u32 {
    _ = storage;
    _ = lun;
    _ = media_id;
    media_status.* = 0;
    return k_ux_success;
}

fn wlunFillLun(p: *UxSlaveClassStorageParameter, idx: u32) void {
    p.lun[idx].last_lba = k_wlun_sectors - 1;
    p.lun[idx].block_length = k_wlun_block_size;
    p.lun[idx].media_type = k_ux_media_fat_disk;
    p.lun[idx].removable_flag = k_ux_media_is_removable;
    p.lun[idx].read_only_flag = k_ux_false;
    p.lun[idx].media_read = wlun_msc_read;
    p.lun[idx].media_write = wlun_msc_write;
    p.lun[idx].media_status = wlun_msc_status;
}

fn wlunUsbOpen() u16 {
    const built = demoUsbBuildFrameworks();
    if (built != k_ra8_ok) return built;

    var msc_params: UxSlaveClassStorageParameter = .{};
    msc_params.number_lun = k_wlun_count;
    msc_params.vendor_id = &s_msc_vendor_id;
    msc_params.product_id = &s_msc_product_id;
    msc_params.product_rev = &s_msc_product_rev;
    var idx: u32 = 0;
    while (idx < k_wlun_count) : (idx += 1) {
        wlunFillLun(&msc_params, idx);
    }

    var fw: Ra8UsbDeviceFrameworks = .{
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
    const cfg: Ra8UsbDeviceOpenCfg = .{
        .port = k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = k_wlun_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .ops = ux_device_port_stack_ops(),
        .class_driver = &s_wlun_msc_driver,
        .class_param = &msc_params,
    };
    return ra8_usb_device_open(&cfg);
}

export fn wlun_device_worker(arg: u32) callconv(.c) void {
    _ = arg;
    var e = wlunUsbOpen();
    if (e != k_ra8_ok) {
        const ep: *volatile u32 = &s_dbg_dev_err;
        ep.* = e;
        return;
    }
    const ds: *volatile u32 = &s_dbg_dev_step;
    ds.* = k_wlun_dev_step_class;
    e = ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_fs);
    if (e != k_ra8_ok) {
        const ep: *volatile u32 = &s_dbg_dev_err;
        ep.* = e;
        return;
    }
    ds.* = k_wlun_dev_step_dcd;
    e = ra8_usb_device_attach(k_ra8_usb_speed_fs, true);
    if (e != k_ra8_ok) {
        const ep: *volatile u32 = &s_dbg_dev_err;
        ep.* = e;
        return;
    }
    ds.* = k_wlun_dev_step_attach;
    while (true) {
        ds.* = k_wlun_dev_step_parked;
        _ = _tx_thread_sleep(k_wlun_idle_ticks);
    }
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    const kup: *volatile bool = &s_tx_kernel_up;
    kup.* = true;
    _ = _txe_thread_create(
        &s_device_thread,
        @ptrCast(&s_device_thread_name),
        wlun_device_worker,
        0,
        &s_device_stack,
        k_wlun_thread_stack,
        k_wlun_dev_priority,
        k_wlun_dev_priority,
        k_tx_no_time_slice,
        k_tx_auto_start,
        k_tx_thread_size,
    );
    _ = _txe_thread_create(
        &s_host_thread,
        @ptrCast(&s_host_thread_name),
        host.wlun_host_worker,
        0,
        &s_host_stack,
        k_wlun_host_stack,
        k_wlun_host_priority,
        k_wlun_host_priority,
        k_tx_no_time_slice,
        k_tx_auto_start,
        k_tx_thread_size,
    );
}

fn wlunPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn wlunRouteUsbOrHalt() void {
    if (ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (ra8_board_io_expander_set_usbhs_host_mode() != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (ra8_board_usbhs_pwr_set(true) != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (ra8_pfs_route_peripheral(k_ra8_board_usbhs_pin_vbus, k_ra8_psel_usb_hs, "wlun.hs_vbus") != k_ra8_ok) {
        wlunPanicHalt();
    }
}

fn wlunSetupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .console_baud = k_wlun_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) {
        wlunPanicHalt();
    }
    if (ra8_cgc_usbhs_pll_enable() != k_ra8_ok) {
        wlunPanicHalt();
    }
    wlunRouteUsbOrHalt();
}

pub fn main() void {
    wlunSetupOrHalt();
    ra8_isr_globals_enable();
    _tx_initialize_kernel_enter();
    wlunPanicHalt();
}
