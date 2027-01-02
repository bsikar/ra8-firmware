//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig implementation of the RA8P1 board-support layer, forwarding to
//! `internal/*` policy modules, `BoardHooks`, and `ra8_hal`.
//!
//! Ring 5 / BSP, World S. Every register write happens inside `ra8_hal`
//! (HUM R01UH1064EJ). On non-freestanding host builds (`off_target`), unhooked
//! hardware-register entry points return safe host stubs so unit tests run
//! cleanly without touching MCU MMIO addresses.

const builtin = @import("builtin");
const std = @import("std");
const bringup_mod = @import("internal/bringup.zig");
const console_mod = @import("internal/console.zig");
const hooks = @import("internal/hooks.zig");
const identity = @import("internal/identity.zig");
const peripherals = @import("internal/rev1_peripherals.zig");
const pins = @import("internal/pins.zig");
const sci_hal = @import("internal/sci_hal.zig");
const vocab = @import("internal/vocab.zig");

const Err = vocab.Err;
pub const ErrCode = vocab.ErrCode;
const Level = vocab.Level;
const Pull = vocab.Pull;

const hal_abi = @import("ra8_hal").abi;
const hal_glcdc = @import("ra8_hal").glcdc;
const IcuIrqCfg = hooks.IcuIrqCfg;
const I2cCfg = hooks.I2cCfg;
const ClockRates = hooks.ClockRates;

pub const off_target: bool = builtin.os.tag != .freestanding;

fn ra8_gpio_output_init(pin: u16, init_level: u8) ErrCode {
    if (hooks.get().gpio_output_init) |cb| return cb(pin, init_level);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_gpio_output_init(pin, init_level);
}
fn ra8_gpio_input_init(pin: u16, pull: u8) ErrCode {
    if (hooks.get().gpio_input_init) |cb| return cb(pin, pull);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_gpio_input_init(pin, pull);
}
fn ra8_gpio_write(pin: u16, level: u8) ErrCode {
    if (hooks.get().gpio_write) |cb| return cb(pin, level);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_gpio_write(pin, level);
}
fn ra8_gpio_read(pin: u16, out_level: *u8) ErrCode {
    if (hooks.get().gpio_read) |cb| return cb(pin, out_level);
    if (comptime off_target) {
        out_level.* = Level.high;
        return Err.ok;
    }
    return hal_abi.ra8_gpio_read(pin, out_level);
}
fn ra8_gpio_toggle(pin: u16) ErrCode {
    if (hooks.get().gpio_toggle) |cb| return cb(pin);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_gpio_toggle(pin);
}
fn ra8_pfs_route_peripheral(pin: u16, psel: u8, label: [*:0]const u8) ErrCode {
    if (hooks.get().pfs_route_peripheral) |cb| return cb(pin, psel, label);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_pfs_route_peripheral(pin, psel, label);
}
fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: *const IcuIrqCfg) ErrCode {
    if (hooks.get().icu_configure_irq_pin) |cb| return cb(irq_num, cfg);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_icu_configure_irq_pin(irq_num, cfg);
}
fn ra8_isr_register(event: u16, handler: hooks.IsrHandler, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) ErrCode {
    if (hooks.get().isr_register) |cb| return cb(event, handler, ctx, priority, out_slot);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_isr_register(event, handler, ctx, priority, out_slot);
}
fn ra8_isr_globals_enable() void {
    if (hooks.get().bringup_isr_globals_enable) |cb| {
        cb();
        return;
    }
    if (hooks.get().isr_globals_enable) |cb| {
        cb();
        return;
    }
    if (comptime off_target) return;
    hal_abi.ra8_isr_globals_enable();
}
fn ra8_cgc_init() ErrCode {
    if (hooks.get().cgc_init) |cb| return cb();
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_cgc_init();
}
fn ra8_cgc_get_clock_hz(clock_id: u8, out_hz: *u32) ErrCode {
    if (hooks.get().bringup_get_clock_hz) |cb| return cb(clock_id, out_hz);
    if (hooks.get().cgc_get_clock_hz) |cb| return cb(clock_id, out_hz);
    if (comptime off_target) {
        out_hz.* = switch (clock_id) {
            vocab.ClockId.cpuclk0 => bringup_mod.StandardRates.cpuclk0_hz,
            vocab.ClockId.pclka => bringup_mod.StandardRates.pclka_hz,
            vocab.ClockId.pclkb => bringup_mod.StandardRates.pclkb_hz,
            else => bringup_mod.StandardRates.pclka_hz,
        };
        return Err.ok;
    }
    return hal_abi.ra8_cgc_get_clock_hz(clock_id, out_hz);
}
fn ra8_mstp_init() ErrCode {
    if (hooks.get().bringup_mstp_init) |cb| return cb();
    if (hooks.get().mstp_init) |cb| return cb();
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_mstp_init();
}
fn ra8_mstp_enable(mstp_id: u32) ErrCode {
    if (hooks.get().mstp_enable) |cb| return cb(mstp_id);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_mstp_enable(@intCast(mstp_id));
}
fn ra8_cgc_usbfs_clock_enable() ErrCode {
    if (hooks.get().cgc_usbfs_clock_enable) |cb| return cb();
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_cgc_usbfs_clock_enable();
}
fn ra8_cgc_usbhs_pll_enable() ErrCode {
    if (hooks.get().cgc_usbhs_pll_enable) |cb| return cb();
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_cgc_usbhs_pll_enable();
}
fn ra8_sdramc_init(_: u32) ErrCode {
    if (hooks.get().sdramc_init) |cb| return cb();
    if (comptime off_target) return Err.ok;
    for (pins.Sdram.routes) |r| {
        _ = hal_abi.ra8_gpio_release(r.pin);
    }
    return hal_abi.ra8_sdramc_init();
}
fn ra8_xspi0_init() ErrCode {
    if (hooks.get().xspi_init) |cb| return cb(pins.Ospi.instance, 0);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_xspi_init(pins.Ospi.instance, 0);
}
fn ra8_pmic_write_reg(addr7: u8, reg: u8, val: u8) ErrCode {
    var pclkb_hz: u32 = bringup_mod.StandardRates.pclkb_hz;
    _ = ra8_cgc_get_clock_hz(vocab.ClockId.pclkb, &pclkb_hz);
    const i2c_cfg = I2cCfg{
        .bus_hz = 100_000,
        .pclkb_hz = if (pclkb_hz != 0) pclkb_hz else bringup_mod.StandardRates.pclkb_hz,
    };
    const init_err = if (hooks.get().i2c_init) |cb|
        cb(peripherals.pmic_i2c_channel, &i2c_cfg)
    else if (comptime off_target)
        Err.ok
    else
        hal_abi.ra8_i2c_init(peripherals.pmic_i2c_channel, &i2c_cfg);
    if (init_err != Err.ok) return init_err;

    const payload = [2]u8{ reg, val };
    if (hooks.get().i2c_write) |cb| {
        return cb(peripherals.pmic_i2c_channel, addr7, &payload, payload.len, true);
    }
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_i2c_write(peripherals.pmic_i2c_channel, addr7, &payload, payload.len, true);
}

pub fn delayCycles(cycles: u32) void {
    if (comptime off_target) return;
    var i: u32 = 0;
    while (i < cycles) : (i += 1) {
        asm volatile ("nop");
    }
}

pub fn delayUs(microseconds: u32) void {
    if (comptime off_target) return;
    const iters = @as(u64, microseconds) * 250;
    delayCycles(@intCast(@min(iters, @as(u64, 0xFFFF_FFFF))));
}

pub fn delayMs(milliseconds: u32) void {
    if (hooks.get().delay_ms) |cb| {
        cb(milliseconds);
        return;
    }
    if (comptime off_target) return;
    var i: u32 = 0;
    while (i < milliseconds) : (i += 1) {
        delayUs(1000);
    }
}

/// ICU encodings the switch IRQ uses: falling edge, filter sampled at PCLKB.
const IcuMode = struct {
    const irqmd_falling: u8 = 0;
    const fclksel_pclkb: u8 = 0;
};

/// Default ISR priority matching the RA8 ISR HAL.
const isr_prio_default: u8 = 8;

/// `ra8_board_info_t`.
pub const BoardInfo = extern struct {
    name: [*:0]const u8,
    doc_rev: [*:0]const u8,
    mcu: [*:0]const u8,
};

pub const board_name: [*:0]const u8 = identity.Board.name;
pub const board_doc_rev: [*:0]const u8 = identity.Board.doc_rev;
pub const board_mcu: [*:0]const u8 = identity.Board.mcu;

pub fn getInfo(out: ?*BoardInfo) ErrCode {
    const info = out orelse return Err.invalid_arg;
    info.* = .{
        .name = board_name,
        .doc_rev = board_doc_rev,
        .mcu = board_mcu,
    };
    return Err.ok;
}

pub fn ledPin(led: u8, out_pin: ?*u16) ErrCode {
    const slot = out_pin orelse return Err.invalid_arg;
    slot.* = pins.ledPin(led) orelse return Err.invalid_arg;
    return Err.ok;
}

pub fn ledInit(led: u8) ErrCode {
    if (hooks.get().bringup_led_init) |cb| return cb(led);
    const pin = pins.ledPin(led) orelse return Err.invalid_arg;
    return ra8_gpio_output_init(pin, Level.low);
}

pub fn ledOn(led: u8) ErrCode {
    const pin = pins.ledPin(led) orelse return Err.invalid_arg;
    return ra8_gpio_write(pin, Level.high);
}

pub fn ledOff(led: u8) ErrCode {
    const pin = pins.ledPin(led) orelse return Err.invalid_arg;
    return ra8_gpio_write(pin, Level.low);
}

pub fn ledToggle(led: u8) ErrCode {
    const pin = pins.ledPin(led) orelse return Err.invalid_arg;
    return ra8_gpio_toggle(pin);
}

pub fn swPin(sw: u8, out_pin: ?*u16) ErrCode {
    const slot = out_pin orelse return Err.invalid_arg;
    slot.* = pins.swPin(sw) orelse return Err.invalid_arg;
    return Err.ok;
}

pub fn swInit(sw: u8) ErrCode {
    const pin = pins.swPin(sw) orelse return Err.invalid_arg;
    return ra8_gpio_input_init(pin, Pull.up);
}

pub fn swRead(sw: u8, out_pressed: ?*u8) ErrCode {
    const slot = out_pressed orelse return Err.invalid_arg;
    const pin = pins.swPin(sw) orelse return Err.invalid_arg;

    var level: u8 = Level.high;
    const err = ra8_gpio_read(pin, &level);
    // GCOVR_EXCL_LINE -- static board pins cannot fail validation
    if (err != Err.ok) return err;

    slot.* = @intFromBool(pins.pressed(level));
    return Err.ok;
}

pub fn swAttachIrq(
    sw: u8,
    cb: hooks.IsrHandler,
    ctx: ?*anyopaque,
) ErrCode {
    const handler = cb orelse return Err.invalid_arg;
    const irq_num = pins.swIrqNum(sw) orelse return Err.invalid_arg;

    const cfg = IcuIrqCfg{
        .sense = IcuMode.irqmd_falling,
        .filter_div = IcuMode.fclksel_pclkb,
        .filter_en = true,
    };
    const icu_err = ra8_icu_configure_irq_pin(irq_num, &cfg);
    // GCOVR_EXCL_LINE -- IRQ12/13 are well inside the 32-channel limit
    if (icu_err != Err.ok) return icu_err;

    const event = pins.swEvent(sw) orelse return Err.invalid_arg;
    return ra8_isr_register(event, handler, ctx, isr_prio_default, null);
}

var console: console_mod.Console(sci_hal) = .{};

pub fn consoleInit(baud: u32) ErrCode {
    if (hooks.get().bringup_uart_console_init) |cb| return cb(baud);
    return console.init(baud);
}

pub fn consoleWrite(data: ?[*]const u8, len: usize) ErrCode {
    return console.write(data, len);
}

pub fn consoleRead(out: ?[*]u8, cap: usize, out_len: ?*usize) ErrCode {
    return console.read(out, cap, out_len);
}

pub fn consoleFlush() ErrCode {
    return console.flush();
}

pub fn clocksInit(out_rates: ?*ClockRates) ErrCode {
    const out = out_rates orelse return Err.invalid_arg;
    if (hooks.get().bringup_clocks_init) |cb| return cb(out);
    const err = ra8_cgc_init();
    if (err != Err.ok) return err;
    out.* = .{
        .cpuclk0_hz = bringup_mod.StandardRates.cpuclk0_hz,
        .pclka_hz = bringup_mod.StandardRates.pclka_hz,
    };
    return Err.ok;
}

pub fn clockGetHz(clock_id: u8, out_hz: *u32) ErrCode {
    return ra8_cgc_get_clock_hz(clock_id, out_hz);
}

pub fn bringupRun(cfg: ?*const bringup_mod.Cfg, out: ?*bringup_mod.Rates) ErrCode {
    const ops = bringup_mod.Ops{
        .clocks_init = clocksInitDirect,
        .mstp_init = ra8_mstp_init,
        .get_clock_hz = ra8_cgc_get_clock_hz,
        .console_init = consoleInit,
        .led_init = ledInit,
        .isr_globals_enable = ra8_isr_globals_enable,
    };
    return bringup_mod.run(ops, cfg, out);
}

fn clocksInitDirect(out_rates: *ClockRates) ErrCode {
    return clocksInit(out_rates);
}

pub fn sharedRamGet(out: ?*bringup_mod.SharedRam) ErrCode {
    return bringup_mod.describeSharedRam(out);
}

/// Concrete `ra8_hal`-backed `Ops` for `rev1_peripherals` bring-up.
pub fn rev1Ops() peripherals.Ops {
    return .{
        .route_pin = ra8_pfs_route_peripheral,
        .gpio_output_init = ra8_gpio_output_init,
        .gpio_write = ra8_gpio_write,
        .sdramc_init = ra8_sdramc_init,
        .xspi_init = ra8_xspi0_init,
        .pmic_write_reg = ra8_pmic_write_reg,
        .delay_ms = delayMs,
    };
}

fn routeTable(routes: []const pins.PinRoute) ErrCode {
    for (routes) |r| {
        const err = ra8_pfs_route_peripheral(r.pin, r.psel, r.label);
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

pub fn pinsXspiInit() ErrCode {
    var err = ra8_gpio_output_init(pins.Ospi.reset_pin, Level.low);
    if (err != Err.ok) return err;
    delayMs(vocab.Xspi.reset_low_ms);
    err = ra8_gpio_write(pins.Ospi.reset_pin, Level.high);
    if (err != Err.ok) return err;
    delayMs(vocab.Xspi.reset_high_ms);
    return routeTable(&pins.Ospi.routes);
}

pub fn pinsSdramInit() ErrCode {
    return routeTable(&pins.Sdram.routes);
}

pub fn pinsSdhiInit() ErrCode {
    return routeTable(&pins.Sdhi.routes);
}

pub fn pinsI2cInit() ErrCode {
    return routeTable(&pins.I2c.routes);
}

pub fn pinsSpiInit() ErrCode {
    return routeTable(&pins.Spi.routes);
}

pub fn pinsCanfdInit() ErrCode {
    return routeTable(&pins.Canfd.routes);
}

pub fn pinsPmod2SpiInit() ErrCode {
    const err = routeTable(&pins.Pmod.pmod2_spi_routes);
    if (err != Err.ok) return err;
    return ra8_gpio_output_init(pins.Pmod.pmod2_cs, Level.high);
}

pub fn pinsPmod2SpiCsSet(asserted: bool) ErrCode {
    return ra8_gpio_write(pins.Pmod.pmod2_cs, if (asserted) Level.low else Level.high);
}

pub fn pinsArduinoPinInit(pin: u16, mode: u8) ErrCode {
    return switch (mode) {
        vocab.Arduino.mode_input => ra8_gpio_input_init(pin, Pull.none),
        vocab.Arduino.mode_input_pullup => ra8_gpio_input_init(pin, Pull.up),
        vocab.Arduino.mode_output => ra8_gpio_output_init(pin, Level.low),
        else => Err.invalid_arg,
    };
}

pub fn pinsArduinoWrite(pin: u16, level: u32) ErrCode {
    return ra8_gpio_write(pin, @intCast(level & 1));
}

pub fn pinsArduinoRead(pin: u16, out_level: *u8) ErrCode {
    return ra8_gpio_read(pin, out_level);
}

pub fn panelPowerOn() ErrCode {
    const err = ra8_gpio_output_init(pins.Display.reset_pin, Level.low);
    if (err != Err.ok) return err;
    delayMs(vocab.Panel.reset_pulse_ms);
    return ra8_gpio_write(pins.Display.reset_pin, Level.high);
}

pub fn panelBacklightInit(initial_on: bool) ErrCode {
    return ra8_gpio_output_init(pins.Display.blen_pin, if (initial_on) Level.high else Level.low);
}

pub fn panelBacklightSet(on: bool) ErrCode {
    return ra8_gpio_write(pins.Display.blen_pin, if (on) Level.high else Level.low);
}

pub fn panelGlcdcInit(fmt: u8) ErrCode {
    const rerr = routeTable(&pins.Display.routes);
    if (rerr != Err.ok) return rerr;
    const cfg = hal_glcdc.Config{
        .framebuffer_addr = 0,
        .width_px = 480,
        .height_px = 854,
        .format = fmt,
        .timing = .{
            .h_active = 480,
            .h_front = 16,
            .h_back = 16,
            .h_sync = 4,
            .v_active = 854,
            .v_front = 8,
            .v_back = 8,
            .v_sync = 2,
        },
    };
    const err = if (hooks.get().glcdc_init) |cb|
        cb(&cfg)
    else if (comptime off_target)
        Err.ok
    else
        hal_abi.ra8_glcdc_init(&cfg);
    if (err != Err.ok) return err;
    if (hooks.get().glcdc_start) |cb| return cb(true);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_glcdc_start(true);
}

pub fn panelMipiDsiInit() ErrCode {
    const perr = panelPowerOn();
    if (perr != Err.ok) return perr;
    const MipiDsiCfg = extern struct {
        lane_count: u8 = 2,
        lane_mbps: u16 = 500,
        video_mode: u8 = 0,
    };
    const cfg = MipiDsiCfg{};
    if (hooks.get().mipi_dsi_init) |cb| return cb(&cfg);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_mipi_dsi_init(&cfg);
}

const SsieCfg = extern struct {
    role: u8 = 1,
    format: u8 = 0,
    data_word: u8 = 1,
    system_word: u8 = 3,
    bclk_div: u8 = 5,
    use_gpt_clk: bool = false,
    long_frame: bool = true,
    bckp_rising: bool = false,
    lrckp_low: bool = false,
    spdp_high: bool = false,
    byte_swap: bool = false,
    lr_continue: bool = false,
    bck_idle_stop: bool = false,
    enable_aucke: bool = false,
    tx_threshold: u8 = 4,
    rx_threshold: u8 = 4,
};

pub fn audioInit(sample_rate_hz: u32, bit_depth: u8, channels: u8) ErrCode {
    if (sample_rate_hz == 0) return Err.invalid_arg;
    if (bit_depth != 16 and bit_depth != 24 and bit_depth != 32) return Err.invalid_arg;
    if (channels != 1 and channels != 2) return Err.invalid_arg;

    const rerr = routeTable(&pins.Audio.ssie_routes);
    if (rerr != Err.ok) return rerr;

    const cfg = SsieCfg{
        .data_word = switch (bit_depth) {
            16 => 1,
            24 => 4,
            else => 6,
        },
    };
    const ierr = if (hooks.get().ssie_init) |cb|
        cb(pins.Audio.ssie_channel, &cfg)
    else if (comptime off_target)
        Err.ok
    else
        hal_abi.ra8_ssie_init(pins.Audio.ssie_channel, &cfg);
    if (ierr != Err.ok) return ierr;

    const dir_tx: u8 = 1;
    if (hooks.get().ssie_start) |cb| return cb(pins.Audio.ssie_channel, dir_tx);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_ssie_start(pins.Audio.ssie_channel, dir_tx);
}

pub fn audioPlaySampleBlock(buf: []const i16) ErrCode {
    for (buf) |sample| {
        const word: u32 = @as(u32, @as(u16, @bitCast(sample))) << 16;
        const err = if (hooks.get().ssie_write_sample) |cb|
            cb(pins.Audio.ssie_channel, word)
        else if (comptime off_target)
            Err.ok
        else
            hal_abi.ra8_ssie_write_sample(pins.Audio.ssie_channel, word);
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

pub fn audioPdmRoute() ErrCode {
    return routeTable(&pins.Audio.pdm_routes);
}

pub fn cameraRoutePins() ErrCode {
    return routeTable(&pins.Camera.routes);
}

pub fn cameraReset() ErrCode {
    var err = ra8_gpio_output_init(pins.Camera.pwdn_pin, Level.low);
    if (err != Err.ok) return err;
    err = ra8_gpio_output_init(pins.Camera.reset_pin, Level.low);
    if (err != Err.ok) return err;
    delayMs(5);
    return ra8_gpio_write(pins.Camera.reset_pin, Level.high);
}

pub fn cameraInit(out_status: ?*peripherals.Status) ErrCode {
    var local = peripherals.Status{};
    const target = out_status orelse &local;
    return peripherals.initCamera(rev1Ops(), target);
}

pub fn usbHsPowerSet(on: bool) ErrCode {
    return ra8_gpio_output_init(pins.Usb.hs_vbusen, if (on) Level.high else Level.low);
}

fn usbHsClockAndMstp() ErrCode {
    const cerr = ra8_cgc_usbhs_pll_enable();
    if (cerr != Err.ok) return cerr;
    return ra8_mstp_enable(vocab.Usb.mstp_usbhs);
}

pub fn usbHsDeviceInit() ErrCode {
    var err = usbHsClockAndMstp();
    if (err != Err.ok) return err;
    err = usbHsPowerSet(false);
    if (err != Err.ok) return err;
    if (hooks.get().usb_device_init) |cb| return cb(vocab.Usb.speed_hs);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_usb_device_init(vocab.Usb.speed_hs);
}

pub fn usbHsHostInit() ErrCode {
    var err = usbHsClockAndMstp();
    if (err != Err.ok) return err;
    err = usbHsPowerSet(true);
    if (err != Err.ok) return err;
    if (hooks.get().usb_host_init) |cb| return cb(vocab.Usb.speed_hs);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_usb_host_init(vocab.Usb.speed_hs);
}

pub fn usbPortInit(port: u32, role: u32) ErrCode {
    if (role > 1) return Err.invalid_arg;
    if (port == 0) {
        var err = ra8_cgc_usbfs_clock_enable();
        if (err != Err.ok) return err;
        err = routeTable(&pins.Usb.fs_routes);
        if (err != Err.ok) return err;
        return ra8_gpio_output_init(pins.Usb.fs_vbusen, if (role == 1) Level.high else Level.low);
    }
    if (port == 1) {
        return if (role == 1) usbHsHostInit() else usbHsDeviceInit();
    }
    return Err.invalid_arg;
}

test "ra8_board_ra8p1 Zig impl dispatches through BoardHooks" {
    const Fake = struct {
        var toggled: u16 = 0;
        fn toggle(pin: u16) ErrCode {
            toggled = pin;
            return Err.ok;
        }
    };
    hooks.reset();
    defer hooks.reset();
    hooks.set(.{ .gpio_toggle = &Fake.toggle });
    try std.testing.expectEqual(Err.ok, ledToggle(0));
    try std.testing.expectEqual(pins.ledPin(0).?, Fake.toggled);
}

test "ra8_board_ra8p1 rev1Ops wires sdramc, xspi, and pmic I2C through BoardHooks" {
    const Mock = struct {
        var sdram_called: bool = false;
        var xspi_inst: u8 = 0xFF;
        var i2c_ch: u8 = 0xFF;
        var i2c_addr: u8 = 0;
        var i2c_reg: u8 = 0;
        var i2c_val: u8 = 0;

        fn reset() void {
            sdram_called = false;
            xspi_inst = 0xFF;
            i2c_ch = 0xFF;
            i2c_addr = 0;
            i2c_reg = 0;
            i2c_val = 0;
        }
        fn sdramInit() ErrCode {
            sdram_called = true;
            return Err.ok;
        }
        fn xspiInit(inst: u8, _: u32) ErrCode {
            xspi_inst = inst;
            return Err.ok;
        }
        fn i2cInit(ch: u8, _: *const I2cCfg) ErrCode {
            i2c_ch = ch;
            return Err.ok;
        }
        fn i2cWrite(ch: u8, addr: u8, data: [*]const u8, len: u32, _: bool) ErrCode {
            i2c_ch = ch;
            i2c_addr = addr;
            if (len >= 2) {
                i2c_reg = data[0];
                i2c_val = data[1];
            }
            return Err.ok;
        }
    };

    hooks.reset();
    defer hooks.reset();
    Mock.reset();
    hooks.set(.{
        .sdramc_init = &Mock.sdramInit,
        .xspi_init = &Mock.xspiInit,
        .i2c_init = &Mock.i2cInit,
        .i2c_write = &Mock.i2cWrite,
    });

    var st = peripherals.Status{};
    try std.testing.expectEqual(Err.ok, peripherals.initMask(rev1Ops(), peripherals.Mask.all, &st));
    try std.testing.expectEqual(peripherals.Mask.all, st.initialized_mask);
    try std.testing.expect(Mock.sdram_called);
    try std.testing.expectEqual(pins.Ospi.instance, Mock.xspi_inst);
    try std.testing.expectEqual(peripherals.pmic_i2c_channel, Mock.i2c_ch);
    try std.testing.expectEqual(peripherals.pmic_i2c_addr_7bit, Mock.i2c_addr);
    try std.testing.expectEqual(peripherals.pmic_reg_rail_en, Mock.i2c_reg);
    try std.testing.expectEqual(peripherals.pmic_rail_all_mask, Mock.i2c_val);
}
