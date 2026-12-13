//! USB host-mode MSC browse over the on-board self-loop.

const abi = @import("usb_abi.zig");
const host = @import("usb_host_msc_browse_host.zig");
const steps = @import("usb_host_msc_browse_steps.zig");

var s_tx_kernel_up: bool = false;
var s_device_thread: [abi.k_tx_thread_bytes]u8 align(4) = undefined;
var s_device_stack: [abi.k_thread_stack]u8 align(8) = undefined;
var s_host_thread: [abi.k_tx_thread_bytes]u8 align(4) = undefined;
var s_host_stack: [abi.k_host_stack]u8 align(8) = undefined;
var s_usbx_pool: [abi.k_usbx_pool_bytes]u8 align(4) = undefined;

var s_msc_vendor_id: [9]u8 = "RA8D2   \x00".*;
var s_msc_product_id: [17]u8 = "SELFTEST MRAM RO\x00".*;
var s_msc_product_rev: [5]u8 = "0001\x00".*;
var s_dev_name: [16]u8 = "selftest_device\x00".*;
var s_host_name: [14]u8 = "selftest_host\x00".*;

var s_device_framework_fs: [128]u8 = undefined;
var s_device_framework_fs_len: u32 = 0;
var s_string_framework: [204]u8 = undefined;
var s_string_framework_len: u32 = 0;
var s_language_id_framework: [4]u8 = undefined;
var s_language_id_framework_len: u32 = 0;

const k_demo_usb_device: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x000E,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 SELFTEST",
    .serial = "00000004",
    .langid = abi.k_ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
};

const k_demo_usb_msc_fs: abi.DescMsc = .{
    .in_ep = 0x81,
    .out_ep = 0x02,
    .data_bytes = 64,
    .high_speed = false,
};

pub export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    const p: *const volatile bool = &s_tx_kernel_up;
    if (p.*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn buildFrameworks() u32 {
    const func: [1]abi.UsbClass = .{.{ .kind = abi.k_ra8_usb_class_msc, .payload = .{ .msc = k_demo_usb_msc_fs } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &k_demo_usb_device, .classes = &func, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    const err = abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != abi.k_ra8_ok) return err;
    s_device_framework_fs_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return abi.k_ra8_ok;
}

fn usbOpen() u32 {
    const built = buildFrameworks();
    if (built != abi.k_ra8_ok) return built;
    var msc_params: abi.StorageParam = .{
        .number_lun = 1,
        .vendor_id = &s_msc_vendor_id,
        .product_id = &s_msc_product_id,
        .product_rev = &s_msc_product_rev,
    };
    msc_params.lun[0] = .{
        .last_lba = abi.k_fat_total_sectors - 1,
        .block_length = abi.k_block_size,
        .media_type = abi.k_ux_media_fat_disk,
        .removable_flag = abi.k_ux_media_is_removable,
        .read_only_flag = abi.k_ux_true,
        .media_read = steps.mscRead,
        .media_write = steps.mscWrite,
        .media_status = steps.mscStatus,
    };
    var fw: abi.UsbFrameworks = .{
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
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = abi.k_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops_with_dcd(),
        .class_driver = &abi.k_msc_driver,
        .class_param = &msc_params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn deviceWorker(_: u32) callconv(.c) void {
    if (usbOpen() != abi.k_ra8_ok) return;
    if (abi.ra8_usb_device_attach(abi.k_ra8_usb_speed_fs, true) != abi.k_ra8_ok) return;
    while (true) {
        _ = abi._tx_thread_sleep(abi.k_idle_ticks);
    }
}

fn hostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(abi.k_boot_wait_ticks);
    while (true) {
        if (host.hostPass() == abi.k_ra8_ok) break;
        _ = abi._tx_thread_sleep(abi.k_retry_ticks);
    }
    while (true) {
        _ = abi._tx_thread_sleep(abi.k_idle_ticks);
    }
}

pub export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    const p_up: *volatile bool = &s_tx_kernel_up;
    p_up.* = true;
    _ = abi._txe_thread_create(&s_device_thread, @ptrCast(&s_dev_name), deviceWorker, 0, &s_device_stack, abi.k_thread_stack, abi.k_dev_priority, abi.k_dev_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
    _ = abi._txe_thread_create(&s_host_thread, @ptrCast(&s_host_name), hostWorker, 0, &s_host_stack, abi.k_host_stack, abi.k_host_priority, abi.k_host_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

export fn main() callconv(.c) void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = abi.k_baud,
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
