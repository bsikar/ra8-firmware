//! USB self-loop config B: FS host reads the HS device's MSC MRAM disk.

const rtos_rt = @import("rtos_runtime");
const abi = @import("example_helpers").usb_selftest;
const fatdisk = @import("usb_selftest_fs_host_fatdisk.zig");
const host = @import("usb_selftest_fs_host_host.zig");

var tx_kernel_up: bool = false;
var device_thread: rtos_rt.Thread = .{};
var device_stack: [abi.thread_stack_val]u8 align(8) = @splat(0);
var host_thread: rtos_rt.Thread = .{};
var host_stack: [abi.host_stack_val]u8 align(8) = @splat(0);

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &tx_kernel_up).*) {
        abi.timerInterrupt();
        abi.usb_dcd_irq_reenable();
    }
}

fn appDefine(_: ?*anyopaque) void {
    @as(*volatile bool, &tx_kernel_up).* = true;
    device_thread.spawn(.{ .name = "device_thread", .entry = &fatdisk.selftestDeviceWorker, .stack = &device_stack, .priority = abi.dev_priority }) catch {};
    host_thread.spawn(.{ .name = "host_thread", .entry = &host.selftestHostWorker, .stack = &host_stack, .priority = abi.host_priority }) catch {};
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = abi.baud_val,
        .leds_mask = abi.ra8_board_bringup_led1 | abi.ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbhs_pin_vbus, abi.ra8_psel_usb_hs, "selftest.hs_vbus") != abi.ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(false) != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbfs_pin_vbus, abi.ra8_psel_usb_fs, "selftest.fs_vbus") != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbfs_pin_vbusen, abi.ra8_psel_usb_fs, "selftest.fs_vbusen") != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbfs_pin_dp, abi.ra8_psel_usb_fs, "selftest.fs_dp") != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbfs_pin_dm, abi.ra8_psel_usb_fs, "selftest.fs_dm") != abi.ok) panicHalt();
    abi.ra8_isr_globals_enable();
    rtos_rt.setAppDefine(&appDefine);
    rtos_rt.enterKernel();
    panicHalt();
}
