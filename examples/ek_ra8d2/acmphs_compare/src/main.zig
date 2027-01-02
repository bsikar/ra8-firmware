const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_level_low: u8 = 0;
const ra8_level_high: u8 = 1;
const ra8_acmphs_edge_none: u8 = 0;
const acmphs_demo_period_ms: u32 = 1000;
const acmphs_demo_channel: u8 = 0;
const acmphs_demo_ivpsel: u8 = 0;
const acmphs_demo_ivrefsel: u8 = 0;

const AcmphsCfg = extern struct {
    ivpsel: u8,
    ivrefsel: u8,
    edge: u8,
    filter_en: bool,
    invert_out: bool,
};

fn ra8_acmphs_channel_init(ch: u8, cfg: *const AcmphsCfg) u16 {
    return hal.abi.ra8_acmphs_channel_init(ch, cfg);
}

pub export var g_acmphs_compare_tick: u32 = 0;
pub export var g_acmphs_compare_err: u32 = 0;
pub export var g_acmphs_compare_last_level: u32 = 0;

fn recordErr() void {
    const err_ptr: *volatile u32 = &g_acmphs_compare_err;
    err_ptr.* +%= 1;
}

fn panicHalt() noreturn {
    recordErr();
    while (true) {
        asm volatile ("wfi");
    }
}

fn setup() u16 {
    const bringup_cfg: board.bringup.Cfg = .{ .leds_mask = board.bringup.Leds.all };
    var bringup_out: board.bringup.Rates = .{};
    var err = board.bringup.run(&bringup_cfg, &bringup_out);
    if (err != core.err.ok) return err;
    err = hal.abi.ra8_acmphs_init();
    if (err != core.err.ok) return err;
    const cfg: AcmphsCfg = .{
        .ivpsel = acmphs_demo_ivpsel,
        .ivrefsel = acmphs_demo_ivrefsel,
        .edge = ra8_acmphs_edge_none,
        .filter_en = false,
        .invert_out = false,
    };
    return ra8_acmphs_channel_init(acmphs_demo_channel, &cfg);
}

fn oneIter() u16 {
    var lv: u8 = ra8_level_low;
    const err = hal.abi.ra8_acmphs_read_output(acmphs_demo_channel, &lv);
    if (err != core.err.ok) return err;
    if (lv > ra8_level_high) return core.err.invalid_state;
    const last_lv: *volatile u32 = &g_acmphs_compare_last_level;
    last_lv.* = lv;
    if (lv == ra8_level_high) {
        return board.leds.toggle(board.leds.led1);
    }
    return board.leds.toggle(board.leds.led2);
}

pub fn main() void {
    if (setup() != core.err.ok) panicHalt();
    hal.isr.enableGlobals();

    const tick: *volatile u32 = &g_acmphs_compare_tick;
    while (true) {
        if (oneIter() != core.err.ok) {
            _ = board.leds.on(board.leds.led3);
            break;
        }
        tick.* += 1;
        core.time.delayMs(acmphs_demo_period_ms);
    }
    panicHalt();
}
