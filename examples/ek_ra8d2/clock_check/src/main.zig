const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const if_api = @import("fw_if_api");

const k_fw_clock_module_core: u8 = 1;
const k_clock_check_half_period_ms: u32 = 500;

const ExpectedClock = struct {
    id: u8,
    expected_hz: u32,
};

const k_expected = [_]ExpectedClock{
    .{ .id = 0, .expected_hz = 1_000_000_000 },
    .{ .id = 1, .expected_hz = 250_000_000 },
    .{ .id = 2, .expected_hz = 250_000_000 },
    .{ .id = 3, .expected_hz = 125_000_000 },
    .{ .id = 4, .expected_hz = 62_500_000 },
    .{ .id = 5, .expected_hz = 125_000_000 },
    .{ .id = 6, .expected_hz = 250_000_000 },
    .{ .id = 7, .expected_hz = 250_000_000 },
    .{ .id = 8, .expected_hz = 125_000_000 },
    .{ .id = 9, .expected_hz = 250_000_000 },
};

// Native Zig module imports above replace all extern declarations.

pub export var g_clock_check_match: u32 = 0;
pub export var g_clock_check_mismatch: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn pinsInit() u16 {
    var err = board.leds.init(board.leds.led1);
    if (err != core.err.ok) return err;
    err = board.leds.init(board.leds.led2);
    if (err != core.err.ok) return err;
    return board.leds.init(board.leds.led3);
}

fn pinsToggleAll() u16 {
    var err = board.leds.toggle(board.leds.led1);
    if (err != core.err.ok) return err;
    err = board.leds.toggle(board.leds.led2);
    if (err != core.err.ok) return err;
    return board.leds.toggle(board.leds.led3);
}

fn verifyAll() bool {
    for (k_expected) |item| {
        var hz: u32 = 0;
        if (hal.abi.ra8_cgc_get_clock_hz(item.id, &hz) != core.err.ok) return false;
        if (hz != item.expected_hz) return false;
    }
    return true;
}

pub fn main() void {
    if (hal.abi.ra8_cgc_init() != core.err.ok) panicHalt();
    var cpuclk0_hz: u32 = 0;
    const clk_core: if_api.clock.Module = .{ .kind = k_fw_clock_module_core, .index = 0 };
    if (if_api.clock.rateFor(@ptrCast(board.clock.handle()), clk_core, &cpuclk0_hz) != core.err.ok) panicHalt();
    if (core.time.init(cpuclk0_hz) != core.err.ok) panicHalt();
    if (pinsInit() != core.err.ok) panicHalt();
    hal.isr.enableGlobals();

    const match_p: *volatile u32 = &g_clock_check_match;
    const mismatch_p: *volatile u32 = &g_clock_check_mismatch;
    while (true) {
        if (pinsToggleAll() != core.err.ok) {
            mismatch_p.* += 1;
            break;
        }
        if (verifyAll()) {
            match_p.* += 1;
        } else {
            mismatch_p.* += 1;
        }
        core.time.delayMs(k_clock_check_half_period_ms);
    }
    panicHalt();
}
