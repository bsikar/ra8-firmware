const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_err_hw_error: u16 = 0x204;
const k_ra8_err_no_data: u16 = 0x10A;
const k_ra8_ctms_self_test_1: u8 = 3;

const k_can_demo_period_ms: u32 = 1000;
const k_can_demo_bitrate: u32 = 250000;
const k_can_demo_id: u32 = 0x456;
const k_can_demo_channel: u8 = 0;
const k_can_demo_dlc: u8 = 8;

const Ra8CanfdFrame = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [64]u8 = @splat(0),
};

extern fn ra8_canfd_init(ch: u8) callconv(.c) u16;
extern fn ra8_canfd_set_bitrate(ch: u8, nominal: u32, data: u32) callconv(.c) u16;
extern fn ra8_canfd_set_test_mode(ch: u8, mode: u8) callconv(.c) u16;
extern fn ra8_canfd_transmit(ch: u8, frame: *const Ra8CanfdFrame) callconv(.c) u16;
extern fn ra8_canfd_receive(ch: u8, frame: *Ra8CanfdFrame) callconv(.c) u16;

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
    if (ra8_canfd_init(k_can_demo_channel) != core.err.ok) panicHalt();
    if (ra8_canfd_set_bitrate(k_can_demo_channel, k_can_demo_bitrate, 0) != core.err.ok) panicHalt();
    if (ra8_canfd_set_test_mode(k_can_demo_channel, k_ra8_ctms_self_test_1) != core.err.ok) panicHalt();
}

fn oneRoundTrip(seq: u8) u16 {
    var tx: Ra8CanfdFrame = .{
        .id = k_can_demo_id,
        .dlc = k_can_demo_dlc,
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

    if (ra8_canfd_transmit(k_can_demo_channel, &tx) != core.err.ok) return k_ra8_err_hw_error;
    var rx: Ra8CanfdFrame = .{};
    if (ra8_canfd_receive(k_can_demo_channel, &rx) != core.err.ok) return k_ra8_err_no_data;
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
        core.time.delayMs(k_can_demo_period_ms);
    }
}
