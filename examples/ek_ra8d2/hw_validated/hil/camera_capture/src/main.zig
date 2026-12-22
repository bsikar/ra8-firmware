//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OV5640 parallel (CEU) camera capture + plausibility self-test.
//! [Ring 6 / APP] {World: S}

const cam_ceu = @import("cam_ceu.zig");
const cam_image = @import("cam_image.zig");

comptime {
    _ = &cam_image.g_cam_rgb_0;
    _ = &cam_image.g_cam_rgb_90;
    _ = &cam_image.g_cam_rgb_180;
    _ = &cam_image.g_cam_rgb_270;
    _ = &cam_image.g_cam_rgb_frame_bytes;
    _ = &cam_image.cam_image_generate;
    _ = &cam_ceu.cam_probe_sync_activity;
}

const k_ra8_ok: u16 = 0;
const k_ra8_ov5640_mode_vga_uyvy: u8 = 0;
const k_ra8_camera_format_uyvy422: u8 = 1;
const k_ra8_board_camera_i2c_channel: u8 = 1;

const k_cam_baud: u32 = 115200;
const k_cam_xclk_hz: u32 = 24000000;
const k_cam_mode_settle_ms: u32 = 100;
const k_cam_capture_poll_ms: u32 = 5;
const k_cam_capture_tries: u32 = 800;
const k_cam_cache_line: u32 = 32;
const k_cam_dec_cap: u32 = 99999999;
const k_cam_gpt_probe_iters: u32 = 64;

const k_cam_nibble_mask: u32 = 0x0F;
const k_cam_dec_base: u32 = 10;
const k_cam_byte_max: u32 = 0xFF;
const k_cam_scan_lo: u8 = 0x08;
const k_cam_scan_hi: u8 = 0x77;

const k_cam_line_bytes: u16 = 1280;
const k_cam_bytes_per_pixel: u8 = 2;
const k_cam_xclk_gpt_ch: u8 = 12;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8I2cBusOps = extern struct {
    write: ?*const anyopaque = null,
    read: ?*const anyopaque = null,
    transfer: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Ra8Ov5640Bus = extern struct {
    read_reg: ?*const anyopaque = null,
    write_reg: ?*const anyopaque = null,
    delay_ms: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Ra8Ov5640 = extern struct {
    bus: Ra8Ov5640Bus = .{},
    address: u8 = 0,
    initialized: bool = false,
};

const Ra8Ov5640I2cCtx = extern struct {
    bus: Ra8I2cBusOps = .{},
};

const Ra8CameraSource = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Ra8CameraSourceInfo = extern struct {
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

const Ra8CameraSourceCeuState = extern struct {
    info: Ra8CameraSourceInfo = .{},
    capture_format: u8 = 0,
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
    last_events: u32 = 0,
    initialized: bool = false,
};

const Ra8CameraBuffer = extern struct {
    data: ?[*]u8 = null,
    capacity: u32 = 0,
};

const Ra8CameraFrame = extern struct {
    data: ?[*]const u8 = null,
    bytes: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

const Ra8CeuEdgeInfo = extern struct {
    data: u8 = 0,
    hsync: u8 = 0,
    vsync: u8 = 0,
    field: u8 = 0,
};

const Ra8CeuByteSwap = extern struct {
    swap_8_bit: bool = false,
    swap_16_bit: bool = false,
    swap_32_bit: bool = false,
};

const Ra8CeuScale = extern struct {
    h_mantissa: u16 = 0,
    h_fraction: u16 = 0,
    v_mantissa: u16 = 0,
    v_fraction: u16 = 0,
    h_output_clip: u16 = 0,
    v_output_clip: u16 = 0,
};

const Ra8CeuConfig = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    x_start_px: u16 = 0,
    y_start_px: u16 = 0,
    x_capture_px: u16 = 0,
    y_capture_lines: u16 = 0,
    dst_stride: u16 = 0,
    frame_drop: u8 = 0,
    bytes_per_pixel: u8 = 0,
    interrupts: u32 = 0,
    capture_format: u8 = 0,
    capture_mode: u8 = 0,
    data_bus: u8 = 0,
    hsync_polarity: u8 = 0,
    vsync_polarity: u8 = 0,
    field_polarity: u8 = 0,
    input_order: u8 = 0,
    output_format: u8 = 0,
    burst_mode: u8 = 0,
    first_field: u8 = 0,
    edge: Ra8CeuEdgeInfo = .{},
    byte_swap: Ra8CeuByteSwap = .{},
    scale: Ra8CeuScale = .{},
    interlace: bool = false,
    one_field_only: bool = false,
    bundle_write: bool = false,
    low_pass_filter: bool = false,
    image_area_size: u32 = 0,
};

const Ra8CameraSourceCeuCfg = extern struct {
    ceu: Ra8CeuConfig = .{},
    output: Ra8CameraSourceInfo = .{},
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
};

comptime {
    if (@sizeOf(Ra8I2cBusOps) != 16) @compileError("Ra8I2cBusOps");
    if (@sizeOf(Ra8Ov5640) != 20) @compileError("Ra8Ov5640");
    if (@sizeOf(Ra8Ov5640I2cCtx) != 16) @compileError("Ra8Ov5640I2cCtx");
    if (@sizeOf(Ra8CameraSource) != 8) @compileError("Ra8CameraSource");
    if (@sizeOf(Ra8CameraSourceInfo) != 16) @compileError("Ra8CameraSourceInfo");
    if (@sizeOf(Ra8CameraSourceCeuState) != 36) @compileError("Ra8CameraSourceCeuState");
    if (@sizeOf(Ra8CameraBuffer) != 8) @compileError("Ra8CameraBuffer");
    if (@sizeOf(Ra8CameraFrame) != 20 or @offsetOf(Ra8CameraFrame, "format") != 16) @compileError("Ra8CameraFrame");
    if (@sizeOf(Ra8CeuConfig) != 60 or @offsetOf(Ra8CeuConfig, "scale") != 38 or @offsetOf(Ra8CeuConfig, "image_area_size") != 56) @compileError("Ra8CeuConfig");
    if (@sizeOf(Ra8CameraSourceCeuCfg) != 84 or @offsetOf(Ra8CameraSourceCeuCfg, "output") != 60 or @offsetOf(Ra8CameraSourceCeuCfg, "poll_attempts") != 80) @compileError("Ra8CameraSourceCeuCfg");
}

pub export var g_cam_chipid: u32 = 0;
pub export var g_cam_frame_ok: u32 = 0;
pub export var g_cam_min: u32 = 0;
pub export var g_cam_max: u32 = 0;
pub export var g_cam_mean: u32 = 0;
pub export var g_cam_verdict: u32 = 0;

var s_camera_sensor = Ra8Ov5640{};
var s_cam_sensor_i2c = Ra8Ov5640I2cCtx{};
var s_camera_source = Ra8CameraSource{};
var s_camera_source_state = Ra8CameraSourceCeuState{};
var s_camera_frame = Ra8CameraFrame{};
var s_camera_capture: [cam_image.k_cam_uyvy_frame_bytes]u8 align(k_cam_cache_line) = @splat(0);

inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_sdramc_init() callconv(.c) u16;
inline fn ra8_board_camera_xclk_start(freq_hz: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_camera_xclk_start(freq_hz: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_xclk_start(freq_hz));
}
inline fn ra8_board_camera_select_parallel() u16 {
    const Abi = struct {
        extern fn ra8_board_camera_select_parallel() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_select_parallel());
}
inline fn ra8_board_camera_route_parallel_pins() u16 {
    const Abi = struct {
        extern fn ra8_board_camera_route_parallel_pins() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_route_parallel_pins());
}
inline fn ra8_board_camera_reset() u16 {
    const Abi = struct {
        extern fn ra8_board_camera_reset() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_reset());
}
extern fn ra8_board_camera_delay_ms(ctx: ?*anyopaque, ms: u32) callconv(.c) void;
inline fn ra8_board_camera_i2c_ops(out: ?*Ra8I2cBusOps) u16 {
    const Abi = struct {
        extern fn ra8_board_camera_i2c_ops(out: ?*Ra8I2cBusOps) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_i2c_ops(out));
}
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_gpt_read(channel: u8, out: ?*u32) callconv(.c) u16;
extern fn ra8_i2c_scan(channel: u8, peripheral_7b: u8, out_acked: ?*bool) callconv(.c) u16;
extern fn ra8_i2c_transfer(channel: u8, peripheral_7b: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) u16;
extern fn fw_ov5640_bind_i2c(out_dev: ?*Ra8Ov5640, out_ctx: ?*Ra8Ov5640I2cCtx, ops: ?*const Ra8I2cBusOps, delay_ms: ?*const fn (?*anyopaque, u32) callconv(.c) void) callconv(.c) u16;
extern fn fw_ov5640_probe(dev: ?*Ra8Ov5640, out_id: ?*u16) callconv(.c) u16;
extern fn fw_ov5640_configure(dev: ?*Ra8Ov5640, mode: u8) callconv(.c) u16;
extern fn fw_camera_source_ceu_init(source: ?*Ra8CameraSource, state: ?*Ra8CameraSourceCeuState, cfg: ?*const Ra8CameraSourceCeuCfg) callconv(.c) u16;
extern fn fw_camera_source_capture(source: ?*Ra8CameraSource, buffer: ?*const Ra8CameraBuffer, out_frame: ?*Ra8CameraFrame) callconv(.c) u16;
extern fn fw_camera_source_ceu_get_last_events(state: ?*const Ra8CameraSourceCeuState, out_events: ?*u32) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;

fn camPuts(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn camPutHex(value: u32, width: u8) void {
    const k_hex = "0123456789ABCDEF";
    if (width < 1 or width > 8) return;
    var buf: [8]u8 = @splat(0);
    var i: u8 = width;
    var v = value;
    while (i > 0) {
        i -= 1;
        buf[i] = k_hex[v & k_cam_nibble_mask];
        v >>= 4;
    }
    _ = ra8_board_uart_console_write(&buf, width);
}

fn camPutU32(value: u32) void {
    if (value > k_cam_dec_cap) return;
    var buf: [8]u8 = @splat(0);
    var i: usize = buf.len;
    var v = value;
    while (true) {
        i -= 1;
        buf[i] = @intCast('0' + (v % k_cam_dec_base));
        v /= k_cam_dec_base;
        if (v == 0 or i == 0) break;
    }
    _ = ra8_board_uart_console_write(@ptrCast(&buf[i]), buf.len - i);
}

fn sensorBind() u16 {
    var ops = Ra8I2cBusOps{};
    const err = ra8_board_camera_i2c_ops(&ops);
    if (err != k_ra8_ok) return err;
    return fw_ov5640_bind_i2c(&s_camera_sensor, &s_cam_sensor_i2c, &ops, ra8_board_camera_delay_ms);
}

fn captureSourceBind() u16 {
    const cfg = Ra8CameraSourceCeuCfg{
        .ceu = .{
            .width_px = cam_image.k_cam_image_width_px,
            .height_px = cam_image.k_cam_image_height_px,
            .x_capture_px = k_cam_line_bytes,
            .y_capture_lines = cam_image.k_cam_image_height_px,
            .dst_stride = k_cam_line_bytes,
            .bytes_per_pixel = k_cam_bytes_per_pixel,
            .capture_format = 1,
            .output_format = 1,
            .byte_swap = .{ .swap_8_bit = false, .swap_16_bit = true, .swap_32_bit = true },
            .scale = .{ .h_output_clip = cam_image.k_cam_image_width_px, .v_output_clip = cam_image.k_cam_image_height_px },
        },
        .output = .{
            .frame_bytes_max = cam_image.k_cam_uyvy_frame_bytes,
            .stride_bytes = k_cam_line_bytes,
            .width = cam_image.k_cam_image_width_px,
            .height = cam_image.k_cam_image_height_px,
            .format = k_ra8_camera_format_uyvy422,
        },
        .poll_interval_ms = k_cam_capture_poll_ms,
        .poll_attempts = k_cam_capture_tries,
    };
    return fw_camera_source_ceu_init(&s_camera_source, &s_camera_source_state, &cfg);
}

fn frameIsPlausible(frame: *const Ra8CameraFrame) bool {
    const data = frame.data orelse return false;
    if (frame.bytes != cam_image.k_cam_uyvy_frame_bytes or frame.stride_bytes != k_cam_line_bytes) return false;
    if (frame.width != cam_image.k_cam_image_width_px or frame.height != cam_image.k_cam_image_height_px) return false;
    if (frame.format != k_ra8_camera_format_uyvy422) return false;

    var lo: u32 = k_cam_byte_max;
    var hi: u32 = 0;
    var sum: u32 = 0;
    for (0..frame.bytes) |i| {
        const b: u32 = data[i];
        if (b < lo) lo = b;
        if (b > hi) hi = b;
        sum +%= b;
    }
    @as(*volatile u32, @ptrCast(&g_cam_min)).* = lo;
    @as(*volatile u32, @ptrCast(&g_cam_max)).* = hi;
    @as(*volatile u32, @ptrCast(&g_cam_mean)).* = sum / frame.bytes;
    return hi != lo;
}

fn busScan() void {
    camPuts(" scan=");
    var a: u8 = k_cam_scan_lo;
    while (a <= k_cam_scan_hi) : (a += 1) {
        var acked = false;
        if (ra8_i2c_scan(k_ra8_board_camera_i2c_channel, a, &acked) != k_ra8_ok or !acked) continue;
        camPutHex(a, 2);
        const reg: u8 = 0;
        var v: u8 = 0;
        if (ra8_i2c_transfer(k_ra8_board_camera_i2c_channel, a, @ptrCast(&reg), 1, @ptrCast(&v), 1) == k_ra8_ok) {
            camPuts(":");
            camPutHex(v, 2);
        }
        camPuts(".");
    }
}

fn park() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn bringup() u16 {
    const bringup_cfg = Ra8BoardBringupCfg{ .console_baud = k_cam_baud };
    var bringup_out = Ra8BoardBringupOut{};
    var err = ra8_board_bringup(&bringup_cfg, &bringup_out);
    if (err != k_ra8_ok) return err;
    err = ra8_sdramc_init();
    if (err != k_ra8_ok) return err;
    err = ra8_board_camera_xclk_start(k_cam_xclk_hz);
    if (err != k_ra8_ok) return err;
    err = ra8_board_camera_select_parallel();
    if (err != k_ra8_ok) return err;
    ra8_delay_ms(k_cam_mode_settle_ms);
    return k_ra8_ok;
}

fn printHsyncProbe(probe: *const cam_ceu.CamCeuSyncProbe) void {
    camPuts(" h=");
    camPutU32(probe.hsync_high_min);
    camPuts("-");
    camPutU32(probe.hsync_high_max);
    camPuts(" l=");
    camPutU32(probe.hsync_low_min);
    camPuts("-");
    camPutU32(probe.hsync_low_max);
    camPuts(" hc=");
    camPutU32(probe.hsync_high_cycles_min);
    camPuts("-");
    camPutU32(probe.hsync_high_cycles_max);
}

fn printDataProbe(probe: *const cam_ceu.CamCeuSyncProbe) void {
    camPuts(" pc=");
    camPutU32(probe.pclk_edges);
    camPuts(" ph=");
    camPutU32(probe.pclk_half_cycles_min);
    camPuts(" data=");
    camPutU32(probe.data_samples);
    camPuts("/");
    camPutU32(probe.data_changes);
    camPuts(" ");
    camPutHex(probe.data_min, 2);
    camPuts("-");
    camPutHex(probe.data_max, 2);
    camPuts(" &");
    camPutHex(probe.data_and, 2);
    camPuts(" |");
    camPutHex(probe.data_or, 2);
}

fn printLineProbe(probe: *const cam_ceu.CamCeuSyncProbe) void {
    camPuts(" lineclk=");
    camPutU32(probe.measured_lines);
    camPuts("/");
    camPutU32(probe.line_pclk_min);
    camPuts("-");
    camPutU32(probe.line_pclk_max);
    camPuts("/");
    camPutU32(probe.line_pclk_mean);
    camPuts(" long=");
    camPutU32(probe.line_pclk_long);
}

fn printSyncProbe(probe: *const cam_ceu.CamCeuSyncProbe) void {
    camPuts(" dvp_sync_edges=");
    camPutU32(probe.vsync_edges);
    camPuts("/");
    camPutU32(probe.hsync_edges);
    printHsyncProbe(probe);
    printDataProbe(probe);
    printLineProbe(probe);
}

fn prepareCapture() u16 {
    s_camera_frame = .{};
    var err = fw_ov5640_configure(&s_camera_sensor, k_ra8_ov5640_mode_vga_uyvy);
    if (err == k_ra8_ok) {
        var sync_probe = cam_ceu.CamCeuSyncProbe{};
        err = cam_ceu.cam_probe_sync_activity(&sync_probe);
        printSyncProbe(&sync_probe);
    }
    if (err == k_ra8_ok) err = ra8_board_camera_route_parallel_pins();
    if (err == k_ra8_ok) err = captureSourceBind();
    camPuts(" ceu=");
    camPuts(if (err == k_ra8_ok) "OK" else "ERR");
    return err;
}

fn captureFrameAndReport(ready: bool) bool {
    var frame_ok = false;
    if (ready) {
        const capture = Ra8CameraBuffer{
            .data = &s_camera_capture,
            .capacity = s_camera_capture.len,
        };
        frame_ok = fw_camera_source_capture(&s_camera_source, &capture, &s_camera_frame) == k_ra8_ok;
    }
    @as(*volatile u32, @ptrCast(&g_cam_frame_ok)).* = if (frame_ok) 1 else 0;
    camPuts(" bytes=");
    camPutU32(s_camera_frame.bytes);
    camPuts(" frame=");
    camPuts(if (frame_ok) "OK" else "ERR");

    var cetcr: u32 = 0;
    _ = fw_camera_source_ceu_get_last_events(&s_camera_source_state, &cetcr);
    camPuts(" cetcr=");
    camPutHex(cetcr, 8);
    return frame_ok;
}

fn finishVerdict(frame_ok: bool) void {
    var plausible = false;
    var rgb_ok = false;
    if (frame_ok) {
        plausible = frameIsPlausible(&s_camera_frame);
        if (plausible) {
            rgb_ok = cam_image.cam_image_generate(s_camera_frame.data, s_camera_frame.bytes) == k_ra8_ok;
        }
    }
    camPuts(" min=");
    camPutU32(@as(*const volatile u32, @ptrCast(&g_cam_min)).*);
    camPuts(" max=");
    camPutU32(@as(*const volatile u32, @ptrCast(&g_cam_max)).*);
    camPuts(" mean=");
    camPutU32(@as(*const volatile u32, @ptrCast(&g_cam_mean)).*);
    camPuts(" rgb=");
    camPuts(if (rgb_ok) "OK" else "ERR");
    camPuts(" rgb_bytes=");
    camPutU32(cam_image.g_cam_rgb_frame_bytes);
    const passed = plausible and rgb_ok;
    @as(*volatile u32, @ptrCast(&g_cam_verdict)).* = if (passed) 1 else 0;
    camPuts(if (passed) " verdict=PASS\r\n" else " verdict=FAIL\r\n");
}

fn captureAndVerdict() void {
    const prep_err = prepareCapture();
    const frame_ok = captureFrameAndReport(prep_err == k_ra8_ok);
    finishVerdict(frame_ok);
}

fn runCamera() void {
    camPuts("cam: ");

    var cnt_ref: u32 = 0;
    var gpt_running = false;
    _ = ra8_gpt_read(k_cam_xclk_gpt_ch, &cnt_ref);
    for (0..k_cam_gpt_probe_iters) |_| {
        var cnt: u32 = 0;
        _ = ra8_gpt_read(k_cam_xclk_gpt_ch, &cnt);
        if (cnt != cnt_ref) {
            gpt_running = true;
            break;
        }
    }
    camPuts(" gpt=");
    camPuts(if (gpt_running) "RUN" else "DEAD");

    var rst_err = ra8_board_camera_reset();
    if (rst_err == k_ra8_ok) {
        rst_err = sensorBind();
    }

    busScan();

    var chip: u16 = 0;
    const id_ok = rst_err == k_ra8_ok and fw_ov5640_probe(&s_camera_sensor, &chip) == k_ra8_ok;
    @as(*volatile u32, @ptrCast(&g_cam_chipid)).* = chip;
    camPuts(" chipid=");
    camPutHex(chip, 4);
    camPuts(" xclk=OK rst=");
    camPuts(if (rst_err == k_ra8_ok) "OK" else "ERR");
    camPuts(" sccb=");
    camPuts(if (id_ok) "OK" else "ERR");

    if (!id_ok) {
        camPuts(" verdict=FAIL\r\n");
        return;
    }

    captureAndVerdict();
}

pub fn main() void {
    if (bringup() != k_ra8_ok) {
        camPuts("cam: bringup ERROR verdict=FAIL\r\n");
        park();
    }
    ra8_isr_globals_enable();
    runCamera();
    park();
}
