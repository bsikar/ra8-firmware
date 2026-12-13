//! USB self-loop soak test: 16x 1 MiB MRAM verification sweeps over HS host <-> FS MSC device.

const abi = @import("usb_abi.zig");
const dev = @import("usb_selftest_device.zig");
const host = @import("usb_selftest_host.zig");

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

fn selftestHostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(abi.k_boot_wait_ticks);
    while (true) {
        if (host.selftestHostPass() == abi.k_ra8_ok) break;
        _ = abi._tx_thread_sleep(abi.k_retry_ticks);
    }
    while (true) _ = abi._tx_thread_sleep(abi.k_idle_ticks);
}

export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile bool, &s_tx_kernel_up).* = true;
    _ = abi._txe_thread_create(&s_device_thread, &s_dev_name, dev.selftestDeviceWorker, 0, &s_device_stack, abi.k_thread_stack, abi.k_dev_priority, abi.k_dev_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
    _ = abi._txe_thread_create(&s_host_thread, &s_host_name, selftestHostWorker, 0, &s_host_stack, abi.k_host_stack, abi.k_host_priority, abi.k_host_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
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
    if (abi.ra8_board_usb_port_init(abi.k_ra8_board_usb_port_fs, abi.k_ra8_board_usb_role_device) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbhs_pin_vbus, abi.k_ra8_psel_usb_hs, "selftest.hs_vbus") != abi.k_ra8_ok) panicHalt();
    abi.ra8_isr_globals_enable();
    abi._tx_initialize_kernel_enter();
    panicHalt();
}
