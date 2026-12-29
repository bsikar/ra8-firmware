//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-disassembly dual-chip OTA orchestrator (RA8FW-2086):
//! 1. `Ra8OtaManager`: `fw_ota`-aligned RA8D2 MRAM A/B bank staging with
//!    SHA-256 + signature verification, anti-rollback version floor, bank swap,
//!    and dual-core (M85 + M33) post-boot self-test with automatic rollback.
//! 2. `C6CoprocessorOta`: In-system ESP32-C6 co-processor chunked firmware
//!    update over `ra8_c6proto` SPI with per-chunk CRC32, version check, and
//!    hardware recovery-boot fallback.

const std = @import("std");

pub const sha256_len: usize = 32;
pub const max_sig_len: usize = 64;
pub const max_ra8_image_bytes: u32 = 512 * 1024; // 512 KiB per MRAM bank
pub const max_c6_chunk_bytes: usize = 1024; // Fits cleanly in ESP-Hosted SPI frame
pub const max_unconfirmed_boots: u8 = 2;

pub const OtaError = error{
    InvalidState,
    InvalidArg,
    ImageTooLarge,
    AntiRollbackViolation,
    OffsetMismatch,
    DigestMismatch,
    SignatureInvalid,
    StorageError,
    TransportError,
    CrcMismatch,
    VersionMismatch,
    RecoveryFailed,
};

pub const Ra8Phase = enum(u8) {
    idle = 0,
    receiving = 1,
    verifying = 2,
    reboot_pending = 3,
    pending_confirm = 4,
    confirmed = 5,
    rolled_back = 6,
    failed = 7,

    pub fn asStr(self: Ra8Phase) []const u8 {
        return switch (self) {
            .idle => "idle",
            .receiving => "receiving",
            .verifying => "verifying",
            .reboot_pending => "reboot_pending",
            .pending_confirm => "pending_confirm",
            .confirmed => "confirmed",
            .rolled_back => "rolled_back",
            .failed => "failed",
        };
    }
};

pub const BankMetadata = extern struct {
    magic: u32 = 0x4F54_4142, // "OTAB"
    active_bank: u8 = 0, // 0 = Bank A, 1 = Bank B
    previous_bank: u8 = 0,
    pending_confirm: u8 = 0,
    unconfirmed_boots: u8 = 0,
    active_version: u32 = 1,
    min_version_floor: u32 = 1,
    staged_version: u32 = 0,
    staged_size: u32 = 0,
    staged_sha256: [sha256_len]u8 = @splat(0),
    crc32: u32 = 0,

    pub fn seal(self: *BankMetadata) void {
        self.crc32 = self.computeCrc32();
    }

    comptime {
        std.debug.assert(@offsetOf(BankMetadata, "crc32") + @sizeOf(u32) == @sizeOf(BankMetadata));
    }

    pub fn computeCrc32(self: *const BankMetadata) u32 {
        const bytes = std.mem.asBytes(self);
        return std.hash.Crc32.hash(bytes[0..@offsetOf(BankMetadata, "crc32")]);
    }

    pub fn isValid(self: *const BankMetadata) bool {
        return self.magic == 0x4F54_4142 and
            self.active_bank <= 1 and
            self.previous_bank <= 1 and
            self.crc32 == self.computeCrc32();
    }
};

pub const MramBankBackend = struct {
    ctx: *anyopaque,
    eraseBank: *const fn (ctx: *anyopaque, bank: u8) OtaError!void,
    writeBank: *const fn (ctx: *anyopaque, bank: u8, offset: u32, data: []const u8) OtaError!void,
    readBank: *const fn (ctx: *anyopaque, bank: u8, offset: u32, out: []u8) OtaError!void,
    setStartupBank: *const fn (ctx: *anyopaque, bank: u8) OtaError!void,
    verifySignature: *const fn (ctx: *anyopaque, digest: *const [sha256_len]u8, sig: []const u8) bool,
    saveMetadata: *const fn (ctx: *anyopaque, meta: *const BankMetadata) OtaError!void,
    loadMetadata: *const fn (ctx: *anyopaque) OtaError!BankMetadata,
    requestReboot: *const fn (ctx: *anyopaque) void,
};

/// `fw_ota`-compatible RA8D2 MRAM A/B OTA manager with automatic rollback.
pub const Ra8OtaManager = struct {
    backend: MramBankBackend,
    meta: BankMetadata = .{},
    phase: Ra8Phase = .idle,
    target_bank: u8 = 1,
    expected_size: u32 = 0,
    bytes_written: u32 = 0,
    staged_version: u32 = 0,
    expected_sha256: [sha256_len]u8 = @splat(0),
    signature: [max_sig_len]u8 = @splat(0),
    sig_len: usize = 0,
    reboots_requested: u32 = 0,

    pub fn init(backend: MramBankBackend) OtaError!Ra8OtaManager {
        var meta = try backend.loadMetadata(backend.ctx);
        if (!meta.isValid()) {
            meta = .{};
            meta.seal();
            try backend.saveMetadata(backend.ctx, &meta);
        }
        return .{
            .backend = backend,
            .meta = meta,
            .phase = if (meta.pending_confirm != 0) .pending_confirm else .idle,
        };
    }

    pub fn inactiveBank(self: *const Ra8OtaManager) u8 {
        return self.meta.active_bank ^ 1;
    }

    pub fn progressPct(self: *const Ra8OtaManager) u8 {
        if (self.expected_size == 0) return 0;
        return @intCast(@min(@as(u64, 100), (@as(u64, self.bytes_written) * 100) / self.expected_size));
    }

    /// Begin staging a new RA8D2 image into the inactive MRAM bank.
    pub fn begin(
        self: *Ra8OtaManager,
        total_size: u32,
        new_version: u32,
        expected_sha256: [sha256_len]u8,
        sig: []const u8,
    ) OtaError!void {
        if (self.phase == .receiving or self.phase == .verifying) return error.InvalidState;
        if (total_size == 0 or total_size > max_ra8_image_bytes) return error.ImageTooLarge;
        if (sig.len == 0 or sig.len > max_sig_len) return error.InvalidArg;
        if (new_version < self.meta.min_version_floor) return error.AntiRollbackViolation;

        const bank = self.inactiveBank();
        try self.backend.eraseBank(self.backend.ctx, bank);

        self.target_bank = bank;
        self.expected_size = total_size;
        self.bytes_written = 0;
        self.staged_version = new_version;
        self.expected_sha256 = expected_sha256;
        @memcpy(self.signature[0..sig.len], sig);
        self.sig_len = sig.len;
        self.phase = .receiving;
    }

    /// Write a contiguous chunk to the inactive MRAM bank.
    pub fn writeChunk(self: *Ra8OtaManager, offset: u32, data: []const u8) OtaError!void {
        if (self.phase != .receiving) return error.InvalidState;
        if (offset != self.bytes_written) return error.OffsetMismatch;
        if (data.len == 0) return;
        const end_u64: u64 = @as(u64, offset) + data.len;
        if (end_u64 > self.expected_size) return error.ImageTooLarge;

        try self.backend.writeBank(self.backend.ctx, self.target_bank, offset, data);
        self.bytes_written += @intCast(data.len);
    }

    /// Re-read the staged MRAM bank, verify SHA-256 + signature, commit bank swap
    /// metadata as `pending_confirm`, switch hardware startup bank, and request reboot.
    pub fn finalizeAndCommit(self: *Ra8OtaManager) OtaError!void {
        if (self.phase != .receiving or self.bytes_written != self.expected_size) {
            self.phase = .failed;
            return error.InvalidState;
        }
        self.phase = .verifying;

        // Readback hash over inactive MRAM bank to catch flash/bus bitflips.
        var hasher = std.crypto.hash.sha2.Sha256.init(.{});
        var scratch: [512]u8 = undefined;
        var off: u32 = 0;
        while (off < self.expected_size) {
            const take: usize = @intCast(@min(@as(u32, scratch.len), self.expected_size - off));
            try self.backend.readBank(self.backend.ctx, self.target_bank, off, scratch[0..take]);
            hasher.update(scratch[0..take]);
            off += @intCast(take);
        }
        var actual_digest: [sha256_len]u8 = undefined;
        hasher.final(&actual_digest);

        if (!std.mem.eql(u8, &actual_digest, &self.expected_sha256)) {
            self.phase = .failed;
            return error.DigestMismatch;
        }
        if (!self.backend.verifySignature(self.backend.ctx, &actual_digest, self.signature[0..self.sig_len])) {
            self.phase = .failed;
            return error.SignatureInvalid;
        }

        // Persist pending swap metadata BEFORE swapping bank.
        self.meta.previous_bank = self.meta.active_bank;
        self.meta.active_bank = self.target_bank;
        self.meta.pending_confirm = 1;
        self.meta.unconfirmed_boots = 0;
        self.meta.staged_version = self.staged_version;
        self.meta.staged_size = self.expected_size;
        self.meta.staged_sha256 = actual_digest;
        self.meta.seal();
        try self.backend.saveMetadata(self.backend.ctx, &self.meta);
        try self.backend.setStartupBank(self.backend.ctx, self.target_bank);

        self.phase = .reboot_pending;
        self.reboots_requested +%= 1;
        self.backend.requestReboot(self.backend.ctx);
    }

    /// Dual-core post-boot self-check (M85 + M33).
    /// Confirms the staged MRAM bank only if both cores pass self-test; otherwise
    /// automatically rolls back to `previous_bank` and triggers a recovery reboot.
    pub fn postBootSelfCheck(
        self: *Ra8OtaManager,
        m85_self_test_ok: bool,
        m33_self_test_ok: bool,
    ) OtaError!Ra8Phase {
        if (self.meta.pending_confirm == 0) {
            self.phase = .confirmed;
            return .confirmed;
        }

        self.meta.unconfirmed_boots +|= 1;
        if (m85_self_test_ok and m33_self_test_ok and self.meta.unconfirmed_boots <= max_unconfirmed_boots) {
            self.meta.pending_confirm = 0;
            self.meta.active_version = self.meta.staged_version;
            if (self.meta.staged_version > self.meta.min_version_floor) {
                self.meta.min_version_floor = self.meta.staged_version;
            }
            self.meta.unconfirmed_boots = 0;
            self.meta.seal();
            try self.backend.saveMetadata(self.backend.ctx, &self.meta);
            self.phase = .confirmed;
            return .confirmed;
        }

        // Rollback to known-good bank!
        const good_bank = self.meta.previous_bank;
        self.meta.active_bank = good_bank;
        self.meta.pending_confirm = 0;
        self.meta.unconfirmed_boots = 0;
        self.meta.seal();
        try self.backend.saveMetadata(self.backend.ctx, &self.meta);
        try self.backend.setStartupBank(self.backend.ctx, good_bank);
        self.phase = .rolled_back;
        self.reboots_requested +%= 1;
        self.backend.requestReboot(self.backend.ctx);
        return .rolled_back;
    }
};

// ============================================================================
// In-system ESP32-C6 co-processor OTA & recovery (zero chassis disassembly)
// ============================================================================

pub const C6Phase = enum(u8) {
    idle = 0,
    updating = 1,
    verifying = 2,
    complete = 3,
    recovering = 4,
    failed = 5,

    pub fn asStr(self: C6Phase) []const u8 {
        return switch (self) {
            .idle => "idle",
            .updating => "updating",
            .verifying => "verifying",
            .complete => "complete",
            .recovering => "recovering",
            .failed => "failed",
        };
    }
};

pub const C6Transport = struct {
    ctx: *anyopaque,
    otaBegin: *const fn (ctx: *anyopaque, total_size: u32) OtaError!void,
    otaWriteChunk: *const fn (ctx: *anyopaque, seq: u32, data: []const u8, crc32: u32) OtaError!void,
    otaEnd: *const fn (ctx: *anyopaque, expected_crc32: u32) OtaError!void,
    queryVersion: *const fn (ctx: *anyopaque) OtaError!u32,
    hardwareReset: *const fn (ctx: *anyopaque, recovery_bootloader: bool) void,
};

pub const C6CoprocessorOta = struct {
    transport: C6Transport,
    phase: C6Phase = .idle,
    active_version: u32 = 0,
    expected_version: u32 = 0,
    total_size: u32 = 0,
    bytes_sent: u32 = 0,
    next_seq: u32 = 0,
    whole_crc: std.hash.Crc32 = std.hash.Crc32.init(),
    recovery_attempts: u32 = 0,

    pub fn init(transport: C6Transport) C6CoprocessorOta {
        const ver = transport.queryVersion(transport.ctx) catch 0;
        return .{
            .transport = transport,
            .active_version = ver,
        };
    }

    pub fn begin(self: *C6CoprocessorOta, total_size: u32, target_version: u32) OtaError!void {
        if (total_size == 0 or total_size > 2 * 1024 * 1024) return error.ImageTooLarge;
        try self.transport.otaBegin(self.transport.ctx, total_size);
        self.total_size = total_size;
        self.expected_version = target_version;
        self.bytes_sent = 0;
        self.next_seq = 0;
        self.whole_crc = std.hash.Crc32.init();
        self.phase = .updating;
    }

    pub fn sendData(self: *C6CoprocessorOta, data: []const u8) OtaError!void {
        if (self.phase != .updating) return error.InvalidState;
        if (@as(u64, self.bytes_sent) + data.len > self.total_size) return error.ImageTooLarge;

        var pos: usize = 0;
        while (pos < data.len) {
            const take = @min(max_c6_chunk_bytes, data.len - pos);
            const slice = data[pos .. pos + take];
            const chunk_crc = std.hash.Crc32.hash(slice);
            // Retry once on transient SPI transport glitch.
            self.transport.otaWriteChunk(self.transport.ctx, self.next_seq, slice, chunk_crc) catch {
                self.transport.otaWriteChunk(self.transport.ctx, self.next_seq, slice, chunk_crc) catch |err| {
                    self.phase = .failed;
                    return err;
                };
            };
            self.whole_crc.update(slice);
            self.next_seq +%= 1;
            self.bytes_sent += @intCast(take);
            pos += take;
        }
    }

    pub fn finalizeAndVerify(self: *C6CoprocessorOta) OtaError!u32 {
        if (self.phase != .updating or self.bytes_sent != self.total_size) {
            self.phase = .failed;
            return error.InvalidState;
        }
        self.phase = .verifying;
        const crc_final = self.whole_crc.final();
        self.transport.otaEnd(self.transport.ctx, crc_final) catch |err| {
            self.phase = .failed;
            return err;
        };
        // Normal reset into newly flashed co-processor image.
        self.transport.hardwareReset(self.transport.ctx, false);
        const reported = self.transport.queryVersion(self.transport.ctx) catch {
            return self.triggerRecovery();
        };
        if (self.expected_version != 0 and reported != self.expected_version) {
            self.phase = .failed;
            return error.VersionMismatch;
        }
        self.active_version = reported;
        self.phase = .complete;
        return reported;
    }

    /// Pulse the ESP32-C6 reset/boot pins into in-system recovery bootloader
    /// so the co-processor can be reflashed from RA8D2 without opening the chassis.
    pub fn triggerRecovery(self: *C6CoprocessorOta) OtaError!u32 {
        self.phase = .recovering;
        self.recovery_attempts +%= 1;
        self.transport.hardwareReset(self.transport.ctx, true);
        const ver = self.transport.queryVersion(self.transport.ctx) catch {
            self.phase = .failed;
            return error.RecoveryFailed;
        };
        self.active_version = ver;
        return ver;
    }
};

// ============================================================================
// Unit tests
// ============================================================================

fn repeatTestBytes(comptime pat: []const u8, comptime n: usize) [pat.len * n]u8 {
    var out: [pat.len * n]u8 = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        @memcpy(out[i * pat.len .. (i + 1) * pat.len], pat);
    }
    return out;
}

const MockMram = struct {
    banks: [2][4096]u8 = .{ @splat(0xFF), @splat(0xFF) },
    startup_bank: u8 = 0,
    meta: BankMetadata = .{},
    meta_initialized: bool = false,
    allow_sig: bool = true,
    reboots: u32 = 0,

    fn backend(self: *MockMram) MramBankBackend {
        return .{
            .ctx = self,
            .eraseBank = eraseBank,
            .writeBank = writeBank,
            .readBank = readBank,
            .setStartupBank = setStartupBank,
            .verifySignature = verifySignature,
            .saveMetadata = saveMetadata,
            .loadMetadata = loadMetadata,
            .requestReboot = requestReboot,
        };
    }

    fn eraseBank(ctx: *anyopaque, bank: u8) OtaError!void {
        const self: *MockMram = @ptrCast(@alignCast(ctx));
        @memset(&self.banks[bank], 0xFF);
    }

    fn writeBank(ctx: *anyopaque, bank: u8, offset: u32, data: []const u8) OtaError!void {
        const self: *MockMram = @ptrCast(@alignCast(ctx));
        if (offset + data.len > self.banks[bank].len) return error.StorageError;
        @memcpy(self.banks[bank][offset .. offset + data.len], data);
    }

    fn readBank(ctx: *anyopaque, bank: u8, offset: u32, out: []u8) OtaError!void {
        const self: *MockMram = @ptrCast(@alignCast(ctx));
        if (offset + out.len > self.banks[bank].len) return error.StorageError;
        @memcpy(out, self.banks[bank][offset .. offset + out.len]);
    }

    fn setStartupBank(ctx: *anyopaque, bank: u8) OtaError!void {
        const self: *MockMram = @ptrCast(@alignCast(ctx));
        self.startup_bank = bank;
    }

    fn verifySignature(ctx: *anyopaque, _: *const [sha256_len]u8, _: []const u8) bool {
        const self: *MockMram = @ptrCast(@alignCast(ctx));
        return self.allow_sig;
    }

    fn saveMetadata(ctx: *anyopaque, meta: *const BankMetadata) OtaError!void {
        const self: *MockMram = @ptrCast(@alignCast(ctx));
        self.meta = meta.*;
        self.meta_initialized = true;
    }

    fn loadMetadata(ctx: *anyopaque) OtaError!BankMetadata {
        const self: *MockMram = @ptrCast(@alignCast(ctx));
        if (!self.meta_initialized) {
            self.meta = .{};
            self.meta.seal();
            self.meta_initialized = true;
        }
        return self.meta;
    }

    fn requestReboot(ctx: *anyopaque) void {
        const self: *MockMram = @ptrCast(@alignCast(ctx));
        self.reboots += 1;
    }
};

test "RA8D2 OTA round-trip succeeds and confirms after M85 + M33 self-test" {
    var mram: MockMram = .{};
    var mgr = try Ra8OtaManager.init(mram.backend());
    try std.testing.expectEqual(@as(u8, 0), mgr.meta.active_bank);

    const image = &repeatTestBytes("RA8D2_FIRMWARE_IMAGE_V2_PAYLOAD_", 32); // 1024 bytes
    var digest: [sha256_len]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(image, &digest, .{});
    const sig = @as([64]u8, @splat(0xA5));

    try mgr.begin(image.len, 2, digest, &sig);
    try mgr.writeChunk(0, image[0..512]);
    try mgr.writeChunk(512, image[512..]);
    try mgr.finalizeAndCommit();

    try std.testing.expectEqual(Ra8Phase.reboot_pending, mgr.phase);
    try std.testing.expectEqual(@as(u8, 1), mram.startup_bank);
    try std.testing.expectEqual(@as(u32, 1), mram.reboots);

    // Reboot into new manager instance and pass M85 + M33 self-check.
    var booted = try Ra8OtaManager.init(mram.backend());
    try std.testing.expectEqual(Ra8Phase.pending_confirm, booted.phase);
    const res = try booted.postBootSelfCheck(true, true);
    try std.testing.expectEqual(Ra8Phase.confirmed, res);
    try std.testing.expectEqual(@as(u32, 2), booted.meta.active_version);
    try std.testing.expectEqual(@as(u32, 2), booted.meta.min_version_floor);

    // Anti-rollback refuses downgrading back to version 1.
    try std.testing.expectError(
        error.AntiRollbackViolation,
        booted.begin(image.len, 1, digest, &sig),
    );
}

test "RA8D2 OTA automatically rolls back to known-good bank when M33 self-test fails" {
    var mram: MockMram = .{};
    var mgr = try Ra8OtaManager.init(mram.backend());

    const image = &repeatTestBytes("BAD_M33_SELF_TEST_IMAGE_PAYLOAD_", 16);
    var digest: [sha256_len]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(image, &digest, .{});
    const sig = @as([64]u8, @splat(0x5A));

    try mgr.begin(image.len, 2, digest, &sig);
    try mgr.writeChunk(0, image);
    try mgr.finalizeAndCommit();
    try std.testing.expectEqual(@as(u8, 1), mram.startup_bank);

    // Simulate boot where M85 is alive but M33 safety core fails self-test.
    var booted = try Ra8OtaManager.init(mram.backend());
    const res = try booted.postBootSelfCheck(true, false);
    try std.testing.expectEqual(Ra8Phase.rolled_back, res);
    try std.testing.expectEqual(@as(u8, 0), mram.startup_bank);
    try std.testing.expectEqual(@as(u8, 0), booted.meta.active_bank);
}

test "RA8D2 OTA rejects tampered bank readback digest and invalid signatures" {
    var mram: MockMram = .{};
    var mgr = try Ra8OtaManager.init(mram.backend());

    const image = &repeatTestBytes("SIGNED_IMAGE_DATA_BLOCK_01234567", 8);
    var digest: [sha256_len]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(image, &digest, .{});
    const sig = @as([64]u8, @splat(0x11));

    try mgr.begin(image.len, 2, digest, &sig);
    try mgr.writeChunk(0, image);
    // Flip a bit in MRAM bank 1 before verify -> must fail with DigestMismatch and keep bank 0!
    mram.banks[1][10] ^= 0x01;
    try std.testing.expectError(error.DigestMismatch, mgr.finalizeAndCommit());
    try std.testing.expectEqual(@as(u8, 0), mram.startup_bank);

    // Invalid signature also refuses bank swap.
    mram.allow_sig = false;
    try mgr.begin(image.len, 2, digest, &sig);
    try mgr.writeChunk(0, image);
    try std.testing.expectError(error.SignatureInvalid, mgr.finalizeAndCommit());
    try std.testing.expectEqual(@as(u8, 0), mram.startup_bank);
}

test "C6CoprocessorOta updates over chunked CRC32 transport and recovers on unresponsive reboot" {
    const MockC6 = struct {
        ver: u32 = 100,
        next_ver: u32 = 200,
        chunks: u32 = 0,
        crc_acc: std.hash.Crc32 = std.hash.Crc32.init(),
        fail_once: bool = true,
        unresponsive_after_boot: bool = false,
        recovery_resets: u32 = 0,

        fn iface(self: *@This()) C6Transport {
            return .{
                .ctx = self,
                .otaBegin = beginFn,
                .otaWriteChunk = writeFn,
                .otaEnd = endFn,
                .queryVersion = verFn,
                .hardwareReset = resetFn,
            };
        }
        fn beginFn(ctx: *anyopaque, _: u32) OtaError!void {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            s.chunks = 0;
            s.crc_acc = std.hash.Crc32.init();
        }
        fn writeFn(ctx: *anyopaque, _: u32, data: []const u8, crc32: u32) OtaError!void {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            if (s.fail_once) {
                s.fail_once = false;
                return error.TransportError;
            }
            if (std.hash.Crc32.hash(data) != crc32) return error.CrcMismatch;
            s.crc_acc.update(data);
            s.chunks += 1;
        }
        fn endFn(ctx: *anyopaque, expected: u32) OtaError!void {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            if (s.crc_acc.final() != expected) return error.CrcMismatch;
        }
        fn verFn(ctx: *anyopaque) OtaError!u32 {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            if (s.unresponsive_after_boot) return error.TransportError;
            return s.ver;
        }
        fn resetFn(ctx: *anyopaque, recovery: bool) void {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            if (recovery) {
                s.recovery_resets += 1;
                s.unresponsive_after_boot = false;
                s.ver = 1; // bootloader recovery version
            } else {
                s.ver = s.next_ver;
            }
        }
    };

    var c6: MockC6 = .{};
    var ota = C6CoprocessorOta.init(c6.iface());
    try std.testing.expectEqual(@as(u32, 100), ota.active_version);

    const payload = &repeatTestBytes("ESP32C6_HOSTED_BIN_", 120); // 2280 bytes -> 3 chunks
    try ota.begin(payload.len, 200);
    try ota.sendData(payload);
    const new_ver = try ota.finalizeAndVerify();
    try std.testing.expectEqual(@as(u32, 200), new_ver);
    try std.testing.expectEqual(C6Phase.complete, ota.phase);
    try std.testing.expectEqual(@as(u32, 3), c6.chunks);

    // Unresponsive co-processor after bad boot automatically enters recovery bootloader.
    c6.unresponsive_after_boot = true;
    const rec_ver = try ota.triggerRecovery();
    try std.testing.expectEqual(@as(u32, 1), rec_ver);
    try std.testing.expectEqual(@as(u32, 1), c6.recovery_resets);
}
