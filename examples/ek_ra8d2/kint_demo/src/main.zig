//! Key-interrupt (KINT / IRQ pin) input demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const ra8_board_sw1: u8 = 0;
const ra8_board_sw_released: u8 = 0;
const ra8_board_sw_pressed: u8 = 1;
const ra8_icu_irqmd_falling: u8 = 0;
const ra8_icu_fclksel_pclkb_64: u8 = 3;
const kint_demo_baud: u32 = 115200;
const kint_demo_poll_ms: u32 = 20;
const kint_demo_debounce_ms: u32 = 50;
const kint_demo_irq_channel: u8 = 13;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;
const IcuIrqCfg = extern struct { sense: u8 = 0, filter_div: u8 = 0, filter_en: bool = false };

comptime {
    if (@sizeOf(IcuIrqCfg) != 3) @compileError("IcuIrqCfg size mismatch");
}

const ra8_icu_init = hal.direct.ra8_icu_init;
const log_msg = "kint: SW1 press\r\n";
const boot_msg = "kint_demo: boot\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = BringupCfg{};
    var out = BringupOut{};
    if (board.bringup.run(&cfg, &out) != ok) panicHalt();
    if (ra8_icu_init() != ok) panicHalt();
    if (board.console.init(kint_demo_baud) != ok) panicHalt();
}

fn armSwitchIrq() u16 {
    const err = board.switches.init(ra8_board_sw1);
    if (err != ok) return err;
    const cfg = IcuIrqCfg{ .sense = ra8_icu_irqmd_falling, .filter_div = ra8_icu_fclksel_pclkb_64, .filter_en = true };
    return hal.abi.ra8_icu_configure_irq_pin(kint_demo_irq_channel, &cfg);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (armSwitchIrq() != ok) panicHalt();
    _ = board.console.write(boot_msg);
    var prev: u8 = ra8_board_sw_released;
    while (true) {
        var now: u8 = ra8_board_sw_released;
        if (board.switches.read(ra8_board_sw1, &now) != ok) break;
        if (prev == ra8_board_sw_released and now == ra8_board_sw_pressed) {
            if (board.console.write(log_msg) != ok) break;
            core.time.delayMs(kint_demo_debounce_ms);
        }
        prev = now;
        core.time.delayMs(kint_demo_poll_ms);
    }
    panicHalt();
}
