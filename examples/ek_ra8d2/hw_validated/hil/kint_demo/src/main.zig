//! Key-interrupt (KINT / IRQ pin) input demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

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

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;
const IcuIrqCfg = extern struct { sense: u8 = 0, filter_div: u8 = 0, filter_en: bool = false };

comptime {
    if (@sizeOf(IcuIrqCfg) != 3) @compileError("IcuIrqCfg size mismatch");
}

extern fn ra8_icu_init() callconv(.c) u16;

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
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_icu_init() != k_ra8_ok) panicHalt();
    if (board.console.init(k_kint_demo_baud) != k_ra8_ok) panicHalt();
}

fn armSwitchIrq() u16 {
    const err = board.switches.init(k_ra8_board_sw1);
    if (err != k_ra8_ok) return err;
    const cfg = IcuIrqCfg{ .sense = k_ra8_icu_irqmd_falling, .filter_div = k_ra8_icu_fclksel_pclkb_64, .filter_en = true };
    return hal.abi.ra8_icu_configure_irq_pin(k_kint_demo_irq_channel, &cfg);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (armSwitchIrq() != k_ra8_ok) panicHalt();
    _ = board.console.write(s_boot_msg);
    var prev: u8 = k_ra8_board_sw_released;
    while (true) {
        var now: u8 = k_ra8_board_sw_released;
        if (board.switches.read(k_ra8_board_sw1, &now) != k_ra8_ok) break;
        if (prev == k_ra8_board_sw_released and now == k_ra8_board_sw_pressed) {
            if (board.console.write(s_log_msg) != k_ra8_ok) break;
            core.time.delayMs(k_kint_demo_debounce_ms);
        }
        prev = now;
        core.time.delayMs(k_kint_demo_poll_ms);
    }
    panicHalt();
}
