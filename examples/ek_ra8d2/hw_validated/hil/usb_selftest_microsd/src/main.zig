//! USB self-loop: HS host reads the microSD card exposed read-only as an FS device MSC.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");
const steps = @import("usb_selftest_microsd_steps.zig");

var s_tx_kernel_up: bool = false;
var s_device_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_device_stack: [app_cfg.k_microsd_thread_stack]u8 align(8) = @splat(0);
var s_host_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_host_stack: [app_cfg.k_microsd_host_stack]u8 align(8) = @splat(0);
var s_dbg_sd_err: u32 = app_cfg.k_microsd_no_mismatch;
var s_dbg_sd_blocks: u32 = 0;
var s_pclka_hz: u32 = 0;

var s_dev_name = "microsd_device".*;
var s_host_name = "microsd_host".*;

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &s_tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn spiSetClock(ctx: ?*const anyopaque, hz: u32) callconv(.c) u16 {
    const pclka = @as(*const u32, @ptrCast(@alignCast(ctx.?))).*;
    return abi.ra8_sci_spi_set_clock(app_cfg.k_microsd_sd_spi_channel, hz, pclka);
}

fn spiCs(_: ?*const anyopaque, asserted: bool) callconv(.c) u16 {
    return abi.ra8_board_pmod2_spi_cs_set(asserted);
}

fn spiXfer(_: ?*const anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u16 {
    return abi.ra8_sci_spi_xfer(app_cfg.k_microsd_sd_spi_channel, tx, rx, len);
}

fn sdSpiOpen() u16 {
    const err = abi.ra8_board_pmod2_spi_bus_init();
    if (err != abi.k_ra8_ok_u16) return err;
    const cfg: abi.SciSpiCfg = .{
        .baud_hz = abi.k_ra8_sdmmc_spi_clock_init_hz,
        .pclk_hz = s_pclka_hz,
        .mode = abi.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    return abi.ra8_sci_spi_init(app_cfg.k_microsd_sd_spi_channel, &cfg);
}

fn sdSnapshot() u16 {
    var err = sdSpiOpen();
    if (err != abi.k_ra8_ok_u16) {
        @as(*volatile u32, &s_dbg_sd_err).* = err;
        return err;
    }
    const tr: abi.SdmmcSpiTransport = .{ .set_clock = spiSetClock, .cs = spiCs, .xfer = spiXfer, .ctx = &s_pclka_hz };
    err = abi.ra8_sdmmc_spi_init(&tr);
    if (err != abi.k_ra8_ok_u16) {
        @as(*volatile u32, &s_dbg_sd_err).* = err;
        return err;
    }
    var blocks: u32 = 0;
    _ = abi.ra8_sdmmc_spi_get_capacity(&blocks);
    @as(*volatile u32, &s_dbg_sd_blocks).* = blocks;
    for (0..app_cfg.k_microsd_sectors) |lba| {
        const off = lba * app_cfg.k_microsd_block_size;
        err = abi.ra8_sdmmc_spi_read_block(@intCast(lba), steps.s_usb_selftest_microsd_sd_snapshot[off..].ptr);
        if (err != abi.k_ra8_ok_u16) {
            @as(*volatile u32, &s_dbg_sd_err).* = err;
            return err;
        }
    }
    const lo = steps.s_usb_selftest_microsd_sd_snapshot[app_cfg.k_microsd_bootsig_off] == app_cfg.k_microsd_bootsig_lo;
    const hi = steps.s_usb_selftest_microsd_sd_snapshot[app_cfg.k_microsd_bootsig_off + 1] == app_cfg.k_microsd_bootsig_hi;
    @as(*volatile u32, &steps.s_usb_selftest_microsd_dbg_bootsig).* = if (lo and hi) 1 else 0;
    @as(*volatile u32, &s_dbg_sd_err).* = 0;
    return abi.k_ra8_ok_u16;
}

export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile bool, &s_tx_kernel_up).* = true;
    _ = abi._txe_thread_create(&s_device_thread, &s_dev_name, steps.microsdDeviceWorker, 0, &s_device_stack, app_cfg.k_microsd_thread_stack, app_cfg.k_microsd_dev_priority, app_cfg.k_microsd_dev_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
    _ = abi._txe_thread_create(&s_host_thread, &s_host_name, steps.microsdHostWorker, 0, &s_host_stack, app_cfg.k_microsd_host_stack, app_cfg.k_microsd_host_priority, app_cfg.k_microsd_host_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = app_cfg.k_microsd_baud,
        .leds_mask = abi.k_ra8_board_bringup_led1 | abi.k_ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.k_ra8_ok) panicHalt();
    var pclka_hz: u32 = 0;
    const mod: abi.FwClockModule = .{ .kind = abi.k_fw_clock_module_uart, .index = abi.k_ra8_board_pmod2_sci_channel };
    if (abi.fw_clock_rate_for(abi.ra8_board_clock(), mod, &pclka_hz) != abi.k_ra8_ok) panicHalt();
    s_pclka_hz = pclka_hz;
    _ = sdSnapshot();
    if (abi.ra8_board_usb_port_init(abi.k_ra8_board_usb_port_fs, abi.k_ra8_board_usb_role_device) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbhs_pin_vbus, abi.k_ra8_psel_usb_hs, "microsd.hs_vbus") != abi.k_ra8_ok) panicHalt();
    abi.ra8_isr_globals_enable();
    abi._tx_initialize_kernel_enter();
    panicHalt();
}
