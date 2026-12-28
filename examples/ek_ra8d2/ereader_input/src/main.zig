//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Headless on-silicon HIL gate for e-reader interaction / hit-test.
//! [Ring 7 / App] {World: NS}

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const ui = @import("fw_ui");

const k_ra8_ok: u16 = 0;
const k_iu_uart_baud: u32 = 115200;
const k_iu_dec_ten: usize = 10;

const k_iu_act_book0: u16 = 10;
const k_iu_act_book1: u16 = 11;
const k_iu_act_book2: u16 = 12;
const k_iu_act_book3: u16 = 13;
const k_iu_act_toolbar: u16 = 20;

const k_iu_screen_library: u16 = 1;
const k_iu_screen_reading: u16 = 2;

const k_iu_miss_gutter_x: i32 = 112;
const k_iu_miss_gutter_y: i32 = 70;
const k_iu_miss_off_x: i32 = 300;
const k_iu_miss_off_y: i32 = 400;
const k_iu_tap_half: i32 = 2;
const k_iu_miss_count: u32 = 2;

const k_iu_grid_col0_x: i32 = 8;
const k_iu_grid_col1_x: i32 = 116;
const k_iu_grid_row0_y: i32 = 40;
const k_iu_grid_row1_y: i32 = 110;
const k_iu_cell_w: i32 = 100;
const k_iu_cell_h: i32 = 60;
const k_iu_toolbar_y: i32 = 4;
const k_iu_toolbar_w: i32 = 60;
const k_iu_toolbar_h: i32 = 28;

const Ra8BoardBringupCfg = board.bringup.Cfg;

const Ra8BoardBringupOut = board.bringup.Rates;

const Ra8UiRect = ui.Rect;
const Ra8UiTarget = ui.Target;
const Ra8UiNav = ui.Nav;

const k_iu_targets = [_]Ra8UiTarget{
    .{ .rect = .{ .x = k_iu_grid_col0_x, .y = k_iu_grid_row0_y, .w = k_iu_cell_w, .h = k_iu_cell_h }, .action_id = k_iu_act_book0 },
    .{ .rect = .{ .x = k_iu_grid_col1_x, .y = k_iu_grid_row0_y, .w = k_iu_cell_w, .h = k_iu_cell_h }, .action_id = k_iu_act_book1 },
    .{ .rect = .{ .x = k_iu_grid_col0_x, .y = k_iu_grid_row1_y, .w = k_iu_cell_w, .h = k_iu_cell_h }, .action_id = k_iu_act_book2 },
    .{ .rect = .{ .x = k_iu_grid_col1_x, .y = k_iu_grid_row1_y, .w = k_iu_cell_w, .h = k_iu_cell_h }, .action_id = k_iu_act_book3 },
    .{ .rect = .{ .x = k_iu_grid_col0_x, .y = k_iu_toolbar_y, .w = k_iu_toolbar_w, .h = k_iu_toolbar_h }, .action_id = k_iu_act_toolbar },
};

const k_msg_boot = "ui-hil: boot\r\n";
const k_msg_fail = "ui-hil: FAIL init\r\n";
const k_msg_pre = "ui-hil: taps=";
const k_msg_hits = " hits=";
const k_msg_nav = " nav_ok=";
const k_msg_pass = " PASS\r\n";
const k_msg_failr = " FAIL\r\n";

fn iuPrint(msg: []const u8) void {
    _ = board.console.write(msg);
}

fn iuPanicHalt() noreturn {
    iuPrint(k_msg_fail);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn iuPrintUint(val_in: u32) void {
    var value = val_in;
    var buf: [k_iu_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < k_iu_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        iuPrint(buf[n - 1 - i .. n - i]);
    }
}

fn iuTap(px: i32, py: i32, want_hit: bool, want_act: u16, hits: *u32) bool {
    if (ui.hitTest(&k_iu_targets, px, py)) |action| {
        hits.* +%= 1;
        return want_hit and action == want_act;
    }
    return !want_hit;
}

fn iuNavCheck() bool {
    var nav = ui.Nav.init(k_iu_screen_library);
    if ((nav.top() catch return false) != k_iu_screen_library) return false;
    nav.push(k_iu_screen_reading) catch return false;
    if ((nav.top() catch return false) != k_iu_screen_reading) return false;
    if ((nav.pop() catch return false) != k_iu_screen_library) return false;
    if (nav.pop()) |_| return false else |_| {}
    return (nav.top() catch return false) == k_iu_screen_library;
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_iu_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) iuPanicHalt();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    iuPrint(k_msg_boot);

    var taps: u32 = 0;
    var hits: u32 = 0;
    var ok = true;

    for (k_iu_targets) |t| {
        const cx = t.rect.x + @divTrunc(t.rect.w, k_iu_tap_half);
        const cy = t.rect.y + @divTrunc(t.rect.h, k_iu_tap_half);
        ok = iuTap(cx, cy, true, t.action_id, &hits) and ok;
        taps += 1;
    }
    ok = iuTap(k_iu_miss_gutter_x, k_iu_miss_gutter_y, false, 0, &hits) and ok;
    taps += 1;
    ok = iuTap(k_iu_miss_off_x, k_iu_miss_off_y, false, 0, &hits) and ok;
    taps += 1;

    const nav_ok = iuNavCheck();
    ok = ok and nav_ok and hits == k_iu_targets.len and taps == k_iu_targets.len + k_iu_miss_count;

    iuPrint(k_msg_pre);
    iuPrintUint(taps);
    iuPrint(k_msg_hits);
    iuPrintUint(hits);
    iuPrint(k_msg_nav);
    iuPrintUint(if (nav_ok) 1 else 0);
    iuPrint(if (ok) k_msg_pass else k_msg_failr);

    while (true) {
        asm volatile ("wfi");
    }
}
