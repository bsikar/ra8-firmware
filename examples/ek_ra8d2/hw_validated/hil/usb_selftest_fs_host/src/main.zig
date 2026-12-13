//! USB self-loop config B: FS host reads the HS device's MSC MRAM disk.

const abi = @import("usb_abi.zig");
const fatdisk = @import("usb_selftest_fs_host_fatdisk.zig");
const host = @import("usb_selftest_fs_host_host.zig");

var s_tx_kernel_up: bool = false;
var s_device_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_device_stack: [abi.k_thread_stack]u8 align(8) = @splat(0);
var s_host_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_host_stack: [abi.k_host_stack]u8 align(8) = @splat(0);

var s_dev_name = "selftest_device".*;
var s_host_name = "selftest_host".*;

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &s_tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile bool, &s_tx_kernel_up).* = true;
    _ = abi._txe_thread_create(&s_device_thread, &s_dev_name, fatdisk.selftestDeviceWorker, 0, &s_device_stack, abi.k_thread_stack, abi.k_dev_priority, abi.k_dev_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
    _ = abi._txe_thread_create(&s_host_thread, &s_host_name, host.selftestHostWorker, 0, &s_host_stack, abi.k_host_stack, abi.k_host_priority, abi.k_host_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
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
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbhs_pin_vbus, abi.k_ra8_psel_usb_hs, "selftest.hs_vbus") != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(false) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbfs_pin_vbus, abi.k_ra8_psel_usb_fs, "selftest.fs_vbus") != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbfs_pin_vbusen, abi.k_ra8_psel_usb_fs, "selftest.fs_vbusen") != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbfs_pin_dp, abi.k_ra8_psel_usb_fs, "selftest.fs_dp") != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbfs_pin_dm, abi.k_ra8_psel_usb_fs, "selftest.fs_dm") != abi.k_ra8_ok) panicHalt();
    abi.ra8_isr_globals_enable();
    abi._tx_initialize_kernel_enter();
    panicHalt();
}
