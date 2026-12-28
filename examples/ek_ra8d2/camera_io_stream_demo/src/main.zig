//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! fw_camera_io demo: move one encoded frame through a codec into an ra8_io sink.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const camera = @import("fw_camera");
const camera_io = @import("fw_camera_io");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_no_mem: u16 = core.err.no_mem;
const k_ra8_err_invalid_state: u16 = core.err.invalid_state;
const k_ra8_err_null_ptr: u16 = core.err.null_ptr;
const camera_format_jpeg: u8 = 2;

const uart_chan: u8 = 8;
const console_baud_val: u32 = 115_200;
const frame_bytes: u32 = 64;
const width_val: u16 = 16;
const height_val: u16 = 16;
const marker_hi: u8 = 0xFF;
const soi_lo: u8 = 0xD8;
const eoi_lo: u8 = 0xD9;
const fill_seed: u32 = 0x41;
const fill_step: u32 = 7;
const marker_len: u32 = 2;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;
const IoStream = io.Stream;
const IoStreamUartState = io.StreamUartState;

const IoStreamRamState = extern struct {
    buf: ?[*]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};

const CameraBuffer = camera.Buffer;
const CameraFrame = camera.Frame;
const CameraSourceInfo = camera.Info;
const CameraSource = camera.Source;
const CameraCodec = camera.Codec;
const CameraSourceMemoryState = camera.MemorySourceState;

var frame_store: [frame_bytes]u8 = @splat(0);
var capture_state: [frame_bytes]u8 = @splat(0);
var sink_store: [frame_bytes]u8 = @splat(0);
var uart: IoStream = .{ .iface = null, .ctx = null };
var uart_state: IoStreamUartState = .{};

fn print(text: [:0]const u8) void {
    _ = io.abi.ra8_io_stream_puts(&uart, text.ptr);
}

fn buildFrame() void {
    const last = frame_bytes - 1;
    for (0..frame_bytes) |i| {
        frame_store[i] = @truncate(fill_seed + (@as(u32, @intCast(i)) * fill_step));
    }
    frame_store[0] = marker_hi;
    frame_store[1] = soi_lo;
    frame_store[last - 1] = marker_hi;
    frame_store[last] = eoi_lo;
}

fn frameView() CameraFrame {
    return .{
        .data = &frame_store,
        .bytes = frame_bytes,
        .stride_bytes = 0,
        .width = width_val,
        .height = height_val,
        .format = camera_format_jpeg,
    };
}

fn captureLeg(out_frame: *CameraFrame) u16 {
    const replay = frameView();
    var source = CameraSource{};
    var state = CameraSourceMemoryState{};
    const bind_err = camera.fw_camera_source_memory_init(&source, &state, &replay);
    if (bind_err != k_ra8_ok) return bind_err;

    var info = CameraSourceInfo{};
    const info_err = camera.fw_camera_source_get_info(&source, &info);
    if (info_err != k_ra8_ok) return info_err;
    if (info.format != camera_format_jpeg or
        info.width != width_val or
        info.height != height_val or
        info.frame_bytes_max < frame_bytes)
    {
        return k_ra8_err_invalid_state;
    }

    const capture = CameraBuffer{ .data = &capture_state, .capacity = frame_bytes };
    const capture_err = camera.fw_camera_source_capture(&source, &capture, out_frame);
    if (capture_err != k_ra8_ok) return capture_err;
    if (out_frame.data != @as(?[*]const u8, &capture_state) or
        out_frame.bytes != frame_bytes or
        !std.mem.eql(u8, &capture_state, &frame_store))
    {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn streamLeg(codec: *CameraCodec, frame: *const CameraFrame) u16 {
    var sink = IoStream{ .iface = null, .ctx = null };
    var sink_state = IoStreamRamState{};
    const sink_err = io.abi.ra8_io_stream_ram_init(&sink, &sink_state, &sink_store, frame_bytes);
    if (sink_err != k_ra8_ok) return sink_err;

    const zero_copy = CameraBuffer{};
    var written: u32 = 0;
    const bridge_err = camera_io.fw_camera_codec_encode_to_stream(@ptrCast(codec), @ptrCast(frame), @ptrCast(&zero_copy), &sink, &written);
    if (bridge_err != k_ra8_ok) return bridge_err;

    var used: u32 = 0;
    const used_err = io.abi.ra8_io_stream_ram_used(&sink_state, &used);
    if (used_err != k_ra8_ok) return used_err;
    if (written != frame_bytes or used != frame_bytes or !std.mem.eql(u8, &sink_store, &frame_store)) {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn refusalLegs(codec: *CameraCodec, frame: *const CameraFrame) u16 {
    const zero_copy = CameraBuffer{};
    var written: u32 = frame_bytes;
    if (camera_io.fw_camera_codec_encode_to_stream(@ptrCast(codec), @ptrCast(frame), @ptrCast(&zero_copy), null, &written) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }

    const short_cap = frame_bytes - marker_len;
    var sink = IoStream{ .iface = null, .ctx = null };
    var sink_state = IoStreamRamState{};
    const sink_err = io.abi.ra8_io_stream_ram_init(&sink, &sink_state, &sink_store, short_cap);
    if (sink_err != k_ra8_ok) return sink_err;

    written = 0;
    if (camera_io.fw_camera_codec_encode_to_stream(@ptrCast(codec), @ptrCast(frame), @ptrCast(&zero_copy), &sink, &written) != k_ra8_err_no_mem) {
        return k_ra8_err_invalid_state;
    }
    if (written != short_cap) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn runDemo() u16 {
    buildFrame();
    @memset(&capture_state, 0);
    @memset(&sink_store, 0);

    var captured = CameraFrame{};
    const capture_err = captureLeg(&captured);
    if (capture_err != k_ra8_ok) return capture_err;

    var codec = CameraCodec{};
    const codec_err = camera.fw_camera_codec_passthrough_init(&codec);
    if (codec_err != k_ra8_ok) return codec_err;

    const stream_err = streamLeg(&codec, &captured);
    if (stream_err != k_ra8_ok) return stream_err;
    return refusalLegs(&codec, &captured);
}

pub fn main() void {
    const bringup_cfg = BringupCfg{ .console_baud = console_baud_val };
    var bringup_out = BringupOut{};
    _ = board.bringup.run(&bringup_cfg, &bringup_out);
    core.log.init();
    _ = io.stream.uartInit(&uart, &uart_state, uart_chan);
    _ = io.abi.ra8_io_log_attach(&uart);
    print("camera_io_stream_demo: boot\r\n");

    const err = runDemo();
    if (err == k_ra8_ok) {
        print("camera_io_stream_demo: bridge PASS\r\n");
    } else {
        print("camera_io_stream_demo: bridge FAIL err ");
        _ = io.abi.ra8_io_stream_put_u32(&uart, err);
        print("\r\n");
    }

    _ = hal.abi.ra8_sci_flush(uart_chan);
    while (true) {}
}
