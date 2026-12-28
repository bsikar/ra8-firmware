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
