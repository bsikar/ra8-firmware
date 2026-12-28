//! USB host-mode MSC browse over the on-board self-loop.

const abi = @import("example_helpers").usb_api;
const host = @import("usb_host_msc_browse_host.zig");
const steps = @import("usb_host_msc_browse_steps.zig");

var tx_kernel_up: bool = false;
var device_thread: [abi.tx_thread_bytes]u8 align(4) = undefined;
var device_stack: [abi.thread_stack_val]u8 align(8) = undefined;
var host_thread: [abi.tx_thread_bytes]u8 align(4) = undefined;
var host_stack: [abi.host_stack_val]u8 align(8) = undefined;
var usbx_pool: [abi.usbx_pool_bytes]u8 align(4) = undefined;

var msc_vendor_id: [9]u8 = "RA8D2   \x00".*;
var msc_product_id: [17]u8 = "SELFTEST MRAM RO\x00".*;
var msc_product_rev: [5]u8 = "0001\x00".*;
var dev_name: [16]u8 = "selftest_device\x00".*;
var host_name: [14]u8 = "selftest_host\x00".*;

var device_framework_fs: [128]u8 = undefined;
var device_framework_fs_len: u32 = 0;
var string_framework: [204]u8 = undefined;
var string_framework_len: u32 = 0;
var language_id_framework: [4]u8 = undefined;
var language_id_framework_len: u32 = 0;

const demo_usb_device: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x000E,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 SELFTEST",
    .serial = "00000004",
    .langid = abi.k_ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
};

const demo_usb_msc_fs: abi.DescMsc = .{
    .in_ep = 0x81,
    .out_ep = 0x02,
    .data_bytes = 64,
    .high_speed = false,
};

pub export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    const p: *const volatile bool = &tx_kernel_up;
    if (p.*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn buildFrameworks() u32 {
    const func: [1]abi.UsbClass = .{.{ .kind = abi.k_ra8_usb_class_msc, .payload = .{ .msc = demo_usb_msc_fs } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &demo_usb_device, .classes = &func, .class_count = 1 };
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
    device_framework_fs_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return abi.k_ra8_ok;
}

fn usbOpen() u32 {
    const built = buildFrameworks();
    if (built != abi.k_ra8_ok) return built;
    var msc_params: abi.StorageParam = .{
        .number_lun = 1,
        .vendor_id = &msc_vendor_id,
        .product_id = &msc_product_id,
        .product_rev = &msc_product_rev,
    };
    msc_params.lun[0] = .{
        .last_lba = abi.fat_total_sectors - 1,
        .block_length = abi.block_size_val,
        .media_type = abi.ux_media_fat_disk,
        .removable_flag = abi.ux_media_is_removable,
        .read_only_flag = abi.ux_true,
        .media_read = steps.mscRead,
        .media_write = steps.mscWrite,
        .media_status = steps.mscStatus,
    };
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .device_len = device_framework_fs_len,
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
        .pool_bytes = abi.usbx_pool_bytes,
        .pool = &usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops_with_dcd(),
        .class_driver = &abi.msc_driver,
        .class_param = &msc_params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn deviceWorker(_: u32) callconv(.c) void {
    if (usbOpen() != abi.k_ra8_ok) return;
    if (abi.ra8_usb_device_attach(abi.k_ra8_usb_speed_fs, true) != abi.k_ra8_ok) return;
    while (true) {
        _ = abi._tx_thread_sleep(abi.idle_ticks);
    }
}

fn hostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(abi.boot_wait_ticks);
    while (true) {
        if (host.hostPass() == abi.k_ra8_ok) break;
        _ = abi._tx_thread_sleep(abi.retry_ticks);
    }
    while (true) {
        _ = abi._tx_thread_sleep(abi.idle_ticks);
    }
}

pub export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    const up_ptr: *volatile bool = &tx_kernel_up;
    up_ptr.* = true;
    _ = abi._txe_thread_create(&device_thread, @ptrCast(&dev_name), deviceWorker, 0, &device_stack, abi.thread_stack_val, abi.dev_priority, abi.dev_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
    _ = abi._txe_thread_create(&host_thread, @ptrCast(&host_name), hostWorker, 0, &host_stack, abi.host_stack_val, abi.host_priority, abi.host_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = abi.baud_val,
        .leds_mask = abi.k_ra8_board_bringup_led1 | abi.k_ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.k_ra8_board_usb_port_fs, abi.k_ra8_board_usb_role_device) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbhs_pin_vbus, abi.k_ra8_psel_usb_hs, "selftest.hs_vbus") != abi.k_ra8_ok) panicHalt();
    abi.ra8_isr_globals_enable();
    abi._tx_initialize_kernel_enter();
    panicHalt();
}
