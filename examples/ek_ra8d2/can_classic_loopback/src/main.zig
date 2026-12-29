const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const hw_error: u16 = 0x204;
const no_data: u16 = 0x10A;
const ra8_ctms_self_test_1: u8 = 3;

const can_demo_period_ms: u32 = 1000;
const can_demo_bitrate: u32 = 250000;
const can_demo_id: u32 = 0x456;
const can_demo_channel: u8 = 0;
const can_demo_dlc: u8 = 8;

const Ra8CanfdFrame = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [64]u8 = @splat(0),
};

fn ra8_canfd_init(ch: u8) u16 {
    return hal.abi.ra8_canfd_init(ch);
}
const ra8_canfd_set_bitrate = hal.direct.ra8_canfd_set_bitrate;
const ra8_canfd_set_test_mode = hal.direct.ra8_canfd_set_test_mode;
const ra8_canfd_transmit = hal.direct.ra8_canfd_transmit;
const ra8_canfd_receive = hal.direct.ra8_canfd_receive;
pub export var g_can_match: u32 = 0;
pub export var g_can_mismatch: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt();
    if (ra8_canfd_init(can_demo_channel) != core.err.ok) panicHalt();
    if (ra8_canfd_set_bitrate(can_demo_channel, can_demo_bitrate, 0) != core.err.ok) panicHalt();
    if (ra8_canfd_set_test_mode(can_demo_channel, ra8_ctms_self_test_1) != core.err.ok) panicHalt();
}

fn oneRoundTrip(seq: u8) u16 {
    var tx: Ra8CanfdFrame = .{
        .id = can_demo_id,
        .dlc = can_demo_dlc,
        .is_extended = 0,
        .is_fd = 0,
        .is_brs = 0,
    };
    tx.data[0] = seq;
    tx.data[1] = 0xC1;
    tx.data[2] = 0xA5;
    tx.data[3] = 0x5C;
    tx.data[4] = 0x10;
    tx.data[5] = 0x20;
    tx.data[6] = 0x30;
    tx.data[7] = 0x40;

    if (ra8_canfd_transmit(can_demo_channel, &tx) != core.err.ok) return hw_error;
    var rx: Ra8CanfdFrame = .{};
    if (ra8_canfd_receive(can_demo_channel, &rx) != core.err.ok) return no_data;
    return core.err.ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const match_p: *volatile u32 = &g_can_match;
    const mismatch_p: *volatile u32 = &g_can_mismatch;
    var seq: u8 = 0;
    while (true) {
        if (oneRoundTrip(seq) == core.err.ok) {
            _ = board.leds.toggle(board.leds.led1);
            match_p.* += 1;
        } else {
            _ = board.leds.toggle(board.leds.led2);
            mismatch_p.* += 1;
        }
        seq +%= 1;
        core.time.delayMs(can_demo_period_ms);
    }
}
