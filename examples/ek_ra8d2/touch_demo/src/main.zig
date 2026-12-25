const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u32 = core.err.ok;
const k_ra8_touch_irq_pin_unset: u8 = 32;

const k_td_uart_baud: u32 = 115200;
const k_td_max_points: u8 = 5;
const k_td_poll_max: u32 = 64;
const k_td_dec_ten: usize = 10;

const Ra8BoardBringupCfg = board.bringup.Cfg;
const Ra8BoardBringupOut = board.bringup.Rates;

const Ra8BoardTouchCfg = extern struct {
    max_points: u8,
    irq_pin: u8,
};

const Ra8TouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

const s_msg_boot = "touch-demo: boot\r\n";
const s_msg_fail = "touch: FAIL setup\r\n";
const s_msg_open = "touch: FAIL open\r\n";
const s_msg_pre = "touch: open=OK pts=";
const s_msg_x = " x=";
const s_msg_y = " y=";
const s_msg_eol = "\r\n";

fn tdPrint(msg: []const u8) void {
    _ = board.console.write(msg);
}

fn tdPanicHalt(msg: []const u8) noreturn {
    tdPrint(msg);
    while (true) {
        asm volatile ("wfi");
    }
}

fn tdPrintUint(val_in: u32) void {
    var value = val_in;
    var buf: [k_td_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < k_td_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        tdPrint(buf[n - 1 - i .. n - i]);
    }
}

fn tdPollPoints(out_x: *u16, out_y: *u16) u8 {
    var pts = std.mem.zeroes([k_td_max_points]Ra8TouchPoint);
    var seen: u8 = 0;
    out_x.* = 0;
    out_y.* = 0;
    var i: u32 = 0;
    while (i < k_td_poll_max and seen == 0) : (i += 1) {
        var got: u8 = 0;
        if (hal.abi.ra8_touch_read(&pts, k_td_max_points, &got) == k_ra8_ok and got >= 1) {
            out_x.* = pts[0].x;
            out_y.* = pts[0].y;
            seen = got;
        }
    }
    return seen;
}

fn tdSetupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_td_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) tdPanicHalt(s_msg_fail);
}

pub fn main() void {
    tdSetupOrHalt();
    hal.isr.enableGlobals();
    tdPrint(s_msg_boot);

    const cfg = Ra8BoardTouchCfg{
        .max_points = k_td_max_points,
        .irq_pin = k_ra8_touch_irq_pin_unset,
    };
    if (board.abi.ra8_board_touch_open(&cfg) != k_ra8_ok) tdPanicHalt(s_msg_open);

    var px: u16 = 0;
    var py: u16 = 0;
    const seen = tdPollPoints(&px, &py);
    tdPrint(s_msg_pre);
    tdPrintUint(seen);
    tdPrint(s_msg_x);
    tdPrintUint(px);
    tdPrint(s_msg_y);
    tdPrintUint(py);
    tdPrint(s_msg_eol);

    while (true) {
        asm volatile ("wfi");
    }
}
