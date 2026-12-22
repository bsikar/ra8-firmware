//! Affine 5-point touch calibration solve, apply, and blob serialization demo.

const k_uart_chan: u8 = 8;
const k_console_baud: u32 = 115200;
const k_screen_w: u16 = 800;
const k_screen_h: u16 = 480;
const k_inset_px: u16 = 40;
const k_raw_gain: i32 = 5;
const k_raw_off_x: i32 = 20;
const k_raw_off_y: i32 = 16;
const k_targets: i32 = 5;
const k_probe_raw_x: i32 = 2100;
const k_probe_raw_y: i32 = 1216;
const k_probe_pixel_x: i32 = 400;
const k_probe_pixel_y: i32 = 227;
const k_probe_tol_px: i32 = 2;
const k_true_gain: f32 = 0.2;
const k_true_skew: f32 = 0.0;
const k_true_bias_x: f32 = -20.0;
const k_true_bias_y: f32 = -16.0;
const k_coeff_tol: f32 = 1.0e-3;
const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 259;
const k_ra8_touch_cal_blob_size: usize = 36;
const k_ra8_touch_cal_storage_version: u8 = 1;

const ra8_err_t = u16;
const ra8_board_bringup_cfg_t = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_io_stream_t = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const fw_touch_cal_point_t = extern struct { x: i32 = 0, y: i32 = 0 };
const fw_touch_cal_matrix_t = extern struct { a: f32 = 0, b: f32 = 0, c: f32 = 0, d: f32 = 0, e: f32 = 0, f: f32 = 0 };
const fw_touch_cal_run_cfg_t = extern struct {
    screen_width: u16 = 0,
    screen_height: u16 = 0,
    inset_px: u16 = 0,
    draw_target: ?*const fn (?*anyopaque, fw_touch_cal_point_t) callconv(.c) ra8_err_t = null,
    draw_ctx: ?*anyopaque = null,
    read_raw: ?*const fn (?*anyopaque, *fw_touch_cal_point_t) callconv(.c) ra8_err_t = null,
    read_ctx: ?*anyopaque = null,
};
const tc_panel_t = struct { last_target: fw_touch_cal_point_t = .{}, draws: i32 = 0, reads: i32 = 0, ordered: bool = true };

extern fn ra8_log_init() callconv(.c) void;
inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_console_stream(out: *ra8_io_stream_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_console_stream(out: *ra8_io_stream_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_console_stream(out));
}
extern fn ra8_io_log_attach(s: *ra8_io_stream_t) callconv(.c) ra8_err_t;
extern fn ra8_io_stream_puts(s: *ra8_io_stream_t, str: [*:0]const u8) callconv(.c) ra8_err_t;
extern fn ra8_sci_flush(channel: u8) callconv(.c) ra8_err_t;
extern fn fw_touch_cal_run(cfg: *const fw_touch_cal_run_cfg_t, out_matrix: *fw_touch_cal_matrix_t) callconv(.c) ra8_err_t;
extern fn fw_touch_cal_apply(raw: fw_touch_cal_point_t, matrix: *const fw_touch_cal_matrix_t, screen_width: u16, screen_height: u16, out_screen: *fw_touch_cal_point_t) callconv(.c) ra8_err_t;
extern fn fw_touch_cal_save(matrix: *const fw_touch_cal_matrix_t, dst: [*]u8, dst_size: usize) callconv(.c) ra8_err_t;
extern fn fw_touch_cal_load(src: [*]const u8, src_size: usize, out_matrix: *fw_touch_cal_matrix_t) callconv(.c) ra8_err_t;

var s_panel: tc_panel_t = .{};
var s_uart: ra8_io_stream_t = .{};

fn printStr(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn near(got: f32, want: f32) bool {
    const diff = got - want;
    return (if (diff < 0.0) -diff else diff) <= k_coeff_tol;
}

fn drawTarget(ctx: ?*anyopaque, target: fw_touch_cal_point_t) callconv(.c) ra8_err_t {
    const panel: *tc_panel_t = @ptrCast(@alignCast(ctx orelse return k_ra8_err_invalid_arg));
    panel.last_target = target;
    panel.draws += 1;
    return k_ra8_ok;
}

fn readRaw(ctx: ?*anyopaque, out_raw: *fw_touch_cal_point_t) callconv(.c) ra8_err_t {
    const panel: *tc_panel_t = @ptrCast(@alignCast(ctx orelse return k_ra8_err_invalid_arg));
    if (panel.draws != panel.reads + 1) panel.ordered = false;
    out_raw.x = (panel.last_target.x + k_raw_off_x) * k_raw_gain;
    out_raw.y = (panel.last_target.y + k_raw_off_y) * k_raw_gain;
    panel.reads += 1;
    return k_ra8_ok;
}

fn runAndSolve(out_mtx: *fw_touch_cal_matrix_t) ra8_err_t {
    const cfg = fw_touch_cal_run_cfg_t{ .screen_width = k_screen_w, .screen_height = k_screen_h, .inset_px = k_inset_px, .draw_target = drawTarget, .draw_ctx = &s_panel, .read_raw = readRaw, .read_ctx = &s_panel };
    const err = fw_touch_cal_run(&cfg, out_mtx);
    if (err != k_ra8_ok) return err;
    const swept = s_panel.draws == k_targets and s_panel.reads == k_targets and s_panel.ordered;
    const fitted = near(out_mtx.a, k_true_gain) and near(out_mtx.b, k_true_skew) and
        near(out_mtx.c, k_true_bias_x) and near(out_mtx.d, k_true_skew) and
        near(out_mtx.e, k_true_gain) and near(out_mtx.f, k_true_bias_y);
    return if (swept and fitted) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn applyProbe(mtx: *const fw_touch_cal_matrix_t) ra8_err_t {
    const raw = fw_touch_cal_point_t{ .x = k_probe_raw_x, .y = k_probe_raw_y };
    var pixel = fw_touch_cal_point_t{};
    const err = fw_touch_cal_apply(raw, mtx, k_screen_w, k_screen_h, &pixel);
    if (err != k_ra8_ok) return err;
    return if (@abs(pixel.x - k_probe_pixel_x) <= k_probe_tol_px and @abs(pixel.y - k_probe_pixel_y) <= k_probe_tol_px) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn blobRoundTrip(mtx: *const fw_touch_cal_matrix_t) ra8_err_t {
    var blob: [k_ra8_touch_cal_blob_size]u8 = @splat(0);
    var err = fw_touch_cal_save(mtx, &blob, blob.len);
    if (err != k_ra8_ok) return err;
    if (blob[0] != 'T' or blob[1] != 'C' or blob[2] != 'A' or blob[3] != 'L' or blob[4] != k_ra8_touch_cal_storage_version) return k_ra8_err_invalid_arg;
    var back = fw_touch_cal_matrix_t{};
    err = fw_touch_cal_load(&blob, blob.len, &back);
    if (err != k_ra8_ok) return err;
    const same = near(back.a, mtx.a) and near(back.b, mtx.b) and near(back.c, mtx.c) and
        near(back.d, mtx.d) and near(back.e, mtx.e) and near(back.f, mtx.f);
    return if (same) k_ra8_ok else k_ra8_err_invalid_arg;
}

pub fn main() void {
    ra8_log_init();
    const bcfg = ra8_board_bringup_cfg_t{ .console_baud = k_console_baud };
    var bout = ra8_board_bringup_out_t{};
    const bringup_err = ra8_board_bringup(&bcfg, &bout);
    _ = ra8_board_console_stream(&s_uart);
    _ = ra8_io_log_attach(&s_uart);
    printStr("touch_cal_matrix_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        printStr("touch_cal_matrix_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(k_uart_chan);
        while (true) {}
    }
    var mtx = fw_touch_cal_matrix_t{};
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
    _ = ra8_sci_flush(k_uart_chan);
    while (true) {}
}
