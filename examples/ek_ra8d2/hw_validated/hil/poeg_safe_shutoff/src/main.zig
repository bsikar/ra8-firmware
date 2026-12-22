const std = @import("std");

const k_ra8_ok: u32 = 0;
const k_ra8_err_null_ptr: u32 = 0x504;

const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_4: u8 = 1;

const k_ra8_poeg_status_ssf: u32 = 8;
const k_ra8_poeg_status_st: u32 = 65536;

const k_poeg_demo_baud: u32 = 115200;
const k_poeg_demo_period_ms: u32 = 1000;
const k_poeg_demo_settle_ms: u32 = 2;
const k_poeg_demo_gpt_prd: u32 = 0x0000FFFF;
const k_poeg_demo_gpt_duty: u32 = 0x00008000;
const k_poeg_demo_gpt_channel: u8 = 0;
const k_poeg_demo_group: u8 = 0;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8GptCfg = extern struct {
    mode: u8,
    prescaler: u8,
    period: u32,
    duty_a: u32,
    duty_b: u32,
    auto_start: bool,
};

const Ra8PoegCfg = extern struct {
    enable_pin: bool,
    enable_ioc: bool,
    enable_osc_stop: bool,
    invert_input: bool,
};

extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
inline fn ra8_gpt_init(channel: u8, cfg: *const Ra8GptCfg) u32 {
    const Abi = struct {
        extern fn ra8_gpt_init(channel: u8, cfg: *const Ra8GptCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_gpt_init(channel, cfg));
}
inline fn ra8_gpt_read(channel: u8, out_count: *u32) u32 {
    const Abi = struct {
        extern fn ra8_gpt_read(channel: u8, out_count: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_gpt_read(channel, out_count));
}
inline fn ra8_poeg_init(group: u8, cfg: *const Ra8PoegCfg) u32 {
    const Abi = struct {
        extern fn ra8_poeg_init(group: u8, cfg: *const Ra8PoegCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_poeg_init(group, cfg));
}
inline fn ra8_poeg_trigger_stop(group: u8) u32 {
    const Abi = struct {
        extern fn ra8_poeg_trigger_stop(group: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_poeg_trigger_stop(group));
}
inline fn ra8_poeg_get_status(group: u8, out_status: *u32) u32 {
    const Abi = struct {
        extern fn ra8_poeg_get_status(group: u8, out_status: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_poeg_get_status(group, out_status));
}
inline fn ra8_poeg_clear_status(group: u8, mask: u32) u32 {
    const Abi = struct {
        extern fn ra8_poeg_clear_status(group: u8, mask: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_poeg_clear_status(group, mask));
}
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_poeg_shutoffs: u32 = 0;
pub export var g_poeg_last_status: u32 = 0;
pub export var g_poeg_heartbeat: u32 = 0;
pub export var g_poeg_mismatch: u32 = 0;

const s_poeg_demo_ok_msg = "poeg: pwm=run shutoff=highZ reenable=on ok=Y\r\n";
const s_poeg_demo_bad_msg = "poeg: pwm=? shutoff=? reenable=? ok=N\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{
        .console_baud = k_poeg_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn armGpt() u32 {
    const cfg = Ra8GptCfg{
        .mode = k_ra8_gpt_mode_saw_pwm,
        .prescaler = k_ra8_gpt_ps_div_4,
        .period = k_poeg_demo_gpt_prd,
        .duty_a = k_poeg_demo_gpt_duty,
        .duty_b = k_poeg_demo_gpt_duty,
        .auto_start = true,
    };
    return ra8_gpt_init(k_poeg_demo_gpt_channel, &cfg);
}

fn armPoeg() u32 {
    const cfg = Ra8PoegCfg{
        .enable_pin = false,
        .enable_ioc = false,
        .enable_osc_stop = false,
        .invert_input = false,
    };
    return ra8_poeg_init(k_poeg_demo_group, &cfg);
}

fn poegDemoCycle(out_ok: *u8) u32 {
    out_ok.* = 0;

    var before: u32 = 0;
    const rd0 = ra8_gpt_read(k_poeg_demo_gpt_channel, &before);
    if (rd0 != k_ra8_ok) return rd0;

    const terr = ra8_poeg_trigger_stop(k_poeg_demo_group);
    if (terr != k_ra8_ok) return terr;

    var asserted: u32 = 0;
    const serr = ra8_poeg_get_status(k_poeg_demo_group, &asserted);
    if (serr != k_ra8_ok) return serr;

    const p_last: *volatile u32 = &g_poeg_last_status;
    p_last.* = asserted;
    const shutoff: u8 = if ((asserted & k_ra8_poeg_status_ssf) != 0) 1 else 0;

    ra8_delay_ms(k_poeg_demo_settle_ms);

    const cerr = ra8_poeg_clear_status(k_poeg_demo_group, k_ra8_poeg_status_ssf);
    if (cerr != k_ra8_ok) return cerr;

    var cleared: u32 = 0;
    const cs = ra8_poeg_get_status(k_poeg_demo_group, &cleared);
    if (cs != k_ra8_ok) return cs;

    const reenabled: u8 = if ((cleared & k_ra8_poeg_status_ssf) == 0) 1 else 0;

    var after: u32 = 0;
    const rd1 = ra8_gpt_read(k_poeg_demo_gpt_channel, &after);
    if (rd1 != k_ra8_ok) return rd1;

    const running: u8 = if (after != before) 1 else 0;
    out_ok.* = if (shutoff != 0 and reenabled != 0 and running != 0) 1 else 0;
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    if (armGpt() != k_ra8_ok) panicHalt();
    if (armPoeg() != k_ra8_ok) panicHalt();

    while (true) {
        var ok: u8 = 0;
        const err = poegDemoCycle(&ok);
        const good: u8 = if (err == k_ra8_ok and ok != 0) 1 else 0;
        if (good != 0) {
            _ = ra8_board_uart_console_write(s_poeg_demo_ok_msg.ptr, s_poeg_demo_ok_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
            const p: *volatile u32 = &g_poeg_shutoffs;
            p.* = p.* + 1;
        } else {
            _ = ra8_board_uart_console_write(s_poeg_demo_bad_msg.ptr, s_poeg_demo_bad_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
            const p: *volatile u32 = &g_poeg_mismatch;
            p.* = p.* + 1;
        }
        const hb: *volatile u32 = &g_poeg_heartbeat;
        hb.* = hb.* + 1;
        ra8_delay_ms(k_poeg_demo_period_ms);
    }
}
