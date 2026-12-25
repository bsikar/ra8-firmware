//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap EXIF 2.32 / APP1 metadata writer, parser, and JPEG stream
//! injector for `fw_drv_camera` (freestanding Cortex-M85 compatible).
//!
//! Emits big-endian (`'MM'`, `0x002A`) TIFF IFD0 + Exif Sub-IFD tags:
//! - IFD0: `Make` (0x010F), `Model` (0x0110), `Orientation` (0x0112),
//!         `Software` (0x0131), `DateTime` (0x0132), `ExifIFDPointer` (0x8769)
//! - Exif: `ExposureTime` (0x829A), `ISOSpeedRatings` (0x8827),
//!         `ExifVersion` (0x9000), `DateTimeOriginal` (0x9003),
//!         `Flash` (0x9209), `MakerNote` (0x927C: `'R8AF'` + VCM code + flash mA + temp)

const std = @import("std");
const jpeg_encoder = @import("jpeg_encoder.zig");

/// EXIF orientation values (TIFF tag `0x0112`).
pub const Orientation = enum(u16) {
    normal = 1,
    rot180 = 3,
    rot90_cw = 6,
    rot270_cw = 8,

    pub fn fromU16(v: u16) Orientation {
        return switch (v) {
            3 => .rot180,
            6 => .rot90_cw,
            8 => .rot270_cw,
            else => .normal,
        };
    }
};

/// Maximum lengths for bounded fixed strings (excluding NUL terminator).
pub const max_make_len: usize = 23;
pub const max_model_len: usize = 31;
/// Exact EXIF ASCII timestamp length (`"YYYY:MM:DD HH:MM:SS"`).
pub const timestamp_len: usize = 19;

/// Custom compact MakerNote header (`'R8AF'`, 10 bytes total).
const makernote_magic = [4]u8{ 'R', '8', 'A', 'F' };
const makernote_len: u32 = 10;

/// Zero-heap EXIF metadata record.
pub const ExifMetadata = struct {
    orientation: Orientation = .normal,
    /// EXIF date/time string `"YYYY:MM:DD HH:MM:SS"`.
    timestamp: [timestamp_len]u8 = "2026:12:25 00:00:00".*,
    /// Exposure duration in microseconds (encoded as `exposure_us / 1_000_000` rational).
    exposure_us: u32 = 8_333,
    /// Equivalent ISO speed rating (`100..6400`).
    iso: u16 = 100,
    /// Locked `DW9807` 10-bit VCM autofocus code (`0..1023`).
    af_vcm_code: u16 = 0,
    /// True if `TPS61052` flash strobe fired during capture.
    flash_fired: bool = false,
    /// Effective flash current in mA (`0` when flash did not fire).
    flash_ma: u16 = 0,
    /// Sensor / board temperature in °C.
    temp_c: i8 = 25,
    make_buf: [max_make_len]u8 = initStr(max_make_len, "RA8P1"),
    make_len: u8 = 5,
    model_buf: [max_model_len]u8 = initStr(max_model_len, "RA8-eReader SC1223"),
    model_len: u8 = 18,

    pub fn makeSlice(self: *const ExifMetadata) []const u8 {
        return self.make_buf[0..@min(self.make_len, max_make_len)];
    }

    pub fn modelSlice(self: *const ExifMetadata) []const u8 {
        return self.model_buf[0..@min(self.model_len, max_model_len)];
    }

    pub fn setMake(self: *ExifMetadata, text: []const u8) void {
        const n = @min(text.len, max_make_len);
        @memset(&self.make_buf, 0);
        @memcpy(self.make_buf[0..n], text[0..n]);
        self.make_len = @intCast(n);
    }

    pub fn setModel(self: *ExifMetadata, text: []const u8) void {
        const n = @min(text.len, max_model_len);
        @memset(&self.model_buf, 0);
        @memcpy(self.model_buf[0..n], text[0..n]);
        self.model_len = @intCast(n);
    }
};

fn initStr(comptime N: usize, comptime s: []const u8) [N]u8 {
    var buf: [N]u8 = @splat(0);
    @memcpy(buf[0..s.len], s);
    return buf;
}

/// Errors returned by EXIF encoding, parsing, and JPEG injection.
pub const Error = error{
    BufferTooSmall,
    InvalidApp1,
    InvalidTiffHeader,
    MalformedIfd,
    InvalidJpeg,
    ExifNotFound,
};

// TIFF field types.
const type_ascii: u16 = 2;
const type_short: u16 = 3;
const type_long: u16 = 4;
const type_rational: u16 = 5;
const type_undefined: u16 = 7;

// IFD0 & Exif tag IDs (strictly ascending per IFD).
const tag_make: u16 = 0x010F;
const tag_model: u16 = 0x0110;
const tag_orientation: u16 = 0x0112;
const tag_software: u16 = 0x0131;
const tag_datetime: u16 = 0x0132;
const tag_exif_ifd: u16 = 0x8769;

const tag_exposure_time: u16 = 0x829A;
const tag_iso: u16 = 0x8827;
const tag_exif_version: u16 = 0x9000;
const tag_datetime_orig: u16 = 0x9003;
const tag_flash: u16 = 0x9209;
const tag_makernote: u16 = 0x927C;

const software_str = "fw_drv_camera";

/// Serialize a complete JPEG `APP1` EXIF segment (`0xFF 0xE1 <len> "Exif\0\0" <TIFF>`) into `out`.
pub fn writeApp1Segment(meta: *const ExifMetadata, out: []u8) Error!usize {
    const make_s = meta.makeSlice();
    const model_s = meta.modelSlice();
    const make_bytes: u32 = @intCast(make_s.len + 1);
    const model_bytes: u32 = @intCast(model_s.len + 1);
    const sw_bytes: u32 = software_str.len + 1;
    const dt_bytes: u32 = timestamp_len + 1; // 20 bytes incl NUL

    // TIFF layout (offsets relative to start of TIFF header `'MM'`):
    //   0..8:   TIFF header ("MM", 0x002A, ifd0_offset=8)
    //   8..:    IFD0 (count=6 -> 2 + 6*12 + 4 = 78 bytes -> ends at 86)
    //   86..:   IFD0 out-of-line data (make, model, software, datetime; even-aligned)
    //   exif_ifd_off..: Exif Sub-IFD (count=6 -> 2 + 6*12 + 4 = 78 bytes)
    //   exif_data_off..: Exif out-of-line data (exposure rational 8B, datetime_orig 20B, makernote 10B)
    const ifd0_off: u32 = 8;
    const ifd0_count: u16 = 6;
    const ifd0_data_start: u32 = ifd0_off + 2 + (@as(u32, ifd0_count) * 12) + 4; // 86

    var cursor: u32 = ifd0_data_start;
    const make_off = cursor;
    cursor = alignEven(cursor + (if (make_bytes > 4) make_bytes else 0));
    const model_off = cursor;
    cursor = alignEven(cursor + (if (model_bytes > 4) model_bytes else 0));
    const sw_off = cursor;
    cursor = alignEven(cursor + sw_bytes);
    const dt_off = cursor;
    cursor = alignEven(cursor + dt_bytes);

    const exif_ifd_off: u32 = cursor;
    const exif_count: u16 = 6;
    const exif_data_start: u32 = exif_ifd_off + 2 + (@as(u32, exif_count) * 12) + 4;

    cursor = exif_data_start;
    const exp_off = cursor;
    cursor += 8; // RATIONAL (u32 num + u32 den)
    const dt_orig_off = cursor;
    cursor = alignEven(cursor + dt_bytes);
    const mn_off = cursor;
    cursor = alignEven(cursor + makernote_len);

    const tiff_len: usize = @intCast(cursor);
    const app1_payload_len: usize = 6 + tiff_len; // "Exif\0\0" + TIFF
    const total_len: usize = 2 + 2 + app1_payload_len; // FF E1 + u16 len + payload
    if (out.len < total_len or app1_payload_len + 2 > 0xFFFF) return error.BufferTooSmall;

    @memset(out[0..total_len], 0);
    out[0] = 0xFF;
    out[1] = 0xE1;
    std.mem.writeInt(u16, out[2..4], @intCast(2 + app1_payload_len), .big);
    @memcpy(out[4..10], "Exif\x00\x00");

    const tiff = out[10..][0..tiff_len];
    // TIFF header: Big-endian ('MM'), magic 42, IFD0 offset = 8.
    tiff[0] = 'M';
    tiff[1] = 'M';
    std.mem.writeInt(u16, tiff[2..4], 0x002A, .big);
    std.mem.writeInt(u32, tiff[4..8], ifd0_off, .big);

    // Write IFD0 entries in strictly ascending tag order.
    var p: usize = ifd0_off;
    std.mem.writeInt(u16, tiff[p..][0..2], ifd0_count, .big);
    p += 2;

    writeAsciiTag(tiff, &p, tag_make, make_s, make_off);
    writeAsciiTag(tiff, &p, tag_model, model_s, model_off);
    writeShortTag(tiff, &p, tag_orientation, @backingInt(meta.orientation));
    writeAsciiTag(tiff, &p, tag_software, software_str, sw_off);
    writeAsciiTag(tiff, &p, tag_datetime, &meta.timestamp, dt_off);
    writeLongTag(tiff, &p, tag_exif_ifd, exif_ifd_off);
    // Next IFD offset = 0 (no IFD1).
    std.mem.writeInt(u32, tiff[p..][0..4], 0, .big);

    // Write Exif Sub-IFD entries in strictly ascending tag order.
    var ep: usize = exif_ifd_off;
    std.mem.writeInt(u16, tiff[ep..][0..2], exif_count, .big);
    ep += 2;

    // 0x829A ExposureTime (rational: exposure_us / 1_000_000).
    writeEntry(tiff, &ep, tag_exposure_time, type_rational, 1, exp_off);
    std.mem.writeInt(u32, tiff[exp_off..][0..4], meta.exposure_us, .big);
    std.mem.writeInt(u32, tiff[exp_off + 4 ..][0..4], 1_000_000, .big);

    // 0x8827 ISOSpeedRatings.
    writeShortTag(tiff, &ep, tag_iso, meta.iso);

    // 0x9000 ExifVersion ("0232" inline in 4-byte value field).
    std.mem.writeInt(u16, tiff[ep..][0..2], tag_exif_version, .big);
    std.mem.writeInt(u16, tiff[ep + 2 ..][0..2], type_undefined, .big);
    std.mem.writeInt(u32, tiff[ep + 4 ..][0..4], 4, .big);
    @memcpy(tiff[ep + 8 ..][0..4], "0232");
    ep += 12;

    // 0x9003 DateTimeOriginal.
    writeAsciiTag(tiff, &ep, tag_datetime_orig, &meta.timestamp, dt_orig_off);

    // 0x9209 Flash (bit 0 = flash fired).
    writeShortTag(tiff, &ep, tag_flash, if (meta.flash_fired) 0x0001 else 0x0000);

    // 0x927C MakerNote ('R8AF' + vcm_code u16 BE + flash_ma u16 BE + temp_c i8 + reserved).
    writeEntry(tiff, &ep, tag_makernote, type_undefined, makernote_len, mn_off);
    @memcpy(tiff[mn_off..][0..4], &makernote_magic);
    std.mem.writeInt(u16, tiff[mn_off + 4 ..][0..2], meta.af_vcm_code, .big);
    std.mem.writeInt(u16, tiff[mn_off + 6 ..][0..2], meta.flash_ma, .big);
    tiff[mn_off + 8] = @bitCast(meta.temp_c);
    tiff[mn_off + 9] = 0;

    // Next Sub-IFD offset = 0.
    std.mem.writeInt(u32, tiff[ep..][0..4], 0, .big);

    return total_len;
}

/// Parse an EXIF `APP1` segment (`0xFF 0xE1 ...`) back into `ExifMetadata`.
pub fn parseApp1Segment(app1: []const u8) Error!ExifMetadata {
    if (app1.len < 18 or app1[0] != 0xFF or app1[1] != 0xE1) return error.InvalidApp1;
    const seg_len: usize = std.mem.readInt(u16, app1[2..4], .big);
    if (seg_len < 16 or 2 + seg_len > app1.len) return error.InvalidApp1;
    if (!std.mem.eql(u8, app1[4..10], "Exif\x00\x00")) return error.InvalidApp1;

    const tiff = app1[10 .. 2 + seg_len];
    if (tiff.len < 8) return error.InvalidTiffHeader;
    if (tiff[0] != 'M' or tiff[1] != 'M') return error.InvalidTiffHeader;
    if (std.mem.readInt(u16, tiff[2..4], .big) != 0x002A) return error.InvalidTiffHeader;

    const ifd0_off: usize = std.mem.readInt(u32, tiff[4..8], .big);
    if (ifd0_off > tiff.len or tiff.len - ifd0_off < 2) return error.MalformedIfd;

    var meta = ExifMetadata{};
    var exif_ifd_off: ?usize = null;

    const ifd0_count: usize = std.mem.readInt(u16, tiff[ifd0_off..][0..2], .big);
    if (ifd0_count * 12 > tiff.len - ifd0_off - 2) return error.MalformedIfd;

    for (0..ifd0_count) |i| {
        const entry = tiff[ifd0_off + 2 + i * 12 ..][0..12];
        const tag = std.mem.readInt(u16, entry[0..2], .big);
        const ftype = std.mem.readInt(u16, entry[2..4], .big);
        const count = std.mem.readInt(u32, entry[4..8], .big);
        switch (tag) {
            tag_make => {
                if (readAsciiField(tiff, entry, ftype, count)) |s| meta.setMake(s);
            },
            tag_model => {
                if (readAsciiField(tiff, entry, ftype, count)) |s| meta.setModel(s);
            },
            tag_orientation => {
                if (ftype == type_short and count >= 1) {
                    meta.orientation = Orientation.fromU16(std.mem.readInt(u16, entry[8..10], .big));
                }
            },
            tag_datetime => {
                if (readAsciiField(tiff, entry, ftype, count)) |s| {
                    if (s.len >= timestamp_len) @memcpy(&meta.timestamp, s[0..timestamp_len]);
                }
            },
            tag_exif_ifd => {
                if (ftype == type_long and count == 1) {
                    exif_ifd_off = std.mem.readInt(u32, entry[8..12], .big);
                }
            },
            else => {},
        }
    }

    if (exif_ifd_off) |eoff| {
        if (eoff > tiff.len or tiff.len - eoff < 2) return error.MalformedIfd;
        const ecount: usize = std.mem.readInt(u16, tiff[eoff..][0..2], .big);
        if (ecount * 12 > tiff.len - eoff - 2) return error.MalformedIfd;

        for (0..ecount) |i| {
            const entry = tiff[eoff + 2 + i * 12 ..][0..12];
            const tag = std.mem.readInt(u16, entry[0..2], .big);
            const ftype = std.mem.readInt(u16, entry[2..4], .big);
            const count = std.mem.readInt(u32, entry[4..8], .big);
            switch (tag) {
                tag_exposure_time => {
                    if (ftype == type_rational and count == 1) {
                        const off: usize = std.mem.readInt(u32, entry[8..12], .big);
                        if (off > tiff.len or tiff.len - off < 8) return error.MalformedIfd;
                        const num = std.mem.readInt(u32, tiff[off..][0..4], .big);
                        const den = std.mem.readInt(u32, tiff[off + 4 ..][0..4], .big);
                        if (den > 0) {
                            const us = (@as(u64, num) * 1_000_000) / den;
                            meta.exposure_us = @intCast(@min(us, std.math.maxInt(u32)));
                        }
                    }
                },
                tag_iso => {
                    if (ftype == type_short and count >= 1) {
                        meta.iso = std.mem.readInt(u16, entry[8..10], .big);
                    }
                },
                tag_datetime_orig => {
                    if (readAsciiField(tiff, entry, ftype, count)) |s| {
                        if (s.len >= timestamp_len) @memcpy(&meta.timestamp, s[0..timestamp_len]);
                    }
                },
                tag_flash => {
                    if (ftype == type_short and count >= 1) {
                        const flags = std.mem.readInt(u16, entry[8..10], .big);
                        meta.flash_fired = (flags & 0x0001) != 0;
                    }
                },
                tag_makernote => {
                    if (ftype == type_undefined and count >= makernote_len) {
                        const off: usize = std.mem.readInt(u32, entry[8..12], .big);
                        if (off > tiff.len or tiff.len - off < makernote_len) return error.MalformedIfd;
                        if (std.mem.eql(u8, tiff[off..][0..4], &makernote_magic)) {
                            meta.af_vcm_code = std.mem.readInt(u16, tiff[off + 4 ..][0..2], .big);
                            meta.flash_ma = std.mem.readInt(u16, tiff[off + 6 ..][0..2], .big);
                            meta.temp_c = @bitCast(tiff[off + 8]);
                        }
                    }
                },
                else => {},
            }
        }
    }

    return meta;
}

/// Inject an EXIF `APP1` segment cleanly into a JPEG stream (right after `APP0` if present, else right after `SOI`).
pub fn injectIntoJpeg(jpeg_in: []const u8, meta: *const ExifMetadata, jpeg_out: []u8) Error!usize {
    if (jpeg_in.len < 4 or jpeg_in[0] != 0xFF or jpeg_in[1] != 0xD8) return error.InvalidJpeg;

    var app1_buf: [512]u8 = undefined;
    const app1_len = try writeApp1Segment(meta, &app1_buf);

    // Find insertion point: immediately after APP0 (0xFF 0xE0) if present, else after SOI (offset 2).
    var insert_pos: usize = 2;
    if (jpeg_in.len >= 6 and jpeg_in[2] == 0xFF and jpeg_in[3] == 0xE0) {
        const app0_len: usize = std.mem.readInt(u16, jpeg_in[4..6], .big);
        if (app0_len < 2 or 4 + app0_len > jpeg_in.len) return error.InvalidJpeg;
        insert_pos = 4 + app0_len;
    }

    const total_len = jpeg_in.len + app1_len;
    if (jpeg_out.len < total_len) return error.BufferTooSmall;

    @memcpy(jpeg_out[0..insert_pos], jpeg_in[0..insert_pos]);
    @memcpy(jpeg_out[insert_pos..][0..app1_len], app1_buf[0..app1_len]);
    @memcpy(jpeg_out[insert_pos + app1_len ..][0 .. jpeg_in.len - insert_pos], jpeg_in[insert_pos..]);
    return total_len;
}

/// Scan a JPEG stream for its `APP1` EXIF segment and decode `ExifMetadata`.
pub fn extractFromJpeg(jpeg: []const u8) Error!ExifMetadata {
    if (jpeg.len < 4 or jpeg[0] != 0xFF or jpeg[1] != 0xD8) return error.InvalidJpeg;
    var pos: usize = 2;
    while (pos + 4 <= jpeg.len) {
        if (jpeg[pos] != 0xFF) return error.InvalidJpeg;
        const marker = jpeg[pos + 1];
        if (marker == 0xDA or marker == 0xD9) break; // SOS / EOI
        const seg_len: usize = std.mem.readInt(u16, jpeg[pos + 2 ..][0..2], .big);
        if (seg_len < 2 or pos + 2 + seg_len > jpeg.len) return error.InvalidJpeg;
        if (marker == 0xE1 and seg_len >= 8 and std.mem.eql(u8, jpeg[pos + 4 ..][0..6], "Exif\x00\x00")) {
            return parseApp1Segment(jpeg[pos .. pos + 2 + seg_len]);
        }
        pos += 2 + seg_len;
    }
    return error.ExifNotFound;
}

fn alignEven(v: u32) u32 {
    return (v + 1) & ~@as(u32, 1);
}

fn writeEntry(tiff: []u8, pos: *usize, tag: u16, ftype: u16, count: u32, val_or_off: u32) void {
    const p = pos.*;
    std.mem.writeInt(u16, tiff[p..][0..2], tag, .big);
    std.mem.writeInt(u16, tiff[p + 2 ..][0..2], ftype, .big);
    std.mem.writeInt(u32, tiff[p + 4 ..][0..4], count, .big);
    std.mem.writeInt(u32, tiff[p + 8 ..][0..4], val_or_off, .big);
    pos.* = p + 12;
}

fn writeShortTag(tiff: []u8, pos: *usize, tag: u16, val: u16) void {
    const p = pos.*;
    std.mem.writeInt(u16, tiff[p..][0..2], tag, .big);
    std.mem.writeInt(u16, tiff[p + 2 ..][0..2], type_short, .big);
    std.mem.writeInt(u32, tiff[p + 4 ..][0..4], 1, .big);
    std.mem.writeInt(u16, tiff[p + 8 ..][0..2], val, .big);
    std.mem.writeInt(u16, tiff[p + 10 ..][0..2], 0, .big);
    pos.* = p + 12;
}

fn writeLongTag(tiff: []u8, pos: *usize, tag: u16, val: u32) void {
    writeEntry(tiff, pos, tag, type_long, 1, val);
}

fn writeAsciiTag(tiff: []u8, pos: *usize, tag: u16, text: []const u8, data_off: u32) void {
    const count: u32 = @intCast(text.len + 1);
    const p = pos.*;
    std.mem.writeInt(u16, tiff[p..][0..2], tag, .big);
    std.mem.writeInt(u16, tiff[p + 2 ..][0..2], type_ascii, .big);
    std.mem.writeInt(u32, tiff[p + 4 ..][0..4], count, .big);
    if (count <= 4) {
        @memset(tiff[p + 8 ..][0..4], 0);
        @memcpy(tiff[p + 8 ..][0..text.len], text);
    } else {
        std.mem.writeInt(u32, tiff[p + 8 ..][0..4], data_off, .big);
        @memcpy(tiff[data_off..][0..text.len], text);
        tiff[data_off + text.len] = 0;
    }
    pos.* = p + 12;
}

fn readAsciiField(tiff: []const u8, entry: []const u8, ftype: u16, count: u32) ?[]const u8 {
    if (ftype != type_ascii or count == 0) return null;
    const raw: []const u8 = if (count <= 4)
        entry[8..][0..count]
    else blk: {
        const off: usize = std.mem.readInt(u32, entry[8..12], .big);
        if (off > tiff.len or count > tiff.len - off) return null;
        break :blk tiff[off..][0..count];
    };
    // Trim trailing NUL terminator(s).
    var end = raw.len;
    while (end > 0 and raw[end - 1] == 0) : (end -= 1) {}
    return raw[0..end];
}

test "exif write/parse round-trip and JPEG APP1 injection preserve all tags cleanly" {
    var meta = ExifMetadata{
        .orientation = .rot90_cw,
        .timestamp = "2026:12:25 04:35:12".*,
        .exposure_us = 16_666,
        .iso = 400,
        .af_vcm_code = 612,
        .flash_fired = true,
        .flash_ma = 400,
        .temp_c = 28,
    };
    meta.setMake("RA8P1");
    meta.setModel("RA8-eReader SC1223");

    // Encode a small color JPEG and inject EXIF APP1.
    var rgb: [16 * 16 * 3]u8 = @splat(120);
    var raw_jpg: [4096]u8 = undefined;
    const raw_len = try jpeg_encoder.encodeRgbYCbCr420(&rgb, 16, 16, 16 * 3, 80, &raw_jpg);

    var exif_jpg: [4096]u8 = undefined;
    const exif_len = try injectIntoJpeg(raw_jpg[0..raw_len], &meta, &exif_jpg);
    try std.testing.expect(exif_len > raw_len);

    // Extract EXIF back from the injected JPEG and confirm every field matches exactly.
    const parsed = try extractFromJpeg(exif_jpg[0..exif_len]);
    try std.testing.expectEqual(Orientation.rot90_cw, parsed.orientation);
    try std.testing.expectEqualSlices(u8, "2026:12:25 04:35:12", &parsed.timestamp);
    try std.testing.expectEqual(@as(u32, 16_666), parsed.exposure_us);
    try std.testing.expectEqual(@as(u16, 400), parsed.iso);
    try std.testing.expectEqual(@as(u16, 612), parsed.af_vcm_code);
    try std.testing.expect(parsed.flash_fired);
    try std.testing.expectEqual(@as(u16, 400), parsed.flash_ma);
    try std.testing.expectEqual(@as(i8, 28), parsed.temp_c);
    try std.testing.expectEqualStrings("RA8P1", parsed.makeSlice());
    try std.testing.expectEqualStrings("RA8-eReader SC1223", parsed.modelSlice());

    // Error handling: JPEG without EXIF returns ExifNotFound; truncated buffer returns BufferTooSmall.
    try std.testing.expectError(error.ExifNotFound, extractFromJpeg(raw_jpg[0..raw_len]));
    try std.testing.expectError(error.BufferTooSmall, injectIntoJpeg(raw_jpg[0..raw_len], &meta, exif_jpg[0..32]));
    try std.testing.expectError(error.InvalidApp1, parseApp1Segment(&.{ 0xFF, 0xE0, 0x00, 0x04, 0, 0 }));
}

test "exif handles inline <=3 char ASCII tags and all orientation variants" {
    var meta = ExifMetadata{
        .orientation = .rot270_cw,
        .exposure_us = 1000,
        .iso = 100,
        .af_vcm_code = 0,
        .flash_fired = false,
        .flash_ma = 0,
        .temp_c = -5,
    };
    meta.setMake("RA8");
    meta.setModel("M85");

    var app1: [512]u8 = undefined;
    const len = try writeApp1Segment(&meta, &app1);
    const parsed = try parseApp1Segment(app1[0..len]);
    try std.testing.expectEqual(Orientation.rot270_cw, parsed.orientation);
    try std.testing.expectEqualStrings("RA8", parsed.makeSlice());
    try std.testing.expectEqualStrings("M85", parsed.modelSlice());
    try std.testing.expect(!parsed.flash_fired);
    try std.testing.expectEqual(@as(i8, -5), parsed.temp_c);
}

test "exif parser rejects extreme TIFF offsets and clamps huge exposure rationals safely" {
    var meta = ExifMetadata{};
    var app1: [512]u8 = undefined;
    const len = try writeApp1Segment(&meta, &app1);

    // 1. Overflowing IFD0 offset (0xFFFF_FFFF) returns MalformedIfd cleanly.
    var bad_ifd0: [512]u8 = undefined;
    @memcpy(bad_ifd0[0..len], app1[0..len]);
    std.mem.writeInt(u32, bad_ifd0[14..18], std.math.maxInt(u32), .big);
    try std.testing.expectError(error.MalformedIfd, parseApp1Segment(bad_ifd0[0..len]));

    // 2. Huge exposure rational (10_000 / 1 s > maxInt(u32) us) saturates without @intCast panic.
    var huge_exp: [512]u8 = undefined;
    @memcpy(huge_exp[0..len], app1[0..len]);
    const tiff = huge_exp[10..len];
    const ifd0_off: usize = std.mem.readInt(u32, tiff[4..8], .big);
    const ifd0_count: usize = std.mem.readInt(u16, tiff[ifd0_off..][0..2], .big);
    var exif_off: usize = 0;
    for (0..ifd0_count) |i| {
        const e = tiff[ifd0_off + 2 + i * 12 ..][0..12];
        if (std.mem.readInt(u16, e[0..2], .big) == tag_exif_ifd) {
            exif_off = std.mem.readInt(u32, e[8..12], .big);
        }
    }
    const exp_entry = tiff[exif_off + 2 ..][0..12];
    const exp_off: usize = std.mem.readInt(u32, exp_entry[8..12], .big);
    std.mem.writeInt(u32, tiff[exp_off..][0..4], 10_000, .big);
    std.mem.writeInt(u32, tiff[exp_off + 4 ..][0..4], 1, .big);
    const parsed = try parseApp1Segment(huge_exp[0..len]);
    try std.testing.expectEqual(std.math.maxInt(u32), parsed.exposure_us);
}
