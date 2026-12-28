//! Affine 5-point touch calibration solve, apply, and blob serialization demo.

const board = @import("ra8_board");
const core = @import("fw_core");
const io = @import("ra8_io");
const hal = @import("ra8_hal");
const touch_cal = @import("fw_touch_cal");

const uart_chan: u8 = 8;
const console_baud_val: u32 = 115200;
const screen_w: u16 = 800;
const screen_h: u16 = 480;
const inset_px_val: u16 = 40;
const raw_gain: i32 = 5;
const raw_off_x: i32 = 20;
const raw_off_y: i32 = 16;
const targets: i32 = 5;
const probe_raw_x: i32 = 2100;
const probe_raw_y: i32 = 1216;
const probe_pixel_x: i32 = 400;
const probe_pixel_y: i32 = 227;
const probe_tol_px: i32 = 2;
const true_gain: f32 = 0.2;
const true_skew: f32 = 0.0;
const true_bias_x: f32 = -20.0;
const true_bias_y: f32 = -16.0;
const coeff_tol: f32 = 1.0e-3;
const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 259;

const Ra8Err = u16;
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8IoStream = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const FwTouchCalPoint = touch_cal.Point;
const FwTouchCalMatrix = touch_cal.Matrix;
const FwTouchCalRunCfg = touch_cal.RunConfig;
const TcPanel = struct { last_target: FwTouchCalPoint = .{}, draws: i32 = 0, reads: i32 = 0, ordered: bool = true };

const ra8_log_init = core.log.init;
inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) Ra8Err {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_console_stream(out: *Ra8IoStream) Ra8Err {
    return board.console_stream.open(@ptrCast(@alignCast(out)));
}
inline fn ra8_io_log_attach(s: *Ra8IoStream) Ra8Err {
    return io.abi.ra8_io_log_attach(@ptrCast(@alignCast(s)));
}
inline fn ra8_io_stream_puts(s: *Ra8IoStream, str: [:0]const u8) Ra8Err {
    return io.abi.ra8_io_stream_puts(@ptrCast(@alignCast(s)), str.ptr);
}
const ra8_sci_flush = hal.abi.ra8_sci_flush;

var panel_val: TcPanel = .{};
var uart: Ra8IoStream = .{};

fn printStr(text: [:0]const u8) void {
    _ = ra8_io_stream_puts(&uart, text);
}

fn near(got: f32, want: f32) bool {
    const diff = got - want;
    return (if (diff < 0.0) -diff else diff) <= coeff_tol;
}

fn drawTarget(ctx: ?*anyopaque, target: FwTouchCalPoint) Ra8Err {
    const panel: *TcPanel = @ptrCast(@alignCast(ctx orelse return k_ra8_err_invalid_arg));
    panel.last_target = target;
    panel.draws += 1;
    return k_ra8_ok;
}

fn readRaw(ctx: ?*anyopaque, out_raw: *FwTouchCalPoint) Ra8Err {
    const panel: *TcPanel = @ptrCast(@alignCast(ctx orelse return k_ra8_err_invalid_arg));
    if (panel.draws != panel.reads + 1) panel.ordered = false;
    out_raw.x = (panel.last_target.x + raw_off_x) * raw_gain;
    out_raw.y = (panel.last_target.y + raw_off_y) * raw_gain;
    panel.reads += 1;
    return k_ra8_ok;
}

fn runAndSolve(out_mtx: *FwTouchCalMatrix) Ra8Err {
    const cfg = FwTouchCalRunCfg{ .screen_width = screen_w, .screen_height = screen_h, .inset_px = inset_px_val, .draw_target = drawTarget, .draw_ctx = &panel_val, .read_raw = readRaw, .read_ctx = &panel_val };
    const err = touch_cal.run(&cfg, out_mtx);
    if (err != k_ra8_ok) return err;
    const swept = panel_val.draws == targets and panel_val.reads == targets and panel_val.ordered;
    const fitted = near(out_mtx.a, true_gain) and near(out_mtx.b, true_skew) and
        near(out_mtx.c, true_bias_x) and near(out_mtx.d, true_skew) and
        near(out_mtx.e, true_gain) and near(out_mtx.f, true_bias_y);
    return if (swept and fitted) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn applyProbe(mtx: *const FwTouchCalMatrix) Ra8Err {
    const raw = FwTouchCalPoint{ .x = probe_raw_x, .y = probe_raw_y };
    var pixel = FwTouchCalPoint{};
    const err = touch_cal.apply(raw, mtx, screen_w, screen_h, &pixel);
    if (err != k_ra8_ok) return err;
    return if (@abs(pixel.x - probe_pixel_x) <= probe_tol_px and @abs(pixel.y - probe_pixel_y) <= probe_tol_px) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn blobRoundTrip(mtx: *const FwTouchCalMatrix) Ra8Err {
    var blob: [touch_cal.blob_size]u8 = @splat(0);
    var err = touch_cal.save(mtx, &blob, blob.len);
    if (err != k_ra8_ok) return err;
    if (blob[0] != 'T' or blob[1] != 'C' or blob[2] != 'A' or blob[3] != 'L' or blob[4] != touch_cal.storage_version) return k_ra8_err_invalid_arg;
    var back = FwTouchCalMatrix{};
    err = touch_cal.load(&blob, blob.len, &back);
    if (err != k_ra8_ok) return err;
    const same = near(back.a, mtx.a) and near(back.b, mtx.b) and near(back.c, mtx.c) and
        near(back.d, mtx.d) and near(back.e, mtx.e) and near(back.f, mtx.f);
    return if (same) k_ra8_ok else k_ra8_err_invalid_arg;
}

pub fn main() void {
    ra8_log_init();
    const bcfg = Ra8BoardBringupCfg{ .console_baud = console_baud_val };
    var bout = Ra8BoardBringupOut{};
    const bringup_err = ra8_board_bringup(&bcfg, &bout);
    _ = ra8_board_console_stream(&uart);
    _ = ra8_io_log_attach(&uart);
    printStr("touch_cal_matrix_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        printStr("touch_cal_matrix_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(uart_chan);
        while (true) {}
    }
    var mtx = FwTouchCalMatrix{};
    var pass = true;
    if (runAndSolve(&mtx) == k_ra8_ok) printStr("touch_cal_matrix_demo: run+solve PASS\r\n") else {
        printStr("touch_cal_matrix_demo: run+solve FAIL\r\n");
        pass = false;
    }
    if (applyProbe(&mtx) == k_ra8_ok) printStr("touch_cal_matrix_demo: apply PASS\r\n") else {
        printStr("touch_cal_matrix_demo: apply FAIL\r\n");
        pass = false;
    }
    if (blobRoundTrip(&mtx) == k_ra8_ok) printStr("touch_cal_matrix_demo: blob PASS\r\n") else {
        printStr("touch_cal_matrix_demo: blob FAIL\r\n");
        pass = false;
    }
    printStr(if (pass) "touch_cal_matrix_demo: ALL PASS\r\n" else "touch_cal_matrix_demo: ALL FAIL\r\n");
    _ = ra8_sci_flush(uart_chan);
    while (true) {}
}
