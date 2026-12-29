//! USB self-loop soak test: 16x 1 MiB MRAM verification sweeps over HS host <-> FS MSC device.

const tx_rt = @import("ra8_c6proto").tx_types;
const abi = @import("example_helpers").usb_selftest;
const dev = @import("usb_selftest_device.zig");
const host = @import("usb_selftest_host.zig");

var tx_kernel_up: bool = false;
var device_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var device_stack: [abi.thread_stack_val]u8 align(8) = @splat(0);
var host_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var host_stack: [abi.host_stack_val]u8 align(8) = @splat(0);

var dev_name = "selftest_device".*;
var host_name = "selftest_host".*;

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn selftestHostWorker(_: u32) callconv(.c) void {
    _ = tx_rt._tx_thread_sleep(abi.boot_wait_ticks);
    while (true) {
        if (host.selftestHostPass() == abi.ok) break;
        _ = tx_rt._tx_thread_sleep(abi.retry_ticks);
    }
    while (true) _ = tx_rt._tx_thread_sleep(abi.idle_ticks);
}

fn txApplicationDefine(_: ?*anyopaque) void {
    @as(*volatile bool, &tx_kernel_up).* = true;
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&device_thread)), &dev_name, @ptrCast(&dev.selftestDeviceWorker), 0, &device_stack, abi.thread_stack_val, abi.dev_priority, abi.dev_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&host_thread)), &host_name, @ptrCast(&selftestHostWorker), 0, &host_stack, abi.host_stack_val, abi.host_priority, abi.host_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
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
    if (abi.ra8_board_usb_port_init(abi.ra8_board_usb_port_fs, abi.ra8_board_usb_role_device) != abi.ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbhs_pin_vbus, abi.ra8_psel_usb_hs, "selftest.hs_vbus") != abi.ok) panicHalt();
    abi.ra8_isr_globals_enable();
    tx_rt.setAppDefine(&txApplicationDefine);
    tx_rt._tx_initialize_kernel_enter();
    panicHalt();
}
