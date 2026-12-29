//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig buffer-to-buffer DEFLATE/zlib compression and decompression backed
//! directly by `fw_deflate` with caller-provided scratch memory.

const std = @import("std");
const fw_deflate = @import("fw_deflate");

pub const Error = error{
    ScratchTooSmall,
    OutputTooSmall,
    CorruptStream,
    Busy,
};

pub const Ra8Err = u16;
const ok: Ra8Err = 0;
const fail: Ra8Err = 0x101;
const err_no_mem: Ra8Err = 0x102;
const err_invalid_size: Ra8Err = 0x105;
const err_null_ptr: Ra8Err = 0x504;

/// Minimum caller-supplied scratch buffer size in bytes (aligned to `@alignOf(fw_deflate.Deflater)`).
pub const scratch_bytes: u32 = @sizeOf(fw_deflate.Deflater);
pub const scratch_align: u32 = @alignOf(fw_deflate.Deflater);

/// Compatibility alias for `libs/core/ra8_io` until Wave 2 migrates `ra8_io`.
pub const ra8_compress_scratch_bytes: u32 = scratch_bytes;

var decompress_busy: std.atomic.Value(bool) = .init(false);
var decompress_inflater: fw_deflate.Inflater = .{};

/// Return the minimum compressor scratch size in bytes.
pub fn scratchSize() u32 {
    return scratch_bytes;
}

fn deflaterFromScratch(scratch: []u8) Error!*fw_deflate.Deflater {
    const base_addr = @intFromPtr(scratch.ptr);
    const aligned_addr = std.mem.alignForward(usize, base_addr, scratch_align);
    const pad = aligned_addr - base_addr;
    if (pad > scratch.len or scratch.len - pad < scratch_bytes) {
        return error.ScratchTooSmall;
    }
    return @ptrFromInt(aligned_addr);
}

fn mapDeflateErr(err: fw_deflate.deflate.DeflateError) Error {
    return switch (err) {
        error.OutputTooSmall => error.OutputTooSmall,
        error.AlreadyFinished => error.CorruptStream,
    };
}

/// Raw RFC 1951 DEFLATE compression into `out` using caller-supplied `scratch`.
pub fn compress(src: []const u8, out: []u8, scratch: []u8) Error!usize {
    const deflater = try deflaterFromScratch(scratch);
    return fw_deflate.deflateSliceWith(deflater, src, out, .{}) catch |e| return mapDeflateErr(e);
}

/// RFC 1950 zlib-wrapped DEFLATE compression into `out` using caller-supplied `scratch`.
pub fn compressZlib(src: []const u8, out: []u8, scratch: []u8) Error!usize {
    const deflater = try deflaterFromScratch(scratch);
    return fw_deflate.zlibCompressWith(deflater, src, out, .{}) catch |e| return mapDeflateErr(e);
}

/// Raw RFC 1951 DEFLATE decompression using a caller-provided `Inflater`.
pub fn decompressWith(inflater: *fw_deflate.Inflater, src: []const u8, out: []u8) Error!usize {
    const res = fw_deflate.inflateSliceWith(inflater, src, out) catch |e| switch (e) {
        error.OutputTooSmall => return error.OutputTooSmall,
        else => return error.CorruptStream,
    };
    return res.written;
}

/// Raw RFC 1951 DEFLATE decompression using the module-static `Inflater` (keeps ARM stacks small).
pub fn decompress(src: []const u8, out: []u8) Error!usize {
    if (decompress_busy.cmpxchgStrong(false, true, .acquire, .monotonic) != null) {
        return error.Busy;
    }
    defer decompress_busy.store(false, .release);
    return decompressWith(&decompress_inflater, src, out);
}

/// Map `Error` to RA8 error code for `ra8_io` compatibility.
pub fn toErrCode(err: Error) Ra8Err {
    return switch (err) {
        error.ScratchTooSmall => err_invalid_size,
        error.OutputTooSmall => err_no_mem,
        error.CorruptStream, error.Busy => fail,
    };
}

/// Direct Zig compatibility wrappers (zero `extern fn` / archive bridge).
pub const abi = struct {
    pub fn fw_compress(
        src: ?[*]const u8,
        src_len: u32,
        out: ?[*]u8,
        out_cap: u32,
        scratch: ?*anyopaque,
        scratch_len: u32,
        out_len: ?*u32,
    ) Ra8Err {
        return compressRawAbi(src, src_len, out, out_cap, scratch, scratch_len, out_len);
    }

    pub fn ra8_decompress(
        src: ?[*]const u8,
        src_len: u32,
        out: ?[*]u8,
        out_cap: u32,
        out_len: ?*u32,
    ) Ra8Err {
        return decompressRawAbi(src, src_len, out, out_cap, out_len);
    }
};

pub fn compressRawAbi(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) Ra8Err {
    const src_ptr = src orelse return err_null_ptr;
    const out_ptr = out orelse return err_null_ptr;
    const scratch_ptr = scratch orelse return err_null_ptr;
    const out_len_ptr = out_len orelse return err_null_ptr;
    const scratch_slice: [*]u8 = @ptrCast(scratch_ptr);
    const written = compress(
        src_ptr[0..src_len],
        out_ptr[0..out_cap],
        scratch_slice[0..scratch_len],
    ) catch |e| return toErrCode(e);
    out_len_ptr.* = @intCast(written);
    return ok;
}

pub fn decompressRawAbi(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) Ra8Err {
    const src_ptr = src orelse return err_null_ptr;
    const out_ptr = out orelse return err_null_ptr;
    const out_len_ptr = out_len orelse return err_null_ptr;
    const written = decompress(
        src_ptr[0..src_len],
        out_ptr[0..out_cap],
    ) catch |e| return toErrCode(e);
    out_len_ptr.* = @intCast(written);
    return ok;
}

test "compress and decompress round-trip" {
    const testing = std.testing;
    const payload = "hello ra8 compress hello ra8 compress hello ra8 compress";
    var scratch: [scratch_bytes]u8 align(scratch_align) = undefined;
    var compressed: [256]u8 = undefined;
    var restored: [256]u8 = undefined;

    const comp_len = try compress(payload, &compressed, &scratch);
    try testing.expect(comp_len > 0);
    try testing.expect(comp_len < payload.len);

    const rest_len = try decompress(compressed[0..comp_len], &restored);
    try testing.expectEqualStrings(payload, restored[0..rest_len]);
}

// ---- Inlined from tests/fw_compress.zig ----
const fw_compress = @This();

const payload_bytes: usize = 4096;
const out_bytes: usize = 8192;
const seed_mul: usize = 31;
const pattern_mod: usize = 7;
const zlib_cmf: u8 = 0x78;

var payload_buf: [payload_bytes]u8 = @splat(0);
var packed_buf: [out_bytes]u8 = @splat(0);
var restored_buf: [payload_bytes]u8 = @splat(0);
var scratch_buf: [fw_compress.scratch_bytes]u8 align(fw_compress.scratch_align) = @splat(0);

fn fillPayload() void {
    for (0..payload_bytes) |i| {
        payload_buf[i] = @intCast((i * seed_mul) % pattern_mod);
    }
}

test "compress round-trip" {
    fillPayload();

    const packed_len = try fw_compress.compress(&payload_buf, &packed_buf, &scratch_buf);
    try std.testing.expect(packed_len > 0);
    try std.testing.expect(packed_len < payload_bytes);

    const restored_len = try fw_compress.decompress(packed_buf[0..packed_len], &restored_buf);
    try std.testing.expectEqual(payload_bytes, restored_len);
    try std.testing.expectEqualSlices(u8, &payload_buf, restored_buf[0..restored_len]);
}

test "zlib compress round-trip" {
    fillPayload();

    const packed_len = try fw_compress.compressZlib(&payload_buf, &packed_buf, &scratch_buf);
    try std.testing.expect(packed_len > 0);
    try std.testing.expectEqual(zlib_cmf, packed_buf[0]);

    var inflater: fw_deflate.Inflater = .{};
    const restored = try fw_deflate.zlibDecompressWith(&inflater, packed_buf[0..packed_len], &restored_buf);
    try std.testing.expectEqual(payload_bytes, restored.written);
    try std.testing.expectEqualSlices(u8, &payload_buf, &restored_buf);
}

test "compress rejects undersized scratch" {
    fillPayload();
    try std.testing.expectEqual(fw_compress.scratch_bytes, fw_compress.scratchSize());
    try std.testing.expectError(
        error.ScratchTooSmall,
        fw_compress.compress(&payload_buf, &packed_buf, scratch_buf[0 .. fw_compress.scratch_bytes - 1]),
    );
    try std.testing.expectError(
        error.ScratchTooSmall,
        fw_compress.compressZlib(&payload_buf, &packed_buf, scratch_buf[0 .. fw_compress.scratch_bytes - 1]),
    );
}

test "compress overflow and decompress validation" {
    fillPayload();
    var tiny: [4]u8 = @splat(0);
    try std.testing.expectError(
        error.OutputTooSmall,
        fw_compress.compress(&payload_buf, &tiny, &scratch_buf),
    );

    const packed_len = try fw_compress.compress(&payload_buf, &packed_buf, &scratch_buf);
    var small: [8]u8 = @splat(0);
    try std.testing.expectError(
        error.OutputTooSmall,
        fw_compress.decompress(packed_buf[0..packed_len], &small),
    );
}
