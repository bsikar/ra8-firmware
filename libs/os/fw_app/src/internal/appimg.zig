//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The `.fwapp` v3 container format: the on-disk 224-byte header, the proofs a
//! candidate must pass, and the two byte runs a signature covers. Pure layout
//! and validation with zero allocation, I/O, or cryptography. The admission
//! decision lives in `appimg_verify.zig`.

const std = @import("std");

/// Fixed byte-widths of the header's sized fields.
pub const Width = struct {
    /// SHA-256 payload digest length.
    pub const sha256: usize = 32;
    /// Ed25519 raw `R || S` signature length.
    pub const signature: usize = 64;
    /// `app_id` field width, including the NUL.
    pub const app_id: usize = 32;
    /// `display_name` field width, including the NUL.
    pub const display_name: usize = 32;
};

/// Container magic, format revision (v3-only), and the loadable-size caps.
pub const Format = struct {
    /// Wire magic bytes `"FWAP"` (`0x46 0x57 0x41 0x50` on disk, endian-independent).
    pub const magic: [4]u8 = .{ 'F', 'W', 'A', 'P' };
    /// Sole supported container format revision (v3, 224-byte header).
    pub const version: u32 = 0x00000003;
    /// Authoritative syscall-table ABI major generation the runner implements today.
    pub const abi_major: u16 = 3;
    /// Authoritative syscall-table ABI minor generation the runner implements today.
    pub const abi_minor: u16 = 0;
    /// Backwards-compatible alias for `abi_major`.
    pub const api_version_current: u16 = abi_major;
    /// Backwards-compatible alias for `abi_minor`.
    pub const api_minor_current: u16 = abi_minor;
    /// Largest code, data or stack segment the loader will admit (4 MiB).
    pub const segment_max: u32 = 1024 * 1024;
    /// Smallest stack a module may ask for (512 B).
    pub const stack_min: u32 = 1024;
    /// On-disk header size for format v3 (bytes).
    pub const header_bytes: usize = 224;
    /// Fixed byte size of a 16x16 2-bit grayscale icon (4 pixels/byte).
    pub const icon_bytes: u32 = 64;
};

/// Capability bits an app may declare in the manifest and a host may grant.
pub const Capability = struct {
    pub const none: u32 = 0x00000000;
    pub const display: u32 = 0x00000001;
    pub const storage: u32 = 0x00000002;
    pub const network: u32 = 0x00000004;
    pub const led: u32 = 0x00000008;
    /// Mask of every bit this revision defines.
    pub const known: u32 = 0x0000_FFFF;
    /// 64-bit capability mask matching `package_v3.CapMask.known`.
    pub const known_u64: u64 = 0x0000_0000_0000_FFFF;
};

/// Package flags for format v3.
pub const Flags = struct {
    pub const none: u16 = 0x0000;
    pub const pic_code: u16 = 1 << 0;
    pub const xip_capable: u16 = 1 << 1;
    pub const debug_build: u16 = 1 << 2;
    pub const known: u16 = pic_code | xip_capable | debug_build;
};

/// Why a candidate image was refused.
pub const Error = error{
    /// The buffer is shorter than the header, or shorter than the payload it names.
    ShortImage,
    /// A fixed field fails: magic, unsupported format_version (!= 3), unknown capability,
    /// unterminated or empty identity, or invalid icon metadata.
    Validation,
    /// A size is zero where a segment is required, under its floor, or over its cap.
    OutOfRange,
    /// The app asks for a newer syscall ABI than this runner implements.
    Unsupported,
};

/// On-disk wire header for `.fwapp` format revision 3 (224 bytes, zero padding).
/// Byte-for-byte identical to `package_v3.HeaderV3`.
pub const Header = extern struct {
    magic: [4]u8 = @splat(0),
    format_version: u32 = 0,
    abi_major: u16 = 0,
    abi_minor: u16 = 0,
    app_version_major: u16 = 0,
    app_version_minor: u16 = 0,
    app_version_patch: u16 = 0,
    flags: u16 = 0,
    entry_offset: u32 = 0,
    code_size: u32 = 0,
    data_size: u32 = 0,
    bss_size: u32 = 0,
    stack_size: u32 = 0,
    ram_cap_bytes: u32 = 0,
    flash_cap_bytes: u32 = 0,
    capabilities: u64 = 0,
    app_id: [Width.app_id]u8 = @splat(0),
    display_name: [Width.display_name]u8 = @splat(0),
    icon_offset: u32 = 0,
    icon_length: u32 = 0,
    payload_sha256: [Width.sha256]u8 = @splat(0),
    signature: [Width.signature]u8 = @splat(0),

    /// Byte offset of `signature`, where the signed prefix ends (160).
    pub const signature_offset: usize = 160;

    /// On-disk header size (always 224 bytes for v3).
    pub fn headerSize(_: Header) usize {
        return Format.header_bytes;
    }

    /// On-disk signature offset (always 160 bytes for v3).
    pub fn signatureOffset(_: Header) usize {
        return signature_offset;
    }

    /// Declared payload length: the module image (plus optional icon) following the header.
    pub fn payloadLen(self: Header) usize {
        const code_data = @as(usize, self.code_size) +| @as(usize, self.data_size);
        if (self.icon_length > 0) {
            return @max(code_data, @as(usize, self.icon_offset) +| @as(usize, self.icon_length));
        }
        return code_data;
    }

    /// Total declared file length: header plus payload.
    pub fn imageLen(self: Header) usize {
        return self.headerSize() +| self.payloadLen();
    }
};

comptime {
    std.debug.assert(@sizeOf(Header) == Format.header_bytes);
    std.debug.assert(@offsetOf(Header, "magic") == 0);
    std.debug.assert(@sizeOf(@FieldType(Header, "magic")) == 4);
    std.debug.assert(@offsetOf(Header, "format_version") == 4);
    std.debug.assert(@offsetOf(Header, "capabilities") == 48);
    std.debug.assert(@offsetOf(Header, "app_id") == 56);
    std.debug.assert(@offsetOf(Header, "display_name") == 88);
    std.debug.assert(@offsetOf(Header, "icon_offset") == 120);
    std.debug.assert(@offsetOf(Header, "payload_sha256") == 128);
    std.debug.assert(@offsetOf(Header, "signature") == Header.signature_offset);
}

/// A byte range within the file, measured from its first byte.
pub const Span = struct {
    offset: u32 = 0,
    length: u32 = 0,
};

fn terminated(field: []const u8) bool {
    return std.mem.indexOfScalar(u8, field, 0) != null;
}

/// Prove the fixed content fields: magic, v3 revision, flags, capabilities, text, ABI.
fn checkIdentity(header: Header) Error!void {
    if (!std.mem.eql(u8, &header.magic, &Format.magic)) return Error.Validation;
    if (header.format_version != Format.version) return Error.Validation;
    if ((header.flags & ~Flags.known) != 0) return Error.Validation;
    if ((header.capabilities & ~Capability.known_u64) != 0) return Error.Validation;
    if (!terminated(&header.app_id)) return Error.Validation;
    if (!terminated(&header.display_name)) return Error.Validation;
    if (header.app_id[0] == 0) return Error.Validation;
    if (header.abi_major == 0) return Error.Validation;
    if (header.abi_major > Format.abi_major) return Error.Unsupported;
    if (header.abi_major == Format.abi_major and header.abi_minor > Format.abi_minor) {
        return Error.Unsupported;
    }
}

/// Prove the declared sizes against their caps and against the file length.
fn checkSizes(header: Header, len: usize) Error!void {
    if (header.code_size == 0) return Error.OutOfRange;
    if (header.code_size > Format.segment_max) return Error.OutOfRange;
    if (header.data_size > Format.segment_max) return Error.OutOfRange;
    if (header.stack_size < Format.stack_min) return Error.OutOfRange;
    if (header.stack_size > Format.segment_max) return Error.OutOfRange;
    if (header.entry_offset >= header.code_size) return Error.OutOfRange;

    if (header.icon_length == 0) {
        if (header.icon_offset != 0) return Error.Validation;
    } else {
        if (header.icon_length != Format.icon_bytes) return Error.OutOfRange;
        const code_data = @as(u64, header.code_size) + @as(u64, header.data_size);
        if (header.icon_offset < code_data) return Error.OutOfRange;
        const icon_end = @as(u64, header.icon_offset) + @as(u64, header.icon_length);
        if (icon_end > std.math.maxInt(u32)) return Error.OutOfRange;
    }

    const code_data_u64: u64 = @as(u64, header.code_size) + @as(u64, header.data_size);
    const payload_u64: u64 = if (header.icon_length > 0)
        @max(code_data_u64, @as(u64, header.icon_offset) + @as(u64, header.icon_length))
    else
        code_data_u64;
    const total_u64: u64 = @as(u64, Format.header_bytes) + payload_u64;
    const total_len: usize = std.math.cast(usize, total_u64) orelse return Error.OutOfRange;
    if (len < total_len) return Error.ShortImage;
}

/// Read and validate a v3 header from the head of a file image.
/// Rejects legacy v1/v2 or any non-v3 `format_version` with `Error.Validation`.
pub fn parse(bytes: []const u8) Error!Header {
    if (bytes.len < Format.header_bytes) {
        if (bytes.len >= 8 and std.mem.eql(u8, bytes[0..4], &Format.magic)) {
            const version = std.mem.readInt(u32, bytes[4..8], .little);
            if (version != Format.version) return Error.Validation;
        }
        return Error.ShortImage;
    }

    var candidate: Header = undefined;
    @memcpy(std.mem.asBytes(&candidate), bytes[0..Format.header_bytes]);

    try checkIdentity(candidate);
    try checkSizes(candidate, bytes.len);
    return candidate;
}

/// The leading signed run: the header up to where `signature` begins (0..160).
pub fn signedSpan(header: Header, len: usize) Error!Span {
    if (len < header.headerSize()) return Error.ShortImage;
    return .{ .offset = 0, .length = @intCast(header.signatureOffset()) };
}

/// The payload run: everything after the 224-byte header that the header declares.
pub fn payloadSpan(header: Header, len: usize) Error!Span {
    const h_size = header.headerSize();
    const code_data = std.math.add(usize, header.code_size, header.data_size) catch return Error.OutOfRange;
    const plen = if (header.icon_length > 0) blk: {
        const icon_end = std.math.add(usize, header.icon_offset, header.icon_length) catch return Error.OutOfRange;
        break :blk @max(code_data, icon_end);
    } else code_data;
    const total = std.math.add(usize, h_size, plen) catch return Error.OutOfRange;
    if (len < total) return Error.ShortImage;
    return .{
        .offset = @intCast(h_size),
        .length = std.math.cast(u32, plen) orelse return Error.OutOfRange,
    };
}

/// The icon byte range within the file, or zero-length span when no icon is present.
pub fn iconSpan(header: Header, len: usize) Error!Span {
    if (header.icon_length == 0) return .{ .offset = 0, .length = 0 };
    if (header.icon_length != Format.icon_bytes) return Error.OutOfRange;
    const abs_offset = std.math.add(usize, header.headerSize(), header.icon_offset) catch return Error.OutOfRange;
    const abs_end = std.math.add(usize, abs_offset, header.icon_length) catch return Error.OutOfRange;
    if (len < abs_end) return Error.ShortImage;
    return .{
        .offset = std.math.cast(u32, abs_offset) orelse return Error.OutOfRange,
        .length = header.icon_length,
    };
}

/// Returns the 64-byte icon data slice inside `bytes`, or `null` if the header carries no icon.
pub fn iconSlice(header: Header, bytes: []const u8) Error!?[]const u8 {
    if (header.icon_length == 0) return null;
    const span = try iconSpan(header, bytes.len);
    return bytes[span.offset..][0..span.length];
}

/// Why a capability grant check refused a header.
pub const CapabilityRefusal = enum {
    /// The host passed unknown bits in `granted`.
    malformed_grant,
    /// The app declared at least one capability the host withheld.
    withheld,
};

/// Compare the app's declared capabilities against the host's grant mask.
pub fn capabilitiesPermitted(header: Header, granted: u32) ?CapabilityRefusal {
    if ((granted & ~Capability.known) != 0) return .malformed_grant;
    if ((header.capabilities & ~@as(u64, granted)) != 0) return .withheld;
    return null;
}

test "the on-disk v3 header has the wire layout the format pins" {
    try std.testing.expectEqual(@as(usize, 224), appimg.Format.header_bytes);
    try std.testing.expectEqual(@as(usize, 224), header_bytes);
    try std.testing.expectEqual(@as(usize, 128), @offsetOf(appimg.Header, "payload_sha256"));
    try std.testing.expectEqual(@as(usize, 160), appimg.Header.signature_offset);
}

const appimg = @This();
const header_bytes = @sizeOf(appimg.Header);

/// A valid v3 header, as the base every negative case perturbs.
fn goodHeader() appimg.Header {
    var h: appimg.Header = .{};
    h.magic = appimg.Format.magic;
    h.format_version = appimg.Format.version;
    h.abi_major = appimg.Format.api_version_current;
    h.abi_minor = appimg.Format.api_minor_current;
    h.entry_offset = 0;
    h.code_size = 256;
    h.data_size = 64;
    h.stack_size = appimg.Format.stack_min;
    h.capabilities = appimg.Capability.display;
    @memcpy(h.app_id[0..11], "com.ex.rdr\x00");
    @memcpy(h.display_name[0..7], "Reader\x00");
    h.icon_offset = 0;
    h.icon_length = 0;
    @memset(&h.signature, 0xAB);
    return h;
}

/// Serialise a v3 header followed by the payload it declares.
fn imageOf(allocator: std.mem.Allocator, h: appimg.Header) ![]u8 {
    const hdr_size = h.headerSize();
    const buf = try allocator.alloc(u8, hdr_size + h.payloadLen());
    @memset(buf, 0);
    @memcpy(buf[0..hdr_size], std.mem.asBytes(&h));
    return buf;
}

test "a well-formed v3 image parses and round-trips its fields" {
    const h = goodHeader();
    const image = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(image);

    try std.testing.expectEqualSlices(u8, "FWAP", image[0..4]);

    const parsed = try appimg.parse(image);
    try std.testing.expectEqualSlices(u8, "FWAP", &parsed.magic);
    try std.testing.expectEqual(@as(u32, 3), parsed.format_version);
    try std.testing.expectEqual(@as(u16, 3), parsed.abi_major);
    try std.testing.expectEqual(h.code_size, parsed.code_size);
    try std.testing.expectEqual(h.data_size, parsed.data_size);
    try std.testing.expectEqual(@as(u64, appimg.Capability.display), parsed.capabilities);
    try std.testing.expectEqualStrings("com.ex.rdr", std.mem.sliceTo(&parsed.app_id, 0));
}

test "legacy format v1 and v2 containers are rejected with Validation" {
    var v1: [160 + 64]u8 = @splat(0);
    @memcpy(v1[0..4], &appimg.Format.magic);
    std.mem.writeInt(u32, v1[4..8], 1, .little);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(&v1));

    var v2: [168 + 64]u8 = @splat(0);
    @memcpy(v2[0..4], &appimg.Format.magic);
    std.mem.writeInt(u32, v2[4..8], 2, .little);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(&v2));
}

test "format v3 with icon parses and reports valid icon span" {
    var v3 = goodHeader();
    v3.icon_offset = v3.code_size + v3.data_size;
    v3.icon_length = appimg.Format.icon_bytes;

    const image = try imageOf(std.testing.allocator, v3);
    defer std.testing.allocator.free(image);

    const parsed = try appimg.parse(image);
    try std.testing.expectEqual(@as(u32, 3), parsed.format_version);
    try std.testing.expectEqual(@as(u32, 320), parsed.icon_offset);
    try std.testing.expectEqual(@as(u32, 64), parsed.icon_length);

    const span = try appimg.iconSpan(parsed, image.len);
    try std.testing.expectEqual(@as(u32, 224 + 320), span.offset);
    try std.testing.expectEqual(@as(u32, 64), span.length);

    const slice = (try appimg.iconSlice(parsed, image)).?;
    try std.testing.expectEqual(@as(usize, 64), slice.len);
}

test "an icon length other than 64 when non-zero is out of range" {
    var v3 = goodHeader();
    v3.icon_offset = v3.code_size + v3.data_size;
    v3.icon_length = 63;
    const image = try imageOf(std.testing.allocator, v3);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.OutOfRange, appimg.parse(image));

    var v3_big = goodHeader();
    v3_big.icon_offset = v3_big.code_size + v3_big.data_size;
    v3_big.icon_length = 65;
    const image2 = try imageOf(std.testing.allocator, v3_big);
    defer std.testing.allocator.free(image2);
    try std.testing.expectError(appimg.Error.OutOfRange, appimg.parse(image2));
}

test "an icon overlapping code or data is out of range" {
    var v3 = goodHeader();
    v3.icon_offset = (v3.code_size + v3.data_size) - 1;
    v3.icon_length = appimg.Format.icon_bytes;
    const image = try imageOf(std.testing.allocator, v3);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.OutOfRange, appimg.parse(image));
}

test "a non-zero icon offset when icon length is zero is a validation refusal" {
    var v3 = goodHeader();
    v3.icon_offset = 16;
    v3.icon_length = 0;
    const image = try imageOf(std.testing.allocator, v3);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(image));
}

test "an image shorter than the header is refused before anything is read" {
    const short: [header_bytes - 1]u8 = @splat(0);
    try std.testing.expectError(appimg.Error.ShortImage, appimg.parse(&short));
}

test "the wrong magic is a validation refusal" {
    var h = goodHeader();
    h.magic = .{ 0xDE, 0xAD, 0xBE, 0xEF };
    const image = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(image));

    // Legacy reversed little-endian "PAWF" magic must be rejected.
    var pawf = goodHeader();
    pawf.magic = .{ 'P', 'A', 'W', 'F' };
    const pawf_img = try imageOf(std.testing.allocator, pawf);
    defer std.testing.allocator.free(pawf_img);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(pawf_img));
}

test "a format revision this build does not read is a validation refusal" {
    var h = goodHeader();
    h.format_version = appimg.Format.version + 1;
    const image = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(image));
}

test "an undefined capability bit is refused rather than ignored" {
    var h = goodHeader();
    h.capabilities = appimg.Capability.known_u64 | 0x10000;
    const image = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(image));
}

test "a text field with no NUL inside its width is refused" {
    var h = goodHeader();
    @memset(&h.app_id, 'x');
    const image = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(image));

    var g = goodHeader();
    @memset(&g.display_name, 'y');
    const image2 = try imageOf(std.testing.allocator, g);
    defer std.testing.allocator.free(image2);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(image2));
}

test "an empty app_id is refused" {
    var h = goodHeader();
    @memset(&h.app_id, 0);
    const image = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.Validation, appimg.parse(image));
}

test "an app newer than this firmware is unsupported, not malformed" {
    var h = goodHeader();
    h.abi_major = appimg.Format.api_version_current + 1;
    const image = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.Unsupported, appimg.parse(image));
}

test "a zero or over-cap code size is out of range" {
    var zero = goodHeader();
    zero.code_size = 0;
    zero.entry_offset = 0;
    const a = try imageOf(std.testing.allocator, zero);
    defer std.testing.allocator.free(a);
    try std.testing.expectError(appimg.Error.OutOfRange, appimg.parse(a));

    var over = goodHeader();
    over.code_size = appimg.Format.segment_max + 1;
    over.data_size = 0;
    const b = try std.testing.allocator.alloc(u8, header_bytes);
    defer std.testing.allocator.free(b);
    @memcpy(b, std.mem.asBytes(&over));
    try std.testing.expectError(appimg.Error.OutOfRange, appimg.parse(b));
}

test "a stack below the floor or above the cap is out of range" {
    var low = goodHeader();
    low.stack_size = appimg.Format.stack_min - 1;
    const a = try imageOf(std.testing.allocator, low);
    defer std.testing.allocator.free(a);
    try std.testing.expectError(appimg.Error.OutOfRange, appimg.parse(a));

    var high = goodHeader();
    high.stack_size = appimg.Format.segment_max + 1;
    const b = try std.testing.allocator.alloc(u8, header_bytes);
    defer std.testing.allocator.free(b);
    @memcpy(b, std.mem.asBytes(&high));
    try std.testing.expectError(appimg.Error.OutOfRange, appimg.parse(b));
}

test "an entry offset outside the code area is out of range" {
    var h = goodHeader();
    h.entry_offset = h.code_size;
    const image = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.OutOfRange, appimg.parse(image));
}

test "a file too short for the payload it declares is refused on size" {
    const h = goodHeader();
    const image = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(image);
    try std.testing.expectError(appimg.Error.ShortImage, appimg.parse(image[0 .. image.len - 1]));
}

test "the payload length cannot overflow the size check" {
    var h = goodHeader();
    h.code_size = appimg.Format.segment_max;
    h.data_size = appimg.Format.segment_max;
    h.entry_offset = 0;
    var buf: [header_bytes]u8 = undefined;
    @memcpy(&buf, std.mem.asBytes(&h));
    try std.testing.expectError(appimg.Error.ShortImage, appimg.parse(&buf));
}

test "the signed span ends where the v3 signature field begins" {
    const h = goodHeader();
    const span = try appimg.signedSpan(h, header_bytes);
    try std.testing.expectEqual(@as(u32, 0), span.offset);
    try std.testing.expectEqual(@as(u32, 160), span.length);
    try std.testing.expectError(appimg.Error.ShortImage, appimg.signedSpan(h, header_bytes - 1));
}

test "the payload span starts after the header and covers code plus data" {
    const h = goodHeader();
    const span = try appimg.payloadSpan(h, h.imageLen());
    try std.testing.expectEqual(@as(u32, header_bytes), span.offset);
    try std.testing.expectEqual(h.code_size + h.data_size, span.length);
    try std.testing.expectError(
        appimg.Error.ShortImage,
        appimg.payloadSpan(h, h.imageLen() - 1),
    );
}

test "a grant that covers the manifest permits the load" {
    const h = goodHeader();
    try std.testing.expectEqual(
        @as(?appimg.CapabilityRefusal, null),
        appimg.capabilitiesPermitted(h, appimg.Capability.known),
    );
    try std.testing.expectEqual(
        @as(?appimg.CapabilityRefusal, null),
        appimg.capabilitiesPermitted(h, appimg.Capability.display),
    );
}

test "a withheld capability refuses, and an app declaring nothing never does" {
    var h = goodHeader();
    h.capabilities = appimg.Capability.display | appimg.Capability.network;
    try std.testing.expectEqual(
        appimg.CapabilityRefusal.withheld,
        appimg.capabilitiesPermitted(h, appimg.Capability.display).?,
    );

    h.capabilities = appimg.Capability.none;
    try std.testing.expectEqual(
        @as(?appimg.CapabilityRefusal, null),
        appimg.capabilitiesPermitted(h, appimg.Capability.none),
    );
}

test "a grant carrying an undefined bit is malformed, not merely insufficient" {
    const h = goodHeader();
    try std.testing.expectEqual(
        appimg.CapabilityRefusal.malformed_grant,
        appimg.capabilitiesPermitted(h, appimg.Capability.known | 0x10000).?,
    );
}
