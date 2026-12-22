//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Event Link Controller (ELC) software-event demo for the EK-RA8D2.
//! [Ring 6 / APP] {World: S}

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_elc_event_icu_irq0: u16 = 0x001;

const k_elc_demo_baud: u32 = 115200;
const k_elc_demo_period_ms: u32 = 1000;
const k_elc_demo_slot: u8 = 0;
const k_elc_demo_sw_event_idx: u8 = 0;
const k_elc_demo_print_buf: usize = 48;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_init(id: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(id: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(id));
}
inline fn ra8_board_led_on(id: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(id: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(id));
}
inline fn ra8_board_led_toggle(id: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(id: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(id));
}
extern fn ra8_elc_init() callconv(.c) u16;
extern fn ra8_elc_link(slot: u8, event: u16) callconv(.c) u16;
extern fn ra8_elc_software_trigger(sw_event: u8) callconv(.c) u16;
extern fn ra8_elc_is_enabled(out_enabled: ?*bool) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_elc_demo_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_elc_init() != k_ra8_ok) panicHalt();
    if (ra8_elc_link(k_elc_demo_slot, k_ra8_elc_event_icu_irq0) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) panicHalt();
}

fn uintToDec(buf: [*]u8, val_in: u32) usize {
    var tmp: [10]u8 = undefined;
    var n: usize = 0;
    var r = val_in;
    if (r == 0) {
        buf[0] = '0';
        return 1;
    }
    while (r > 0 and n < tmp.len) {
        tmp[n] = @intCast('0' + (r % 10));
        r /= 10;
        n += 1;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    return n;
}

fn formatLine(out: *[k_elc_demo_print_buf]u8, enabled: bool, trig_count: u32) usize {
    const prefix = "elc: en=";
    const mid = " trig=";
    const suffix = "\r\n";
    var off: usize = 0;
    @memcpy(out[off .. off + prefix.len], prefix);
    off += prefix.len;
    out[off] = if (enabled) '1' else '0';
    off += 1;
    @memcpy(out[off .. off + mid.len], mid);
    off += mid.len;
    off += uintToDec(@ptrCast(&out[off]), trig_count);
    @memcpy(out[off .. off + suffix.len], suffix);
    off += suffix.len;
    return off;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    var trig_count: u32 = 0;
    while (true) {
        if (ra8_elc_software_trigger(k_elc_demo_sw_event_idx) != k_ra8_ok) {
            _ = ra8_board_led_on(k_ra8_board_led2);
            const trig_fail = "elc: FAIL trigger\r\n";
            _ = ra8_board_uart_console_write(trig_fail.ptr, trig_fail.len);
        } else {
            trig_count +%= 1;
        }
        var enabled = false;
        if (ra8_elc_is_enabled(&enabled) != k_ra8_ok) {
            _ = ra8_board_led_on(k_ra8_board_led2);
            const enabled_fail = "elc: FAIL is_enabled\r\n";
            _ = ra8_board_uart_console_write(enabled_fail.ptr, enabled_fail.len);
        }
        var out: [k_elc_demo_print_buf]u8 = @splat(0);
        const len = formatLine(&out, enabled, trig_count);
        if (ra8_board_uart_console_write(&out, len) != k_ra8_ok) break;
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_elc_demo_period_ms);
    }
    panicHalt();
}
