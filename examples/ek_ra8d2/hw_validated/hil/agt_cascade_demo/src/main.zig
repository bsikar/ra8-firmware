const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_led1: u8 = 0;
const k_ra8_agt_cascade_clk_pclkb: u8 = 0;
const k_ra8_agt_agtcr_tundf_msk: u8 = 0x20;

const k_agt_cas_baud: u32 = 115200;
const k_agt_cas_poll_ms: u32 = 10;
const k_agt_cas_reload32: u32 = 0x00017FFF;
const k_agt_cas_hi_channel: u8 = 1;

const s_hex = "0123456789ABCDEF";
const s_head = "agt_cas: tick=";
const s_tail = "\r\n";

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8AgtCascadeCfg = extern struct {
    reload32: u32,
    clock: u8,
    on_underflow: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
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
extern fn ra8_agt_start_cascade(cfg: *const Ra8AgtCascadeCfg) callconv(.c) u16;
extern fn ra8_agt_get_status(ch: u8, out_status: *u8) callconv(.c) u16;
extern fn ra8_agt_stop(ch: u8) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .console_baud = k_agt_cas_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn arm() u16 {
    const cfg: Ra8AgtCascadeCfg = .{
        .reload32 = k_agt_cas_reload32,
        .clock = k_ra8_agt_cascade_clk_pclkb,
    };
    return ra8_agt_start_cascade(&cfg);
}

fn emitTick(tick: u32) u16 {
    var digits: [8]u8 = undefined;
    var i: u32 = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        digits[i] = s_hex[(tick >> shift) & 0xF];
    }
    var err = ra8_board_uart_console_write(s_head.ptr, s_head.len);
    if (err != k_ra8_ok) return err;
    err = ra8_board_uart_console_write(&digits, digits.len);
    if (err != k_ra8_ok) return err;
    return ra8_board_uart_console_write(s_tail.ptr, s_tail.len);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (arm() != k_ra8_ok) panicHalt();

    var tick: u32 = 0;
    while (true) {
        var status: u8 = 0;
        if (ra8_agt_get_status(k_agt_cas_hi_channel, &status) != k_ra8_ok) break;
        if ((status & k_ra8_agt_agtcr_tundf_msk) != 0) {
            if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
            tick +%= 1;
            if (emitTick(tick) != k_ra8_ok) break;
            if (ra8_agt_stop(0) != k_ra8_ok) break;
            if (ra8_agt_stop(k_agt_cas_hi_channel) != k_ra8_ok) break;
            if (arm() != k_ra8_ok) break;
        }
        ra8_delay_ms(k_agt_cas_poll_ms);
    }
    panicHalt();
}
