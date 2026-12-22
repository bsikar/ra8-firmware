const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_cac_demo_baud: u32 = 115200;
const k_cac_demo_period_ms: u32 = 1000;
const k_cac_demo_main_hz: u32 = 24_000_000;
const k_cac_demo_loco_hz: u32 = 32768;
const k_cac_demo_ref_div: u32 = 32;
const k_cac_demo_tol_shift: u5 = 4;
const k_cac_demo_cacr1_main: u8 = 0x00;
const k_cac_demo_cacr2_loco: u8 = 0x09;

const k_ra8_cac_status_ferrf: u8 = 0x01;
const k_ra8_cac_status_ovff: u8 = 0x04;
const k_ra8_cac_base_addr: usize = 0x40202400;

const RCacRegs = extern struct {
    CACR0: u8,
    CACR1: u8,
    CACR2: u8,
    CAICR: u8,
    CASTR: u8,
    _r0: u8,
    CAULVR: u16,
    CALLVR: u16,
    CACNTBR: u16,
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

const s_ok_msg = "cac: meas=ok ferr=0 ovf=0 ok=Y\r\n";
const s_bad_msg = "cac: meas=TIMEOUT-or-err ok=N\r\n";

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
extern fn ra8_cac_init(upper_limit: u16, lower_limit: u16) callconv(.c) u16;
extern fn ra8_cac_measure(out_count: *u16) callconv(.c) u16;
extern fn ra8_cac_get_status(out_status: *u8) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_cac_count: u32 = 0;
pub export var g_cac_ok: u32 = 0;
pub export var g_cac_status: u32 = 0;
pub export var g_cac_heartbeat: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .console_baud = k_cac_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn configure() u16 {
    const expected: u32 = k_cac_demo_main_hz / (k_cac_demo_loco_hz / k_cac_demo_ref_div);
    const tol: u32 = expected >> k_cac_demo_tol_shift;
    const upper: u16 = @intCast(expected + tol);
    const lower: u16 = @intCast(expected - tol);

    const err = ra8_cac_init(upper, lower);
    if (err != k_ra8_ok) return err;

    const cac: *volatile RCacRegs = @ptrFromInt(k_ra8_cac_base_addr);
    cac.CACR1 = k_cac_demo_cacr1_main;
    cac.CACR2 = k_cac_demo_cacr2_loco;
    return k_ra8_ok;
}

fn sample(out_ok: *u8) u16 {
    var count: u16 = 0;
    const meas = ra8_cac_measure(&count);
    const meas_ok = meas == k_ra8_ok;

    var status: u8 = 0;
    const serr = ra8_cac_get_status(&status);
    if (serr != k_ra8_ok) return serr;

    const st_p: *volatile u32 = &g_cac_status;
    const cnt_p: *volatile u32 = &g_cac_count;
    st_p.* = status;
    if (meas_ok) cnt_p.* = count;

    const ferrf = (status & k_ra8_cac_status_ferrf) != 0;
    const ovff = (status & k_ra8_cac_status_ovff) != 0;
    out_ok.* = if (meas_ok and !ferrf and !ovff) 1 else 0;
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (configure() != k_ra8_ok) panicHalt();

    const ok_p: *volatile u32 = &g_cac_ok;
    const hb_p: *volatile u32 = &g_cac_heartbeat;
    while (true) {
        var ok: u8 = 0;
        const err = sample(&ok);
        const good: u32 = if (err == k_ra8_ok and ok != 0) 1 else 0;
        ok_p.* = good;
        if (good != 0) {
            _ = ra8_board_uart_console_write(s_ok_msg.ptr, s_ok_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(s_bad_msg.ptr, s_bad_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        hb_p.* += 1;
        ra8_delay_ms(k_cac_demo_period_ms);
    }
}
