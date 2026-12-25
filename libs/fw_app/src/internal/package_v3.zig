//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Versioned `.fwapp` binary package format v3 (`RA8FW-1803`) with full
//! backward-compatible parsing of legacy v1 (160B) and v2 (168B) containers.
//!
//! Format v3 extends `.fwapp` to a 224-byte naturally aligned `extern struct`
//! header carrying:
//! - Semantic ABI major/minor floor (`abi_major`, `abi_minor`)
//! - App semantic version (`app_version_major/minor/patch`) and package flags
//! - Explicit RAM, stack, BSS, and Flash budget caps enforced at admission
//! - 64-bit capability bitmask (bits 0..3 bit-identical to v1/v2)
//! - Optional 16x16 2-bit grayscale icon metadata (64 bytes)
//! - SHA-256 payload digest (`payload_sha256`)
//! - Ed25519 signature over `header[0..160] || payload`
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");
const appimg = @import("appimg.zig");

const Sha256 = std.crypto.hash.sha2.Sha256;
const Ed25519 = std.crypto.sign.Ed25519;

/// 64-bit capability bitmask for `.fwapp` v3 packages.
/// Bits 0..3 match `appimg.Capability` (`display`, `storage`, `network`, `led`).
pub const CapMask = struct {
    pub const none: u64 = 0x0000_0000_0000_0000;
    pub const display: u64 = 1 << 0;
    pub const fs: u64 = 1 << 1;
    pub const storage: u64 = fs;
    pub const net: u64 = 1 << 2;
    pub const network: u64 = net;
    pub const led: u64 = 1 << 3;
    pub const audio: u64 = 1 << 4;
    pub const camera: u64 = 1 << 5;
    pub const ipc: u64 = 1 << 6;
    pub const crypto: u64 = 1 << 7;
    pub const sensors: u64 = 1 << 8;
    pub const bluetooth: u64 = 1 << 9;
    pub const usb: u64 = 1 << 10;
    pub const timer_hr: u64 = 1 << 11;
    pub const rtc: u64 = 1 << 12;
    pub const power: u64 = 1 << 13;
    pub const clipboard: u64 = 1 << 14;
    pub const notifications: u64 = 1 << 15;

    pub const known: u64 = 0x0000_0000_0000_FFFF;
};

/// Package flags for v3 headers.
pub const Flags = struct {
    pub const none: u16 = 0x0000;
    pub const pic_code: u16 = 1 << 0;
    pub const xip_capable: u16 = 1 << 1;
    pub const debug_build: u16 = 1 << 2;
    pub const known: u16 = pic_code | xip_capable | debug_build;
};

/// Format constants for `.fwapp` v3.
pub const Format = struct {
    pub const magic: u32 = appimg.Format.magic;
    pub const version_v1: u32 = appimg.Format.version_v1;
    pub const version_v2: u32 = appimg.Format.version_v2;
    pub const version_v3: u32 = 0x0000_0003;
    pub const header_bytes_v3: usize = 224;
    pub const signature_offset_v3: usize = 160;
    pub const pubkey_bytes: usize = 32;
    pub const sha256_bytes: usize = 32;
    pub const signature_bytes: usize = 64;
    pub const icon_bytes: u32 = appimg.Format.icon_bytes;
    pub const stack_min: u32 = appimg.Format.stack_min;

    /// Current syscall ABI published by v3 firmware.
    pub const abi_major_current: u16 = 3;
    pub const abi_minor_current: u16 = 0;
};

/// Platform hardware admission ceilings.
pub const PlatformLimits = struct {
    max_ram_bytes: u32 = 512 * 1024,
    max_stack_bytes: u32 = 64 * 1024,
    max_flash_bytes: u32 = 1024 * 1024,
    host_abi_major: u16 = Format.abi_major_current,
    host_abi_minor: u16 = Format.abi_minor_current,
};

/// On-disk wire header for `.fwapp` format revision 3 (224 bytes, zero padding).
pub const HeaderV3 = extern struct {
    magic: u32,
    format_version: u32,
    abi_major: u16,
    abi_minor: u16,
    app_version_major: u16,
    app_version_minor: u16,
    app_version_patch: u16,
    flags: u16,
    entry_offset: u32,
    code_size: u32,
    data_size: u32,
    bss_size: u32,
    stack_size: u32,
    ram_cap_bytes: u32,
    flash_cap_bytes: u32,
    capability_mask: u64,
    app_id: [appimg.Width.app_id]u8,
    display_name: [appimg.Width.display_name]u8,
    icon_offset: u32,
    icon_length: u32,
    payload_sha256: [Format.sha256_bytes]u8,
    signature: [Format.signature_bytes]u8,

    pub fn payloadLenChecked(self: HeaderV3) ?usize {
        const code_data = std.math.add(usize, self.code_size, self.data_size) catch return null;
        if (self.icon_length > 0) {
            const icon_end = std.math.add(usize, self.icon_offset, self.icon_length) catch return null;
            return @max(code_data, icon_end);
        }
        return code_data;
    }

    pub fn imageLenChecked(self: HeaderV3) ?usize {
        const plen = self.payloadLenChecked() orelse return null;
        return std.math.add(usize, Format.header_bytes_v3, plen) catch return null;
    }

    pub fn payloadLen(self: HeaderV3) usize {
        return self.payloadLenChecked() orelse std.math.maxInt(usize);
    }

    pub fn imageLen(self: HeaderV3) usize {
        return self.imageLenChecked() orelse std.math.maxInt(usize);
    }
};

comptime {
    std.debug.assert(@sizeOf(HeaderV3) == Format.header_bytes_v3);
    std.debug.assert(@offsetOf(HeaderV3, "capability_mask") == 48);
    std.debug.assert(@offsetOf(HeaderV3, "app_id") == 56);
    std.debug.assert(@offsetOf(HeaderV3, "display_name") == 88);
    std.debug.assert(@offsetOf(HeaderV3, "icon_offset") == 120);
    std.debug.assert(@offsetOf(HeaderV3, "payload_sha256") == 128);
    std.debug.assert(@offsetOf(HeaderV3, "signature") == Format.signature_offset_v3);
}

/// Errors returned while parsing, packing, or verifying `.fwapp` packages.
pub const Error = error{
    ShortImage,
    InvalidMagic,
    UnsupportedFormat,
    UnsupportedAbi,
    InvalidFlags,
    InvalidCapability,
    InvalidIdentity,
    BudgetExceeded,
    OutOfRange,
    DigestMismatch,
    UnsignedImage,
    AccessDenied,
    BadSignature,
    BufferTooSmall,
    SigningFailed,
};

/// Normalized in-memory manifest produced from v1, v2, or v3 containers.
pub const NormalizedManifest = struct {
    format_version: u32,
    abi_major: u16,
    abi_minor: u16,
    app_version_major: u16,
    app_version_minor: u16,
    app_version_patch: u16,
    flags: u16,
    entry_offset: u32,
    code_size: u32,
    data_size: u32,
    bss_size: u32,
    stack_size: u32,
    ram_cap_bytes: u32,
    flash_cap_bytes: u32,
    capability_mask: u64,
    app_id: [appimg.Width.app_id]u8,
    display_name: [appimg.Width.display_name]u8,
    header_size: usize,
    signature_offset: usize,
    payload_offset: usize,
    payload_len: usize,
    icon_offset: u32,
    icon_length: u32,
    payload_sha256: [Format.sha256_bytes]u8,
    signature: [Format.signature_bytes]u8,

    pub fn appIdSlice(self: *const NormalizedManifest) []const u8 {
        return std.mem.sliceTo(&self.app_id, 0);
    }

    pub fn displayNameSlice(self: *const NormalizedManifest) []const u8 {
        return std.mem.sliceTo(&self.display_name, 0);
    }

    pub fn codeSlice(self: *const NormalizedManifest, image: []const u8) []const u8 {
        const end = std.math.add(usize, self.payload_offset, self.code_size) catch return &.{};
        if (end > image.len) return &.{};
        return image[self.payload_offset..end];
    }

    pub fn dataSlice(self: *const NormalizedManifest, image: []const u8) []const u8 {
        const start = std.math.add(usize, self.payload_offset, self.code_size) catch return &.{};
        const end = std.math.add(usize, start, self.data_size) catch return &.{};
        if (end > image.len) return &.{};
        return image[start..end];
    }

    pub fn iconSlice(self: *const NormalizedManifest, image: []const u8) ?[]const u8 {
        if (self.icon_length == 0) return null;
        const start = std.math.add(usize, self.payload_offset, self.icon_offset) catch return null;
        const end = std.math.add(usize, start, self.icon_length) catch return null;
        if (end > image.len) return null;
        return image[start..end];
    }
};

/// Two non-contiguous signed byte runs (`header[0..sig_off]` and `payload`).
pub const SignedRuns = struct {
    head: []const u8,
    tail: []const u8,
};

/// Pluggable Ed25519 verification callback seam.
pub const VerifyFn = *const fn (
    ctx: ?*anyopaque,
    runs: SignedRuns,
    signature: *const [Format.signature_bytes]u8,
    public_key: *const [Format.pubkey_bytes]u8,
) bool;

/// Policy and trust anchor for admitting a `.fwapp` package.
pub const AdmissionPolicy = struct {
    public_key: *const [Format.pubkey_bytes]u8,
    granted_caps: u64,
    limits: PlatformLimits = .{},
    verify_fn: VerifyFn = defaultEd25519Verify,
    verify_ctx: ?*anyopaque = null,
};

/// Default freestanding Ed25519 signature verifier.
pub fn defaultEd25519Verify(
    ctx: ?*anyopaque,
    runs: SignedRuns,
    signature: *const [Format.signature_bytes]u8,
    public_key: *const [Format.pubkey_bytes]u8,
) bool {
    _ = ctx;
    const key = Ed25519.PublicKey.fromBytes(public_key.*) catch return false;
    var verifier = Ed25519.Signature.fromBytes(signature.*).verifier(key) catch return false;
    verifier.update(runs.head);
    verifier.update(runs.tail);
    verifier.verify() catch return false;
    return true;
}

/// Builder input for creating a v3 `.fwapp` image without heap allocation.
pub const PackSpec = struct {
    abi_major: u16 = Format.abi_major_current,
    abi_minor: u16 = Format.abi_minor_current,
    app_version_major: u16 = 1,
    app_version_minor: u16 = 0,
    app_version_patch: u16 = 0,
    flags: u16 = Flags.pic_code,
    entry_offset: u32 = 0,
    bss_size: u32 = 0,
    stack_size: u32 = 4096,
    ram_cap_bytes: u32 = 32 * 1024,
    flash_cap_bytes: u32 = 64 * 1024,
    capability_mask: u64 = CapMask.none,
    app_id: []const u8,
    display_name: []const u8,
};

/// Compute the exact total byte length needed to pack a v3 package.
pub fn packedSize(code_len: usize, data_len: usize, has_icon: bool) usize {
    const icon_len: usize = if (has_icon) Format.icon_bytes else 0;
    return Format.header_bytes_v3 +| code_len +| data_len +| icon_len;
}

/// Pack and deterministically Ed25519-sign a v3 `.fwapp` into `out_buf` (zero heap).
pub fn packInto(
    out_buf: []u8,
    spec: PackSpec,
    code: []const u8,
    data: []const u8,
    icon: ?*const [Format.icon_bytes]u8,
    key_pair: Ed25519.KeyPair,
) Error![]u8 {
    const icon_extra: usize = if (icon != null) Format.icon_bytes else 0;
    const cd_len = std.math.add(usize, code.len, data.len) catch return Error.OutOfRange;
    const payload_total = std.math.add(usize, cd_len, icon_extra) catch return Error.OutOfRange;
    const need = std.math.add(usize, Format.header_bytes_v3, payload_total) catch return Error.OutOfRange;
    if (out_buf.len < need) return Error.BufferTooSmall;
    if (spec.app_id.len == 0 or spec.app_id.len >= appimg.Width.app_id) return Error.InvalidIdentity;
    if (spec.display_name.len >= appimg.Width.display_name) return Error.InvalidIdentity;
    if (!validIdentityChars(spec.app_id)) return Error.InvalidIdentity;
    if ((spec.capability_mask & ~CapMask.known) != 0) return Error.InvalidCapability;
    if ((spec.flags & ~Flags.known) != 0) return Error.InvalidFlags;

    const code_u32: u32 = std.math.cast(u32, code.len) orelse return Error.OutOfRange;
    const data_u32: u32 = std.math.cast(u32, data.len) orelse return Error.OutOfRange;
    const icon_off: u32 = if (icon != null) std.math.add(u32, code_u32, data_u32) catch return Error.OutOfRange else 0;
    const icon_len: u32 = if (icon != null) Format.icon_bytes else 0;

    var hdr = std.mem.zeroes(HeaderV3);
    hdr.magic = Format.magic;
    hdr.format_version = Format.version_v3;
    hdr.abi_major = spec.abi_major;
    hdr.abi_minor = spec.abi_minor;
    hdr.app_version_major = spec.app_version_major;
    hdr.app_version_minor = spec.app_version_minor;
    hdr.app_version_patch = spec.app_version_patch;
    hdr.flags = spec.flags;
    hdr.entry_offset = spec.entry_offset;
    hdr.code_size = code_u32;
    hdr.data_size = data_u32;
    hdr.bss_size = spec.bss_size;
    hdr.stack_size = spec.stack_size;
    hdr.ram_cap_bytes = spec.ram_cap_bytes;
    hdr.flash_cap_bytes = spec.flash_cap_bytes;
    hdr.capability_mask = spec.capability_mask;
    @memcpy(hdr.app_id[0..spec.app_id.len], spec.app_id);
    @memcpy(hdr.display_name[0..spec.display_name.len], spec.display_name);
    hdr.icon_offset = icon_off;
    hdr.icon_length = icon_len;

    const payload_slice = out_buf[Format.header_bytes_v3..need];
    @memcpy(payload_slice[0..code.len], code);
    @memcpy(payload_slice[code.len..][0..data.len], data);
    if (icon) |ic| {
        @memcpy(payload_slice[icon_off..][0..Format.icon_bytes], ic);
    }

    Sha256.hash(payload_slice, &hdr.payload_sha256, .{});
    @memcpy(out_buf[0..Format.header_bytes_v3], std.mem.asBytes(&hdr));

    // Validate layout and caps before signing.
    _ = try parseWithLimits(out_buf[0..need], .{
        .max_ram_bytes = std.math.maxInt(u32),
        .max_stack_bytes = std.math.maxInt(u32),
        .max_flash_bytes = std.math.maxInt(u32),
        .host_abi_major = spec.abi_major,
        .host_abi_minor = spec.abi_minor,
    });

    var nonce_hasher = Sha256.init(.{});
    nonce_hasher.update(out_buf[0..Format.signature_offset_v3]);
    nonce_hasher.update(&hdr.payload_sha256);
    var base_nonce: [32]u8 = undefined;
    nonce_hasher.final(&base_nonce);

    var signer = key_pair.signerWithBaseNonce(base_nonce, null) catch return Error.SigningFailed;
    signer.update(out_buf[0..Format.signature_offset_v3]);
    signer.update(payload_slice);
    const sig = signer.finalize();
    @memcpy(out_buf[Format.signature_offset_v3..][0..Format.signature_bytes], &sig.toBytes());

    return out_buf[0..need];
}

/// Parse any `.fwapp` container (v1, v2, or v3) without verifying the Ed25519 signature.
pub fn parseWithLimits(bytes: []const u8, limits: PlatformLimits) Error!NormalizedManifest {
    if (bytes.len < 8) return Error.ShortImage;
    const magic = std.mem.readInt(u32, bytes[0..4], .little);
    if (magic != Format.magic) return Error.InvalidMagic;

    const version = std.mem.readInt(u32, bytes[4..8], .little);
    return switch (version) {
        Format.version_v1, Format.version_v2 => parseLegacy(bytes, limits),
        Format.version_v3 => parseV3(bytes, limits),
        else => Error.UnsupportedFormat,
    };
}

/// Full admission check: parse container, enforce resource caps, enforce ABI
/// compatibility, enforce capability policy, verify SHA-256 (v3), and verify Ed25519.
pub fn verify(policy: AdmissionPolicy, bytes: []const u8) Error!NormalizedManifest {
    if ((policy.granted_caps & ~CapMask.known) != 0) return Error.InvalidCapability;
    const manifest = try parseWithLimits(bytes, policy.limits);

    if ((manifest.capability_mask & ~policy.granted_caps) != 0) return Error.AccessDenied;
    if (std.mem.allEqual(u8, &manifest.signature, 0)) return Error.UnsignedImage;

    const runs: SignedRuns = .{
        .head = bytes[0..manifest.signature_offset],
        .tail = bytes[manifest.payload_offset..][0..manifest.payload_len],
    };
    if (!policy.verify_fn(policy.verify_ctx, runs, &manifest.signature, policy.public_key)) {
        return Error.BadSignature;
    }
    return manifest;
}

fn parseLegacy(bytes: []const u8, limits: PlatformLimits) Error!NormalizedManifest {
    const hdr = appimg.parse(bytes) catch |err| return switch (err) {
        appimg.Error.ShortImage => Error.ShortImage,
        appimg.Error.Unsupported => Error.UnsupportedAbi,
        appimg.Error.OutOfRange => Error.OutOfRange,
        appimg.Error.Validation => Error.InvalidIdentity,
    };

    const abi_major: u16 = std.math.cast(u16, hdr.min_api_version) orelse return Error.UnsupportedAbi;
    if (abi_major > limits.host_abi_major) return Error.UnsupportedAbi;

    const ram_needed = std.math.add(u32, hdr.data_size, hdr.stack_size) catch return Error.BudgetExceeded;
    const flash_needed = std.math.add(u32, hdr.code_size, hdr.data_size) catch return Error.BudgetExceeded;
    if (ram_needed > limits.max_ram_bytes or hdr.stack_size > limits.max_stack_bytes or flash_needed > limits.max_flash_bytes) {
        return Error.BudgetExceeded;
    }

    const payload_off = hdr.headerSize();
    const payload_len = hdr.payloadLen();
    if (payload_off > bytes.len or payload_len > bytes.len - payload_off) return Error.ShortImage;
    var digest: [Format.sha256_bytes]u8 = @splat(0);
    Sha256.hash(bytes[payload_off..][0..payload_len], &digest, .{});

    return .{
        .format_version = hdr.format_version,
        .abi_major = abi_major,
        .abi_minor = 0,
        .app_version_major = 0,
        .app_version_minor = 0,
        .app_version_patch = 0,
        .flags = Flags.none,
        .entry_offset = hdr.entry_offset,
        .code_size = hdr.code_size,
        .data_size = hdr.data_size,
        .bss_size = 0,
        .stack_size = hdr.stack_size,
        .ram_cap_bytes = ram_needed,
        .flash_cap_bytes = flash_needed,
        .capability_mask = @as(u64, hdr.capabilities),
        .app_id = hdr.app_id,
        .display_name = hdr.display_name,
        .header_size = hdr.headerSize(),
        .signature_offset = hdr.signatureOffset(),
        .payload_offset = payload_off,
        .payload_len = payload_len,
        .icon_offset = hdr.icon_offset,
        .icon_length = hdr.icon_length,
        .payload_sha256 = digest,
        .signature = hdr.signature,
    };
}

fn parseV3(bytes: []const u8, limits: PlatformLimits) Error!NormalizedManifest {
    if (bytes.len < Format.header_bytes_v3) return Error.ShortImage;
    var hdr: HeaderV3 = undefined;
    @memcpy(std.mem.asBytes(&hdr), bytes[0..Format.header_bytes_v3]);

    if ((hdr.flags & ~Flags.known) != 0) return Error.InvalidFlags;
    if ((hdr.capability_mask & ~CapMask.known) != 0) return Error.InvalidCapability;
    if (!terminated(&hdr.app_id) or !terminated(&hdr.display_name)) return Error.InvalidIdentity;
    const app_id_slice = std.mem.sliceTo(&hdr.app_id, 0);
    if (app_id_slice.len == 0 or !validIdentityChars(app_id_slice)) return Error.InvalidIdentity;

    // ABI compatibility check: major must be <= host major; if equal, minor <= host minor.
    if (hdr.abi_major == 0 or hdr.abi_major > limits.host_abi_major) return Error.UnsupportedAbi;
    if (hdr.abi_major == limits.host_abi_major and hdr.abi_minor > limits.host_abi_minor) {
        return Error.UnsupportedAbi;
    }

    // Sizes and entry offset bounds.
    if (hdr.code_size == 0) return Error.OutOfRange;
    if (hdr.entry_offset >= hdr.code_size) return Error.OutOfRange;
    if (hdr.stack_size < Format.stack_min) return Error.OutOfRange;

    // Declared RAM / stack / flash caps vs platform limits and section sums.
    if (hdr.ram_cap_bytes == 0 or hdr.ram_cap_bytes > limits.max_ram_bytes) return Error.BudgetExceeded;
    if (hdr.flash_cap_bytes == 0 or hdr.flash_cap_bytes > limits.max_flash_bytes) return Error.BudgetExceeded;
    if (hdr.stack_size > limits.max_stack_bytes or hdr.stack_size > hdr.ram_cap_bytes) return Error.BudgetExceeded;

    const ram_db = std.math.add(u64, hdr.data_size, hdr.bss_size) catch return Error.BudgetExceeded;
    const ram_total = std.math.add(u64, ram_db, hdr.stack_size) catch return Error.BudgetExceeded;
    if (ram_total > hdr.ram_cap_bytes) return Error.BudgetExceeded;

    const code_data = std.math.add(u64, hdr.code_size, hdr.data_size) catch return Error.OutOfRange;
    if (code_data > hdr.flash_cap_bytes) return Error.BudgetExceeded;

    // Icon metadata validation.
    if (hdr.icon_length != 0) {
        if (hdr.icon_length != Format.icon_bytes) return Error.OutOfRange;
        if (@as(u64, hdr.icon_offset) < code_data) return Error.OutOfRange;
        const icon_end = std.math.add(u64, hdr.icon_offset, hdr.icon_length) catch return Error.OutOfRange;
        if (icon_end > hdr.flash_cap_bytes) return Error.BudgetExceeded;
    } else if (hdr.icon_offset != 0) {
        return Error.OutOfRange;
    }

    const total_len = hdr.imageLenChecked() orelse return Error.OutOfRange;
    if (bytes.len < total_len) return Error.ShortImage;
    const plen = hdr.payloadLenChecked() orelse return Error.OutOfRange;

    const payload = bytes[Format.header_bytes_v3..][0..plen];
    var computed: [Format.sha256_bytes]u8 = undefined;
    Sha256.hash(payload, &computed, .{});
    if (!std.mem.eql(u8, &computed, &hdr.payload_sha256)) return Error.DigestMismatch;

    return .{
        .format_version = hdr.format_version,
        .abi_major = hdr.abi_major,
        .abi_minor = hdr.abi_minor,
        .app_version_major = hdr.app_version_major,
        .app_version_minor = hdr.app_version_minor,
        .app_version_patch = hdr.app_version_patch,
        .flags = hdr.flags,
        .entry_offset = hdr.entry_offset,
        .code_size = hdr.code_size,
        .data_size = hdr.data_size,
        .bss_size = hdr.bss_size,
        .stack_size = hdr.stack_size,
        .ram_cap_bytes = hdr.ram_cap_bytes,
        .flash_cap_bytes = hdr.flash_cap_bytes,
        .capability_mask = hdr.capability_mask,
        .app_id = hdr.app_id,
        .display_name = hdr.display_name,
        .header_size = Format.header_bytes_v3,
        .signature_offset = Format.signature_offset_v3,
        .payload_offset = Format.header_bytes_v3,
        .payload_len = plen,
        .icon_offset = hdr.icon_offset,
        .icon_length = hdr.icon_length,
        .payload_sha256 = hdr.payload_sha256,
        .signature = hdr.signature,
    };
}

fn terminated(buf: []const u8) bool {
    return std.mem.indexOfScalar(u8, buf, 0) != null;
}

fn validIdentityChars(id: []const u8) bool {
    if (std.mem.eql(u8, id, ".") or std.mem.eql(u8, id, "..")) return false;
    for (id) |b| {
        if (b < 0x21 or b > 0x7E) return false;
        if (b == '/' or b == '\\' or b == ':') return false;
    }
    return true;
}

test "v3 pack, parse, Ed25519 verify, and tamper detection (zero heap)" {
    const seed: [32]u8 = @splat(0x42);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const pubkey = kp.public_key.toBytes();

    const code: [64]u8 = @splat(0x47);
    const data = [_]u8{ 0x11, 0x22, 0x33, 0x44 };
    const icon: [Format.icon_bytes]u8 = @splat(0xAA);

    var buf: [1024]u8 = undefined;
    const img = try packInto(&buf, .{
        .app_id = "com.ra8.calc",
        .display_name = "Calculator",
        .capability_mask = CapMask.display | CapMask.fs | CapMask.audio,
        .stack_size = 2048,
        .bss_size = 1024,
        .ram_cap_bytes = 8192,
        .flash_cap_bytes = 16384,
    }, &code, &data, &icon, kp);

    const manifest = try verify(.{
        .public_key = &pubkey,
        .granted_caps = CapMask.known,
    }, img);
    try std.testing.expectEqual(Format.version_v3, manifest.format_version);
    try std.testing.expectEqualStrings("com.ra8.calc", manifest.appIdSlice());
    try std.testing.expectEqualStrings("Calculator", manifest.displayNameSlice());
    try std.testing.expectEqual(@as(usize, 64), manifest.codeSlice(img).len);
    try std.testing.expectEqual(@as(usize, 4), manifest.dataSlice(img).len);
    const icon_slice = manifest.iconSlice(img) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(usize, 64), icon_slice.len);

    // Withheld capability is rejected.
    try std.testing.expectError(Error.AccessDenied, verify(.{
        .public_key = &pubkey,
        .granted_caps = CapMask.display | CapMask.fs,
    }, img));

    // Tampered payload triggers DigestMismatch.
    var bad_payload: [1024]u8 = undefined;
    @memcpy(bad_payload[0..img.len], img);
    bad_payload[Format.header_bytes_v3] ^= 0xFF;
    try std.testing.expectError(Error.DigestMismatch, verify(.{
        .public_key = &pubkey,
        .granted_caps = CapMask.known,
    }, bad_payload[0..img.len]));

    // Tampered header field (display_name) triggers BadSignature.
    var bad_hdr: [1024]u8 = undefined;
    @memcpy(bad_hdr[0..img.len], img);
    bad_hdr[88] ^= 0x01;
    try std.testing.expectError(Error.BadSignature, verify(.{
        .public_key = &pubkey,
        .granted_caps = CapMask.known,
    }, bad_hdr[0..img.len]));

    // Unsigned image (zero signature) is refused.
    var unsigned: [1024]u8 = undefined;
    @memcpy(unsigned[0..img.len], img);
    @memset(unsigned[Format.signature_offset_v3..][0..Format.signature_bytes], 0);
    try std.testing.expectError(Error.UnsignedImage, verify(.{
        .public_key = &pubkey,
        .granted_caps = CapMask.known,
    }, unsigned[0..img.len]));
}

test "v3 RAM/stack/flash caps and ABI version-skew enforcement" {
    const seed: [32]u8 = @splat(0x77);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const pubkey = kp.public_key.toBytes();
    const code: [32]u8 = @splat(0x00);
    var buf: [512]u8 = undefined;

    // Exceeding RAM cap (bss + stack > ram_cap_bytes) fails at pack time.
    try std.testing.expectError(Error.BudgetExceeded, packInto(&buf, .{
        .app_id = "com.ra8.big",
        .display_name = "Big",
        .stack_size = 4096,
        .bss_size = 4096,
        .ram_cap_bytes = 4096,
        .flash_cap_bytes = 8192,
    }, &code, &.{}, null, kp));

    // Valid package with abi 3.1 rejected on host 3.0.
    const img_3_1 = try packInto(&buf, .{
        .abi_major = 3,
        .abi_minor = 1,
        .app_id = "com.ra8.future",
        .display_name = "Future",
        .stack_size = 2048,
        .ram_cap_bytes = 8192,
        .flash_cap_bytes = 8192,
    }, &code, &.{}, null, kp);

    try std.testing.expectError(Error.UnsupportedAbi, verify(.{
        .public_key = &pubkey,
        .granted_caps = CapMask.known,
        .limits = .{ .host_abi_major = 3, .host_abi_minor = 0 },
    }, img_3_1));

    // Accepted on host 3.1.
    _ = try verify(.{
        .public_key = &pubkey,
        .granted_caps = CapMask.known,
        .limits = .{ .host_abi_major = 3, .host_abi_minor = 1 },
    }, img_3_1);
}

test "v3 parser rejects malformed headers and manifest slicers guard truncated buffers" {
    try std.testing.expectError(Error.ShortImage, parseWithLimits(&[_]u8{ 0, 1, 2 }, .{}));

    var short_magic = [_]u8{ 0, 0, 0, 0, 3, 0, 0, 0 };
    try std.testing.expectError(Error.InvalidMagic, parseWithLimits(&short_magic, .{}));

    var bad_ver: [8]u8 = undefined;
    std.mem.writeInt(u32, bad_ver[0..4], Format.magic, .little);
    std.mem.writeInt(u32, bad_ver[4..8], 99, .little);
    try std.testing.expectError(Error.UnsupportedFormat, parseWithLimits(&bad_ver, .{}));

    const seed: [32]u8 = @splat(0x21);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const code: [32]u8 = @splat(0x90);
    const data = [_]u8{ 1, 2, 3, 4 };
    const icon: [Format.icon_bytes]u8 = @splat(0x55);
    var buf: [512]u8 = undefined;

    // Invalid flags, capabilities, and traversal identities fail packInto.
    try std.testing.expectError(Error.InvalidFlags, packInto(&buf, .{
        .app_id = "com.ra8.ok",
        .display_name = "Ok",
        .flags = 0x8000,
    }, &code, &data, null, kp));
    try std.testing.expectError(Error.InvalidCapability, packInto(&buf, .{
        .app_id = "com.ra8.ok",
        .display_name = "Ok",
        .capability_mask = @as(u64, 1) << 40,
    }, &code, &data, null, kp));
    try std.testing.expectError(Error.InvalidIdentity, packInto(&buf, .{
        .app_id = "../escape",
        .display_name = "Bad",
    }, &code, &data, null, kp));

    const img = try packInto(&buf, .{
        .app_id = "com.ra8.slice",
        .display_name = "Slice",
        .stack_size = 2048,
        .ram_cap_bytes = 8192,
        .flash_cap_bytes = 8192,
    }, &code, &data, &icon, kp);

    const manifest = try parseWithLimits(img, .{});
    // Truncated backing slices return empty/null instead of trapping OOB.
    const truncated = img[0..Format.header_bytes_v3];
    try std.testing.expectEqual(@as(usize, 0), manifest.codeSlice(truncated).len);
    try std.testing.expectEqual(@as(usize, 0), manifest.dataSlice(truncated).len);
    try std.testing.expect(manifest.iconSlice(truncated) == null);

    // Non-zero icon_offset with zero icon_length is rejected.
    var bad_icon: [512]u8 = undefined;
    @memcpy(bad_icon[0..img.len], img);
    std.mem.writeInt(u32, bad_icon[120..124], 36, .little);
    std.mem.writeInt(u32, bad_icon[124..128], 0, .little);
    try std.testing.expectError(Error.OutOfRange, parseWithLimits(bad_icon[0..img.len], .{}));
}
