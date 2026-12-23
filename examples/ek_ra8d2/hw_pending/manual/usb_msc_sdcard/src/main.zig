//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB MSC device serving the live full-capacity Pmod2 SD card (R/W).

const console = @import("usb_msc_sdcard_console.zig");
const steps = @import("usb_msc_sdcard_steps.zig");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const if_api = @import("fw_if_api");
const sdmmc = @import("ra8_sdmmc_spi");
const net_types = @import("net_types");

const k_ra8_ok: u16 = 0;

const k_sdmsc_thread_stack: usize = 4096;
const k_sdmsc_baud: u32 = 115200;
const k_sdmsc_sd_spi_channel: u8 = 0;
const k_sdmsc_dev_priority: u32 = 8;
const k_sdmsc_blocks_per_mib: u32 = 2048;

const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led2: u32 = 2;
const k_ra8_board_clock_uart_pmod2: c_int = 0;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_usb_port_fs: u8 = 0;
const k_ra8_board_usb_role_device: u8 = 0;

const k_ra8_board_pmod2_spi_sck: u16 = 1537;
const k_ra8_board_pmod2_spi_cipo: u16 = 1538;
const k_ra8_board_pmod2_spi_copi: u16 = 1539;
const k_ra8_board_pmod2_spi_cs: u16 = 1540;

const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;
const TX_THREAD_BYTES: usize = 176;

const TxThread = extern struct {
    raw: [TX_THREAD_BYTES]u8 align(4) = @splat(0),
};

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const FwClockModule = extern struct {
    kind: u8 = 0,
    index: u8 = 0,
};

const Ra8SdmmcSpiSciPins = extern struct {
    sck: u16 = 0,
    cipo: u16 = 0,
    copi: u16 = 0,
    cs: u16 = 0,
};

const Ra8SdmmcSpiTransport = extern struct {
    set_clock: ?*const anyopaque = null,
    cs: ?*const anyopaque = null,
    xfer: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    return board.bringup.run(@ptrCast(cfg), @ptrCast(out));
}
const ra8_cgc_usbfs_clock_enable = hal.abi.ra8_cgc_usbfs_clock_enable;
inline fn ra8_board_clock() *const anyopaque {
    return @ptrCast(board.clock.handle());
}
inline fn fw_clock_rate_for(clk: *const anyopaque, module: FwClockModule, out_hz: *u32) u16 {
    return if_api.clock.rateFor(@ptrCast(@alignCast(clk)), .{ .kind = module.kind, .index = module.index }, out_hz);
}
extern fn ra8_sdmmc_spi_transport_sci(sci_channel: u8, pclk_hz: u32, pins: *const Ra8SdmmcSpiSciPins, out: *Ra8SdmmcSpiTransport) callconv(.c) u16;
const ra8_sdmmc_spi_init = sdmmc.abi.ra8_sdmmc_spi_init;
extern fn ra8_sdmmc_spi_get_capacity(out_blocks: *u32) callconv(.c) u16;
inline fn ra8_board_usb_port_init(port: u8, role: u8) u16 {
    return board.usb.portInit(port, role);
}
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_time_on_tick = core.time.onTick;
extern fn _tx_timer_interrupt() callconv(.c) void;
extern fn ux_dcd_ra8_usb_irq_reenable() callconv(.c) void;
const _tx_initialize_kernel_enter = net_types._tx_initialize_kernel_enter;
inline fn _txe_thread_create(
    thread_ptr: *TxThread,
    name_ptr: [*:0]const u8,
    entry_function: ?*const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: *anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    tcb_size: u32,
) u32 {
    return net_types._txe_thread_create(@ptrCast(thread_ptr), @constCast(name_ptr), entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, tcb_size);
}

pub export var s_usb_msc_sdcard_blocks: u32 = 0;

var s_tx_kernel_up: bool = false;
var s_dbg_sd_err: u32 = 0;
var s_device_thread: TxThread = .{};
var s_device_stack: [k_sdmsc_thread_stack]u8 = @splat(0);

comptime {
    _ = console;
    _ = steps;
}

pub export fn SysTick_Handler() callconv(.c) void {
    ra8_time_on_tick();
    if (@as(*const volatile bool, &s_tx_kernel_up).*) {
        _tx_timer_interrupt();
        ux_dcd_ra8_usb_irq_reenable();
    }
}

fn sdmscPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn sdmscPrintCardBanner(blocks: u32) u16 {
    var err = console.sdmsc_print("usb_msc_sdcard: card ");
    if (err != k_ra8_ok) return err;
    err = console.sdmsc_print_dec(blocks);
    if (err != k_ra8_ok) return err;
    err = console.sdmsc_print(" blocks (");
    if (err != k_ra8_ok) return err;
    err = console.sdmsc_print_dec(blocks / k_sdmsc_blocks_per_mib);
    if (err != k_ra8_ok) return err;
    return console.sdmsc_print(" MiB)\r\n");
}

fn sdmscCardUp(pclka_hz: u32) u16 {
    const pins = Ra8SdmmcSpiSciPins{
        .sck = k_ra8_board_pmod2_spi_sck,
        .cipo = k_ra8_board_pmod2_spi_cipo,
        .copi = k_ra8_board_pmod2_spi_copi,
        .cs = k_ra8_board_pmod2_spi_cs,
    };
    var transport = Ra8SdmmcSpiTransport{};
    var err = ra8_sdmmc_spi_transport_sci(k_sdmsc_sd_spi_channel, pclka_hz, &pins, &transport);
    if (err != k_ra8_ok) {
        @as(*volatile u32, &s_dbg_sd_err).* = err;
        _ = console.sdmsc_print_fail("sd transport", err);
        return err;
    }
    err = ra8_sdmmc_spi_init(&transport);
    if (err != k_ra8_ok) {
        @as(*volatile u32, &s_dbg_sd_err).* = err;
        _ = console.sdmsc_print_fail("sd init (card seated?)", err);
        return err;
    }
    var blocks: u32 = 0;
    err = ra8_sdmmc_spi_get_capacity(&blocks);
    if (err != k_ra8_ok) {
        @as(*volatile u32, &s_dbg_sd_err).* = err;
        _ = console.sdmsc_print_fail("sd capacity", err);
        return err;
    }
    @as(*volatile u32, &s_usb_msc_sdcard_blocks).* = blocks;
    @as(*volatile u32, &s_dbg_sd_err).* = 0;
    return sdmscPrintCardBanner(blocks);
}

fn sdmscSetupOrHalt() void {
    const bringup_cfg = Ra8BoardBringupCfg{
        .console_baud = k_sdmsc_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) sdmscPanicHalt();
    if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) sdmscPanicHalt();
    var pclka_hz: u32 = 0;
    const clk_sci = FwClockModule{
        .kind = k_fw_clock_module_uart,
        .index = @intCast(k_ra8_board_clock_uart_pmod2),
    };
    if (fw_clock_rate_for(ra8_board_clock(), clk_sci, &pclka_hz) != k_ra8_ok) sdmscPanicHalt();
    _ = sdmscCardUp(pclka_hz);
    if (ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) {
        sdmscPanicHalt();
    }
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    @as(*volatile bool, &s_tx_kernel_up).* = true;
    _ = _txe_thread_create(
        &s_device_thread,
        "sdmsc_device",
        steps.sdmsc_device_worker,
        0,
        &s_device_stack,
        k_sdmsc_thread_stack,
        k_sdmsc_dev_priority,
        k_sdmsc_dev_priority,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    );
}

pub fn main() void {
    sdmscSetupOrHalt();
    ra8_isr_globals_enable();
    _tx_initialize_kernel_enter();
    sdmscPanicHalt();
}
