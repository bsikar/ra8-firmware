const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_led3: u8 = 2;
const k_fw_clock_module_core: u8 = 1;
const k_clock_check_half_period_ms: u32 = 500;

const FwClockModule = extern struct {
    kind: u8,
    index: u8,
};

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

extern fn ra8_cgc_init() callconv(.c) u16;
extern fn ra8_board_clock() callconv(.c) *const anyopaque;
extern fn fw_clock_rate_for(profile: *const anyopaque, mod: FwClockModule, out_hz: *u32) callconv(.c) u16;
extern fn ra8_time_init(cpu_hz: u32) callconv(.c) u16;
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: *u32) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_clock_check_match: u32 = 0;
pub export var g_clock_check_mismatch: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn pinsInit() u16 {
    var err = ra8_board_led_init(k_ra8_board_led1);
    if (err != k_ra8_ok) return err;
    err = ra8_board_led_init(k_ra8_board_led2);
    if (err != k_ra8_ok) return err;
    return ra8_board_led_init(k_ra8_board_led3);
}

fn pinsToggleAll() u16 {
    var err = ra8_board_led_toggle(k_ra8_board_led1);
    if (err != k_ra8_ok) return err;
    err = ra8_board_led_toggle(k_ra8_board_led2);
    if (err != k_ra8_ok) return err;
    return ra8_board_led_toggle(k_ra8_board_led3);
}

fn verifyAll() bool {
    for (k_expected) |item| {
        var hz: u32 = 0;
        if (ra8_cgc_get_clock_hz(item.id, &hz) != k_ra8_ok) return false;
        if (hz != item.expected_hz) return false;
    }
    return true;
}

pub fn main() void {
    if (ra8_cgc_init() != k_ra8_ok) panicHalt();
    var cpuclk0_hz: u32 = 0;
    const clk_core: FwClockModule = .{ .kind = k_fw_clock_module_core, .index = 0 };
    if (fw_clock_rate_for(ra8_board_clock(), clk_core, &cpuclk0_hz) != k_ra8_ok) panicHalt();
    if (ra8_time_init(cpuclk0_hz) != k_ra8_ok) panicHalt();
    if (pinsInit() != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();

    const match_p: *volatile u32 = &g_clock_check_match;
    const mismatch_p: *volatile u32 = &g_clock_check_mismatch;
    while (true) {
        if (pinsToggleAll() != k_ra8_ok) {
            mismatch_p.* += 1;
            break;
        }
        if (verifyAll()) {
            match_p.* += 1;
        } else {
            mismatch_p.* += 1;
        }
        ra8_delay_ms(k_clock_check_half_period_ms);
    }
    panicHalt();
}
