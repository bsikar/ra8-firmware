//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Reusable ESP32-C6 co-processor chunked OTA state machine (`RA8FW-2695`).
//!
//! Features:
//! - Per-chunk IEEE CRC-32 + whole-image IEEE CRC-32 (and optional SHA-256).
//! - Bounded per-chunk retry with deterministic retry budget accounting.
//! - Monotonic version check with configurable downgrade/same-version policy.
//! - ROM-bootloader recovery fallback hooks when normal RPC/SPI OTA fails.
//! - Zero heap allocation; freestanding ARMv8-M clean.

const std = @import("std");
const impl = @import("internal/root.zig");
const bn = @import("bundle");

pub const default_chunk_size: u16 = 1024;
pub const max_chunk_size_limit: u16 = 4096;
pub const default_max_image_bytes: u32 = 2 * 1024 * 1024;
pub const default_max_chunk_retries: u8 = 3;

pub const State = enum(u8) {
    idle = 0,
    checking_version = 1,
    beginning = 2,
    streaming = 3,
    finalizing = 4,
    rebooting = 5,
    rom_fallback = 6,
    complete = 7,
    failed = 8,
};

pub const Error = error{
    InvalidArg,
    InvalidState,
    ImageTooLarge,
    VersionQueryFailed,
    VersionRejected,
    BeginFailed,
    ChunkTooLarge,
    LengthOverflow,
    RetryExhausted,
    IncompleteImage,
    ImageCrcMismatch,
    ImageSha256Mismatch,
    FinalizeFailed,
    RebootFailed,
    RomFallbackUnavailable,
    RomFallbackFailed,
};

/// Semantic + build firmware version for the ESP32-C6 co-processor.
pub const Version = struct {
    major: u8 = 0,
    minor: u8 = 0,
    patch: u8 = 0,
    build: u16 = 0,

    pub fn compare(a: Version, b: Version) std.math.Order {
        if (a.major != b.major) return std.math.order(a.major, b.major);
        if (a.minor != b.minor) return std.math.order(a.minor, b.minor);
        if (a.patch != b.patch) return std.math.order(a.patch, b.patch);
        return std.math.order(a.build, b.build);
    }

    pub fn isNewerThan(self: Version, other: Version) bool {
        return compare(self, other) == .gt;
    }

    /// Unpack a 32-bit `RA8U` `image_version` word (`major<<24 | minor<<16 | patch<<8 | build_lo`).
    pub fn fromPackedU32(packed_ver: u32) Version {
        return .{
            .major = @truncate(packed_ver >> 24),
            .minor = @truncate(packed_ver >> 16),
            .patch = @truncate(packed_ver >> 8),
            .build = @as(u16, @as(u8, @truncate(packed_ver))),
        };
    }

    pub fn toPackedU32(self: Version) u32 {
        return (@as(u32, self.major) << 24) |
            (@as(u32, self.minor) << 16) |
            (@as(u32, self.patch) << 8) |
            @as(u32, @as(u8, @truncate(self.build)));
    }
};

/// Target ESP32-C6 image metadata passed to `CoprocessorOta.start`.
pub const ImageMeta = struct {
    total_bytes: u32,
    image_crc32: u32,
    target_version: Version,
    chunk_size: u16 = default_chunk_size,
    expected_sha256: ?[32]u8 = null,

    /// Derive `ImageMeta` from an `RA8U` bundle `ImageDesc` targeting `.esp32_c6`.
    pub fn fromBundleDesc(desc: bn.ImageDesc, image_crc32: u32, chunk_size: u16) Error!ImageMeta {
        if (desc.target != @backingInt(bn.Target.esp32_c6)) return error.InvalidArg;
        if (desc.size == 0) return error.InvalidArg;
        return .{
            .total_bytes = desc.size,
            .image_crc32 = image_crc32,
            .target_version = Version.fromPackedU32(desc.image_version),
            .chunk_size = chunk_size,
            .expected_sha256 = desc.sha256,
        };
    }
};

pub const Config = struct {
    max_image_bytes: u32 = default_max_image_bytes,
    max_chunk_size: u16 = max_chunk_size_limit,
    max_chunk_retries: u8 = default_max_chunk_retries,
    allow_downgrade: bool = false,
    allow_same_version: bool = false,
    enable_rom_fallback: bool = true,
};

/// Pluggable transport hooks connecting `CoprocessorOta` to SPI/UART RPC and
/// optional ESP32-C6 ROM bootloader recovery.
pub const Transport = struct {
    ctx: ?*anyopaque = null,
    /// Optional query of the currently running C6 firmware version.
    queryVersionFn: ?*const fn (ctx: ?*anyopaque, out_ver: *Version) u16 = null,
    /// Begin an OTA session on the C6 for `total_bytes` expecting `image_crc32`.
    beginFn: *const fn (ctx: ?*anyopaque, total_bytes: u32, image_crc32: u32) u16,
    /// Send chunk `seq` at byte `offset` along with its per-chunk IEEE CRC-32.
    writeChunkFn: *const fn (
        ctx: ?*anyopaque,
        seq: u32,
        offset: u32,
        data: []const u8,
        chunk_crc32: u32,
    ) u16,
    /// Finalize and verify whole-image CRC-32 on the C6.
    endFn: *const fn (ctx: ?*anyopaque, total_bytes: u32, image_crc32: u32) u16,
    /// Optional reboot trigger to switch the C6 into the newly flashed partition.
    rebootFn: ?*const fn (ctx: ?*anyopaque) u16 = null,
    /// Optional ROM-bootloader fallback: strap GPIO0 low + pulse EN.
    romEnterBootloaderFn: ?*const fn (ctx: ?*anyopaque) u16 = null,
    /// Optional ROM-bootloader fallback: stream image via SLIP/UART ROM protocol.
    romFlashImageFn: ?*const fn (ctx: ?*anyopaque, total_bytes: u32, image_crc32: u32) u16 = null,
    /// Optional ROM-bootloader fallback: release GPIO0 + hard-reset into app.
    romExitBootloaderFn: ?*const fn (ctx: ?*anyopaque) u16 = null,
};

pub const Progress = struct {
    state: State,
    bytes_sent: u32,
    bytes_total: u32,
    chunks_sent: u32,
    retries_used: u32,
    last_transport_err: u16,
    used_rom_fallback: bool,
};

/// Zero-heap ESP32-C6 chunked OTA state machine.
pub const CoprocessorOta = struct {
    cfg: Config,
    transport: Transport,
    state: State = .idle,
    meta: ImageMeta = .{
        .total_bytes = 0,
        .image_crc32 = 0,
        .target_version = .{},
    },
    current_version: ?Version = null,
    bytes_sent: u32 = 0,
    chunks_sent: u32 = 0,
    retries_used: u32 = 0,
    last_transport_err: u16 = impl.err.ok,
    used_rom_fallback: bool = false,
    running_crc: std.hash.Crc32 = std.hash.Crc32.init(),
    running_sha: std.crypto.hash.sha2.Sha256 = std.crypto.hash.sha2.Sha256.init(.{}),

    pub fn init(cfg: Config, transport: Transport) CoprocessorOta {
        return .{
            .cfg = cfg,
            .transport = transport,
        };
    }

    pub fn reset(self: *CoprocessorOta) void {
        self.state = .idle;
        self.meta = .{
            .total_bytes = 0,
            .image_crc32 = 0,
            .target_version = .{},
        };
        self.current_version = null;
        self.bytes_sent = 0;
        self.chunks_sent = 0;
        self.retries_used = 0;
        self.last_transport_err = impl.err.ok;
        self.used_rom_fallback = false;
        self.running_crc = std.hash.Crc32.init();
        self.running_sha = std.crypto.hash.sha2.Sha256.init(.{});
    }

    pub fn progress(self: *const CoprocessorOta) Progress {
        return .{
            .state = self.state,
            .bytes_sent = self.bytes_sent,
            .bytes_total = self.meta.total_bytes,
            .chunks_sent = self.chunks_sent,
            .retries_used = self.retries_used,
            .last_transport_err = self.last_transport_err,
            .used_rom_fallback = self.used_rom_fallback,
        };
    }

    pub fn canRomFallback(self: *const CoprocessorOta) bool {
        return self.cfg.enable_rom_fallback and
            self.transport.romEnterBootloaderFn != null and
            self.transport.romFlashImageFn != null;
    }

    /// Validate metadata, perform version check, and start the C6 OTA session.
    pub fn start(self: *CoprocessorOta, meta: ImageMeta) Error!void {
        if (self.state != .idle and self.state != .complete and self.state != .failed) {
            return error.InvalidState;
        }
        if (meta.total_bytes == 0 or meta.chunk_size == 0) return error.InvalidArg;
        if (meta.total_bytes > self.cfg.max_image_bytes) return error.ImageTooLarge;
        if (meta.chunk_size > self.cfg.max_chunk_size) return error.ChunkTooLarge;

        self.reset();
        self.meta = meta;

        if (self.transport.queryVersionFn) |query_ver| {
            self.state = .checking_version;
            var cur: Version = .{};
            const rc = query_ver(self.transport.ctx, &cur);
            self.last_transport_err = rc;
            if (rc != impl.err.ok) {
                self.state = .failed;
                return error.VersionQueryFailed;
            }
            self.current_version = cur;
            const ord = Version.compare(meta.target_version, cur);
            if (ord == .lt and !self.cfg.allow_downgrade) {
                self.state = .failed;
                return error.VersionRejected;
            }
            if (ord == .eq and !self.cfg.allow_same_version) {
                self.state = .failed;
                return error.VersionRejected;
            }
        }

        self.state = .beginning;
        const begin_rc = self.transport.beginFn(self.transport.ctx, meta.total_bytes, meta.image_crc32);
        self.last_transport_err = begin_rc;
        if (begin_rc != impl.err.ok) {
            self.state = .failed;
            return error.BeginFailed;
        }

        self.running_crc = std.hash.Crc32.init();
        self.running_sha = std.crypto.hash.sha2.Sha256.init(.{});
        self.state = .streaming;
    }

    /// Transmit one chunk with per-chunk IEEE CRC-32 and bounded retries.
    pub fn feedChunk(self: *CoprocessorOta, data: []const u8) Error!void {
        if (self.state != .streaming) return error.InvalidState;
        if (data.len == 0) return error.InvalidArg;
        if (data.len > self.meta.chunk_size) return error.ChunkTooLarge;

        const chunk_len: u32 = std.math.cast(u32, data.len) orelse return error.LengthOverflow;
        const next_bytes = std.math.add(u32, self.bytes_sent, chunk_len) catch return error.LengthOverflow;
        if (next_bytes > self.meta.total_bytes) return error.LengthOverflow;

        const chunk_crc = std.hash.Crc32.hash(data);
        const max_attempts: u16 = @as(u16, self.cfg.max_chunk_retries) + 1;

        var attempt: u16 = 0;
        while (attempt < max_attempts) : (attempt += 1) {
            const rc = self.transport.writeChunkFn(
                self.transport.ctx,
                self.chunks_sent,
                self.bytes_sent,
                data,
                chunk_crc,
            );
            self.last_transport_err = rc;
            if (rc == impl.err.ok) {
                self.running_crc.update(data);
                if (self.meta.expected_sha256 != null) {
                    self.running_sha.update(data);
                }
                self.bytes_sent = next_bytes;
                self.chunks_sent += 1;
                return;
            }
            if (attempt + 1 < max_attempts) {
                self.retries_used +|= 1;
            }
        }

        self.state = .failed;
        return error.RetryExhausted;
    }

    /// Verify whole-image CRC-32 (and optional SHA-256), finalize, and reboot C6.
    pub fn finish(self: *CoprocessorOta) Error!void {
        if (self.state != .streaming) return error.InvalidState;
        if (self.bytes_sent != self.meta.total_bytes) {
            self.state = .failed;
            return error.IncompleteImage;
        }

        self.state = .finalizing;
        const computed_crc = self.running_crc.final();
        if (computed_crc != self.meta.image_crc32) {
            self.state = .failed;
            return error.ImageCrcMismatch;
        }

        if (self.meta.expected_sha256) |expected| {
            var digest: [32]u8 = undefined;
            self.running_sha.final(&digest);
            if (!std.mem.eql(u8, &digest, &expected)) {
                self.state = .failed;
                return error.ImageSha256Mismatch;
            }
        }

        const end_rc = self.transport.endFn(self.transport.ctx, self.meta.total_bytes, self.meta.image_crc32);
        self.last_transport_err = end_rc;
        if (end_rc != impl.err.ok) {
            self.state = .failed;
            return error.FinalizeFailed;
        }

        if (self.transport.rebootFn) |reboot| {
            self.state = .rebooting;
            const rb_rc = reboot(self.transport.ctx);
            self.last_transport_err = rb_rc;
            if (rb_rc != impl.err.ok) {
                self.state = .failed;
                return error.RebootFailed;
            }
        }

        self.state = .complete;
    }

    /// Convenience helper: start, stream an in-memory image in `meta.chunk_size`
    /// slices, and finish.
    pub fn runImage(self: *CoprocessorOta, meta: ImageMeta, image: []const u8) Error!void {
        if (image.len != meta.total_bytes) return error.InvalidArg;
        try self.start(meta);
        var off: usize = 0;
        const step: usize = meta.chunk_size;
        while (off < image.len) {
            const take = @min(step, image.len - off);
            try self.feedChunk(image[off .. off + take]);
            off += take;
        }
        try self.finish();
    }

    /// Execute ROM-bootloader recovery when normal SPI/RPC OTA fails or C6 is
    /// unresponsive (straps GPIO0/EN, flashes via ROM protocol, releases reset).
    pub fn attemptRomFallback(self: *CoprocessorOta, meta: ImageMeta) Error!void {
        if (!self.canRomFallback()) return error.RomFallbackUnavailable;
        if (meta.total_bytes == 0 or meta.total_bytes > self.cfg.max_image_bytes) {
            return error.InvalidArg;
        }

        self.meta = meta;
        self.state = .rom_fallback;

        const enter_fn = self.transport.romEnterBootloaderFn.?;
        const flash_fn = self.transport.romFlashImageFn.?;

        const enter_rc = enter_fn(self.transport.ctx);
        self.last_transport_err = enter_rc;
        if (enter_rc != impl.err.ok) {
            self.state = .failed;
            return error.RomFallbackFailed;
        }

        const flash_rc = flash_fn(self.transport.ctx, meta.total_bytes, meta.image_crc32);
        self.last_transport_err = flash_rc;
        if (flash_rc != impl.err.ok) {
            if (self.transport.romExitBootloaderFn) |exit_fn| {
                _ = exit_fn(self.transport.ctx);
            }
            self.state = .failed;
            return error.RomFallbackFailed;
        }

        if (self.transport.romExitBootloaderFn) |exit_fn| {
            const exit_rc = exit_fn(self.transport.ctx);
            self.last_transport_err = exit_rc;
            if (exit_rc != impl.err.ok) {
                self.state = .failed;
                return error.RomFallbackFailed;
            }
        }

        self.bytes_sent = meta.total_bytes;
        self.used_rom_fallback = true;
        self.state = .complete;
    }
};

// ============================================================================
// Unit tests
// ============================================================================

const MockC6Link = struct {
    running_version: Version = .{ .major = 1, .minor = 0, .patch = 0 },
    query_status: u16 = impl.err.ok,
    begin_status: u16 = impl.err.ok,
    end_status: u16 = impl.err.ok,
    reboot_status: u16 = impl.err.ok,
    /// Fail the first `fail_chunk_nacks` writes for chunk `nack_seq` with crc_mismatch.
    nack_seq: ?u32 = null,
    fail_chunk_nacks: u32 = 0,
    nacks_emitted: u32 = 0,

    received: [4096]u8 = @splat(0),
    received_len: usize = 0,
    begin_calls: u32 = 0,
    end_calls: u32 = 0,
    reboot_calls: u32 = 0,
    rom_enter_calls: u32 = 0,
    rom_flash_calls: u32 = 0,
    rom_exit_calls: u32 = 0,

    fn queryVersion(ctx: ?*anyopaque, out_ver: *Version) u16 {
        const self: *MockC6Link = @ptrCast(@alignCast(ctx.?));
        if (self.query_status != impl.err.ok) return self.query_status;
        out_ver.* = self.running_version;
        return impl.err.ok;
    }

    fn begin(ctx: ?*anyopaque, _: u32, _: u32) u16 {
        const self: *MockC6Link = @ptrCast(@alignCast(ctx.?));
        self.begin_calls += 1;
        self.received_len = 0;
        return self.begin_status;
    }

    fn writeChunk(ctx: ?*anyopaque, seq: u32, offset: u32, data: []const u8, chunk_crc32: u32) u16 {
        const self: *MockC6Link = @ptrCast(@alignCast(ctx.?));
        if (std.hash.Crc32.hash(data) != chunk_crc32) return impl.err.crc_mismatch;
        if (self.nack_seq) |target_seq| {
            if (seq == target_seq and self.nacks_emitted < self.fail_chunk_nacks) {
                self.nacks_emitted += 1;
                return impl.err.crc_mismatch;
            }
        }
        if (offset + data.len > self.received.len) return impl.err.invalid_size;
        @memcpy(self.received[offset .. offset + data.len], data);
        self.received_len = @max(self.received_len, offset + data.len);
        return impl.err.ok;
    }

    fn end(ctx: ?*anyopaque, total_bytes: u32, image_crc32: u32) u16 {
        const self: *MockC6Link = @ptrCast(@alignCast(ctx.?));
        self.end_calls += 1;
        if (self.end_status != impl.err.ok) return self.end_status;
        if (self.received_len != total_bytes) return impl.err.invalid_size;
        if (std.hash.Crc32.hash(self.received[0..total_bytes]) != image_crc32) return impl.err.crc_mismatch;
        return impl.err.ok;
    }

    fn reboot(ctx: ?*anyopaque) u16 {
        const self: *MockC6Link = @ptrCast(@alignCast(ctx.?));
        self.reboot_calls += 1;
        return self.reboot_status;
    }

    fn romEnter(ctx: ?*anyopaque) u16 {
        const self: *MockC6Link = @ptrCast(@alignCast(ctx.?));
        self.rom_enter_calls += 1;
        return impl.err.ok;
    }

    fn romFlash(ctx: ?*anyopaque, _: u32, _: u32) u16 {
        const self: *MockC6Link = @ptrCast(@alignCast(ctx.?));
        self.rom_flash_calls += 1;
        return impl.err.ok;
    }

    fn romExit(ctx: ?*anyopaque) u16 {
        const self: *MockC6Link = @ptrCast(@alignCast(ctx.?));
        self.rom_exit_calls += 1;
        return impl.err.ok;
    }

    fn transport(self: *MockC6Link) Transport {
        return .{
            .ctx = self,
            .queryVersionFn = queryVersion,
            .beginFn = begin,
            .writeChunkFn = writeChunk,
            .endFn = end,
            .rebootFn = reboot,
            .romEnterBootloaderFn = romEnter,
            .romFlashImageFn = romFlash,
            .romExitBootloaderFn = romExit,
        };
    }
};

test "CoprocessorOta streams chunks with per-chunk retry, CRC32, SHA256, and reboot" {
    var img: [1500]u8 = undefined;
    for (&img, 0..) |*b, i| b.* = @truncate(i * 19 + 5);
    const img_crc = std.hash.Crc32.hash(&img);
    var img_sha: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(&img, &img_sha, .{});

    var link = MockC6Link{
        .running_version = .{ .major = 1, .minor = 2, .patch = 0 },
        .nack_seq = 1,
        .fail_chunk_nacks = 2, // Two transient CRC NACKs on chunk 1 -> recovered within 3 retries.
    };
    var ota_sm = CoprocessorOta.init(.{ .max_chunk_retries = 3 }, link.transport());

    const meta = ImageMeta{
        .total_bytes = img.len,
        .image_crc32 = img_crc,
        .target_version = .{ .major = 1, .minor = 3, .patch = 0 },
        .chunk_size = 512,
        .expected_sha256 = img_sha,
    };

    try ota_sm.runImage(meta, &img);
    const p = ota_sm.progress();
    try std.testing.expectEqual(State.complete, p.state);
    try std.testing.expectEqual(@as(u32, img.len), p.bytes_sent);
    try std.testing.expectEqual(@as(u32, 3), p.chunks_sent);
    try std.testing.expectEqual(@as(u32, 2), p.retries_used);
    try std.testing.expect(!p.used_rom_fallback);
    try std.testing.expectEqual(@as(u32, 1), link.end_calls);
    try std.testing.expectEqual(@as(u32, 1), link.reboot_calls);
    try std.testing.expectEqualSlices(u8, &img, link.received[0..img.len]);
}

test "CoprocessorOta enforces version checks and rejects whole-image CRC mismatches" {
    var img: [256]u8 = @splat(0x7A);
    const good_crc = std.hash.Crc32.hash(&img);

    var link = MockC6Link{
        .running_version = .{ .major = 2, .minor = 0, .patch = 0 },
    };
    var ota_sm = CoprocessorOta.init(.{}, link.transport());

    // Downgrade rejected before beginFn is ever invoked.
    try std.testing.expectError(error.VersionRejected, ota_sm.runImage(.{
        .total_bytes = img.len,
        .image_crc32 = good_crc,
        .target_version = .{ .major = 1, .minor = 9, .patch = 9 },
        .chunk_size = 128,
    }, &img));
    try std.testing.expectEqual(@as(u32, 0), link.begin_calls);

    // Same version rejected by default.
    try std.testing.expectError(error.VersionRejected, ota_sm.runImage(.{
        .total_bytes = img.len,
        .image_crc32 = good_crc,
        .target_version = .{ .major = 2, .minor = 0, .patch = 0 },
        .chunk_size = 128,
    }, &img));

    // Whole-image CRC mismatch fails before calling endFn.
    try std.testing.expectError(error.ImageCrcMismatch, ota_sm.runImage(.{
        .total_bytes = img.len,
        .image_crc32 = good_crc ^ 0xFFFF_FFFF,
        .target_version = .{ .major = 2, .minor = 1, .patch = 0 },
        .chunk_size = 128,
    }, &img));
    try std.testing.expectEqual(@as(u32, 0), link.end_calls);
    try std.testing.expectEqual(State.failed, ota_sm.progress().state);
}

test "CoprocessorOta exhausts retries and recovers via ROM-bootloader fallback" {
    var img: [512]u8 = undefined;
    for (&img, 0..) |*b, i| b.* = @truncate(i ^ 0x33);
    const img_crc = std.hash.Crc32.hash(&img);

    var link = MockC6Link{
        .running_version = .{ .major = 1, .minor = 0, .patch = 0 },
        .nack_seq = 0,
        .fail_chunk_nacks = 5, // Exceeds max_chunk_retries = 2.
    };
    var ota_sm = CoprocessorOta.init(.{
        .max_chunk_retries = 2,
        .enable_rom_fallback = true,
    }, link.transport());

    const meta = ImageMeta{
        .total_bytes = img.len,
        .image_crc32 = img_crc,
        .target_version = .{ .major = 1, .minor = 1, .patch = 0 },
        .chunk_size = 256,
    };

    try std.testing.expectError(error.RetryExhausted, ota_sm.runImage(meta, &img));
    try std.testing.expectEqual(@as(u32, 2), ota_sm.progress().retries_used);
    try std.testing.expectEqual(@as(u32, 0), link.end_calls);
    try std.testing.expect(ota_sm.canRomFallback());

    // Invoke ROM-bootloader fallback to recover C6 cleanly.
    try ota_sm.attemptRomFallback(meta);
    try std.testing.expectEqual(State.complete, ota_sm.progress().state);
    try std.testing.expect(ota_sm.progress().used_rom_fallback);
    try std.testing.expectEqual(@as(u32, 1), link.rom_enter_calls);
    try std.testing.expectEqual(@as(u32, 1), link.rom_flash_calls);
    try std.testing.expectEqual(@as(u32, 1), link.rom_exit_calls);
}

test "ImageMeta.fromBundleDesc validates RA8U esp32_c6 target descriptor" {
    var desc = bn.ImageDesc{
        .target = @backingInt(bn.Target.esp32_c6),
        .format = @backingInt(bn.PayloadFmt.c6_img),
        .flags = 0,
        .image_version = 0x02_03_04_05,
        .compat_proto_ver = 1,
        .offset = 256,
        .size = 4096,
        .reserved0 = 0,
        .reserved1 = 0,
        .sha256 = @splat(0xCD),
    };

    const meta = try ImageMeta.fromBundleDesc(desc, 0x1234_5678, 1024);
    try std.testing.expectEqual(@as(u32, 4096), meta.total_bytes);
    try std.testing.expectEqual(@as(u8, 2), meta.target_version.major);
    try std.testing.expectEqual(@as(u8, 3), meta.target_version.minor);
    try std.testing.expectEqual(@as(u8, 4), meta.target_version.patch);
    try std.testing.expectEqual(@as(u16, 5), meta.target_version.build);
    try std.testing.expect(meta.expected_sha256 != null);

    desc.target = @backingInt(bn.Target.fw_app);
    try std.testing.expectError(error.InvalidArg, ImageMeta.fromBundleDesc(desc, 0x1234_5678, 1024));
}
