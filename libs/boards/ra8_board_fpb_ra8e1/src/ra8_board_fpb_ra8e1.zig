//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 board support package (`R7FA8E1AFDCFB`, Cortex-M85):
//! wired to `ra8_hal` and `fw_core` with full unified `@import("ra8_board")`
//! namespaces (`bringup`, `clock`, `info`, `leds`, `switches`, `console`,
//! `pins`, `hooks`/`BoardHooks`, `time`) plus backward-compatible flat helpers.
//! Hardware spec: R01UH1129EJ0110 Rev.1.10 / R20UT5474EG0100 Rev.1.00.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");

const bringup_impl = @import("internal/bringup.zig");
const clocks_impl = @import("internal/clocks.zig");
const hooks_mod = @import("internal/hooks.zig");
const pins_impl = @import("internal/pins.zig");
const vocab = @import("internal/vocab.zig");

pub const Err = vocab.Err;
pub const BoardHooks = hooks_mod.BoardHooks;

const dev_map = hal.regs.device_map.mapFor(.ra8e1);
const scb_cpuid = hal.mmio.FixedMmio(0xE000_ED00){};
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const sci9_mmio = hal.mmio.FixedMmio(dev_map.sci_base + @as(usize, pins_impl.vcom.channel) * 0x100){};

const sci9_mstp_bit: u32 = @as(u32, 1) << @intCast(hal.regs.mstp.ra8_mstp_sci9 & 0xFF);
const sci_off_rdr: usize = 0x00;
const sci_off_tdr: usize = 0x04;
const sci_off_ccr0: usize = 0x08;
const sci_off_ccr1: usize = 0x0C;
const sci_off_ccr2: usize = 0x10;
const sci_off_ccr3: usize = 0x14;
const sci_off_csr: usize = 0x48;
const sci_off_cfclr: usize = 0x68;
const sci_csr_tdre: u32 = 1 << 29;
const sci_csr_tend: u32 = 1 << 30;
const sci_csr_rdrf: u32 = 1 << 31;
const sci_csr_err_mask: u32 = (1 << 24) | (1 << 27) | (1 << 28);
const uart_idle_nops: u32 = 12_000;

var led_state: [2]bool = .{ false, false };

/// Optional 360 MHz PLL1P clock setup from 48 MHz HOCO (48 / 4 * 30 = 360 MHz).
pub fn initClockPll360m() void {
    clocks_impl.initPll360m();
}

/// Compute SCI_B CCR2 BRR field for a given peripheral clock and baud rate (BGDM=1, ABCS=0 -> /16).
pub fn computeSciBrr(pclk_hz: u32, baud: u32) u8 {
    if (baud == 0 or pclk_hz < baud * 16) return 0;
    const raw = pclk_hz / (16 * baud);
    if (raw == 0) return 0;
    return @intCast(@min(raw - 1, 255));
}

fn gpioOutputInit(pin: u16, level: u8) u16 {
    if (hooks_mod.get().gpio_output_init) |cb| return cb(pin, level);
    _ = hal.abi.ra8_gpio_release(pin);
    return hal.abi.ra8_gpio_output_init(pin, level);
}

fn gpioInputInit(pin: u16, pull: u8) u16 {
    if (hooks_mod.get().gpio_input_init) |cb| return cb(pin, pull);
    _ = hal.abi.ra8_gpio_release(pin);
    return hal.abi.ra8_gpio_input_init(pin, pull);
}

fn gpioWrite(pin: u16, level: u8) u16 {
    if (hooks_mod.get().gpio_write) |cb| return cb(pin, level);
    return hal.abi.ra8_gpio_write(pin, level);
}

fn gpioRead(pin: u16, out_level: *u8) u16 {
    if (hooks_mod.get().gpio_read) |cb| return cb(pin, out_level);
    return hal.abi.ra8_gpio_read(pin, out_level);
}

fn pfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    if (hooks_mod.get().pfs_route_peripheral) |cb| return cb(pin, psel, owner);
    _ = hal.abi.ra8_gpio_release(pin);
    return hal.abi.ra8_pfs_route_peripheral(pin, psel, owner);
}

fn defaultMstpInit() u16 {
    return Err.ok;
}

fn defaultTimeInit(cpu_hz: u32) u16 {
    if (hooks_mod.get().time_init) |cb| return cb(cpu_hz);
    return fw_core.time.init(cpu_hz);
}

fn defaultIsrEnable() void {
    if (hooks_mod.get().isr_globals_enable) |cb| {
        cb();
        return;
    }
    hal.abi.ra8_isr_globals_enable();
}

fn initSci9VcomBaud(baud: u32) u16 {
    if (baud == 0) return Err.invalid_arg;
    if (hooks_mod.get().sci_init) |cb| {
        const cfg = hooks_mod.SciCfg{
            .baud = baud,
            .data_bits = 8,
            .parity = 0,
            .stop_bits = 1,
            .pclk_hz = clocks_impl.pclkaHz(),
        };
        return cb(pins_impl.vcom.channel, &cfg);
    }

    mstp_mmio.rmw32(4, sci9_mstp_bit, 0);
    _ = mstp_mmio.read32(4);

    sci9_mmio.write32(sci_off_ccr0, 0x0000_0000);
    sci9_mmio.write32(sci_off_ccr1, 0x0000_0030);
    sci9_mmio.write32(sci_off_ccr3, 0x0000_1283);
    const pclk = clocks_impl.pclkaHz();
    if (baud == 115_200 and pclk == clocks_impl.hoco_48m_hz) {
        sci9_mmio.write32(sci_off_ccr2, 0xFF00_0C04);
    } else {
        const brr: u32 = computeSciBrr(pclk, baud);
        sci9_mmio.write32(sci_off_ccr2, 0xFF00_0004 | (brr << 8));
    }

    const r1 = pfsRoute(pins_impl.vcom.rx, pins_impl.vcom.psel, "ra8_board.vcom");
    if (r1 != Err.ok) return r1;
    const r2 = pfsRoute(pins_impl.vcom.tx, pins_impl.vcom.psel, "ra8_board.vcom");
    if (r2 != Err.ok) return r2;

    sci9_mmio.write32(sci_off_ccr0, 0x0000_0011); // TE | RE
    ra8_board_fpb_ra8e1_delay_cycles(uart_idle_nops);
    return Err.ok;
}

fn formatHex32(value: u32) [8]u8 {
    const hex = "0123456789abcdef";
    var out: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        out[i] = hex[(value >> shift) & 0x0F];
    }
    return out;
}

pub const hooks = struct {
    pub fn set(next: BoardHooks) void {
        hooks_mod.set(next);
    }

    pub fn get() BoardHooks {
        return hooks_mod.get();
    }

    pub fn reset() void {
        hooks_mod.reset();
    }
};

pub const info = struct {
    pub const BoardInfo = extern struct {
        name: [*:0]const u8,
        doc_rev: [*:0]const u8,
        mcu: [*:0]const u8,
    };

    pub fn get(out: *BoardInfo) u16 {
        out.* = .{
            .name = "FPB-RA8E1",
            .doc_rev = "R20UT5474EG0100 Rev.1.00",
            .mcu = "R7FA8E1AFDCFB",
        };
        return Err.ok;
    }
};

pub const clock = struct {
    pub const Rates = clocks_impl.Rates;
    pub const hoco_48m_hz = clocks_impl.hoco_48m_hz;
    pub const pll_360m_hz = clocks_impl.pll_360m_hz;

    pub fn init(out_rates: ?*Rates) u16 {
        return clocks_impl.init(out_rates);
    }

    pub fn initHoco48m() void {
        clocks_impl.initHoco48m();
    }

    pub fn initPll360m() void {
        clocks_impl.initPll360m();
    }

    pub fn sysclkHz() u32 {
        return clocks_impl.sysclkHz();
    }

    pub fn pclkaHz() u32 {
        return clocks_impl.pclkaHz();
    }

    pub fn getClockHz(id: u32, out_hz: *u32) u16 {
        return clocks_impl.getClockHz(id, out_hz);
    }
};

pub const leds = struct {
    pub const led1: u8 = 0;
    pub const led2: u8 = 1;
    pub const count: u8 = 2;

    pub fn pin(led: u8, out_pin: *u16) u16 {
        out_pin.* = switch (led) {
            led1 => pins_impl.leds.led1,
            led2 => pins_impl.leds.led2,
            else => return Err.invalid_arg,
        };
        return Err.ok;
    }

    pub fn init(led: u8) u16 {
        var p: u16 = 0;
        const err = pin(led, &p);
        if (err != Err.ok) return err;
        led_state[led] = false;
        return gpioOutputInit(p, vocab.Io.level_low);
    }

    pub fn set(led: u8, on_state: bool) u16 {
        var p: u16 = 0;
        const err = pin(led, &p);
        if (err != Err.ok) return err;
        led_state[led] = on_state;
        return gpioWrite(p, if (on_state) vocab.Io.level_high else vocab.Io.level_low);
    }

    pub fn on(led: u8) u16 {
        return set(led, true);
    }

    pub fn off(led: u8) u16 {
        return set(led, false);
    }

    pub fn toggle(led: u8) u16 {
        if (led >= count) return Err.invalid_arg;
        return set(led, !led_state[led]);
    }
};

pub const switches = struct {
    pub const sw1: u8 = 0;
    pub const count: u8 = 1;

    pub fn pin(sw: u8, out_pin: *u16) u16 {
        if (sw != sw1) return Err.invalid_arg;
        out_pin.* = pins_impl.switches.sw1;
        return Err.ok;
    }

    pub fn init(sw: u8) u16 {
        if (sw != sw1) return Err.invalid_arg;
        return gpioInputInit(pins_impl.switches.sw1, vocab.Io.pull_up);
    }

    pub fn read(sw: u8, out_pressed: *u8) u16 {
        if (sw != sw1) return Err.invalid_arg;
        var level: u8 = 1;
        const err = gpioRead(pins_impl.switches.sw1, &level);
        if (err != Err.ok) return err;
        out_pressed.* = @intFromBool(level == 0);
        return Err.ok;
    }

    pub fn attachIrq(sw: u8, cb: ?hooks_mod.IsrHandler, ctx: ?*anyopaque) u16 {
        if (sw != sw1) return Err.invalid_arg;
        const h = cb orelse return Err.null_ptr;
        const init_err = switches.init(sw);
        if (init_err != Err.ok) return init_err;
        const icu_cfg = hooks_mod.IcuIrqCfg{ .sense = 0, .filter_div = 0, .filter_en = true };
        if (hooks_mod.get().icu_configure_irq_pin) |cfg_fn| {
            const e = cfg_fn(pins_impl.switches.sw1_irq, &icu_cfg);
            if (e != Err.ok) return e;
        }
        if (hooks_mod.get().isr_register) |reg_fn| {
            return reg_fn(@as(u16, 1) + pins_impl.switches.sw1_irq, h, ctx, 8, null);
        }
        return hal.abi.ra8_isr_register(@as(u16, 1) + pins_impl.switches.sw1_irq, h, ctx, 8, null);
    }
};

pub const console = struct {
    pub fn init(baud: u32) u16 {
        return initSci9VcomBaud(baud);
    }

    pub fn write(data: []const u8) u16 {
        if (data.len == 0) return Err.ok;
        if (hooks_mod.get().sci_write_polling) |cb| {
            return cb(pins_impl.vcom.channel, data.ptr, @intCast(data.len));
        }
        for (data) |ch| {
            ra8_board_fpb_ra8e1_uart_write_byte(ch);
        }
        return Err.ok;
    }

    pub fn read(out: []u8, out_len: *usize) u16 {
        var count: usize = 0;
        while (count < out.len) {
            if (hooks_mod.get().sci_getc_polling) |cb| {
                var b: u8 = 0;
                if (cb(pins_impl.vcom.channel, &b) != Err.ok) break;
                out[count] = b;
            } else {
                const b = ra8_board_fpb_ra8e1_uart_read_byte() orelse break;
                out[count] = b;
            }
            count += 1;
        }
        out_len.* = count;
        return Err.ok;
    }

    pub fn flush() u16 {
        if (hooks_mod.get().sci_flush) |cb| return cb(pins_impl.vcom.channel);
        ra8_board_fpb_ra8e1_uart_flush();
        return Err.ok;
    }
};

pub const pins = struct {
    pub const leds_pins = pins_impl.leds;
    pub const switches_pins = pins_impl.switches;
    pub const vcom = pins_impl.vcom;
    pub const arduino = pins_impl.arduino;
    pub const pmod1 = pins_impl.pmod1;
    pub const pmod2 = pins_impl.pmod2;
    pub const i2c = pins_impl.i2c;
    pub const spi = pins_impl.spi;
    pub const uart = pins_impl.uart;
    pub const adc = pins_impl.adc;
    pub const gpt = pins_impl.gpt;
    pub const canfd = pins_impl.canfd;

    pub fn arduinoPinInit(pin_id: u16, mode: u8) u16 {
        return switch (mode) {
            vocab.Arduino.mode_input => gpioInputInit(pin_id, vocab.Io.pull_none),
            vocab.Arduino.mode_input_pullup => gpioInputInit(pin_id, vocab.Io.pull_up),
            vocab.Arduino.mode_output => gpioOutputInit(pin_id, vocab.Io.level_low),
            else => Err.invalid_arg,
        };
    }

    pub fn arduinoGpioWrite(pin_id: u16, level: u32) u16 {
        return gpioWrite(pin_id, if (level != 0) vocab.Io.level_high else vocab.Io.level_low);
    }

    pub fn arduinoGpioRead(pin_id: u16, out_level: *u8) u16 {
        return gpioRead(pin_id, out_level);
    }

    pub fn pmod1SpiInit() u16 {
        for ([_]u16{ pmod1.io2, pmod1.io3, pmod1.io4 }) |p| {
            const err = pfsRoute(p, vocab.Psel.spi, "ra8_board.pmod1");
            if (err != Err.ok) return err;
        }
        return gpioOutputInit(pmod1.io1, vocab.Io.level_high);
    }

    pub fn pmod2SpiInit() u16 {
        for ([_]u16{ pmod2.io2, pmod2.io3, pmod2.io4 }) |p| {
            const err = pfsRoute(p, vocab.Psel.sci_even, "ra8_board.pmod2");
            if (err != Err.ok) return err;
        }
        return gpioOutputInit(pmod2.io1, vocab.Io.level_high);
    }
};

pub const bringup = struct {
    pub const Leds = bringup_impl.Leds;
    pub const Cfg = bringup_impl.Cfg;
    pub const Rates = bringup_impl.Rates;

    const default_ops = bringup_impl.DefaultOps{
        .mstp_init = defaultMstpInit,
        .time_init = defaultTimeInit,
        .console_init = console.init,
        .led_init = leds.init,
        .isr_enable = defaultIsrEnable,
    };

    pub fn runWithHooks(h: BoardHooks, cfg: ?*const Cfg, out: ?*Rates) u16 {
        return bringup_impl.runWith(h, default_ops, cfg, out);
    }

    pub fn run(cfg: ?*const Cfg, out: ?*Rates) u16 {
        return runWithHooks(hooks_mod.get(), cfg, out);
    }
};

pub const time = struct {
    pub fn init(cpu_hz: u32) u16 {
        return defaultTimeInit(cpu_hz);
    }

    pub fn ms() u32 {
        return fw_core.time.ms();
    }

    pub fn delayCycles(cycles: u32) void {
        ra8_board_fpb_ra8e1_delay_cycles(cycles);
    }

    pub fn delayUs(microseconds: u32) void {
        const iters_per_us: u64 = @max(@as(u64, 1), @as(u64, clocks_impl.sysclkHz()) / 4_000_000);
        const total = @as(u64, microseconds) * iters_per_us;
        ra8_board_fpb_ra8e1_delay_cycles(@intCast(@min(total, @as(u64, 0xFFFF_FFFF))));
    }

    pub fn delayMs(milliseconds: u32) void {
        if (hooks_mod.get().delay_ms) |cb| {
            cb(milliseconds);
            return;
        }
        var i: u32 = 0;
        while (i < milliseconds) : (i += 1) {
            delayUs(1000);
        }
    }
};

pub const abi = struct {
    pub fn ra8_board_bringup(cfg: ?*const bringup.Cfg, out: ?*bringup.Rates) u16 {
        return bringup.run(cfg, out);
    }
    pub fn ra8_board_clocks_init(out_rates: ?*clock.Rates) u16 {
        return clock.init(out_rates);
    }
    pub fn ra8_board_get_info(out: *info.BoardInfo) u16 {
        return info.get(out);
    }
    pub fn ra8_board_led_init(led: u8) u16 {
        return leds.init(led);
    }
    pub fn ra8_board_led_on(led: u8) u16 {
        return leds.on(led);
    }
    pub fn ra8_board_led_off(led: u8) u16 {
        return leds.off(led);
    }
    pub fn ra8_board_led_toggle(led: u8) u16 {
        return leds.toggle(led);
    }
    pub fn ra8_board_sw_init(sw_id: u8) u16 {
        return switches.init(sw_id);
    }
    pub fn ra8_board_sw_read(sw_id: u8, out_pressed: *u8) u16 {
        return switches.read(sw_id, out_pressed);
    }
    pub fn ra8_board_uart_console_init(baud: u32) u16 {
        return console.init(baud);
    }
    pub fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
        if (len == 0) return Err.ok;
        const ptr = data orelse return Err.invalid_arg;
        return console.write(ptr[0..len]);
    }
    pub fn ra8_board_uart_console_flush() u16 {
        return console.flush();
    }
    pub fn ra8_board_set_hooks(next: ?*const BoardHooks) void {
        if (next) |ptr| hooks.set(ptr.*) else hooks.reset();
    }
    pub fn ra8_board_get_hooks(out: ?*BoardHooks) void {
        if (out) |ptr| ptr.* = hooks.get();
    }
};

// Legacy flat helpers (preserved for existing examples and C-style callers).
pub fn ra8_board_fpb_ra8e1_init() void {
    _ = tryInit();
}

pub fn ra8_board_fpb_ra8e1_led1_set(on: bool) void {
    _ = leds.set(leds.led1, on);
}

pub fn ra8_board_fpb_ra8e1_led1_toggle() void {
    _ = leds.toggle(leds.led1);
}

pub fn ra8_board_fpb_ra8e1_led2_set(on: bool) void {
    _ = leds.set(leds.led2, on);
}

pub fn ra8_board_fpb_ra8e1_led2_toggle() void {
    _ = leds.toggle(leds.led2);
}

pub fn ra8_board_fpb_ra8e1_sw1_pressed() bool {
    var pressed: u8 = 0;
    if (switches.read(switches.sw1, &pressed) != Err.ok) return false;
    return pressed != 0;
}

pub fn ra8_board_fpb_ra8e1_uart_write_byte(byte: u8) void {
    while ((sci9_mmio.read32(sci_off_csr) & sci_csr_tdre) == 0) {}
    sci9_mmio.write32(sci_off_tdr, byte);
}

pub fn ra8_board_fpb_ra8e1_uart_read_byte() ?u8 {
    const csr = sci9_mmio.read32(sci_off_csr);
    if ((csr & sci_csr_err_mask) != 0) {
        sci9_mmio.write32(sci_off_cfclr, csr & sci_csr_err_mask);
    }
    if ((csr & sci_csr_rdrf) == 0) return null;
    const b: u8 = @truncate(sci9_mmio.read32(sci_off_rdr));
    sci9_mmio.write32(sci_off_cfclr, sci_csr_rdrf);
    return b;
}

pub fn ra8_board_fpb_ra8e1_uart_flush() void {
    while ((sci9_mmio.read32(sci_off_csr) & sci_csr_tend) == 0) {}
}

pub fn ra8_board_fpb_ra8e1_uart_write_str(str: []const u8) void {
    _ = console.write(str);
}

pub fn ra8_board_fpb_ra8e1_uart_write_hex32(value: u32) void {
    const buf = formatHex32(value);
    _ = console.write(&buf);
}

pub fn ra8_board_fpb_ra8e1_uart_write_u32(value: u32) void {
    var buf: [10]u8 = undefined;
    var idx: usize = 0;
    var v = value;
    if (v == 0) {
        _ = console.write("0");
        return;
    }
    while (v != 0 and idx < buf.len) {
        buf[idx] = '0' + @as(u8, @intCast(v % 10));
        idx += 1;
        v /= 10;
    }
    var rev: [10]u8 = undefined;
    for (0..idx) |i| {
        rev[i] = buf[idx - 1 - i];
    }
    _ = console.write(rev[0..idx]);
}

pub fn ra8_board_fpb_ra8e1_cpuid() u32 {
    return scb_cpuid.read32(0);
}

pub fn ra8_board_fpb_ra8e1_delay_cycles(cycles: u32) void {
    var i: u32 = 0;
    while (i < cycles) : (i += 1) {
        asm volatile ("nop");
    }
}

pub const init = ra8_board_fpb_ra8e1_init;
pub const led1Set = ra8_board_fpb_ra8e1_led1_set;
pub const led1Toggle = ra8_board_fpb_ra8e1_led1_toggle;
pub const led2Set = ra8_board_fpb_ra8e1_led2_set;
pub const led2Toggle = ra8_board_fpb_ra8e1_led2_toggle;
pub const sw1Pressed = ra8_board_fpb_ra8e1_sw1_pressed;
pub const uartWriteByte = ra8_board_fpb_ra8e1_uart_write_byte;
pub const uartReadByte = ra8_board_fpb_ra8e1_uart_read_byte;
pub const uartWriteStr = ra8_board_fpb_ra8e1_uart_write_str;
pub const uartWriteHex32 = ra8_board_fpb_ra8e1_uart_write_hex32;
pub const uartWriteU32 = ra8_board_fpb_ra8e1_uart_write_u32;
pub const cpuid = ra8_board_fpb_ra8e1_cpuid;
pub const delayCycles = ra8_board_fpb_ra8e1_delay_cycles;

pub fn tryInit() u16 {
    const cfg = bringup.Cfg{
        .console_baud = 115_200,
        .leds_mask = bringup.Leds.all,
        .enable_interrupts = false,
    };
    var rates: bringup.Rates = .{};
    const err = bringup.run(&cfg, &rates);
    if (err != Err.ok) return err;
    return switches.init(switches.sw1);
}

test "fpb_ra8e1 unified board API, pinmux tables, and BoardHooks contract" {
    try std.testing.expectEqualSlices(u8, "410fd232", &formatHex32(0x410F_D232));
    try std.testing.expectEqual(@as(u8, 25), computeSciBrr(48_000_000, 115_200));

    var bi: info.BoardInfo = undefined;
    try std.testing.expectEqual(Err.ok, info.get(&bi));
    try std.testing.expectEqualStrings("FPB-RA8E1", std.mem.span(bi.name));
    try std.testing.expectEqualStrings("R7FA8E1AFDCFB", std.mem.span(bi.mcu));
    try std.testing.expectEqualStrings("R20UT5474EG0100 Rev.1.00", std.mem.span(bi.doc_rev));

    var p: u16 = 0;
    try std.testing.expectEqual(Err.ok, leds.pin(leds.led1, &p));
    try std.testing.expectEqual(@as(u16, 0x0404), p);
    try std.testing.expectEqual(Err.ok, leds.pin(leds.led2, &p));
    try std.testing.expectEqual(@as(u16, 0x0408), p);
    try std.testing.expectEqual(Err.invalid_arg, leds.pin(2, &p));
    try std.testing.expectEqual(Err.ok, switches.pin(switches.sw1, &p));
    try std.testing.expectEqual(@as(u16, 0x0009), p);

    const Mock = struct {
        var last_pin: u16 = 0;
        var last_level: u8 = 0xFF;
        var read_val: u8 = 0;
        var wrote: usize = 0;
        fn outInit(pin: u16, lvl: u8) u16 {
            last_pin = pin;
            last_level = lvl;
            return Err.ok;
        }
        fn inInit(pin: u16, _: u8) u16 {
            last_pin = pin;
            return Err.ok;
        }
        fn wr(pin: u16, lvl: u8) u16 {
            last_pin = pin;
            last_level = lvl;
            return Err.ok;
        }
        fn rd(pin: u16, out: *u8) u16 {
            last_pin = pin;
            out.* = read_val;
            return Err.ok;
        }
        fn sciWr(_: u8, _: [*]const u8, len: u32) u16 {
            wrote += len;
            return Err.ok;
        }
        fn route(pin: u16, _: u8, _: [*:0]const u8) u16 {
            last_pin = pin;
            return Err.ok;
        }
    };
    hooks.set(.{
        .gpio_output_init = &Mock.outInit,
        .gpio_input_init = &Mock.inInit,
        .gpio_write = &Mock.wr,
        .gpio_read = &Mock.rd,
        .sci_write_polling = &Mock.sciWr,
        .pfs_route_peripheral = &Mock.route,
    });
    defer hooks.reset();

    try std.testing.expectEqual(Err.ok, leds.init(leds.led1));
    try std.testing.expectEqual(@as(u16, 0x0404), Mock.last_pin);
    try std.testing.expectEqual(Err.ok, leds.on(leds.led1));
    try std.testing.expectEqual(@as(u8, 1), Mock.last_level);
    try std.testing.expectEqual(Err.ok, leds.toggle(leds.led1));
    try std.testing.expectEqual(@as(u8, 0), Mock.last_level);

    Mock.read_val = 0; // active-low pressed
    var pressed: u8 = 0;
    try std.testing.expectEqual(Err.ok, switches.read(switches.sw1, &pressed));
    try std.testing.expectEqual(@as(u8, 1), pressed);

    try std.testing.expectEqual(Err.ok, pins.arduinoPinInit(pins.arduino.d13, vocab.Arduino.mode_output));
    try std.testing.expectEqual(pins.arduino.d13, Mock.last_pin);
    try std.testing.expectEqual(Err.invalid_arg, pins.arduinoPinInit(pins.arduino.d13, 99));
    try std.testing.expectEqual(Err.ok, pins.pmod1SpiInit());
    try std.testing.expectEqual(pins.pmod1.io1, Mock.last_pin);
    try std.testing.expectEqual(Err.ok, pins.pmod2SpiInit());
    try std.testing.expectEqual(pins.pmod2.io1, Mock.last_pin);

    Mock.wrote = 0;
    try std.testing.expectEqual(Err.ok, console.write("ra8e1"));
    try std.testing.expectEqual(@as(usize, 5), Mock.wrote);

    try std.testing.expect(@hasDecl(@This(), "bringup"));
    try std.testing.expect(@hasDecl(@This(), "clock"));
    try std.testing.expect(@hasDecl(@This(), "info"));
    try std.testing.expect(@hasDecl(@This(), "leds"));
    try std.testing.expect(@hasDecl(@This(), "switches"));
    try std.testing.expect(@hasDecl(@This(), "console"));
    try std.testing.expect(@hasDecl(@This(), "pins"));
    try std.testing.expect(@hasDecl(@This(), "hooks"));
    try std.testing.expect(@hasDecl(@This(), "BoardHooks"));
    try std.testing.expect(@hasDecl(@This(), "time"));
}
