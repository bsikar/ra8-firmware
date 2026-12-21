//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bootable freestanding RP2350 (Cortex-M33) demo firmware (RA8FW-1829).
//!
//! Brings up PMSAv8 MPU protection, binds all five neutral `libs/if` HAL
//! adapters (`if_gpio`, `if_uart`, `if_spi`, `if_i2c`, `if_flash`), writes a
//! boot banner over PL011 UART0, configures SysTick + PendSV round-robin
//! scheduling, and idles cleanly in WFI.

const fw_if_api = @import("fw_if_api");
const fw_if = @import("fw_if");
const board = @import("fw_board_rp2350");

const Startup = board.startup.BindStartup(.{
    .entry_fn = boardMain,
    .sv_call = &board.context_switch.rp2350SvcHandler,
    .pend_sv = @ptrCast(&board.context_switch.rp2350PendSvHandler),
    .sys_tick = &board.context_switch.rp2350SysTickHandler,
});

comptime {
    Startup.exportVectors();
}

var g_sched: board.context_switch.Scheduler = board.context_switch.Scheduler.init();
var g_task_a_stack: [512]u8 align(8) = @splat(0);
var g_task_b_stack: [512]u8 align(8) = @splat(0);

var g_gpio_ctrl: board.if_gpio.Controller = board.if_gpio.Controller.init(true);
var g_uart_ctrl: board.if_uart.Controller = board.if_uart.Controller.init(board.if_uart.default_peri_clk_hz, true);
var g_spi_ctrl: board.if_spi.Controller = board.if_spi.Controller.init(board.if_spi.default_peri_clk_hz, true);
var g_i2c_ctrl: board.if_i2c.Controller = board.if_i2c.Controller.init(board.if_i2c.default_peri_clk_hz, true);

fn demoWorker(_: usize) callconv(.c) void {
    while (true) {
        board.context_switch.pendContextSwitch();
        if (comptime board.startup.is_cortex_m33) {
            asm volatile ("wfi");
        }
    }
}

fn boardMain() noreturn {
    board.mpu.applyTable(&board.mpu.canonical_rp2350_regions) catch {};

    var gpio_h: fw_if_api.gpio.Gpio = .{ .iface = null, .ctx = null, .bound = false };
    _ = g_gpio_ctrl.bind(&gpio_h);
    _ = fw_if_api.gpio.configure(&gpio_h, board.if_gpio.led_pin, .{
        .direction = fw_if_api.gpio.Direction.output,
        .pull = fw_if_api.gpio.Pull.none,
    });
    _ = fw_if_api.gpio.write(&gpio_h, board.if_gpio.led_pin, true);

    var uart_h: fw_if_api.uart.Uart = .{ .iface = null, .ctx = null, .bound = false };
    _ = g_uart_ctrl.bind(&uart_h);
    _ = fw_if_api.uart.configure(&uart_h, 0, .{
        .baud = 115_200,
        .data_bits = fw_if_api.uart.DataBits.eight,
        .parity = fw_if_api.uart.Parity.none,
        .stop_bits = fw_if_api.uart.StopBits.one,
    });
    const banner = "fw_board_rp2350: Cortex-M33 boot OK (MPU+SysTick+HAL)\r\n";
    _ = fw_if_api.uart.write(&uart_h, 0, banner.ptr, banner.len);

    var spi_h: fw_if_api.spi.Spi = .{ .iface = null, .ctx = null, .bound = false };
    _ = g_spi_ctrl.bind(&spi_h);
    _ = fw_if_api.spi.configure(&spi_h, 0, .{
        .clock_hz = 1_000_000,
        .mode = fw_if_api.spi.Mode.mode_0,
    });

    var i2c_h: fw_if_api.i2c.I2c = .{ .iface = null, .ctx = null, .bound = false };
    _ = g_i2c_ctrl.bind(&i2c_h);
    _ = fw_if_api.i2c.configure(&i2c_h, 0, .{ .speed = fw_if_api.i2c.Speed.fast });

    var flash = board.if_flash.FlashDevice.initXipPartition(0, 64 * 1024, true) catch unreachable;
    const bd = flash.asBlockdev();
    var caps: fw_if.blockdev.Caps = .{};
    _ = fw_if.blockdev.getCaps(&bd, &caps);

    _ = g_sched.addTask(
        &g_task_a_stack,
        @intFromPtr(&demoWorker),
        1,
        @intFromPtr(&board.startup.defaultTrapHandler),
    ) catch {};
    _ = g_sched.addTask(
        &g_task_b_stack,
        @intFromPtr(&demoWorker),
        2,
        @intFromPtr(&board.startup.defaultTrapHandler),
    ) catch {};
    board.context_switch.bindScheduler(&g_sched);
    board.context_switch.initSysTick(
        board.context_switch.default_sysclk_hz,
        board.context_switch.default_tick_hz,
    ) catch {};

    while (true) {
        if (comptime board.startup.is_cortex_m33) {
            asm volatile ("wfi");
        }
    }
}
