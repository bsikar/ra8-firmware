const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 0x204;
const k_ra8_err_no_data: u16 = 0x10A;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_ctms_self_test_1: u8 = 3;

const k_canfd_filter_period_ms: u32 = 500;
const k_canfd_filter_bitrate: u32 = 500000;
const k_canfd_filter_id_exact: u32 = 0x100;
const k_canfd_filter_id_mask: u32 = 0x110;
const k_canfd_filter_mask_low4: u32 = 0x7F0;
const k_canfd_filter_mask_full: u32 = 0x7FF;
const k_canfd_filter_id_nomatch: u32 = 0x200;
const k_canfd_filter_rx_spin: u32 = 200000;
const k_canfd_filter_drain_max: u8 = 8;

const k_canfd_filter_channel: u8 = 0;
const k_canfd_filter_slot_a: u16 = 0;
const k_canfd_filter_slot_b: u16 = 1;
const k_canfd_filter_dlc: u8 = 8;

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
extern fn ra8_canfd_filter_set(slot: u16, id: u32, mask: u32, dlc: u8) callconv(.c) u16;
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

pub export var g_canfd_filter_match: u32 = 0;
pub export var g_canfd_filter_mismatch: u32 = 0;
pub export var g_canfd_filter_exact_match: u32 = 0;
pub export var g_canfd_filter_exact_mismatch: u32 = 0;
pub export var g_canfd_filter_mask_match: u32 = 0;
pub export var g_canfd_filter_mask_mismatch: u32 = 0;
pub export var g_canfd_filter_nomatch_match: u32 = 0;
pub export var g_canfd_filter_nomatch_mismatch: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn programSlots() u16 {
    const err = ra8_canfd_filter_set(
        k_canfd_filter_slot_a,
        k_canfd_filter_id_exact,
        k_canfd_filter_mask_full,
        k_canfd_filter_dlc,
    );
    if (err != k_ra8_ok) return err;
    return ra8_canfd_filter_set(
        k_canfd_filter_slot_b,
        k_canfd_filter_id_mask,
        k_canfd_filter_mask_low4,
        k_canfd_filter_dlc,
    );
}

fn setupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (ra8_canfd_init(k_canfd_filter_channel) != k_ra8_ok) panicHalt();
    if (ra8_canfd_set_bitrate(k_canfd_filter_channel, k_canfd_filter_bitrate, k_canfd_filter_bitrate) != k_ra8_ok) panicHalt();
    if (programSlots() != k_ra8_ok) panicHalt();
    if (ra8_canfd_set_test_mode(k_canfd_filter_channel, k_ra8_ctms_self_test_1) != k_ra8_ok) panicHalt();
}

fn oneRound(id: u32) u16 {
    var tx: Ra8CanfdFrame = .{
        .id = id,
        .dlc = k_canfd_filter_dlc,
        .is_extended = 0,
        .is_fd = 0,
        .is_brs = 0,
    };
    tx.data[0] = @truncate(id);
    tx.data[1] = @truncate(id >> 8);
    tx.data[2] = 0xA5;
    tx.data[3] = 0x5A;
    tx.data[4] = 0xDE;
    tx.data[5] = 0xAD;
    tx.data[6] = 0xBE;
    tx.data[7] = 0xEF;

    if (ra8_canfd_transmit(k_canfd_filter_channel, &tx) != k_ra8_ok) return k_ra8_err_hw_error;
    var rx: Ra8CanfdFrame = .{};
    var i: u32 = 0;
    while (i < k_canfd_filter_rx_spin) : (i += 1) {
        if (ra8_canfd_receive(k_canfd_filter_channel, &rx) == k_ra8_ok) return k_ra8_ok;
    }
    return k_ra8_err_no_data;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    const match_p: *volatile u32 = &g_canfd_filter_match;
    const mismatch_p: *volatile u32 = &g_canfd_filter_mismatch;
    const em_p: *volatile u32 = &g_canfd_filter_exact_match;
    const emm_p: *volatile u32 = &g_canfd_filter_exact_mismatch;
    const mm_p: *volatile u32 = &g_canfd_filter_mask_match;
    const mmm_p: *volatile u32 = &g_canfd_filter_mask_mismatch;
    const nm_p: *volatile u32 = &g_canfd_filter_nomatch_match;
    const nmm_p: *volatile u32 = &g_canfd_filter_nomatch_mismatch;

    while (true) {
        var scratch: Ra8CanfdFrame = .{};
        var i: u8 = 0;
        while (i < k_canfd_filter_drain_max) : (i += 1) {
            if (ra8_canfd_receive(k_canfd_filter_channel, &scratch) != k_ra8_ok) break;
        }
        if (oneRound(k_canfd_filter_id_exact) == k_ra8_ok) {
            _ = ra8_board_led_toggle(k_ra8_board_led1);
            em_p.* += 1;
            match_p.* += 1;
        } else {
            emm_p.* += 1;
            mismatch_p.* += 1;
        }
        if (oneRound(k_canfd_filter_id_mask) == k_ra8_ok) {
            _ = ra8_board_led_toggle(k_ra8_board_led1);
            mm_p.* += 1;
            match_p.* += 1;
        } else {
            mmm_p.* += 1;
            mismatch_p.* += 1;
        }
        if (oneRound(k_canfd_filter_id_nomatch) == k_ra8_ok) {
            _ = ra8_board_led_toggle(k_ra8_board_led2);
            nmm_p.* += 1;
            mismatch_p.* += 1;
        } else {
            nm_p.* += 1;
            match_p.* += 1;
        }
        ra8_delay_ms(k_canfd_filter_period_ms);
    }
}
