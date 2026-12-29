// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig CEU & camera test helpers for `tests/misc/tests/ra8_{camera,ceu}*.zig`.

const fw_core = @import("fw_core");
const err = fw_core.err;
const hal = @import("ra8_hal");
const board = @import("ra8_board_ek_ra8d2");
const ra8_io = @import("ra8_io");
const fw_jpeg = @import("fw_jpeg");
const mocks = @import("ra8_test_mocks");

pub const Ra8Err = err.Err;
pub const ok = err.ok;
pub const no_mem = err.no_mem;
pub const invalid_arg = err.invalid_arg;
pub const invalid_state = err.invalid_state;
pub const invalid_size = err.invalid_size;
pub const not_supported = err.not_supported;
pub const busy = err.busy;
pub const not_initialized = err.not_initialized;
pub const hw_timeout = err.hw_timeout;
pub const hw_error = err.hw_error;
pub const gpio_conflict = err.gpio_conflict;
pub const null_ptr = err.null_ptr;

pub const ra8_fake_mmap_reset = mocks.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = mocks.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = mocks.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = mocks.ra8_fake_mmio_satisfy_after;
pub const ra8_mstp_init = hal.abi.ra8_mstp_init;
pub const ra8_cgc_get_clock_hz = hal.abi.ra8_cgc_get_clock_hz;

pub const Ra8PortPin = u16;
pub const ra8_clock_id_pclkd: u8 = 6;
pub const ra8_psel_ceu: u8 = 0x0F;
pub inline fn RA8_PIN(port: anytype, pin: anytype) Ra8PortPin {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}
pub inline fn RA8_PIN_PORT(p: anytype) u8 {
    return @intCast((@as(u16, @intCast(p)) >> 8) & 0xFF);
}
pub inline fn RA8_PIN_PIN(p: anytype) u8 {
    return @intCast(@as(u16, @intCast(p)) & 0xFF);
}

pub const ra8_board_cam_d0: Ra8PortPin = board.camera.pins.d0;
pub const ra8_board_cam_d7: Ra8PortPin = board.camera.pins.d7;
pub const ra8_board_cam_pclk: Ra8PortPin = board.camera.pins.pclk;
pub const ra8_board_cam_hsync: Ra8PortPin = board.camera.pins.hsync;
pub const ra8_board_cam_vsync: Ra8PortPin = board.camera.pins.vsync;
pub const ra8_board_cam_xclk: Ra8PortPin = board.camera.pins.xclk;
pub const ra8_board_cam_rst: Ra8PortPin = board.camera.pins.rst;
pub const ra8_board_camera_i2c_channel: u8 = 1;
pub const ra8_board_camera_xclk_start = board.camera.xclkStart;
pub const ra8_board_camera_select_parallel = board.camera.selectParallel;
pub const ra8_board_camera_route_parallel_pins = board.camera.routeParallelPins;
pub const ra8_board_camera_reset = board.camera.reset;

pub const Ra8IoStream = ra8_io.Stream;
pub const Ra8IoStreamRamState = extern struct {
    buf: ?[*]u8 = null,
    cap: u32 = 0,
    used: u32 = 0,
};
pub const ra8_io_stream_ram_init = ra8_io.abi.ra8_io_stream_ram_init;

pub const ra8_jpeg_sw_quality_default: u8 = 75;
pub const fw_jpeg_sw_get_dimensions = fw_jpeg.getDimensionsCode;

// Camera, CEU, and DRW
pub const FwCameraFormat = u8;
pub const ra8_camera_format_rgb888: FwCameraFormat = 0;
pub const ra8_camera_format_uyvy422: FwCameraFormat = 1;
pub const ra8_camera_format_jpeg: FwCameraFormat = 2;

pub const FwCameraSourceInfo = extern struct {
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: FwCameraFormat = 0,
};

pub const FwCameraCodecJpegSwCfg = extern struct {
    rgb_workspace: ?[*]u8 = null,
    rgb_workspace_capacity: u32 = 0,
    output_width: u16 = 0,
    output_height: u16 = 0,
    quality: u8 = 0,
};

pub const FwCameraCodecJpegSwState = extern struct {
    cfg: FwCameraCodecJpegSwCfg = .{},
};

pub const Ra8CeuCaptureFormat = u8;
pub const ra8_ceu_fmt_image_capture: Ra8CeuCaptureFormat = 0;
pub const ra8_ceu_fmt_data_synchronous: Ra8CeuCaptureFormat = 1;
pub const ra8_ceu_fmt_data_enable: Ra8CeuCaptureFormat = 2;

pub const Ra8CeuCaptureMode = u8;
pub const ra8_ceu_capture_single: Ra8CeuCaptureMode = 0;
pub const ra8_ceu_capture_continuous: Ra8CeuCaptureMode = 1;

pub const Ra8CeuDataBus = u8;
pub const ra8_ceu_bus_8_bit: Ra8CeuDataBus = 0;
pub const ra8_ceu_bus_16_bit: Ra8CeuDataBus = 1;

pub const Ra8CeuPolarity = u8;
pub const ra8_ceu_pol_high_active: Ra8CeuPolarity = 0;
pub const ra8_ceu_pol_low_active: Ra8CeuPolarity = 1;

pub const Ra8CeuEdge = u8;
pub const ra8_ceu_edge_rising: Ra8CeuEdge = 0;
pub const ra8_ceu_edge_falling: Ra8CeuEdge = 1;

pub const Ra8CeuInputOrder = u8;
pub const ra8_ceu_input_cb0_y0_cr0_y1: Ra8CeuInputOrder = 0;
pub const ra8_ceu_input_cr0_y0_cb0_y1: Ra8CeuInputOrder = 1;
pub const ra8_ceu_input_y0_cb0_y1_cr0: Ra8CeuInputOrder = 2;
pub const ra8_ceu_input_y0_cr0_y1_cb0: Ra8CeuInputOrder = 3;

pub const Ra8CeuOutputFormat = u8;
pub const ra8_ceu_output_ycbcr_420: Ra8CeuOutputFormat = 0;
pub const ra8_ceu_output_ycbcr_422: Ra8CeuOutputFormat = 1;

pub const Ra8CeuBurstMode = u8;
pub const ra8_ceu_burst_32: Ra8CeuBurstMode = 0;
pub const ra8_ceu_burst_64: Ra8CeuBurstMode = 1;
pub const ra8_ceu_burst_128: Ra8CeuBurstMode = 2;
pub const ra8_ceu_burst_256: Ra8CeuBurstMode = 3;

pub const Ra8CeuFieldSelect = u8;
pub const ra8_ceu_field_immediate: Ra8CeuFieldSelect = 0;
pub const ra8_ceu_field_top: Ra8CeuFieldSelect = 1;
pub const ra8_ceu_field_bottom: Ra8CeuFieldSelect = 2;

pub const Ra8CeuPlane = u8;
pub const ra8_ceu_plane_a: Ra8CeuPlane = 0;
pub const ra8_ceu_plane_b: Ra8CeuPlane = 1;

pub const Ra8CeuByteSwap = extern struct {
    swap_8_bit: bool = false,
    swap_16_bit: bool = false,
    swap_32_bit: bool = false,
};

pub const Ra8CeuEdgeInfo = extern struct {
    data: Ra8CeuEdge = 0,
    hsync: Ra8CeuEdge = 0,
    vsync: Ra8CeuEdge = 0,
    field: Ra8CeuEdge = 0,
};

pub const Ra8CeuScale = extern struct {
    h_mantissa: u16 = 0,
    h_fraction: u16 = 0,
    v_mantissa: u16 = 0,
    v_fraction: u16 = 0,
    h_output_clip: u16 = 0,
    v_output_clip: u16 = 0,
};

pub const Ra8CeuConfig = extern struct {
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
    capture_format: Ra8CeuCaptureFormat = 0,
    capture_mode: Ra8CeuCaptureMode = 0,
    data_bus: Ra8CeuDataBus = 0,
    hsync_polarity: Ra8CeuPolarity = 0,
    vsync_polarity: Ra8CeuPolarity = 0,
    field_polarity: Ra8CeuPolarity = 0,
    input_order: Ra8CeuInputOrder = 0,
    output_format: Ra8CeuOutputFormat = 0,
    burst_mode: Ra8CeuBurstMode = 0,
    first_field: Ra8CeuFieldSelect = 0,
    edge: Ra8CeuEdgeInfo = .{},
    byte_swap: Ra8CeuByteSwap = .{},
    scale: Ra8CeuScale = .{},
    interlace: bool = false,
    one_field_only: bool = false,
    bundle_write: bool = false,
    low_pass_filter: bool = false,
    image_area_size: u32 = 0,
};

pub const Ra8CeuStatus = extern struct {
    events: u32 = 0,
    data_size: u32 = 0,
    capturing: bool = false,
    reset_in_flight: bool = false,
    active_plane: Ra8CeuPlane = 0,
    top_field: bool = false,
};

pub const Ra8CeuBuffers = extern struct {
    y_top: ?[*]u8 = null,
    c_top: ?[*]u8 = null,
    y_bottom: ?[*]u8 = null,
    c_bottom: ?[*]u8 = null,
    y_top_2: ?[*]u8 = null,
    c_top_2: ?[*]u8 = null,
    y_bottom_2: ?[*]u8 = null,
    c_bottom_2: ?[*]u8 = null,
    bundle_size_bytes: u32 = 0,
};

pub const Ra8CeuEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const FwCameraSourceCeuCfg = extern struct {
    ceu: Ra8CeuConfig = .{},
    output: FwCameraSourceInfo = .{},
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
};

pub const FwCameraSourceCeuState = extern struct {
    info: FwCameraSourceInfo = .{},
    capture_format: Ra8CeuCaptureFormat = 0,
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
    last_events: u32 = 0,
    initialized: bool = false,
};

pub const ra8_ceu_capture_stop = hal.direct.ra8_ceu_capture_stop;
pub const ra8_ceu_exit_stop = hal.direct.ra8_ceu_exit_stop;
pub const fw_camera_source_ceu_get_last_events = hal.abi.fw_camera_source_ceu_get_last_events;
pub const ra8_ceu_attach_handler = hal.abi.ra8_ceu_attach_handler;
pub const ra8_ceu_bundle_size_set = hal.abi.ra8_ceu_bundle_size_set;
pub const ra8_ceu_byte_swap_set = hal.abi.ra8_ceu_byte_swap_set;
pub const ra8_ceu_capture_arm = hal.abi.ra8_ceu_capture_arm;
pub const ra8_ceu_capture_disarm = hal.abi.ra8_ceu_capture_disarm;
pub const ra8_ceu_capture_mode_set = hal.abi.ra8_ceu_capture_mode_set;
pub const ra8_ceu_capture_start = hal.abi.ra8_ceu_capture_start;
pub const ra8_ceu_capture_start_ex = hal.abi.ra8_ceu_capture_start_ex;
pub const ra8_ceu_clear_status = hal.abi.ra8_ceu_clear_status;
pub const ra8_ceu_data_size_get = hal.abi.ra8_ceu_data_size_get;
pub const ra8_ceu_deinit = hal.abi.ra8_ceu_deinit;
pub const ra8_ceu_dispatch = hal.abi.ra8_ceu_dispatch;
pub const ra8_ceu_dma_pump = hal.abi.ra8_ceu_dma_pump;
pub const ra8_ceu_enter_stop = hal.abi.ra8_ceu_enter_stop;
pub const ra8_ceu_firewall_set = hal.abi.ra8_ceu_firewall_set;
pub const ra8_ceu_frame_drop_set = hal.abi.ra8_ceu_frame_drop_set;
pub const ra8_ceu_get_status = hal.abi.ra8_ceu_get_status;
pub const ra8_ceu_init = hal.abi.ra8_ceu_init;
pub const ra8_ceu_interrupts_set = hal.abi.ra8_ceu_interrupts_set;
pub const ra8_ceu_low_pass_set = hal.abi.ra8_ceu_low_pass_set;
pub const ra8_ceu_plane_b_program = hal.abi.ra8_ceu_plane_b_program;
pub const ra8_ceu_plane_swap_force = hal.abi.ra8_ceu_plane_swap_force;
pub const ra8_ceu_reset = hal.abi.ra8_ceu_reset;
pub const ra8_ceu_set_dma_buffer = hal.abi.ra8_ceu_set_dma_buffer;
pub const ra8_ceu_status_snapshot = hal.abi.ra8_ceu_status_snapshot;
