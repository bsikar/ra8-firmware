//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig baseline JPEG decoder entry points over `fw_jpeg` internal units.

const bitreader = @import("bitreader");
const dec_ctx = @import("dec_ctx");
const dims = @import("dims");
const huffdec = @import("huffdec");
const stream = @import("stream");
const whole = @import("whole");

pub const Error = enum(u16) {
    ok = 0,
    invalid_size = 0x105,
    not_supported = 0x107,
    protocol_error = 0x406,
    null_ptr = 0x504,
};

pub const Dimensions = struct {
    width: u16,
    height: u16,
};

pub const BitReader = bitreader.BitReader;
pub const Table = huffdec.Table;
pub const PullFn = stream.PullFn;
pub const GeomFn = stream.GeomFn;
pub const RowsFn = stream.RowsFn;

const tag: [*:0]const u8 = "JPEG_SW";
const logEmitError = @import("fw_core").log.emitError;
const read_failed: i32 = -1;

fn mapErr(err: dec_ctx.Error) u16 {
    return @backingInt(switch (err) {
        dec_ctx.Error.InvalidSize => Error.invalid_size,
        dec_ctx.Error.Unsupported => Error.not_supported,
        dec_ctx.Error.Protocol => Error.protocol_error,
    });
}

fn nullPtr(message: [*:0]const u8) u16 {
    logEmitError(tag, message);
    return @backingInt(Error.null_ptr);
}

var whole_ctx: dec_ctx.Ctx = .{};

/// Decode a complete in-memory baseline JPEG into RGB888 (returns `Dimensions`).
pub fn decodeSlice(jpeg: []const u8, out: []u8) dec_ctx.Error!Dimensions {
    if (jpeg.len < whole.min_stream_len) return error.InvalidSize;
    const found = try whole.decode(&whole_ctx, jpeg, out);
    return .{ .width = found.width, .height = found.height };
}

/// Decode a complete in-memory JPEG into RGB888 (error-code form).
pub fn decodeCode(
    jpeg_buf: ?[*]const u8,
    jpeg_len: u32,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) u16 {
    const src = jpeg_buf orelse return nullPtr("jpeg_buf is NULL");
    const dst = out_buf orelse return nullPtr("out_buf is NULL");
    const width = out_w orelse return nullPtr("out_w is NULL");
    const height = out_h orelse return nullPtr("out_h is NULL");

    if (jpeg_len < whole.min_stream_len) return @backingInt(Error.invalid_size);
    const found = whole.decode(&whole_ctx, src[0..jpeg_len], dst[0..out_buf_len]) catch |err| return mapErr(err);
    width.* = found.width;
    height.* = found.height;
    return @backingInt(Error.ok);
}

var stripe_state: stream.State = undefined;

/// Decode a JPEG pulled from a byte source, emitting one MCU row at a time.
pub fn decodeStripesCode(
    pull: ?stream.PullFn,
    pull_ctx: ?*anyopaque,
    window: ?[*]u8,
    window_cap: u32,
    on_geom: ?stream.GeomFn,
    on_rows: ?stream.RowsFn,
    cb_ctx: ?*anyopaque,
) u16 {
    const source = pull orelse return nullPtr("pull must not be nullptr");
    const buffer = window orelse return nullPtr("window must not be nullptr");
    const geometry = on_geom orelse return nullPtr("on_geom must not be nullptr");
    const sink = on_rows orelse return nullPtr("on_rows must not be nullptr");

    if (window_cap < stream.Limit.min_window) return @backingInt(Error.invalid_size);

    stripe_state = .{
        .pull = source,
        .pull_ctx = pull_ctx,
        .window = buffer[0..window_cap],
        .on_rows = sink,
        .cb_ctx = cb_ctx,
    };

    stream.decode(&stripe_state, geometry) catch |err| switch (err) {
        stream.Error.Callback => return stripe_state.callback_err,
        else => |parse_err| return mapErr(@errorCast(parse_err)),
    };
    return @backingInt(Error.ok);
}

/// Read a JPEG's pixel dimensions without decoding it. Re-entrant.
pub fn probeDimensions(jpeg: []const u8) dec_ctx.Error!Dimensions {
    if (jpeg.len < dims.min_stream_len) return error.InvalidSize;
    const found = dims.probe(jpeg) catch |err| switch (err) {
        dims.Error.Unsupported => return error.Unsupported,
        dims.Error.Protocol => return error.Protocol,
    };
    return .{ .width = found.width, .height = found.height };
}

/// Read a JPEG's pixel dimensions without decoding it (error-code form).
pub fn getDimensionsCode(
    jpeg_buf: ?[*]const u8,
    jpeg_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) u16 {
    const buf = jpeg_buf orelse return nullPtr("jpeg_buf is NULL");
    const width = out_w orelse return nullPtr("out_w is NULL");
    const height = out_h orelse return nullPtr("out_h is NULL");

    if (jpeg_len < dims.min_stream_len) return @backingInt(Error.invalid_size);
    const found = dims.probe(buf[0..jpeg_len]) catch |err| switch (err) {
        dims.Error.Unsupported => return @backingInt(Error.not_supported),
        dims.Error.Protocol => return @backingInt(Error.protocol_error),
    };
    width.* = found.width;
    height.* = found.height;
    return @backingInt(Error.ok);
}

/// Take `n` bits from the entropy stream. -1 when the stream is exhausted.
pub fn brGetBits(br: *bitreader.BitReader, n: u8) i32 {
    const bits = br.getBits(n) orelse return read_failed;
    return @intCast(bits);
}

/// Derive canonical codes and lookup tables from BITS and VALS.
pub fn htabBuild(h: *huffdec.Table) void {
    h.build();
}

/// Read one Huffman symbol. -1 on a malformed or truncated code.
pub fn htabDecode(br: *bitreader.BitReader, h: *const huffdec.Table) i32 {
    const symbol = h.decode(br) orelse return read_failed;
    return @intCast(symbol);
}
