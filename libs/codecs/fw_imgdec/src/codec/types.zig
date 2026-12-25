//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Core vocabulary, limits, pixel layouts, request options, and error set for
//! `fw_imgdec`. Mirrors `libs/codecs/fw_imgdec` format/pixel bitmasks so the
//! C ABI adapter can bind directly into `fw_imgdec_t` without translation.

/// Container format of an encoded image.
pub const Format = enum(u8) {
    jpeg,
    png,
    gif,
    bmp,

    /// Matching `fw_imgdec_format_t` bitmask value.
    pub fn maskBit(self: Format) u32 {
        return switch (self) {
            .jpeg => FormatMask.jpeg,
            .png => FormatMask.png,
            .gif => FormatMask.gif,
            .bmp => FormatMask.bmp,
        };
    }

    /// Convert a single-bit `fw_imgdec_format_t` mask to `Format`.
    pub fn fromMaskBit(bit: u32) ?Format {
        return switch (bit) {
            FormatMask.jpeg => .jpeg,
            FormatMask.png => .png,
            FormatMask.gif => .gif,
            FormatMask.bmp => .bmp,
            else => null,
        };
    }
};

/// `fw_imgdec_format_t` bitmask constants.
pub const FormatMask = struct {
    pub const none: u32 = 0;
    pub const jpeg: u32 = 1 << 0;
    pub const png: u32 = 1 << 1;
    pub const gif: u32 = 1 << 3;
    pub const bmp: u32 = 1 << 4;
    pub const supported: u32 = jpeg | png | gif | bmp;
};

/// Destination pixel layout produced by the decoder.
pub const PixelFormat = enum(u8) {
    /// 1 byte/px luminance using stb_image's integer luma rule:
    /// `(77 * R + 150 * G + 29 * B) >> 8`.
    gray8,
    /// 2 bytes/px little-endian RGB565 (`RRRRRGGG_GGGBBBBB`).
    rgb565,
    /// 3 bytes/px packed R, G, B.
    rgb888,
    /// 4 bytes/px packed R, G, B, A.
    rgba8888,

    /// Bytes per pixel for this layout.
    pub fn bytesPerPixel(self: PixelFormat) u32 {
        return switch (self) {
            .gray8 => 1,
            .rgb565 => 2,
            .rgb888 => 3,
            .rgba8888 => 4,
        };
    }

    /// Matching `fw_imgdec_pixel_t` bitmask (0 for `rgb565` which is Zig-native).
    pub fn imgdecBit(self: PixelFormat) u32 {
        return switch (self) {
            .gray8 => PixelMask.grey8,
            .rgb565 => 0,
            .rgb888 => PixelMask.rgb888,
            .rgba8888 => PixelMask.rgba8888,
        };
    }
};

/// `fw_imgdec_pixel_t` bitmask constants.
pub const PixelMask = struct {
    pub const none: u32 = 0;
    pub const grey8: u32 = 1 << 0;
    pub const rgb888: u32 = 1 << 1;
    pub const rgba8888: u32 = 1 << 2;
    pub const supported: u32 = grey8 | rgb888 | rgba8888;
};

/// Decoder limits matching `fw_imgdec_limits_t`.
pub const Limits = struct {
    /// Maximum accepted width or height in pixels (`k_ra8_imgdec_dim_max`).
    pub const dim_max: u32 = 16384;
    /// Default alignment of scratch arena allocations (`k_ra8_imgdec_scratch_align`).
    pub const scratch_align: usize = 16;
    /// Default scratch budget reported to `fw_imgdec` callers.
    pub const default_scratch_bytes: u32 = 128 * 1024;
    /// Maximum supported total pixel count before integer overflow checks.
    pub const max_pixels: u64 = @as(u64, dim_max) * @as(u64, dim_max);
};

/// Closed error set returned by all decode/probe routines.
pub const DecodeError = error{
    /// Unrecognized container signature or unsupported format feature.
    UnsupportedFormat,
    /// Input ended before required headers or pixel payload completed.
    TruncatedData,
    /// Malformed header, invalid Huffman code, bad filter/chunk/marker, or checksum mismatch.
    CorruptData,
    /// Image width/height is zero or exceeds `Limits.dim_max` / option ceiling.
    InvalidDimensions,
    /// Caller's destination buffer or stride is too small for the decoded image.
    DestinationTooSmall,
    /// Bounded scratch arena does not have enough remaining bytes.
    OutOfScratch,
    /// Caller-supplied option or stride is invalid.
    InvalidArgument,
    /// Row-streaming sink callback rejected or aborted the decode.
    SinkError,
};

/// Container geometry and metadata returned by `probe()` and `decodeRows()`.
pub const ImageInfo = struct {
    format: Format,
    width: u32,
    height: u32,
    has_alpha: bool = false,
    bit_depth: u8 = 8,
    components: u8 = 3,
    is_progressive_or_interlaced: bool = false,
};

/// Result metadata returned by whole-surface `decode()`.
pub const DecodedImage = struct {
    width: u32,
    height: u32,
    stride: u32,
    used_bytes: u32,
    format: Format,
    pixel_format: PixelFormat,
    had_alpha: bool,
};

/// Options controlling `decode()` and `decodeRows()`.
pub const DecodeOptions = struct {
    /// Declared format, or `null` to sniff from leading bytes.
    format: ?Format = null,
    /// Requested output pixel format.
    pixel_format: PixelFormat = .rgba8888,
    /// Row stride in bytes for `decode()` (0 = tightly packed `width * bpp`).
    dst_stride: u32 = 0,
    /// Maximum accepted width (clamped to `Limits.dim_max`).
    max_width: u32 = Limits.dim_max,
    /// Maximum accepted height (clamped to `Limits.dim_max`).
    max_height: u32 = Limits.dim_max,
    /// Verify PNG chunk CRC-32 checksums (enabled by default).
    verify_crc: bool = true,
    /// Verify zlib Adler-32 checksums in PNG IDAT streams (enabled by default).
    verify_adler32: bool = true,
};

/// Row-streaming consumer callback interface.
///
/// `row_bytes` holds `width * pixel_format.bytesPerPixel()` bytes formatted
/// in the caller's requested `PixelFormat`. For bottom-up BMPs, rows may be
/// delivered in descending `y` order (`height - 1` down to `0`) so zero
/// full-frame buffering is required; `decode()` writes directly to `dst[y * stride..]`.
pub const RowSink = struct {
    ctx: ?*anyopaque,
    on_row: *const fn (ctx: ?*anyopaque, y: u32, row_bytes: []const u8) DecodeError!void,

    pub inline fn emit(self: RowSink, y: u32, row_bytes: []const u8) DecodeError!void {
        return self.on_row(self.ctx, y, row_bytes);
    }
};

/// Check declared image dimensions against both absolute limits and caller options.
pub fn validateDims(width: u32, height: u32, opts: DecodeOptions) DecodeError!void {
    const max_w = @min(opts.max_width, Limits.dim_max);
    const max_h = @min(opts.max_height, Limits.dim_max);
    if (width == 0 or height == 0) return error.InvalidDimensions;
    if (width > max_w or height > max_h) return error.InvalidDimensions;
    const total = @as(u64, width) * @as(u64, height);
    if (total == 0 or total > Limits.max_pixels) return error.InvalidDimensions;
}

test "codec Format maskBit and fromMaskBit roundtrip all supported formats" {
    const testing = @import("std").testing;
    inline for (.{ Format.jpeg, Format.png, Format.gif, Format.bmp }) |fmt| {
        try testing.expectEqual(@as(?Format, fmt), Format.fromMaskBit(fmt.maskBit()));
    }
    try testing.expectEqual(@as(?Format, null), Format.fromMaskBit(FormatMask.none));
    try testing.expectEqual(@as(?Format, null), Format.fromMaskBit(0x8000_0000));
}
