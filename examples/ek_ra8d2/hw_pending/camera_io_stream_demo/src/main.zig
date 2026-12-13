//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_camera_io demo: move one encoded frame through a codec into an ra8_io sink.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_ra8_err_no_mem: u16 = 0x102;
const k_ra8_err_invalid_state: u16 = 0x104;
const k_ra8_err_null_ptr: u16 = 0x504;
const k_camera_format_jpeg: u8 = 2;

const k_uart_chan: u8 = 8;
const k_console_baud: u32 = 115_200;
const k_frame_bytes: u32 = 64;
const k_width: u16 = 16;
const k_height: u16 = 16;
const k_marker_hi: u8 = 0xFF;
const k_soi_lo: u8 = 0xD8;
const k_eoi_lo: u8 = 0xD9;
const k_fill_seed: u32 = 0x41;
const k_fill_step: u32 = 7;
const k_marker_len: u32 = 2;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const IoStream = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const IoStreamUartState = extern struct {
    channel: u8 = 0,
};

const IoStreamRamState = extern struct {
    buf: ?[*]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};

const CameraBuffer = extern struct {
    data: ?[*]u8 = null,
    capacity: u32 = 0,
};

const CameraFrame = extern struct {
    data: ?[*]const u8 = null,
    bytes: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

const CameraSourceInfo = extern struct {
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

const CameraSource = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const CameraCodec = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const CameraSourceMemoryState = extern struct {
    frame: CameraFrame = .{},
};

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32;
extern fn ra8_log_init() void;
extern fn ra8_io_stream_uart_init(s: *IoStream, state: *IoStreamUartState, channel: u8) u16;
extern fn ra8_io_log_attach(s: *IoStream) u16;
extern fn ra8_io_stream_puts(s: *IoStream, str: [*:0]const u8) u16;
extern fn ra8_io_stream_put_u32(s: *IoStream, value: u32) u16;
extern fn ra8_io_stream_ram_init(
    s: *IoStream,
    state: *IoStreamRamState,
    buf: [*]u8,
    cap: u32,
) u16;
extern fn ra8_io_stream_ram_used(state: *const IoStreamRamState, out_used: *u32) u16;
extern fn ra8_sci_flush(channel: u8) u16;
extern fn ra8_camera_source_memory_init(
    source: *CameraSource,
    state: *CameraSourceMemoryState,
    frame: *const CameraFrame,
) u16;
extern fn ra8_camera_source_get_info(source: *CameraSource, out_info: *CameraSourceInfo) u16;
extern fn ra8_camera_source_capture(
    source: *CameraSource,
    buffer: *const CameraBuffer,
    out_frame: *CameraFrame,
) u16;
extern fn ra8_camera_codec_passthrough_init(codec: *CameraCodec) u16;
extern fn ra8_camera_codec_encode_to_stream(
    codec: *CameraCodec,
    input: *const CameraFrame,
    output_buffer: *const CameraBuffer,
    stream: ?*IoStream,
    out_written: *u32,
) u16;

var s_frame_store: [k_frame_bytes]u8 = @splat(0);
var s_capture: [k_frame_bytes]u8 = @splat(0);
var s_sink_store: [k_frame_bytes]u8 = @splat(0);
var s_uart: IoStream = .{};
var s_uart_state: IoStreamUartState = .{};

fn print(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn buildFrame() void {
    const last = k_frame_bytes - 1;
    for (0..k_frame_bytes) |i| {
        s_frame_store[i] = @truncate(k_fill_seed + (@as(u32, @intCast(i)) * k_fill_step));
    }
    s_frame_store[0] = k_marker_hi;
    s_frame_store[1] = k_soi_lo;
    s_frame_store[last - 1] = k_marker_hi;
    s_frame_store[last] = k_eoi_lo;
}

fn frameView() CameraFrame {
    return .{
        .data = &s_frame_store,
        .bytes = k_frame_bytes,
        .stride_bytes = 0,
        .width = k_width,
        .height = k_height,
        .format = k_camera_format_jpeg,
    };
}

fn captureLeg(out_frame: *CameraFrame) u16 {
    const replay = frameView();
    var source = CameraSource{};
    var state = CameraSourceMemoryState{};
    const bind_err = ra8_camera_source_memory_init(&source, &state, &replay);
    if (bind_err != k_ra8_ok) return bind_err;

    var info = CameraSourceInfo{};
    const info_err = ra8_camera_source_get_info(&source, &info);
    if (info_err != k_ra8_ok) return info_err;
    if (info.format != k_camera_format_jpeg or
        info.width != k_width or
        info.height != k_height or
        info.frame_bytes_max < k_frame_bytes)
    {
        return k_ra8_err_invalid_state;
    }

    const capture = CameraBuffer{ .data = &s_capture, .capacity = k_frame_bytes };
    const capture_err = ra8_camera_source_capture(&source, &capture, out_frame);
    if (capture_err != k_ra8_ok) return capture_err;
    if (out_frame.data != @as(?[*]const u8, &s_capture) or
        out_frame.bytes != k_frame_bytes or
        !std.mem.eql(u8, &s_capture, &s_frame_store))
    {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn streamLeg(codec: *CameraCodec, frame: *const CameraFrame) u16 {
    var sink = IoStream{};
    var sink_state = IoStreamRamState{};
    const sink_err = ra8_io_stream_ram_init(&sink, &sink_state, &s_sink_store, k_frame_bytes);
    if (sink_err != k_ra8_ok) return sink_err;

    const zero_copy = CameraBuffer{};
    var written: u32 = 0;
    const bridge_err = ra8_camera_codec_encode_to_stream(codec, frame, &zero_copy, &sink, &written);
    if (bridge_err != k_ra8_ok) return bridge_err;

    var used: u32 = 0;
    const used_err = ra8_io_stream_ram_used(&sink_state, &used);
    if (used_err != k_ra8_ok) return used_err;
    if (written != k_frame_bytes or used != k_frame_bytes or !std.mem.eql(u8, &s_sink_store, &s_frame_store)) {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn refusalLegs(codec: *CameraCodec, frame: *const CameraFrame) u16 {
    const zero_copy = CameraBuffer{};
    var written: u32 = k_frame_bytes;
    if (ra8_camera_codec_encode_to_stream(codec, frame, &zero_copy, null, &written) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }

    const short_cap = k_frame_bytes - k_marker_len;
    var sink = IoStream{};
    var sink_state = IoStreamRamState{};
    const sink_err = ra8_io_stream_ram_init(&sink, &sink_state, &s_sink_store, short_cap);
    if (sink_err != k_ra8_ok) return sink_err;

    written = 0;
    if (ra8_camera_codec_encode_to_stream(codec, frame, &zero_copy, &sink, &written) != k_ra8_err_no_mem) {
        return k_ra8_err_invalid_state;
    }
    if (written != short_cap) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn runDemo() u16 {
    buildFrame();
    @memset(&s_capture, 0);
    @memset(&s_sink_store, 0);

    var captured = CameraFrame{};
    const capture_err = captureLeg(&captured);
    if (capture_err != k_ra8_ok) return capture_err;

    var codec = CameraCodec{};
    const codec_err = ra8_camera_codec_passthrough_init(&codec);
    if (codec_err != k_ra8_ok) return codec_err;

    const stream_err = streamLeg(&codec, &captured);
    if (stream_err != k_ra8_ok) return stream_err;
    return refusalLegs(&codec, &captured);
}

pub export fn main() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_console_baud };
    var bringup_out = BringupOut{};
    _ = ra8_board_bringup(&bringup_cfg, &bringup_out);
    ra8_log_init();
    _ = ra8_io_stream_uart_init(&s_uart, &s_uart_state, k_uart_chan);
    _ = ra8_io_log_attach(&s_uart);
    print("camera_io_stream_demo: boot\r\n");

    const err = runDemo();
    if (err == k_ra8_ok) {
        print("camera_io_stream_demo: bridge PASS\r\n");
    } else {
        print("camera_io_stream_demo: bridge FAIL err ");
        _ = ra8_io_stream_put_u32(&s_uart, err);
        print("\r\n");
    }

    _ = ra8_sci_flush(k_uart_chan);
    while (true) {}
}
