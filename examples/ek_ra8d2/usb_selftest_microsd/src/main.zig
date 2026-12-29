//! USB self-loop: HS host reads the microSD card exposed read-only as an FS device MSC.

const tx_rt = @import("ra8_c6proto").tx_types;
const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");
const steps = @import("usb_selftest_microsd_steps.zig");

var tx_kernel_up: bool = false;
var device_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var device_stack: [app_cfg.microsd_thread_stack]u8 align(8) = @splat(0);
var host_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var host_stack: [app_cfg.microsd_host_stack]u8 align(8) = @splat(0);
var dbg_sd_err: u32 = app_cfg.microsd_no_mismatch;
var dbg_sd_blocks: u32 = 0;
var pclka_hz_state: u32 = 0;

var dev_name = "microsd_device".*;
var host_name = "microsd_host".*;

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn spiSetClock(ctx: ?*const anyopaque, hz: u32) callconv(.c) u16 {
    const pclka = @as(*const u32, @ptrCast(@alignCast(ctx.?))).*;
    return abi.ra8_sci_spi_set_clock(app_cfg.microsd_sd_spi_channel, hz, pclka);
}

fn spiCs(_: ?*const anyopaque, asserted: bool) callconv(.c) u16 {
    return abi.ra8_board_pmod2_spi_cs_set(asserted);
}

fn spiXfer(_: ?*const anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u16 {
    return abi.ra8_sci_spi_xfer(app_cfg.microsd_sd_spi_channel, tx, rx, len);
}

fn sdSpiOpen() u16 {
    const err = abi.ra8_board_pmod2_spi_bus_init();
    if (err != abi.ra8_ok_u16) return err;
    const cfg: abi.SciSpiCfg = .{
        .baud_hz = abi.ra8_sdmmc_spi_clock_init_hz,
        .pclk_hz = pclka_hz_state,
        .mode = abi.ra8_spi_mode_0,
        .lsb_first = false,
    };
    return abi.ra8_sci_spi_init(app_cfg.microsd_sd_spi_channel, &cfg);
}

fn sdSnapshot() u16 {
    var err = sdSpiOpen();
    if (err != abi.ra8_ok_u16) {
        @as(*volatile u32, &dbg_sd_err).* = err;
        return err;
    }
    const tr: abi.SdmmcSpiTransport = .{ .set_clock = spiSetClock, .cs = spiCs, .xfer = spiXfer, .ctx = &pclka_hz_state };
    err = abi.ra8_sdmmc_spi_init(&tr);
    if (err != abi.ra8_ok_u16) {
        @as(*volatile u32, &dbg_sd_err).* = err;
        return err;
    }
    var blocks: u32 = 0;
    _ = abi.ra8_sdmmc_spi_get_capacity(&blocks);
    @as(*volatile u32, &dbg_sd_blocks).* = blocks;
    for (0..app_cfg.microsd_sectors) |lba| {
        const off = lba * app_cfg.microsd_block_size;
        err = abi.ra8_sdmmc_spi_read_block(@intCast(lba), steps.s_usb_selftest_microsd_sd_snapshot[off..].ptr);
        if (err != abi.ra8_ok_u16) {
            @as(*volatile u32, &dbg_sd_err).* = err;
            return err;
        }
    }
    const lo = steps.s_usb_selftest_microsd_sd_snapshot[app_cfg.microsd_bootsig_off] == app_cfg.microsd_bootsig_lo;
    const hi = steps.s_usb_selftest_microsd_sd_snapshot[app_cfg.microsd_bootsig_off + 1] == app_cfg.microsd_bootsig_hi;
    @as(*volatile u32, &steps.s_usb_selftest_microsd_dbg_bootsig).* = if (lo and hi) 1 else 0;
    @as(*volatile u32, &dbg_sd_err).* = 0;
    return abi.ra8_ok_u16;
}

fn txApplicationDefine(_: ?*anyopaque) void {
    @as(*volatile bool, &tx_kernel_up).* = true;
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&device_thread)), &dev_name, @ptrCast(&steps.microsdDeviceWorker), 0, &device_stack, app_cfg.microsd_thread_stack, app_cfg.microsd_dev_priority, app_cfg.microsd_dev_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&host_thread)), &host_name, @ptrCast(&steps.microsdHostWorker), 0, &host_stack, app_cfg.microsd_host_stack, app_cfg.microsd_host_priority, app_cfg.microsd_host_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = app_cfg.microsd_baud,
        .leds_mask = abi.ra8_board_bringup_led1 | abi.ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.ok) panicHalt();
    var pclka_hz: u32 = 0;
    const mod: abi.FwClockModule = .{ .kind = abi.fw_clock_module_uart_val, .index = abi.ra8_board_pmod2_sci_channel };
    if (abi.fw_clock_rate_for(abi.ra8_board_clock(), mod, &pclka_hz) != abi.ok) panicHalt();
    pclka_hz_state = pclka_hz;
    _ = sdSnapshot();
    if (abi.ra8_board_usb_port_init(abi.ra8_board_usb_port_fs, abi.ra8_board_usb_role_device) != abi.ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbhs_pin_vbus, abi.ra8_psel_usb_hs, "microsd.hs_vbus") != abi.ok) panicHalt();
    abi.ra8_isr_globals_enable();
    tx_rt.setAppDefine(&txApplicationDefine);
    tx_rt._tx_initialize_kernel_enter();
    panicHalt();
}
