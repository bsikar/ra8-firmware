const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 0x204;
const k_ra8_err_no_data: u16 = 0x10A;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_ctms_self_test_1: u8 = 3;
const k_ra8_canfd0_base_addr: usize = 0x40380000;

const k_canfd_demo_period_ms: u32 = 1000;
const k_canfd_demo_bitrate: u32 = 500000;
const k_canfd_demo_id: u32 = 0x123;
const k_canfd_demo_rx_spin: u32 = 200000;
const k_canfd_demo_channel: u8 = 0;
const k_canfd_demo_dlc: u8 = 8;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8CanfdFrame = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [64]u8 = @splat(0),
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_canfd_init(ch: u8) callconv(.c) u16;
extern fn ra8_canfd_set_bitrate(ch: u8, nominal: u32, data: u32) callconv(.c) u16;
extern fn ra8_canfd_set_test_mode(ch: u8, mode: u8) callconv(.c) u16;
extern fn ra8_canfd_transmit(ch: u8, frame: *const Ra8CanfdFrame) callconv(.c) u16;
extern fn ra8_canfd_receive(ch: u8, frame: *Ra8CanfdFrame) callconv(.c) u16;
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_canfd_match: u32 = 0;
pub export var g_canfd_mismatch: u32 = 0;
pub export var g_canfd_init_step: u32 = 0;
pub export var g_canfd_ncfg_after_setbitrate: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (ra8_canfd_init(k_canfd_demo_channel) != k_ra8_ok) panicHalt();

    const step_p: *volatile u32 = &g_canfd_init_step;
    step_p.* = 1;
    if (ra8_canfd_set_bitrate(k_canfd_demo_channel, k_canfd_demo_bitrate, k_canfd_demo_bitrate) != k_ra8_ok) panicHalt();
    step_p.* = 2;

    const ncfg_reg: *const volatile u32 = @ptrFromInt(k_ra8_canfd0_base_addr);
    const ncfg_p: *volatile u32 = &g_canfd_ncfg_after_setbitrate;
    ncfg_p.* = ncfg_reg.*;

    if (ra8_canfd_set_test_mode(k_canfd_demo_channel, k_ra8_ctms_self_test_1) != k_ra8_ok) panicHalt();
    step_p.* = 3;
}

fn oneRoundTrip(seq: u8) u16 {
    var tx: Ra8CanfdFrame = .{
        .id = k_canfd_demo_id,
        .dlc = k_canfd_demo_dlc,
        .is_extended = 0,
        .is_fd = 0,
        .is_brs = 0,
    };
    tx.data[0] = seq;
    tx.data[1] = 0xA5;
    tx.data[2] = 0x5A;
    tx.data[3] = 0xFF;
    tx.data[4] = 0x00;
    tx.data[5] = 0xDE;
    tx.data[6] = 0xAD;
    tx.data[7] = 0xBE;

    if (ra8_canfd_transmit(k_canfd_demo_channel, &tx) != k_ra8_ok) return k_ra8_err_hw_error;
    var rx: Ra8CanfdFrame = .{};
    var i: u32 = 0;
    while (i < k_canfd_demo_rx_spin) : (i += 1) {
        if (ra8_canfd_receive(k_canfd_demo_channel, &rx) == k_ra8_ok) return k_ra8_ok;
    }
    return k_ra8_err_no_data;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    const match_p: *volatile u32 = &g_canfd_match;
    const mismatch_p: *volatile u32 = &g_canfd_mismatch;
    var seq: u8 = 0;
    while (true) {
        if (oneRoundTrip(seq) == k_ra8_ok) {
            _ = ra8_board_led_toggle(k_ra8_board_led1);
            match_p.* += 1;
        } else {
            _ = ra8_board_led_toggle(k_ra8_board_led2);
            mismatch_p.* += 1;
        }
        seq +%= 1;
        ra8_delay_ms(k_canfd_demo_period_ms);
    }
}
