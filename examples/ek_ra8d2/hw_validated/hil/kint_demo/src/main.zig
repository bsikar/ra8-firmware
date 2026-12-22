//! Key-interrupt (KINT / IRQ pin) input demo for EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_sw1: u8 = 0;
const k_ra8_board_sw_released: u8 = 0;
const k_ra8_board_sw_pressed: u8 = 1;
const k_ra8_icu_irqmd_falling: u8 = 0;
const k_ra8_icu_fclksel_pclkb_64: u8 = 3;
const k_kint_demo_baud: u32 = 115200;
const k_kint_demo_poll_ms: u32 = 20;
const k_kint_demo_debounce_ms: u32 = 50;
const k_kint_demo_irq_channel: u8 = 13;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const IcuIrqCfg = extern struct { sense: u8 = 0, filter_div: u8 = 0, filter_en: bool = false };

comptime {
    if (@sizeOf(IcuIrqCfg) != 3) @compileError("IcuIrqCfg size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_icu_init() callconv(.c) u16;
inline fn ra8_board_uart_console_init(baud: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_sw_init(sw: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_sw_init(sw: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_sw_init(sw));
}
inline fn ra8_board_sw_read(sw: u8, out_state: *u8) u16 {
    const Abi = struct {
        extern fn ra8_board_sw_read(sw: u8, out_state: *u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_sw_read(sw, out_state));
}
extern fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: *const IcuIrqCfg) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

const s_log_msg = "kint: SW1 press\r\n";
const s_boot_msg = "kint_demo: boot\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = BringupCfg{};
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_icu_init() != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_kint_demo_baud) != k_ra8_ok) panicHalt();
}

fn armSwitchIrq() u16 {
    const err = ra8_board_sw_init(k_ra8_board_sw1);
    if (err != k_ra8_ok) return err;
    const cfg = IcuIrqCfg{ .sense = k_ra8_icu_irqmd_falling, .filter_div = k_ra8_icu_fclksel_pclkb_64, .filter_en = true };
    return ra8_icu_configure_irq_pin(k_kint_demo_irq_channel, &cfg);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (armSwitchIrq() != k_ra8_ok) panicHalt();
    _ = ra8_board_uart_console_write(s_boot_msg.ptr, s_boot_msg.len);
    var prev: u8 = k_ra8_board_sw_released;
    while (true) {
        var now: u8 = k_ra8_board_sw_released;
        if (ra8_board_sw_read(k_ra8_board_sw1, &now) != k_ra8_ok) break;
        if (prev == k_ra8_board_sw_released and now == k_ra8_board_sw_pressed) {
            if (ra8_board_uart_console_write(s_log_msg.ptr, s_log_msg.len) != k_ra8_ok) break;
            ra8_delay_ms(k_kint_demo_debounce_ms);
        }
        prev = now;
        ra8_delay_ms(k_kint_demo_poll_ms);
    }
    panicHalt();
}
