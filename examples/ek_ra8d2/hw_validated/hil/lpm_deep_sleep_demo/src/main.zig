//! Deep-Sleep mode (LPMD=0, SCR.SLEEPDEEP=1) one-shot entry demo.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;
const k_ra8_sleep_mode_deep_sleep: u8 = 2;
const k_lpm_deep_park_blink_ms: u32 = 500;
const k_lpm_deep_baud: u32 = 115200;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const LpmConfig = extern struct { io_port_keep: bool = false, opa_bus_keep: bool = false, sscr_fast_return: bool = false, dcdc_softstart: u8 = 0, sscr_low_power: u8 = 0 };

comptime {
    if (@sizeOf(LpmConfig) != 5) @compileError("LpmConfig size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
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
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_lpm_prcr_unlock() callconv(.c) u16;
extern fn ra8_lpm_prcr_relock() callconv(.c) u16;
extern fn ra8_lpm_init(cfg: *const LpmConfig) callconv(.c) u16;
extern fn ra8_lpm_enter_sleep(mode: u8) callconv(.c) u16;

const s_msg_boot = "lpm_deep: boot\r\n";
const s_msg_woke = "lpm_deep: woke\r\n";

export var g_lpm_deep_pre_count: u32 = 0;
export var g_lpm_deep_wake_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = k_lpm_deep_baud, .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    const lpm_cfg = LpmConfig{ .io_port_keep = false, .opa_bus_keep = true, .sscr_fast_return = false, .dcdc_softstart = k_ra8_lpm_dcssmode_128us, .sscr_low_power = k_ra8_lpm_ss2lp_default };
    if (ra8_lpm_prcr_unlock() != k_ra8_ok) panicHalt();
    const lpm_err = ra8_lpm_init(&lpm_cfg);
    if (ra8_lpm_prcr_relock() != k_ra8_ok) panicHalt();
    if (lpm_err != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    _ = ra8_board_uart_console_write(s_msg_boot.ptr, s_msg_boot.len);
    const pre: *volatile u32 = &g_lpm_deep_pre_count;
    pre.* += 1;
    if (ra8_lpm_prcr_unlock() != k_ra8_ok) panicHalt();
    const sleep_err = ra8_lpm_enter_sleep(k_ra8_sleep_mode_deep_sleep);
    if (ra8_lpm_prcr_relock() != k_ra8_ok) panicHalt();
    if (sleep_err != k_ra8_ok) panicHalt();
    const wake: *volatile u32 = &g_lpm_deep_wake_count;
    wake.* += 1;
    _ = ra8_board_uart_console_write(s_msg_woke.ptr, s_msg_woke.len);
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        ra8_delay_ms(k_lpm_deep_park_blink_ms);
    }
}
