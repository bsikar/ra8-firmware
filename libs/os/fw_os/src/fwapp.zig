//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `.fwapp` binary manifest parser (header CRC-32, payload CRC-32, pluggable
//! Ed25519 signature verification), capability bitmask policy enforcement, and
//! Armv8.1-M Cortex-M85 PMSAv8 (32-byte aligned, strict W^X, RO/XN) MPU region
//! descriptor builder.

const std = @import("std");
const types = @import("types.zig");
const app_mod = @import("app.zig");

const FwappCapabilities = app_mod.FwappCapabilities;
const FwappSlotInfo = app_mod.FwappSlotInfo;

pub const FWAPP_MAGIC: u32 = 0x50504146; // "FAPP" LE
pub const FWAPP_VERSION: u16 = 2;
pub const MANIFEST_SIZE: usize = 168;
pub const MPU_ALIGN: u32 = 32;
pub const MAX_MPU_REGIONS: usize = 8;

pub const FwappError = error{
    TruncatedHeader,
    BadMagic,
    UnsupportedVersion,
    HeaderCrcMismatch,
    PayloadLengthMismatch,
    PayloadCrcMismatch,
    InvalidAppId,
    InvalidGeometry,
    SignatureRequired,
    SignatureInvalid,
    CapabilityDenied,
    RamBudgetExceeded,
    CodeBudgetExceeded,
    MpuUnaligned,
    MpuOverlap,
    MpuWxViolation,
    MpuTooManyRegions,
    BufferTooSmall,
};

pub const FwappManifest = struct {
    version: u16 = FWAPP_VERSION,
    flags: u32 = 0,
    min_os_version: u16 = 1,
    app_version_major: u16 = 1,
    app_version_minor: u16 = 0,
    app_id_buf: [24]u8 = @splat(0),
    app_id_len: u8 = 0,
    title_buf: [24]u8 = @splat(0),
    title_len: u8 = 0,
    code_offset: u32 = MANIFEST_SIZE,
    code_size: u32 = 0,
    rodata_offset: u32 = 0,
    rodata_size: u32 = 0,
    ram_size: u32 = 0,
    stack_size: u32 = 0,
    entry_offset: u32 = 0,
    requested_caps: FwappCapabilities = .{},
    payload_crc32: u32 = 0,
    signature: [64]u8 = @splat(0),

    pub fn appId(self: *const FwappManifest) []const u8 {
        return self.app_id_buf[0..self.app_id_len];
    }

    pub fn title(self: *const FwappManifest) []const u8 {
        return self.title_buf[0..self.title_len];
    }

    pub fn setAppId(self: *FwappManifest, id: []const u8) void {
        self.app_id_buf = @splat(0);
        const n = @min(id.len, self.app_id_buf.len);
        @memcpy(self.app_id_buf[0..n], id[0..n]);
        self.app_id_len = @intCast(n);
    }

    pub fn setTitle(self: *FwappManifest, t: []const u8) void {
        self.title_buf = @splat(0);
        const n = @min(t.len, self.title_buf.len);
        @memcpy(self.title_buf[0..n], t[0..n]);
        self.title_len = @intCast(n);
    }

    pub fn hasNonZeroSignature(self: *const FwappManifest) bool {
        for (self.signature) |b| {
            if (b != 0) return true;
        }
        return false;
    }

    pub fn toSlotInfo(self: *const FwappManifest, granted: FwappCapabilities, sig_verified: bool) FwappSlotInfo {
        return .{
            .version_major = self.app_version_major,
            .version_minor = self.app_version_minor,
            .mpu_arena_kb = (self.ram_size + 1023) / 1024,
            .capabilities = granted,
            .signature_verified = sig_verified,
        };
    }
};

/// Pluggable Ed25519/crypto signature verifier hook (decoupled from crypto libs).
pub const SignatureVerifier = struct {
    ptr: *anyopaque,
    verify: *const fn (
        ptr: *anyopaque,
        header_bytes: []const u8,
        payload_bytes: []const u8,
        signature: *const [64]u8,
    ) bool,
};

/// Encode a `FwappManifest` into the canonical 168-byte binary header with IEEE CRC-32:
///   0..20    fixed header fields (20B)
///   20..40   app_id (20B, NUL-padded)
///   40..60   title (20B, NUL-padded)
///   60..96   geometry + caps + payload_crc32 (36B)
///   96..100  reserved (4B)
///   100..164 Ed25519 signature (64B)
///   164..168 header_crc32 (4B)
pub fn encodeManifest(m: *const FwappManifest, out: []u8) FwappError!usize {
    if (out.len < MANIFEST_SIZE) return FwappError.BufferTooSmall;
    @memset(out[0..MANIFEST_SIZE], 0);
    std.mem.writeInt(u32, out[0..4], FWAPP_MAGIC, .little);
    std.mem.writeInt(u16, out[4..6], m.version, .little);
    std.mem.writeInt(u16, out[6..8], @intCast(MANIFEST_SIZE), .little);
    std.mem.writeInt(u32, out[8..12], m.flags, .little);
    std.mem.writeInt(u16, out[12..14], m.min_os_version, .little);
    std.mem.writeInt(u16, out[14..16], m.app_version_major, .little);
    std.mem.writeInt(u16, out[16..18], m.app_version_minor, .little);
    std.mem.writeInt(u16, out[18..20], 0, .little);

    @memcpy(out[20..40], m.app_id_buf[0..20]);
    @memcpy(out[40..60], m.title_buf[0..20]);

    std.mem.writeInt(u32, out[60..64], m.code_offset, .little);
    std.mem.writeInt(u32, out[64..68], m.code_size, .little);
    std.mem.writeInt(u32, out[68..72], m.rodata_offset, .little);
    std.mem.writeInt(u32, out[72..76], m.rodata_size, .little);
    std.mem.writeInt(u32, out[76..80], m.ram_size, .little);
    std.mem.writeInt(u32, out[80..84], m.stack_size, .little);
    std.mem.writeInt(u32, out[84..88], m.entry_offset, .little);
    std.mem.writeInt(u32, out[88..92], @bitCast(m.requested_caps), .little);
    std.mem.writeInt(u32, out[92..96], m.payload_crc32, .little);
    std.mem.writeInt(u32, out[96..100], 0, .little);

    @memcpy(out[100..164], &m.signature);
    const hdr_crc = std.hash.Crc32.hash(out[0..164]);
    std.mem.writeInt(u32, out[164..168], hdr_crc, .little);
    return MANIFEST_SIZE;
}

/// Parse and validate a 168-byte `.fwapp` binary manifest header.
pub fn parseManifest(bytes: []const u8) FwappError!FwappManifest {
    if (bytes.len < MANIFEST_SIZE) return FwappError.TruncatedHeader;
    const magic = std.mem.readInt(u32, bytes[0..4], .little);
    if (magic != FWAPP_MAGIC) return FwappError.BadMagic;

    const version = std.mem.readInt(u16, bytes[4..6], .little);
    const hdr_len = std.mem.readInt(u16, bytes[6..8], .little);
    if (version != FWAPP_VERSION or hdr_len != MANIFEST_SIZE) return FwappError.UnsupportedVersion;

    const expected_crc = std.mem.readInt(u32, bytes[164..168], .little);
    const actual_crc = std.hash.Crc32.hash(bytes[0..164]);
    if (expected_crc != actual_crc) return FwappError.HeaderCrcMismatch;

    var m = FwappManifest{
        .version = version,
        .flags = std.mem.readInt(u32, bytes[8..12], .little),
        .min_os_version = std.mem.readInt(u16, bytes[12..14], .little),
        .app_version_major = std.mem.readInt(u16, bytes[14..16], .little),
        .app_version_minor = std.mem.readInt(u16, bytes[16..18], .little),
        .code_offset = std.mem.readInt(u32, bytes[60..64], .little),
        .code_size = std.mem.readInt(u32, bytes[64..68], .little),
        .rodata_offset = std.mem.readInt(u32, bytes[68..72], .little),
        .rodata_size = std.mem.readInt(u32, bytes[72..76], .little),
        .ram_size = std.mem.readInt(u32, bytes[76..80], .little),
        .stack_size = std.mem.readInt(u32, bytes[80..84], .little),
        .entry_offset = std.mem.readInt(u32, bytes[84..88], .little),
        .requested_caps = @bitCast(std.mem.readInt(u32, bytes[88..92], .little)),
        .payload_crc32 = std.mem.readInt(u32, bytes[92..96], .little),
    };
    @memcpy(&m.signature, bytes[100..164]);

    const id_len = boundedCStrLen(bytes[20..40]);
    if (id_len == 0 or !isSafeAsciiId(bytes[20 .. 20 + id_len])) return FwappError.InvalidAppId;
    @memcpy(m.app_id_buf[0..id_len], bytes[20 .. 20 + id_len]);
    m.app_id_len = @intCast(id_len);

    const title_len = boundedCStrLen(bytes[40..60]);
    @memcpy(m.title_buf[0..title_len], bytes[40 .. 40 + title_len]);
    m.title_len = @intCast(title_len);

    if (m.code_size == 0 or m.entry_offset >= m.code_size) return FwappError.InvalidGeometry;
    if (m.ram_size == 0 or m.stack_size == 0 or m.stack_size > m.ram_size) return FwappError.InvalidGeometry;
    if ((m.code_size & (MPU_ALIGN - 1)) != 0 or (m.ram_size & (MPU_ALIGN - 1)) != 0) {
        return FwappError.InvalidGeometry;
    }
    if (m.rodata_size > 0 and (m.rodata_size & (MPU_ALIGN - 1)) != 0) {
        return FwappError.InvalidGeometry;
    }

    return m;
}

/// Verify payload length, payload CRC-32, and optional cryptographic signature.
pub fn verifyImage(
    manifest: *const FwappManifest,
    header_bytes: []const u8,
    payload: []const u8,
    verifier: ?SignatureVerifier,
    require_signature: bool,
) FwappError!bool {
    const expected_payload_len: u64 = @as(u64, manifest.code_size) + @as(u64, manifest.rodata_size);
    if (payload.len != expected_payload_len) return FwappError.PayloadLengthMismatch;

    const crc = std.hash.Crc32.hash(payload);
    if (crc != manifest.payload_crc32) return FwappError.PayloadCrcMismatch;

    if (verifier) |v| {
        if (!v.verify(v.ptr, header_bytes, payload, &manifest.signature)) {
            return FwappError.SignatureInvalid;
        }
        return true;
    }
    if (require_signature) return FwappError.SignatureRequired;
    return false;
}

// ---------------------------------------------------------------------------
// Capability Policy
// ---------------------------------------------------------------------------

pub const CapabilityPolicy = struct {
    allowed_mask: FwappCapabilities = .{
        .display = true,
        .input = true,
        .storage_app_dir = true,
        .audio_control = true,
        .network = false,
        .frontlight = false,
    },
    require_signature: bool = true,
    deny_unknown_reserved_bits: bool = true,
    max_ram_kb: u32 = 256,
    max_code_kb: u32 = 512,

    pub fn evaluate(self: *const CapabilityPolicy, m: *const FwappManifest, sig_verified: bool) FwappError!FwappCapabilities {
        if (self.require_signature and !sig_verified) return FwappError.SignatureRequired;
        if (m.ram_size > @as(u64, self.max_ram_kb) * 1024) return FwappError.RamBudgetExceeded;
        const code_total: u64 = @as(u64, m.code_size) + @as(u64, m.rodata_size);
        if (code_total > @as(u64, self.max_code_kb) * 1024) return FwappError.CodeBudgetExceeded;

        const req_bits: u32 = @bitCast(m.requested_caps);
        const allow_bits: u32 = @bitCast(self.allowed_mask);
        if (self.deny_unknown_reserved_bits and m.requested_caps._reserved != 0) {
            return FwappError.CapabilityDenied;
        }
        if ((req_bits & ~allow_bits) != 0) return FwappError.CapabilityDenied;
        return @bitCast(req_bits & allow_bits);
    }
};

// ---------------------------------------------------------------------------
// Cortex-M85 Armv8.1-M PMSAv8 MPU Region Descriptor Builder
// ---------------------------------------------------------------------------

pub const MpuAccess = enum(u2) {
    privileged_rw_only = 0b00,
    all_rw = 0b01,
    privileged_ro_only = 0b10,
    all_ro = 0b11,
};

pub const MpuShareability = enum(u2) {
    non_shareable = 0b00,
    outer_shareable = 0b10,
    inner_shareable = 0b11,
};

pub const MpuRegionKind = enum(u8) {
    code_rx = 0,
    rodata_ro = 1,
    stack_guard = 2,
    ram_rw = 3,
    shared_ipc_rw = 4,
};

/// Single Cortex-M85 PMSAv8 MPU region descriptor (`RBAR` + `RLAR`).
pub const MpuRegion = struct {
    kind: MpuRegionKind,
    base: u32,
    size: u32,
    access: MpuAccess,
    xn: bool,
    pxn: bool,
    attr_index: u3 = 0,
    shareability: MpuShareability = .non_shareable,
    enabled: bool = true,

    pub fn limit(self: MpuRegion) u32 {
        return self.base + self.size - 1;
    }

    /// Armv8.1-M PMSAv8 `MPU_RBAR`: BASE[31:5] | SH[4:3] | AP[2:1] | XN[0].
    pub fn rbar(self: MpuRegion) u32 {
        return (self.base & 0xFFFF_FFE0) |
            (@as(u32, @backingInt(self.shareability)) << 3) |
            (@as(u32, @backingInt(self.access)) << 1) |
            @as(u32, @intFromBool(self.xn));
    }

    /// Armv8.1-M PMSAv8 `MPU_RLAR`: LIMIT[31:5] | PXN[4] | AttrIndx[3:1] | EN[0].
    pub fn rlar(self: MpuRegion) u32 {
        return (self.limit() & 0xFFFF_FFE0) |
            (@as(u32, @intFromBool(self.pxn)) << 4) |
            (@as(u32, self.attr_index) << 1) |
            @as(u32, @intFromBool(self.enabled));
    }
};

pub const MpuArenaLayout = struct {
    code_base: u32,
    rodata_base: u32 = 0,
    ram_base: u32,
    stack_guard_bytes: u32 = MPU_ALIGN,
    shared_ipc_base: u32 = 0,
    shared_ipc_size: u32 = 0,
    code_attr_index: u3 = 0,
    ram_attr_index: u3 = 1,
    ipc_attr_index: u3 = 2,
};

pub const MpuPlan = struct {
    regions: [MAX_MPU_REGIONS]MpuRegion = undefined,
    count: usize = 0,

    pub fn slice(self: *const MpuPlan) []const MpuRegion {
        return self.regions[0..self.count];
    }

    fn append(self: *MpuPlan, region: MpuRegion) FwappError!void {
        if (self.count >= self.regions.len) return FwappError.MpuTooManyRegions;
        try validateSingleRegion(region);
        for (self.regions[0..self.count]) |existing| {
            if (regionsOverlap(existing, region)) return FwappError.MpuOverlap;
        }
        self.regions[self.count] = region;
        self.count += 1;
    }
};

/// Build and validate a strict W^X, 32-byte aligned Cortex-M85 PMSAv8 MPU plan
/// for a verified `.fwapp` manifest and physical arena placement.
pub fn buildMpuPlan(
    manifest: *const FwappManifest,
    granted: FwappCapabilities,
    layout: MpuArenaLayout,
) FwappError!MpuPlan {
    var plan = MpuPlan{};

    // Region 0: Code (unprivileged RO + execute, privileged XN).
    try plan.append(.{
        .kind = .code_rx,
        .base = layout.code_base,
        .size = manifest.code_size,
        .access = .all_ro,
        .xn = false,
        .pxn = true,
        .attr_index = layout.code_attr_index,
    });

    // Optional Region 1: Rodata (unprivileged RO, XN + PXN).
    if (manifest.rodata_size > 0) {
        const ro_base = if (layout.rodata_base != 0)
            layout.rodata_base
        else
            layout.code_base + manifest.code_size;
        try plan.append(.{
            .kind = .rodata_ro,
            .base = ro_base,
            .size = manifest.rodata_size,
            .access = .all_ro,
            .xn = true,
            .pxn = true,
            .attr_index = layout.code_attr_index,
        });
    }

    // Optional Stack Guard (privileged-only no-user-access barrier at bottom of RAM arena).
    var ram_start = layout.ram_base;
    var ram_avail = manifest.ram_size;
    if (layout.stack_guard_bytes > 0) {
        if ((layout.stack_guard_bytes & (MPU_ALIGN - 1)) != 0) return FwappError.MpuUnaligned;
        if (layout.stack_guard_bytes >= manifest.ram_size) return FwappError.InvalidGeometry;
        try plan.append(.{
            .kind = .stack_guard,
            .base = layout.ram_base,
            .size = layout.stack_guard_bytes,
            .access = .privileged_ro_only,
            .xn = true,
            .pxn = true,
            .attr_index = layout.ram_attr_index,
        });
        ram_start += layout.stack_guard_bytes;
        ram_avail -= layout.stack_guard_bytes;
    }

    // App RAM (unprivileged RW, XN + PXN).
    try plan.append(.{
        .kind = .ram_rw,
        .base = ram_start,
        .size = ram_avail,
        .access = .all_rw,
        .xn = true,
        .pxn = true,
        .attr_index = layout.ram_attr_index,
    });

    // Optional shared IPC/display window only when display or audio_control capability granted.
    if (layout.shared_ipc_size > 0 and (granted.display or granted.audio_control)) {
        try plan.append(.{
            .kind = .shared_ipc_rw,
            .base = layout.shared_ipc_base,
            .size = layout.shared_ipc_size,
            .access = .all_rw,
            .xn = true,
            .pxn = true,
            .attr_index = layout.ipc_attr_index,
            .shareability = .inner_shareable,
        });
    }

    return plan;
}

pub fn validateMpuPlan(plan: *const MpuPlan) FwappError!void {
    const regs = plan.slice();
    for (regs, 0..) |r, i| {
        try validateSingleRegion(r);
        var j = i + 1;
        while (j < regs.len) : (j += 1) {
            if (regionsOverlap(r, regs[j])) return FwappError.MpuOverlap;
        }
    }
}

fn validateSingleRegion(r: MpuRegion) FwappError!void {
    if (r.size < MPU_ALIGN) return FwappError.MpuUnaligned;
    if ((r.base & (MPU_ALIGN - 1)) != 0 or (r.size & (MPU_ALIGN - 1)) != 0) {
        return FwappError.MpuUnaligned;
    }
    const end64: u64 = @as(u64, r.base) + @as(u64, r.size);
    if (end64 > @as(u64, std.math.maxInt(u32)) + 1) return FwappError.InvalidGeometry;

    // Enforce strict W^X: writable regions MUST have XN = true.
    const is_writable = (r.access == .all_rw or r.access == .privileged_rw_only);
    if (is_writable and !r.xn) return FwappError.MpuWxViolation;
}

fn regionsOverlap(a: MpuRegion, b: MpuRegion) bool {
    const a_end: u64 = @as(u64, a.base) + @as(u64, a.size);
    const b_end: u64 = @as(u64, b.base) + @as(u64, b.size);
    return @as(u64, a.base) < b_end and @as(u64, b.base) < a_end;
}

fn boundedCStrLen(slice: []const u8) usize {
    for (slice, 0..) |ch, i| {
        if (ch == 0) return i;
    }
    return slice.len;
}

fn isSafeAsciiId(s: []const u8) bool {
    for (s) |ch| {
        const ok = (ch >= 'a' and ch <= 'z') or
            (ch >= '0' and ch <= '9') or
            ch == '_' or ch == '-' or ch == '.';
        if (!ok) return false;
    }
    return true;
}

test "fwapp manifest encode, parse, CRC-32 verification, and corruption rejection" {
    var payload: [5120]u8 = @splat(0x5A);
    const m = makeValidManifest(&payload);

    var hdr: [os.fwapp.MANIFEST_SIZE]u8 = undefined;
    const n = try os.fwapp.encodeManifest(&m, &hdr);
    try testing.expectEqual(os.fwapp.MANIFEST_SIZE, n);

    const parsed = try os.fwapp.parseManifest(&hdr);
    try testing.expectEqualStrings("chess.fwapp", parsed.appId());
    try testing.expectEqualStrings("Chess", parsed.title());
    try testing.expectEqual(@as(u32, 4096), parsed.code_size);
    try testing.expectEqual(@as(u32, 1024), parsed.rodata_size);
    try testing.expectEqual(@as(u32, 65536), parsed.ram_size);
    try testing.expect(parsed.hasNonZeroSignature());

    // Header CRC tamper rejected.
    var bad_hdr = hdr;
    bad_hdr[25] ^= 0x01;
    try testing.expectError(os.FwappError.HeaderCrcMismatch, os.fwapp.parseManifest(&bad_hdr));

    // Bad magic & truncated header rejected.
    var bad_magic = hdr;
    bad_magic[0] = 0;
    try testing.expectError(os.FwappError.BadMagic, os.fwapp.parseManifest(&bad_magic));
    try testing.expectError(os.FwappError.TruncatedHeader, os.fwapp.parseManifest(hdr[0..64]));

    // Payload CRC & length verification + pluggable signature verifier.
    const MockSig = struct {
        accept: bool = true,
        fn verify(raw: *anyopaque, _: []const u8, _: []const u8, sig: *const [64]u8) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            return self.accept and sig[0] == 0xAB and sig[63] == 0xCD;
        }
    };
    var sig_ok = MockSig{ .accept = true };
    const verified = try os.fwapp.verifyImage(
        &parsed,
        &hdr,
        &payload,
        .{ .ptr = @ptrCast(&sig_ok), .verify = MockSig.verify },
        true,
    );
    try testing.expect(verified);

    // Reject missing verifier when signature required.
    try testing.expectError(
        os.FwappError.SignatureRequired,
        os.fwapp.verifyImage(&parsed, &hdr, &payload, null, true),
    );

    // Reject bad signature.
    var sig_bad = MockSig{ .accept = false };
    try testing.expectError(
        os.FwappError.SignatureInvalid,
        os.fwapp.verifyImage(&parsed, &hdr, &payload, .{ .ptr = @ptrCast(&sig_bad), .verify = MockSig.verify }, true),
    );

    // Reject payload tamper.
    payload[100] ^= 0xFF;
    try testing.expectError(
        os.FwappError.PayloadCrcMismatch,
        os.fwapp.verifyImage(&parsed, &hdr, &payload, null, false),
    );
}

const testing = std.testing;
const os = @import("fw_os.zig");

fn makeValidManifest(payload: []const u8) os.FwappManifest {
    var m = os.FwappManifest{
        .code_offset = os.fwapp.MANIFEST_SIZE,
        .code_size = 4096,
        .rodata_offset = os.fwapp.MANIFEST_SIZE + 4096,
        .rodata_size = 1024,
        .ram_size = 65536,
        .stack_size = 8192,
        .entry_offset = 64,
        .requested_caps = .{ .display = true, .input = true, .storage_app_dir = true },
        .payload_crc32 = std.hash.Crc32.hash(payload),
    };
    m.setAppId("chess.fwapp");
    m.setTitle("Chess");
    m.signature[0] = 0xAB;
    m.signature[63] = 0xCD;
    return m;
}

test "fwapp CapabilityPolicy enforces signature, RAM/code budgets, and capability mask" {
    var payload: [5120]u8 = @splat(0x11);
    var m = makeValidManifest(&payload);
    const policy = os.CapabilityPolicy{
        .allowed_mask = .{ .display = true, .input = true, .storage_app_dir = true },
        .require_signature = true,
        .max_ram_kb = 128,
        .max_code_kb = 64,
    };

    const granted = try policy.evaluate(&m, true);
    try testing.expect(granted.display and granted.input and granted.storage_app_dir);
    try testing.expect(!granted.network);

    // Unsigned rejected when require_signature = true.
    try testing.expectError(os.FwappError.SignatureRequired, policy.evaluate(&m, false));

    // Requesting unallowed network capability denied.
    m.requested_caps.network = true;
    try testing.expectError(os.FwappError.CapabilityDenied, policy.evaluate(&m, true));
    m.requested_caps.network = false;

    // Exceeding RAM budget denied.
    m.ram_size = 256 * 1024;
    try testing.expectError(os.FwappError.RamBudgetExceeded, policy.evaluate(&m, true));
}

test "fwapp Cortex-M85 PMSAv8 MPU builder enforces 32B alignment, non-overlap, and strict W^X" {
    var payload: [5120]u8 = @splat(0x22);
    const m = makeValidManifest(&payload);
    const granted = os.FwappCapabilities{ .display = true, .input = true };

    const plan = try os.fwapp.buildMpuPlan(&m, granted, .{
        .code_base = 0x0204_0000,
        .rodata_base = 0x0204_1000,
        .ram_base = 0x2208_0000,
        .stack_guard_bytes = 64,
        .shared_ipc_base = 0x220C_0000,
        .shared_ipc_size = 4096,
    });
    try os.fwapp.validateMpuPlan(&plan);
    try testing.expectEqual(@as(usize, 5), plan.slice().len);

    // Verify exact Armv8.1-M PMSAv8 RBAR/RLAR invariants per region:
    // Region 0: Code RX (AP=all_ro=0b11, XN=0, PXN=1, EN=1).
    const r_code = plan.slice()[0];
    try testing.expectEqual(os.MpuRegionKind.code_rx, r_code.kind);
    try testing.expectEqual(@as(u32, 0x0204_0000), r_code.rbar() & 0xFFFF_FFE0);
    try testing.expectEqual(@as(u32, 0), r_code.rbar() & 1); // XN = 0
    try testing.expectEqual(@as(u32, 0b11 << 1), r_code.rbar() & 0b110); // AP = all_ro
    try testing.expectEqual(@as(u32, 1 << 4), r_code.rlar() & (1 << 4)); // PXN = 1
    try testing.expectEqual(@as(u32, 1), r_code.rlar() & 1); // EN = 1

    // Region 1: Rodata RO (AP=all_ro, XN=1, PXN=1).
    const r_ro = plan.slice()[1];
    try testing.expectEqual(os.MpuRegionKind.rodata_ro, r_ro.kind);
    try testing.expectEqual(@as(u32, 1), r_ro.rbar() & 1); // XN = 1

    // Region 2: Stack guard (privileged_ro_only, XN=1) and Region 3: RAM RW (all_rw, XN=1).
    const r_guard = plan.slice()[2];
    const r_ram = plan.slice()[3];
    try testing.expectEqual(os.MpuRegionKind.stack_guard, r_guard.kind);
    try testing.expectEqual(@as(u32, 0x2208_0000), r_guard.base);
    try testing.expectEqual(@as(u32, 0x2208_0040), r_ram.base);
    try testing.expectEqual(@as(u32, 65536 - 64), r_ram.size);
    try testing.expectEqual(@as(u32, 1), r_ram.rbar() & 1); // XN = 1 (strict W^X)

    // Unaligned code_base rejected!
    try testing.expectError(os.FwappError.MpuUnaligned, os.fwapp.buildMpuPlan(&m, granted, .{
        .code_base = 0x0204_0010, // not 32B aligned
        .ram_base = 0x2208_0000,
    }));

    // Overlapping RAM & shared IPC rejected!
    try testing.expectError(os.FwappError.MpuOverlap, os.fwapp.buildMpuPlan(&m, granted, .{
        .code_base = 0x0204_0000,
        .ram_base = 0x2208_0000,
        .shared_ipc_base = 0x2208_1000,
        .shared_ipc_size = 4096,
    }));

    // Direct W^X violation rejected by validateMpuPlan!
    var wx_plan = os.MpuPlan{};
    wx_plan.regions[0] = .{
        .kind = .ram_rw,
        .base = 0x2208_0000,
        .size = 4096,
        .access = .all_rw,
        .xn = false, // RWX violation!
        .pxn = true,
    };
    wx_plan.count = 1;
    try testing.expectError(os.FwappError.MpuWxViolation, os.fwapp.validateMpuPlan(&wx_plan));
}
