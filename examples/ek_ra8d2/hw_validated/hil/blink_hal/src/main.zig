const k_ra8_ok: u16 = 0;
const k_ra8_board_led_count: u8 = 3;
const k_blink_cpu_hz_at_reset: u32 = 8_400_000;
const k_blink_half_period_ms: u32 = 500;

extern fn ra8_time_init(cpu_hz: u32) callconv(.c) u16;
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_blink_hal_tick: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn pinsInit() u16 {
    var i: u8 = 0;
    while (i < k_ra8_board_led_count) : (i += 1) {
        const err = ra8_board_led_init(i);
        if (err != k_ra8_ok) return err;
    }
    return k_ra8_ok;
}

fn pinsToggleAll() u16 {
    var i: u8 = 0;
    while (i < k_ra8_board_led_count) : (i += 1) {
        const err = ra8_board_led_toggle(i);
        if (err != k_ra8_ok) return err;
    }
    return k_ra8_ok;
}

pub fn main() void {
    if (ra8_time_init(k_blink_cpu_hz_at_reset) != k_ra8_ok) panicHalt();
    if (pinsInit() != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();

    const tick: *volatile u32 = &g_blink_hal_tick;
    while (true) {
        if (pinsToggleAll() != k_ra8_ok) break;
        tick.* += 1;
        ra8_delay_ms(k_blink_half_period_ms);
    }
    panicHalt();
}
