const std = @import("std");

const k_ra8_ok: u32 = 0;
const k_ra8_err_invalid_arg: u32 = 0x103;
const k_ra8_err_hw_error: u32 = 0x204;
const k_ra8_touch_irq_pin_unset: u8 = 32;
const k_ra8_board_fb_align_bytes: usize = 64;
const k_display_pixfmt_rgb565: u8 = 0;
const k_display_refresh_fast: u8 = 0;
const k_ra8_touch_cal_n_targets: usize = 5;

const k_tc_fb_w: u16 = 512;
const k_tc_fb_h: u16 = 512;
const k_tc_inset_px: u16 = 40;
const k_tc_cross_half: i32 = 12;
const k_tc_verify_tol: i32 = 2;
const k_tc_color_bg: u16 = 0x0000;
const k_tc_color_target: u16 = 0xFFFF;
const k_tc_color_corrected: u16 = 0x07E0;
const k_tc_uart_baud: u32 = 115200;
const k_tc_max_points: u8 = 5;
const k_tc_poll_max: u32 = 20000;
const k_tc_dec_ten: usize = 10;
const k_tc_blob_cap: usize = 36;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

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

const Ra8TouchCalPoint = extern struct {
    x: i32 = 0,
    y: i32 = 0,
};

const Ra8TouchCalMatrix = extern struct {
    bytes: [24]u8 = @splat(0),
    _align: [0]u32 = .{},
};

const DisplayRect = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: u8 = 0,
};

const DisplayCfg = extern struct {
    iface: *const anyopaque,
    framebuffer: *anyopaque,
    framebuffer_bytes: u32,
    width_px: u16,
    height_px: u16,
    pixfmt: u8,
    panel_timing: ?*const anyopaque,
};

const DrawTargetFn = *const fn (?*anyopaque, Ra8TouchCalPoint) callconv(.c) u16;
const ReadRawFn = *const fn (?*anyopaque, *Ra8TouchCalPoint) callconv(.c) u16;

const Ra8TouchCalRunCfg = extern struct {
    screen_width: u16,
    screen_height: u16,
    inset_px: u16,
    draw_target: DrawTargetFn,
    draw_ctx: ?*anyopaque,
    read_raw: ReadRawFn,
    read_ctx: ?*anyopaque,
};

const TcCapture = struct {
    disp: ?*anyopaque = null,
    targets: [k_ra8_touch_cal_n_targets]Ra8TouchCalPoint = @splat(Ra8TouchCalPoint{}),
    raws: [k_ra8_touch_cal_n_targets]Ra8TouchCalPoint = @splat(Ra8TouchCalPoint{}),
    n_drawn: u8 = 0,
    n_read: u8 = 0,
};

extern const k_display_backend_lcd_ra8_glcdc: anyopaque;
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
const s_ra8_panel_ek_ra8d2_timing: Ra8GlcdcTiming = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_board_touch_open(cfg: *const Ra8BoardTouchCfg) callconv(.c) u32;
inline fn ra8_touch_read(pts: [*]Ra8TouchPoint, max_pts: u8, out_count: *u8) u32 {
    const Abi = struct {
        extern fn ra8_touch_read(pts: [*]Ra8TouchPoint, max_pts: u8, out_count: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_touch_read(pts, max_pts, out_count));
}
inline fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.display_init(cfg, out_handle));
}
inline fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) u32 {
    const Abi = struct {
        extern fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) callconv(.c) u16;
    };
    return @intCast(Abi.display_get_framebuffer(d, out));
}
extern fn display_full_rect(d: *const anyopaque) callconv(.c) DisplayRect;
inline fn display_flush(d: *anyopaque, rect: DisplayRect, hint: u8) u32 {
    const Abi = struct {
        extern fn display_flush(d: *anyopaque, rect: DisplayRect, hint: u8) callconv(.c) u16;
    };
    return @intCast(Abi.display_flush(d, rect, hint));
}
extern fn fw_touch_cal_run(cfg: *const Ra8TouchCalRunCfg, out_matrix: *Ra8TouchCalMatrix) callconv(.c) u32;
extern fn fw_touch_cal_apply(raw: Ra8TouchCalPoint, m: *const Ra8TouchCalMatrix, w: u16, h: u16, out: *Ra8TouchCalPoint) callconv(.c) u32;
extern fn fw_touch_cal_save(m: *const Ra8TouchCalMatrix, buf: [*]u8, len: usize) callconv(.c) u32;
extern fn fw_touch_cal_load(buf: [*]const u8, len: usize, out_m: *Ra8TouchCalMatrix) callconv(.c) u32;

var s_framebuffer: [@as(usize, k_tc_fb_w) * @as(usize, k_tc_fb_h)]u16 align(k_ra8_board_fb_align_bytes) = @splat(0);
var s_capture = TcCapture{};

const s_tc_msg_boot = "touchcal: boot\r\n";
const s_tc_msg_fail_in = "touchcal: FAIL init\r\n";
const s_tc_msg_fail_gl = "touchcal: FAIL glcdc\r\n";
const s_tc_msg_fail_op = "touchcal: FAIL open\r\n";
const s_tc_msg_tgt = "touchcal: target ";
const s_tc_msg_cal_ok = "touchcal: cal=OK verify=";
const s_tc_msg_ok = "OK";
const s_tc_msg_bad = "FAIL";
const s_tc_msg_maxerr = " maxerr=";
const s_tc_msg_skip = "touchcal: cal=SKIP got=";
const s_tc_msg_ready = "touchcal: ready dim=512x512\r\n";
const s_tc_msg_comma = ",";
const s_tc_msg_eol = "\r\n";

fn tcPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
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
    var buf: [k_tc_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < k_tc_dec_ten) {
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
    if (x >= 0 and x < k_tc_fb_w and y >= 0 and y < k_tc_fb_h) {
        s_framebuffer[@as(usize, @intCast(y)) * k_tc_fb_w + @as(usize, @intCast(x))] = color;
    }
}

fn tcDrawCross(cx: i32, cy: i32, color: u16) void {
    var d: i32 = -k_tc_cross_half;
    while (d <= k_tc_cross_half) : (d += 1) {
        tcPutPx(cx + d, cy, color);
        tcPutPx(cx, cy + d, color);
    }
}

fn tcSetupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_tc_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) tcPanicHalt(s_tc_msg_fail_in);
}

fn tcGlcdcBringup(out_disp: *?*anyopaque) bool {
    s_framebuffer = @splat(k_tc_color_bg);
    const cfg = DisplayCfg{
        .iface = &k_display_backend_lcd_ra8_glcdc,
        .framebuffer = &s_framebuffer,
        .framebuffer_bytes = s_framebuffer.len * @sizeOf(u16),
        .width_px = k_tc_fb_w,
        .height_px = k_tc_fb_h,
        .pixfmt = k_display_pixfmt_rgb565,
        .panel_timing = &s_ra8_panel_ek_ra8d2_timing,
    };
    var d_opt: ?*anyopaque = null;
    if (display_init(&cfg, &d_opt) != k_ra8_ok) return false;
    const d = d_opt orelse return false;
    var fb = DisplayFb{};
    if (display_get_framebuffer(d, &fb) != k_ra8_ok) return false;
    if (fb.pixels != @as(?*anyopaque, &s_framebuffer)) return false;
    out_disp.* = d;
    return true;
}

fn tcTouchBringup() bool {
    const cfg = Ra8BoardTouchCfg{
        .max_points = k_tc_max_points,
        .irq_pin = k_ra8_touch_irq_pin_unset,
    };
    return ra8_board_touch_open(&cfg) == k_ra8_ok;
}

fn tcDrawTarget(ctx_opt: ?*anyopaque, target: Ra8TouchCalPoint) callconv(.c) u16 {
    const ctx_ptr = ctx_opt orelse return @intCast(k_ra8_err_invalid_arg);
    const cap: *TcCapture = @ptrCast(@alignCast(ctx_ptr));
    if (cap.n_drawn >= k_ra8_touch_cal_n_targets) return @intCast(k_ra8_err_invalid_arg);
    cap.targets[cap.n_drawn] = target;
    cap.n_drawn += 1;
    tcDrawCross(target.x, target.y, k_tc_color_target);
    if (cap.disp) |d| {
        _ = display_flush(d, display_full_rect(d), k_display_refresh_fast);
    }
    tcPrint(s_tc_msg_tgt);
    tcPrintUint(@bitCast(target.x));
    tcPrint(s_tc_msg_comma);
    tcPrintUint(@bitCast(target.y));
    tcPrint(s_tc_msg_eol);
    return @intCast(k_ra8_ok);
}

fn tcReadRaw(ctx_opt: ?*anyopaque, out_raw: *Ra8TouchCalPoint) callconv(.c) u16 {
    const ctx_ptr = ctx_opt orelse return @intCast(k_ra8_err_invalid_arg);
    const cap: *TcCapture = @ptrCast(@alignCast(ctx_ptr));
    if (cap.n_read >= k_ra8_touch_cal_n_targets) return @intCast(k_ra8_err_invalid_arg);
    var pts = std.mem.zeroes([k_tc_max_points]Ra8TouchPoint);
    var i: u32 = 0;
    while (i < k_tc_poll_max) : (i += 1) {
        var got: u8 = 0;
        const rc = ra8_touch_read(&pts, k_tc_max_points, &got);
        if (rc == k_ra8_ok and got >= 1) {
            out_raw.x = pts[0].x;
            out_raw.y = pts[0].y;
            cap.raws[cap.n_read] = out_raw.*;
            cap.n_read += 1;
            return @intCast(k_ra8_ok);
        }
    }
    return @intCast(k_ra8_err_hw_error);
}

fn tcAxisErr(a: i32, b: i32) i32 {
    const d = a - b;
    return if (d < 0) -d else d;
}

fn tcBlobRoundtrip(m: *const Ra8TouchCalMatrix) bool {
    var blob0: [k_tc_blob_cap]u8 = @splat(0);
    var blob1: [k_tc_blob_cap]u8 = @splat(0);
    var back = Ra8TouchCalMatrix{};
    if (fw_touch_cal_save(m, &blob0, blob0.len) != k_ra8_ok) return false;
    if (fw_touch_cal_load(&blob0, blob0.len, &back) != k_ra8_ok) return false;
    if (fw_touch_cal_save(&back, &blob1, blob1.len) != k_ra8_ok) return false;
    return std.mem.eql(u8, &blob0, &blob1);
}

fn tcApplyAndMeasure(m: *const Ra8TouchCalMatrix, cap: *TcCapture, out_max: *i32) u32 {
    var worst: i32 = 0;
    for (0..cap.n_read) |i| {
        var screen = Ra8TouchCalPoint{};
        const rc = fw_touch_cal_apply(cap.raws[i], m, k_tc_fb_w, k_tc_fb_h, &screen);
        if (rc != k_ra8_ok) return rc;
        const ex = tcAxisErr(screen.x, cap.targets[i].x);
        const ey = tcAxisErr(screen.y, cap.targets[i].y);
        worst = @max(worst, @max(ex, ey));
        tcDrawCross(screen.x, screen.y, k_tc_color_corrected);
    }
    if (cap.disp) |d| {
        _ = display_flush(d, display_full_rect(d), k_display_refresh_fast);
    }
    out_max.* = worst;
    return k_ra8_ok;
}

fn tcRunCalibration(disp: ?*anyopaque, out_matrix: *Ra8TouchCalMatrix) u32 {
    s_capture = .{ .disp = disp };
    const cfg = Ra8TouchCalRunCfg{
        .screen_width = k_tc_fb_w,
        .screen_height = k_tc_fb_h,
        .inset_px = k_tc_inset_px,
        .draw_target = tcDrawTarget,
        .draw_ctx = &s_capture,
        .read_raw = tcReadRaw,
        .read_ctx = &s_capture,
    };
    return fw_touch_cal_run(&cfg, out_matrix);
}

fn tcReportOk(maxerr: i32, verify_ok: bool) void {
    tcPrint(s_tc_msg_cal_ok);
    tcPrint(if (verify_ok) s_tc_msg_ok else s_tc_msg_bad);
    tcPrint(s_tc_msg_maxerr);
    tcPrintUint(@bitCast(maxerr));
    tcPrint(s_tc_msg_eol);
}

fn tcCalibrateAndReport(disp: ?*anyopaque) void {
    var matrix = Ra8TouchCalMatrix{};
    const run_rc = tcRunCalibration(disp, &matrix);
    if (run_rc != k_ra8_ok) {
        tcPrint(s_tc_msg_skip);
        tcPrintUint(s_capture.n_read);
        tcPrint(s_tc_msg_eol);
        return;
    }
    var maxerr: i32 = 0;
    if (tcApplyAndMeasure(&matrix, &s_capture, &maxerr) != k_ra8_ok) {
        tcReportOk(maxerr, false);
        return;
    }
    const blob_ok = tcBlobRoundtrip(&matrix);
    const verify_ok = (run_rc == k_ra8_ok) and (maxerr <= k_tc_verify_tol) and blob_ok;
    tcReportOk(maxerr, verify_ok);
}

pub fn main() void {
    tcSetupOrHalt();
    ra8_isr_globals_enable();
    tcPrint(s_tc_msg_boot);

    var disp: ?*anyopaque = null;
    if (!tcGlcdcBringup(&disp)) tcPanicHalt(s_tc_msg_fail_gl);
    if (!tcTouchBringup()) tcPanicHalt(s_tc_msg_fail_op);

    tcCalibrateAndReport(disp);
    tcPrint(s_tc_msg_ready);

    while (true) {
        asm volatile ("wfi");
    }
}
