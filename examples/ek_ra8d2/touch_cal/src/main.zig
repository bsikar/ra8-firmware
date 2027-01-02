const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");
const display_pal = @import("ra8_display_pal");
const touch_cal = @import("fw_touch_cal");

const hw_error: u32 = 0x204;
const ra8_touch_irq_pin_unset: u8 = 32;
const ra8_board_fb_align_bytes: usize = 64;
const display_pixfmt_rgb565: u8 = 0;
const display_refresh_fast_val: u8 = 0;
const ra8_touch_cal_n_targets: usize = 5;

const tc_fb_w: u16 = 512;
const tc_fb_h: u16 = 512;
const tc_inset_px: u16 = 40;
const tc_cross_half: i32 = 12;
const tc_verify_tol: i32 = 2;
const tc_color_bg: u16 = 0x0000;
const tc_color_target: u16 = 0xFFFF;
const tc_color_corrected: u16 = 0x07E0;
const tc_uart_baud: u32 = 115200;
const tc_max_points: u8 = 5;
const tc_poll_max: u32 = 20000;
const tc_dec_ten: usize = 10;
const tc_blob_cap: usize = 36;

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

const Ra8TouchCalPoint = touch_cal.Point;
const Ra8TouchCalMatrix = touch_cal.Matrix;
const Ra8TouchCalRunCfg = touch_cal.RunConfig;

const TcCapture = struct {
    disp: ?*display_pal.Handle = null,
    targets: [ra8_touch_cal_n_targets]Ra8TouchCalPoint = @splat(Ra8TouchCalPoint{}),
    raws: [ra8_touch_cal_n_targets]Ra8TouchCalPoint = @splat(Ra8TouchCalPoint{}),
    n_drawn: u8 = 0,
    n_read: u8 = 0,
};

const display_backend_lcd_ra8_glcdc_val = display_pal.backend_lcd_ra8_glcdc;
const Ra8GlcdcTiming = extern struct {
    h_active: u16,
    h_front: u16,
    h_back: u16,
    h_sync: u16,
    v_active: u16,
    v_front: u16,
    v_back: u16,
    v_sync: u16,
};
const ra8_panel_ek_ra8d2_timing: Ra8GlcdcTiming = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

var framebuffer_val: [@as(usize, tc_fb_w) * @as(usize, tc_fb_h)]u16 align(ra8_board_fb_align_bytes) = @splat(0);
var capture = TcCapture{};

const tc_msg_boot = "touchcal: boot\r\n";
const tc_msg_fail_in = "touchcal: FAIL init\r\n";
const tc_msg_fail_gl = "touchcal: FAIL glcdc\r\n";
const tc_msg_fail_op = "touchcal: FAIL open\r\n";
const tc_msg_tgt = "touchcal: target ";
const tc_msg_cal_ok = "touchcal: cal=OK verify=";
const tc_msg_ok = "OK";
const tc_msg_bad = "FAIL";
const tc_msg_maxerr = " maxerr=";
const tc_msg_skip = "touchcal: cal=SKIP got=";
const tc_msg_ready = "touchcal: ready dim=512x512\r\n";
const tc_msg_comma = ",";
const tc_msg_eol = "\r\n";

fn tcPrint(msg: []const u8) void {
    _ = board.console.write(msg);
}

fn tcPanicHalt(msg: []const u8) noreturn {
    tcPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn tcPrintUint(val_in: u32) void {
    var value = val_in;
    var buf: [tc_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < tc_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        tcPrint(buf[n - 1 - i .. n - i]);
    }
}

fn tcPutPx(x: i32, y: i32, color: u16) void {
    if (x >= 0 and x < tc_fb_w and y >= 0 and y < tc_fb_h) {
        framebuffer_val[@as(usize, @intCast(y)) * tc_fb_w + @as(usize, @intCast(x))] = color;
    }
}

fn tcDrawCross(cx: i32, cy: i32, color: u16) void {
    var d: i32 = -tc_cross_half;
    while (d <= tc_cross_half) : (d += 1) {
        tcPutPx(cx + d, cy, color);
        tcPutPx(cx, cy + d, color);
    }
}

fn tcSetupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = tc_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) tcPanicHalt(tc_msg_fail_in);
}

fn tcGlcdcBringup(out_disp: *?*display_pal.Handle) bool {
    framebuffer_val = @splat(tc_color_bg);
    const cfg = display_pal.Config{
        .iface = &display_backend_lcd_ra8_glcdc_val,
        .framebuffer = &framebuffer_val,
        .framebuffer_bytes = framebuffer_val.len * @sizeOf(u16),
        .width_px = tc_fb_w,
        .height_px = tc_fb_h,
        .pixfmt = display_pixfmt_rgb565,
        .panel_timing = &ra8_panel_ek_ra8d2_timing,
    };
    var d_opt: ?*display_pal.Handle = null;
    display_pal.lcd.setBoardHooks(display_pal.lcd.LcdBoardHooks.fromStateless(
        board.abi.ra8_board_lcd_panel_power_on,
        board.abi.ra8_board_glcdc_init,
    ));
    if (display_pal.abi.display_init(&cfg, &d_opt) != core.err.ok) return false;
    const d = d_opt orelse return false;
    var fb = display_pal.Fb{};
    if (display_pal.abi.display_get_framebuffer(d, &fb) != core.err.ok) return false;
    if (fb.pixels != @as(?*anyopaque, &framebuffer_val)) return false;
    out_disp.* = d;
    return true;
}

fn tcTouchBringup() bool {
    const cfg = Ra8BoardTouchCfg{
        .max_points = tc_max_points,
        .irq_pin = ra8_touch_irq_pin_unset,
    };
    return board.abi.ra8_board_touch_open(&cfg) == core.err.ok;
}

fn tcDrawTarget(ctx_opt: ?*anyopaque, target: Ra8TouchCalPoint) u16 {
    const ctx_ptr = ctx_opt orelse return @intCast(core.err.invalid_arg);
    const cap: *TcCapture = @ptrCast(@alignCast(ctx_ptr));
    if (cap.n_drawn >= ra8_touch_cal_n_targets) return @intCast(core.err.invalid_arg);
    cap.targets[cap.n_drawn] = target;
    cap.n_drawn += 1;
    tcDrawCross(target.x, target.y, tc_color_target);
    if (cap.disp) |d| {
        _ = display_pal.abi.display_flush(d, display_pal.abi.display_full_rect(d), display_refresh_fast_val);
    }
    tcPrint(tc_msg_tgt);
    tcPrintUint(@bitCast(target.x));
    tcPrint(tc_msg_comma);
    tcPrintUint(@bitCast(target.y));
    tcPrint(tc_msg_eol);
    return @intCast(core.err.ok);
}

fn tcReadRaw(ctx_opt: ?*anyopaque, out_raw: *Ra8TouchCalPoint) u16 {
    const ctx_ptr = ctx_opt orelse return @intCast(core.err.invalid_arg);
    const cap: *TcCapture = @ptrCast(@alignCast(ctx_ptr));
    if (cap.n_read >= ra8_touch_cal_n_targets) return @intCast(core.err.invalid_arg);
    var pts: [tc_max_points]Ra8TouchPoint = @splat(.{});
    var i: u32 = 0;
    while (i < tc_poll_max) : (i += 1) {
        var got: u8 = 0;
        const rc = ext_ic.abi.ra8_touch_read(&pts, tc_max_points, &got);
        if (rc == core.err.ok and got >= 1) {
            out_raw.x = pts[0].x;
            out_raw.y = pts[0].y;
            cap.raws[cap.n_read] = out_raw.*;
            cap.n_read += 1;
            return @intCast(core.err.ok);
        }
    }
    return @intCast(hw_error);
}

fn tcAxisErr(a: i32, b: i32) i32 {
    const d = a - b;
    return if (d < 0) -d else d;
}

fn tcBlobRoundtrip(m: *const Ra8TouchCalMatrix) bool {
    var blob0: [tc_blob_cap]u8 = @splat(0);
    var blob1: [tc_blob_cap]u8 = @splat(0);
    var back = Ra8TouchCalMatrix{};
    if (touch_cal.save(m, &blob0, blob0.len) != core.err.ok) return false;
    if (touch_cal.load(&blob0, blob0.len, &back) != core.err.ok) return false;
    if (touch_cal.save(&back, &blob1, blob1.len) != core.err.ok) return false;
    return std.mem.eql(u8, &blob0, &blob1);
}

fn tcApplyAndMeasure(m: *const Ra8TouchCalMatrix, cap: *TcCapture, out_max: *i32) u32 {
    var worst: i32 = 0;
    for (0..cap.n_read) |i| {
        var screen = Ra8TouchCalPoint{};
        const rc = touch_cal.apply(cap.raws[i], m, tc_fb_w, tc_fb_h, &screen);
        if (rc != core.err.ok) return rc;
        const ex = tcAxisErr(screen.x, cap.targets[i].x);
        const ey = tcAxisErr(screen.y, cap.targets[i].y);
        worst = @max(worst, @max(ex, ey));
        tcDrawCross(screen.x, screen.y, tc_color_corrected);
    }
    if (cap.disp) |d| {
        _ = display_pal.abi.display_flush(d, display_pal.abi.display_full_rect(d), display_refresh_fast_val);
    }
    out_max.* = worst;
    return core.err.ok;
}

fn tcRunCalibration(disp: ?*display_pal.Handle, out_matrix: *Ra8TouchCalMatrix) u32 {
    capture = .{ .disp = disp };
    const cfg = Ra8TouchCalRunCfg{
        .screen_width = tc_fb_w,
        .screen_height = tc_fb_h,
        .inset_px = tc_inset_px,
        .draw_target = tcDrawTarget,
        .draw_ctx = &capture,
        .read_raw = tcReadRaw,
        .read_ctx = &capture,
    };
    return touch_cal.run(&cfg, out_matrix);
}

fn tcReportOk(maxerr: i32, verify_ok: bool) void {
    tcPrint(tc_msg_cal_ok);
    tcPrint(if (verify_ok) tc_msg_ok else tc_msg_bad);
    tcPrint(tc_msg_maxerr);
    tcPrintUint(@bitCast(maxerr));
    tcPrint(tc_msg_eol);
}

fn tcCalibrateAndReport(disp: ?*display_pal.Handle) void {
    var matrix = Ra8TouchCalMatrix{};
    const run_rc = tcRunCalibration(disp, &matrix);
    if (run_rc != core.err.ok) {
        tcPrint(tc_msg_skip);
        tcPrintUint(capture.n_read);
        tcPrint(tc_msg_eol);
        return;
    }
    var maxerr: i32 = 0;
    if (tcApplyAndMeasure(&matrix, &capture, &maxerr) != core.err.ok) {
        tcReportOk(maxerr, false);
        return;
    }
    const blob_ok = tcBlobRoundtrip(&matrix);
    const verify_ok = (run_rc == core.err.ok) and (maxerr <= tc_verify_tol) and blob_ok;
    tcReportOk(maxerr, verify_ok);
}

pub fn main() void {
    tcSetupOrHalt();
    hal.isr.enableGlobals();
    tcPrint(tc_msg_boot);

    var disp: ?*display_pal.Handle = null;
    if (!tcGlcdcBringup(&disp)) tcPanicHalt(tc_msg_fail_gl);
    if (!tcTouchBringup()) tcPanicHalt(tc_msg_fail_op);

    tcCalibrateAndReport(disp);
    tcPrint(tc_msg_ready);

    while (true) {
        asm volatile ("wfi");
    }
}
