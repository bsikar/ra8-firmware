const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_led1: u8 = 0;
const k_ra8_adc_res_12bit: u8 = 2;
const k_ra8_adc_trig_software: u8 = 0;

const k_adc_b_demo_baud: u32 = 115200;
const k_adc_b_demo_period_ms: u32 = 500;
const k_adc_b_demo_vref_mv: u32 = 3300;
const k_adc_b_demo_full_scale: u32 = 4095;
const k_adc_b_demo_channel: u8 = 0;
const k_adc_b_demo_dec_digits: usize = 5;
const k_adc_b_demo_line_max: usize = 32;
const k_adc_b_demo_radix: u16 = 10;

const s_log_prefix = "adc: raw=";
const s_mv_sep = " mv=";
const s_pass_msg = "adc: read PASS\r\n";

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8AdcCfg = extern struct {
    resolution: u8,
    trigger: u8,
    right_aligned: bool,
    scan_mode: bool,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_adc_init_configured(cfg: *const Ra8AdcCfg) callconv(.c) u16;
extern fn ra8_adc_read_channel(ch: u8, out_raw: *u16) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn u16ToDec(buf: []u8, val: u16) usize {
    if (val == 0) {
        buf[0] = '0';
        return 1;
    }
    var tmp: [k_adc_b_demo_dec_digits]u8 = undefined;
    var n: usize = 0;
    var v: u16 = val;
    while (v != 0) {
        tmp[n] = @intCast('0' + (v % k_adc_b_demo_radix));
        v /= k_adc_b_demo_radix;
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        buf[i] = tmp[n - 1 - i];
    }
    return n;
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .console_baud = k_adc_b_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn arm() u16 {
    const cfg: Ra8AdcCfg = .{
        .resolution = k_ra8_adc_res_12bit,
        .trigger = k_ra8_adc_trig_software,
        .right_aligned = true,
        .scan_mode = false,
    };
    return ra8_adc_init_configured(&cfg);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (arm() != k_ra8_ok) panicHalt();

    while (true) {
        var raw: u16 = 0;
        if (ra8_adc_read_channel(k_adc_b_demo_channel, &raw) != k_ra8_ok) break;
        const mv: u16 = @intCast((@as(u32, raw) * k_adc_b_demo_vref_mv) / k_adc_b_demo_full_scale);

        var line: [k_adc_b_demo_line_max]u8 = undefined;
        var pos: usize = 0;
        @memcpy(line[pos..][0..s_log_prefix.len], s_log_prefix);
        pos += s_log_prefix.len;
        pos += u16ToDec(line[pos..], raw);
        @memcpy(line[pos..][0..s_mv_sep.len], s_mv_sep);
        pos += s_mv_sep.len;
        pos += u16ToDec(line[pos..], mv);
        line[pos] = '\r';
        pos += 1;
        line[pos] = '\n';
        pos += 1;

        _ = ra8_board_uart_console_write(&line, pos);
        _ = ra8_board_uart_console_write(s_pass_msg.ptr, s_pass_msg.len);
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_adc_b_demo_period_ms);
    }
    panicHalt();
}
