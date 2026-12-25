//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Embedded & folder cover-art pipeline interface (`RA8FW-1700`): zero-heap
//! JPEG/PNG/WebP sniffing & dimension inspection, folder artwork priority
//! matching, bounded-RAM decode planning/dispatch, and LRU thumbnail cache
//! metadata with CRC-32 serialization.

const std = @import("std");
const metadata = @import("metadata.zig");
const catalog = @import("catalog.zig");

pub const CoverArtError = error{
    UnsupportedFormat,
    TruncatedHeader,
    InvalidDimensions,
    ExceedsSourceLimit,
    DimensionsTooLarge,
    ExceedsRamBudget,
    ScratchTooSmall,
    OutputTooSmall,
    DecoderFailure,
    CorruptedCache,
    BufferTooSmall,
};

pub const ImageFormat = enum(u8) {
    unknown = 0,
    jpeg = 1,
    png = 2,
    webp_vp8 = 3,
    webp_vp8l = 4,
    webp_vp8x = 5,
};

pub const PixelFormat = enum(u8) {
    rgb565 = 0,
    rgb888 = 1,
    argb8888 = 2,

    pub fn bytesPerPixel(self: PixelFormat) u32 {
        return switch (self) {
            .rgb565 => 2,
            .rgb888 => 3,
            .argb8888 => 4,
        };
    }
};

pub const ImageInfo = struct {
    format: ImageFormat = .unknown,
    width: u32 = 0,
    height: u32 = 0,
    has_alpha: bool = false,
    progressive: bool = false,
    bits_per_channel: u8 = 8,
    channels: u8 = 3,
    byte_size: u32 = 0,
};

pub const ArtSource = enum(u8) {
    none = 0,
    embedded = 1,
    folder = 2,
};

/// Sniffs JPEG, PNG, or WebP headers and extracts exact image dimensions
/// without allocating memory or decoding pixel data.
pub fn sniff(data: []const u8) CoverArtError!ImageInfo {
    if (data.len < 8) return error.TruncatedHeader;

    if (std.mem.eql(u8, data[0..8], "\x89PNG\r\n\x1a\n")) {
        return sniffPng(data);
    }
    if (data[0] == 0xFF and data[1] == 0xD8) {
        return sniffJpeg(data);
    }
    if (data.len >= 16 and std.mem.eql(u8, data[0..4], "RIFF") and std.mem.eql(u8, data[8..12], "WEBP")) {
        return sniffWebp(data);
    }
    return error.UnsupportedFormat;
}

/// Returns a deterministic priority rank (0 = highest) for standard DAP folder
/// artwork filenames (e.g. `cover.jpg`, `folder.png`, `front.webp`), or `null`.
pub fn matchFolderArtFilename(filename: []const u8) ?u8 {
    // Strip directory prefix if provided.
    var base = filename;
    for (filename, 0..) |c, i| {
        if (c == '/' or c == '\\') base = filename[i + 1 ..];
    }
    const dot = std.mem.lastIndexOfScalar(u8, base, '.') orelse return null;
    const stem = base[0..dot];
    const ext = base[dot + 1 ..];

    if (!(std.ascii.eqlIgnoreCase(ext, "jpg") or
        std.ascii.eqlIgnoreCase(ext, "jpeg") or
        std.ascii.eqlIgnoreCase(ext, "png") or
        std.ascii.eqlIgnoreCase(ext, "webp")))
    {
        return null;
    }

    const stems = [_][]const u8{
        "cover",
        "folder",
        "front",
        "album",
        "albumart",
        "artwork",
    };
    for (stems, 0..) |cand, rank| {
        if (std.ascii.eqlIgnoreCase(stem, cand)) return @intCast(rank);
    }
    return null;
}

/// Chooses between embedded track artwork and a discovered folder artwork file.
pub fn selectBestArtSource(
    embedded: *const metadata.CoverArtRef,
    folder_rank: ?u8,
    prefer_embedded: bool,
) ArtSource {
    if (prefer_embedded) {
        if (embedded.present and embedded.length > 0) return .embedded;
        if (folder_rank != null) return .folder;
        return .none;
    }
    if (folder_rank != null) return .folder;
    if (embedded.present and embedded.length > 0) return .embedded;
    return .none;
}

/// Memory and geometry guardrails for bounded-RAM cover-art decoding on MCU.
pub const RamBudget = struct {
    max_scratch_bytes: u32 = 64 * 1024,
    max_source_bytes: u32 = 2 * 1024 * 1024,
    max_source_width: u32 = 4096,
    max_source_height: u32 = 4096,
    target_thumb_w: u16 = 160,
    target_thumb_h: u16 = 160,
    pixel_format: PixelFormat = .rgb565,
    /// Height of one streaming decode strip (e.g. 16 rows for JPEG MCU strip).
    strip_rows: u16 = 16,
};

pub const DecodePlan = struct {
    info: ImageInfo,
    /// Power-of-two decoder downscale shift (`0`=1x, `1`=1/2, `2`=1/4, `3`=1/8).
    downscale_shift: u3,
    thumb_w: u16,
    thumb_h: u16,
    thumb_bytes: u32,
    strip_scratch_bytes: u32,
    total_ram_bytes: u32,
};

/// Validates image metadata against `budget` and computes a strip-buffered
/// decode plan that fits strictly within `budget.max_scratch_bytes`.
pub fn planDecode(data: []const u8, budget: RamBudget) CoverArtError!DecodePlan {
    if (data.len > budget.max_source_bytes) return error.ExceedsSourceLimit;
    const info = try sniff(data);
    if (info.width == 0 or info.height == 0) return error.InvalidDimensions;
    if (info.width > budget.max_source_width or info.height > budget.max_source_height) {
        return error.DimensionsTooLarge;
    }
    if (budget.target_thumb_w == 0 or budget.target_thumb_h == 0 or budget.strip_rows == 0) {
        return error.InvalidDimensions;
    }

    const thumb_dims = fitAspect(info.width, info.height, budget.target_thumb_w, budget.target_thumb_h);
    const thumb_bytes_u64: u64 = @as(u64, thumb_dims.w) * @as(u64, thumb_dims.h) * @as(u64, budget.pixel_format.bytesPerPixel());
    if (thumb_bytes_u64 > budget.max_scratch_bytes) return error.ExceedsRamBudget;
    const decode_bpp: u64 = if (info.has_alpha) 4 else 3;

    // Pick the smallest downscale shift (0..3) whose strip scratch + thumb fits the RAM budget.
    var shift: u3 = 0;
    while (true) {
        const scaled_w: u64 = @max(@as(u64, 1), (@as(u64, info.width) + ((@as(u64, 1) << shift) - 1)) >> shift);
        const strip_bytes_u64: u64 = scaled_w * @as(u64, budget.strip_rows) * decode_bpp;
        const total_u64 = strip_bytes_u64 +| thumb_bytes_u64;
        if (total_u64 <= budget.max_scratch_bytes) {
            return .{
                .info = info,
                .downscale_shift = shift,
                .thumb_w = thumb_dims.w,
                .thumb_h = thumb_dims.h,
                .thumb_bytes = @intCast(thumb_bytes_u64),
                .strip_scratch_bytes = @intCast(strip_bytes_u64),
                .total_ram_bytes = @intCast(total_u64),
            };
        }
        if (shift == 3) return error.ExceedsRamBudget;
        shift += 1;
    }
}

/// Pluggable image-to-thumbnail decoder vtable (pure Zig or hardware JPEG2D).
pub const DecoderVtable = struct {
    decode_to_thumb: *const fn (
        ctx: *anyopaque,
        src: []const u8,
        plan: *const DecodePlan,
        scratch: []u8,
        thumb_out: []u8,
    ) CoverArtError!usize,
};

pub const DecodeResult = struct {
    plan: DecodePlan,
    bytes_written: usize,
    payload_crc32: u32,
};

/// Enforces RAM guardrails before dispatching cover art to a backend decoder.
pub fn dispatchDecode(
    src: []const u8,
    budget: RamBudget,
    decoder_ctx: *anyopaque,
    decoder: *const DecoderVtable,
    scratch: []u8,
    thumb_out: []u8,
) CoverArtError!DecodeResult {
    const plan = try planDecode(src, budget);
    if (scratch.len < plan.strip_scratch_bytes) return error.ScratchTooSmall;
    if (thumb_out.len < plan.thumb_bytes) return error.OutputTooSmall;

    const written = try decoder.decode_to_thumb(
        decoder_ctx,
        src,
        &plan,
        scratch[0..plan.strip_scratch_bytes],
        thumb_out[0..plan.thumb_bytes],
    );
    if (written > plan.thumb_bytes) return error.OutputTooSmall;

    return .{
        .plan = plan,
        .bytes_written = written,
        .payload_crc32 = std.hash.Crc32.hash(thumb_out[0..written]),
    };
}

/// Deterministic 64-bit cache key combining album identity and art payload CRC.
pub fn computeArtKey(album_artist: []const u8, album: []const u8, source_crc32: u32) u64 {
    var h = catalog.fnv1a64(album_artist);
    h ^= 0x55AA_55AA_55AA_55AA;
    h *%= 0x100000001b3;
    h ^= catalog.fnv1a64(album);
    h *%= 0x100000001b3;
    h ^= source_crc32;
    return h;
}

pub const ThumbCacheEntry = struct {
    art_key: u64 = 0,
    flash_offset: u32 = 0,
    byte_size: u32 = 0,
    payload_crc32: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    pixel_format: PixelFormat = .rgb565,
    source_format: ImageFormat = .unknown,
    last_access_tick: u32 = 0,
    valid: bool = false,
};

pub const PutResult = struct {
    slot: u16,
    evicted: bool,
    evicted_key: u64,
};

const thumb_magic = "RA8THM01";
const thumb_header_bytes: usize = 16;
const thumb_entry_bytes: usize = 32;

/// Fixed-capacity LRU thumbnail cache metadata table with CRC-32 serialization.
pub fn ThumbCacheIndex(comptime max_slots: usize) type {
    comptime {
        std.debug.assert(max_slots > 0 and max_slots <= std.math.maxInt(u16));
    }
    return struct {
        const Self = @This();
        pub const capacity: usize = max_slots;

        entries: [max_slots]ThumbCacheEntry = @splat(.{}),
        active_count: u16 = 0,

        pub fn reset(self: *Self) void {
            self.entries = @splat(.{});
            self.active_count = 0;
        }

        pub fn lookup(self: *Self, art_key: u64, now_tick: u32) ?*ThumbCacheEntry {
            for (&self.entries) |*e| {
                if (e.valid and e.art_key == art_key) {
                    e.last_access_tick = now_tick;
                    return e;
                }
            }
            return null;
        }

        /// Inserts or updates `entry`, evicting the least-recently-used slot when full.
        pub fn putOrEvict(self: *Self, entry: ThumbCacheEntry, now_tick: u32) PutResult {
            // Update existing slot if key already cached.
            for (&self.entries, 0..) |*e, i| {
                if (e.valid and e.art_key == entry.art_key) {
                    e.* = entry;
                    e.valid = true;
                    e.last_access_tick = now_tick;
                    return .{ .slot = @intCast(i), .evicted = false, .evicted_key = 0 };
                }
            }
            // Use first free slot if available.
            for (&self.entries, 0..) |*e, i| {
                if (!e.valid) {
                    e.* = entry;
                    e.valid = true;
                    e.last_access_tick = now_tick;
                    self.active_count += 1;
                    return .{ .slot = @intCast(i), .evicted = false, .evicted_key = 0 };
                }
            }
            // Evict least-recently-used slot.
            var victim: usize = 0;
            var oldest_tick: u32 = self.entries[0].last_access_tick;
            for (self.entries[1..], 1..) |e, i| {
                if (e.last_access_tick < oldest_tick) {
                    oldest_tick = e.last_access_tick;
                    victim = i;
                }
            }
            const evicted_key = self.entries[victim].art_key;
            self.entries[victim] = entry;
            self.entries[victim].valid = true;
            self.entries[victim].last_access_tick = now_tick;
            return .{ .slot = @intCast(victim), .evicted = true, .evicted_key = evicted_key };
        }

        pub fn invalidate(self: *Self, art_key: u64) bool {
            for (&self.entries) |*e| {
                if (e.valid and e.art_key == art_key) {
                    e.valid = false;
                    self.active_count -= 1;
                    return true;
                }
            }
            return false;
        }

        pub fn serialize(self: *const Self, out: []u8) CoverArtError!usize {
            const needed = thumb_header_bytes + @as(usize, self.active_count) * thumb_entry_bytes + 4;
            if (out.len < needed) return error.BufferTooSmall;

            @memcpy(out[0..8], thumb_magic);
            std.mem.writeInt(u16, out[8..10], 1, .little);
            std.mem.writeInt(u16, out[10..12], self.active_count, .little);
            std.mem.writeInt(u32, out[12..16], 0, .little);

            var pos: usize = thumb_header_bytes;
            for (self.entries) |e| {
                if (!e.valid) continue;
                std.mem.writeInt(u64, out[pos .. pos + 8][0..8], e.art_key, .little);
                std.mem.writeInt(u32, out[pos + 8 .. pos + 12][0..4], e.flash_offset, .little);
                std.mem.writeInt(u32, out[pos + 12 .. pos + 16][0..4], e.byte_size, .little);
                std.mem.writeInt(u32, out[pos + 16 .. pos + 20][0..4], e.payload_crc32, .little);
                std.mem.writeInt(u16, out[pos + 20 .. pos + 22][0..2], e.width, .little);
                std.mem.writeInt(u16, out[pos + 22 .. pos + 24][0..2], e.height, .little);
                out[pos + 24] = @backingInt(e.pixel_format);
                out[pos + 25] = @backingInt(e.source_format);
                out[pos + 26] = 0;
                out[pos + 27] = 0;
                std.mem.writeInt(u32, out[pos + 28 .. pos + 32][0..4], e.last_access_tick, .little);
                pos += thumb_entry_bytes;
            }
            const crc = std.hash.Crc32.hash(out[0..pos]);
            std.mem.writeInt(u32, out[pos .. pos + 4][0..4], crc, .little);
            return pos + 4;
        }

        pub fn deserialize(self: *Self, data: []const u8) CoverArtError!void {
            if (data.len < thumb_header_bytes + 4) return error.CorruptedCache;
            if (!std.mem.eql(u8, data[0..8], thumb_magic)) return error.CorruptedCache;
            if (std.mem.readInt(u16, data[8..10], .little) != 1) return error.CorruptedCache;
            const count = std.mem.readInt(u16, data[10..12], .little);
            if (count > max_slots) return error.CorruptedCache;

            const expected = thumb_header_bytes + @as(usize, count) * thumb_entry_bytes + 4;
            if (data.len < expected) return error.CorruptedCache;
            const body_len = expected - 4;
            const stored_crc = std.mem.readInt(u32, data[body_len .. body_len + 4][0..4], .little);
            if (std.hash.Crc32.hash(data[0..body_len]) != stored_crc) return error.CorruptedCache;

            self.reset();
            var pos: usize = thumb_header_bytes;
            for (0..count) |i| {
                const pf_raw = data[pos + 24];
                const sf_raw = data[pos + 25];
                if (pf_raw > 2 or sf_raw > 5) return error.CorruptedCache;
                self.entries[i] = .{
                    .art_key = std.mem.readInt(u64, data[pos .. pos + 8][0..8], .little),
                    .flash_offset = std.mem.readInt(u32, data[pos + 8 .. pos + 12][0..4], .little),
                    .byte_size = std.mem.readInt(u32, data[pos + 12 .. pos + 16][0..4], .little),
                    .payload_crc32 = std.mem.readInt(u32, data[pos + 16 .. pos + 20][0..4], .little),
                    .width = std.mem.readInt(u16, data[pos + 20 .. pos + 22][0..2], .little),
                    .height = std.mem.readInt(u16, data[pos + 22 .. pos + 24][0..2], .little),
                    .pixel_format = @fromBackingInt(@intCast(pf_raw)),
                    .source_format = @fromBackingInt(@intCast(sf_raw)),
                    .last_access_tick = std.mem.readInt(u32, data[pos + 28 .. pos + 32][0..4], .little),
                    .valid = true,
                };
                pos += thumb_entry_bytes;
            }
            self.active_count = count;
        }
    };
}

// Internal image header parsers

fn sniffPng(data: []const u8) CoverArtError!ImageInfo {
    if (data.len < 29) return error.TruncatedHeader;
    const chunk_len = std.mem.readInt(u32, data[8..12], .big);
    if (chunk_len < 13 or !std.mem.eql(u8, data[12..16], "IHDR")) return error.UnsupportedFormat;
    const width = std.mem.readInt(u32, data[16..20], .big);
    const height = std.mem.readInt(u32, data[20..24], .big);
    const bit_depth = data[24];
    const color_type = data[25];
    const interlace = data[28];

    const channels: u8 = switch (color_type) {
        0 => 1,
        2 => 3,
        3 => 3,
        4 => 2,
        6 => 4,
        else => 3,
    };
    return .{
        .format = .png,
        .width = width,
        .height = height,
        .has_alpha = (color_type == 4 or color_type == 6),
        .progressive = interlace != 0,
        .bits_per_channel = bit_depth,
        .channels = channels,
        .byte_size = @intCast(@min(data.len, std.math.maxInt(u32))),
    };
}

fn sniffJpeg(data: []const u8) CoverArtError!ImageInfo {
    var pos: usize = 2;
    while (pos + 2 <= data.len) {
        if (data[pos] != 0xFF) return error.UnsupportedFormat;
        while (pos < data.len and data[pos] == 0xFF) : (pos += 1) {}
        if (pos >= data.len) return error.TruncatedHeader;
        const marker = data[pos];
        pos += 1;

        if (marker == 0xD9 or marker == 0xDA) break; // EOI or SOS before SOF
        if (marker == 0x01 or (marker >= 0xD0 and marker <= 0xD8)) continue; // Standalone markers

        if (pos + 2 > data.len) return error.TruncatedHeader;
        const seg_len: usize = std.mem.readInt(u16, data[pos .. pos + 2][0..2], .big);
        if (seg_len < 2 or pos + seg_len > data.len) return error.TruncatedHeader;

        // SOF0 (Baseline), SOF1 (Extended), SOF2 (Progressive), SOF3 (Lossless)
        if (marker == 0xC0 or marker == 0xC1 or marker == 0xC2 or marker == 0xC3) {
            if (seg_len < 8) return error.TruncatedHeader;
            const precision = data[pos + 2];
            const height = std.mem.readInt(u16, data[pos + 3 .. pos + 5][0..2], .big);
            const width = std.mem.readInt(u16, data[pos + 5 .. pos + 7][0..2], .big);
            const comps = data[pos + 7];
            return .{
                .format = .jpeg,
                .width = width,
                .height = height,
                .has_alpha = false,
                .progressive = (marker == 0xC2),
                .bits_per_channel = precision,
                .channels = comps,
                .byte_size = @intCast(@min(data.len, std.math.maxInt(u32))),
            };
        }
        pos += seg_len;
    }
    return error.TruncatedHeader;
}

fn sniffWebp(data: []const u8) CoverArtError!ImageInfo {
    const chunk = data[12..16];
    if (std.mem.eql(u8, chunk, "VP8 ")) {
        if (data.len < 30) return error.TruncatedHeader;
        if (data[23] != 0x9D or data[24] != 0x01 or data[25] != 0x2A) return error.UnsupportedFormat;
        const raw_w = std.mem.readInt(u16, data[26..28], .little);
        const raw_h = std.mem.readInt(u16, data[28..30], .little);
        return .{
            .format = .webp_vp8,
            .width = raw_w & 0x3FFF,
            .height = raw_h & 0x3FFF,
            .has_alpha = false,
            .channels = 3,
            .byte_size = @intCast(@min(data.len, std.math.maxInt(u32))),
        };
    } else if (std.mem.eql(u8, chunk, "VP8L")) {
        if (data.len < 25 or data[20] != 0x2F) return error.TruncatedHeader;
        const bits = std.mem.readInt(u32, data[21..25], .little);
        const w = (bits & 0x3FFF) + 1;
        const h = ((bits >> 14) & 0x3FFF) + 1;
        const alpha = ((bits >> 28) & 1) != 0;
        return .{
            .format = .webp_vp8l,
            .width = w,
            .height = h,
            .has_alpha = alpha,
            .channels = if (alpha) 4 else 3,
            .byte_size = @intCast(@min(data.len, std.math.maxInt(u32))),
        };
    } else if (std.mem.eql(u8, chunk, "VP8X")) {
        if (data.len < 30) return error.TruncatedHeader;
        const flags = data[20];
        const alpha = (flags & 0x10) != 0;
        const w_m1: u32 = @as(u32, data[24]) | (@as(u32, data[25]) << 8) | (@as(u32, data[26]) << 16);
        const h_m1: u32 = @as(u32, data[27]) | (@as(u32, data[28]) << 8) | (@as(u32, data[29]) << 16);
        return .{
            .format = .webp_vp8x,
            .width = w_m1 + 1,
            .height = h_m1 + 1,
            .has_alpha = alpha,
            .channels = if (alpha) 4 else 3,
            .byte_size = @intCast(@min(data.len, std.math.maxInt(u32))),
        };
    }
    return error.UnsupportedFormat;
}

const Dims = struct { w: u16, h: u16 };

fn fitAspect(src_w: u32, src_h: u32, max_w: u16, max_h: u16) Dims {
    const lhs: u64 = @as(u64, src_w) * @as(u64, max_h);
    const rhs: u64 = @as(u64, src_h) * @as(u64, max_w);
    if (lhs >= rhs) {
        const h: u32 = @max(1, @as(u32, @intCast((@as(u64, src_h) * max_w + src_w / 2) / src_w)));
        return .{ .w = max_w, .h = @intCast(@min(h, max_h)) };
    }
    const w: u32 = @max(1, @as(u32, @intCast((@as(u64, src_w) * max_h + src_h / 2) / src_h)));
    return .{ .w = @intCast(@min(w, max_w)), .h = max_h };
}

const testing = std.testing;

test "JPEG, PNG, and WebP (VP8/VP8L/VP8X) header sniffing" {
    // Minimal PNG header: 600x400 RGBA
    var png: [29]u8 = @splat(0);
    @memcpy(png[0..8], "\x89PNG\r\n\x1a\n");
    std.mem.writeInt(u32, png[8..12], 13, .big);
    @memcpy(png[12..16], "IHDR");
    std.mem.writeInt(u32, png[16..20], 600, .big);
    std.mem.writeInt(u32, png[20..24], 400, .big);
    png[24] = 8;
    png[25] = 6; // RGBA
    const png_info = try sniff(&png);
    try testing.expectEqual(ImageFormat.png, png_info.format);
    try testing.expectEqual(@as(u32, 600), png_info.width);
    try testing.expectEqual(@as(u32, 400), png_info.height);
    try testing.expect(png_info.has_alpha);

    // Minimal JPEG with APP0 + SOF2 (progressive 1000x1000)
    const jpeg = [_]u8{
        0xFF, 0xD8, // SOI
        0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, // APP0 (len 4)
        0xFF, 0xC2, 0x00, 0x0B, // SOF2 (len 11)
        0x08, // 8-bit precision
        0x03, 0xE8, // height = 1000
        0x03, 0xE8, // width = 1000
        0x03, // 3 components
        0x00,
        0x00,
        0x00,
    };
    const jpg_info = try sniff(&jpeg);
    try testing.expectEqual(ImageFormat.jpeg, jpg_info.format);
    try testing.expectEqual(@as(u32, 1000), jpg_info.width);
    try testing.expectEqual(@as(u32, 1000), jpg_info.height);
    try testing.expect(jpg_info.progressive);

    // WebP VP8L lossless: 512x256 with alpha
    var webp_l: [25]u8 = @splat(0);
    @memcpy(webp_l[0..4], "RIFF");
    @memcpy(webp_l[8..12], "WEBP");
    @memcpy(webp_l[12..16], "VP8L");
    webp_l[20] = 0x2F;
    const packed_bits: u32 = (512 - 1) | ((256 - 1) << 14) | (1 << 28);
    std.mem.writeInt(u32, webp_l[21..25], packed_bits, .little);
    const webp_info = try sniff(&webp_l);
    try testing.expectEqual(ImageFormat.webp_vp8l, webp_info.format);
    try testing.expectEqual(@as(u32, 512), webp_info.width);
    try testing.expectEqual(@as(u32, 256), webp_info.height);
    try testing.expect(webp_info.has_alpha);
}

const StubDecoder = struct {
    calls: u32 = 0,
    fill_byte: u8 = 0x5A,

    fn decode(
        ctx: *anyopaque,
        _: []const u8,
        plan: *const DecodePlan,
        scratch: []u8,
        thumb_out: []u8,
    ) CoverArtError!usize {
        const self: *StubDecoder = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        @memset(scratch, 0xAA);
        @memset(thumb_out[0..plan.thumb_bytes], self.fill_byte);
        return plan.thumb_bytes;
    }
};

test "Bounded-RAM planning, decoder dispatch, folder priority, and LRU thumb cache" {
    try testing.expectEqual(@as(?u8, 0), matchFolderArtFilename("/music/album/Cover.JPG"));
    try testing.expectEqual(@as(?u8, 1), matchFolderArtFilename("folder.png"));
    try testing.expectEqual(@as(?u8, 2), matchFolderArtFilename("FRONT.webp"));
    try testing.expectEqual(@as(?u8, null), matchFolderArtFilename("notes.txt"));

    // 1600x800 PNG -> 2:1 aspect ratio -> fits 64x64 target as 64x32 RGB565 (4096 B thumb).
    var png: [29]u8 = @splat(0);
    @memcpy(png[0..8], "\x89PNG\r\n\x1a\n");
    std.mem.writeInt(u32, png[8..12], 13, .big);
    @memcpy(png[12..16], "IHDR");
    std.mem.writeInt(u32, png[16..20], 1600, .big);
    std.mem.writeInt(u32, png[20..24], 800, .big);
    png[24] = 8;
    png[25] = 2; // RGB

    const tight_budget = RamBudget{
        .max_scratch_bytes = 24 * 1024, // Forces downscale_shift >= 2 (400px * 16 * 3 = 19200 + 4096 = 23296 <= 24576)
        .target_thumb_w = 64,
        .target_thumb_h = 64,
        .pixel_format = .rgb565,
        .strip_rows = 16,
    };

    var stub = StubDecoder{};
    const vtable = DecoderVtable{ .decode_to_thumb = StubDecoder.decode };
    var scratch: [24 * 1024]u8 = undefined;
    var thumb: [4096]u8 = undefined;

    const res = try dispatchDecode(&png, tight_budget, @ptrCast(&stub), &vtable, &scratch, &thumb);
    try testing.expectEqual(@as(u32, 1), stub.calls);
    try testing.expectEqual(@as(u3, 2), res.plan.downscale_shift);
    try testing.expectEqual(@as(u16, 64), res.plan.thumb_w);
    try testing.expectEqual(@as(u16, 32), res.plan.thumb_h);
    try testing.expectEqual(@as(usize, 4096), res.bytes_written);

    // LRU Thumbnail Cache metadata test + serialization
    var cache: ThumbCacheIndex(2) = .{};
    const k1 = computeArtKey("Artist A", "Album 1", res.payload_crc32);
    const k2 = computeArtKey("Artist B", "Album 2", res.payload_crc32);
    const k3 = computeArtKey("Artist C", "Album 3", res.payload_crc32);

    _ = cache.putOrEvict(.{ .art_key = k1, .flash_offset = 0, .byte_size = 4096, .width = 64, .height = 32 }, 10);
    _ = cache.putOrEvict(.{ .art_key = k2, .flash_offset = 4096, .byte_size = 4096, .width = 64, .height = 32 }, 20);
    // Touch k1 at tick 30 so k2 becomes the LRU victim.
    try testing.expect(cache.lookup(k1, 30) != null);
    const ev = cache.putOrEvict(.{ .art_key = k3, .flash_offset = 4096, .byte_size = 4096, .width = 64, .height = 32 }, 40);
    try testing.expect(ev.evicted);
    try testing.expectEqual(k2, ev.evicted_key);

    var buf: [256]u8 = undefined;
    const n = try cache.serialize(&buf);
    var cache2: ThumbCacheIndex(2) = .{};
    try cache2.deserialize(buf[0..n]);
    try testing.expectEqual(@as(u16, 2), cache2.active_count);
    try testing.expect(cache2.lookup(k1, 50) != null);
    try testing.expect(cache2.lookup(k3, 50) != null);
    try testing.expect(cache2.lookup(k2, 50) == null);
}

test "adversarial: planDecode handles huge thumbnail dimensions without u32 overflow" {
    var png: [29]u8 = @splat(0);
    @memcpy(png[0..8], "\x89PNG\r\n\x1a\n");
    std.mem.writeInt(u32, png[8..12], 13, .big);
    @memcpy(png[12..16], "IHDR");
    std.mem.writeInt(u32, png[16..20], 4000, .big);
    std.mem.writeInt(u32, png[20..24], 4000, .big);
    png[24] = 8;
    png[25] = 6;
    const res = planDecode(&png, .{
        .target_thumb_w = 65535,
        .target_thumb_h = 65535,
        .pixel_format = .argb8888,
        .strip_rows = 65535,
        .max_scratch_bytes = 64 * 1024,
    });
    try testing.expectError(error.ExceedsRamBudget, res);
}
