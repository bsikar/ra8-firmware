//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap A/B signed firmware OTA state machine:
//! - Chunked staging into inactive slot with incremental SHA-256 + signature hook
//! - CRC-32 protected dual-slot boot metadata
//! - Battery >= 20% or charging guard + anti-rollback version/epoch floor
//! - Trial-boot confirmation and automatic rollback on boot-loop / watchdog
//!   integrating cleanly with `CrashRecovery`.

const std = @import("std");
const services_mod = @import("services.zig");
const crash_mod = @import("crash_recovery.zig");

const PowerStatus = services_mod.PowerStatus;
const CrashRecovery = crash_mod.CrashRecovery;

pub const OTA_META_MAGIC: u32 = 0x41544F46; // "FOTA" LE
pub const OTA_META_VERSION: u16 = 1;
pub const MIN_BATTERY_PCT: u8 = 20;

pub const OtaManagerError = error{
    LowBattery,
    RollbackRejected,
    InvalidState,
    InvalidOffset,
    SizeMismatch,
    SlotFull,
    HashMismatch,
    SignatureRequired,
    SignatureInvalid,
    FlashFailed,
    CorruptMeta,
};

pub const OtaSlot = enum(u8) {
    slot_a = 0,
    slot_b = 1,

    pub fn other(self: OtaSlot) OtaSlot {
        return if (self == .slot_a) .slot_b else .slot_a;
    }
};

pub const SemVer = extern struct {
    major: u16 = 0,
    minor: u16 = 0,
    patch: u16 = 0,
    _pad: u16 = 0,

    pub fn compare(a: SemVer, b: SemVer) std.math.Order {
        if (a.major != b.major) return std.math.order(a.major, b.major);
        if (a.minor != b.minor) return std.math.order(a.minor, b.minor);
        return std.math.order(a.patch, b.patch);
    }

    pub fn isOlderThan(self: SemVer, floor: SemVer) bool {
        return compare(self, floor) == .lt;
    }
};

pub const OtaImageHeader = struct {
    version: SemVer = .{},
    security_epoch: u32 = 1,
    image_size: u32 = 0,
    expected_sha256: [32]u8 = @splat(0),
    signature: [64]u8 = @splat(0),
};

/// Dual-slot persistent OTA boot metadata sealed with IEEE CRC-32.
pub const OtaBootMeta = extern struct {
    magic: u32 = OTA_META_MAGIC,
    meta_version: u16 = OTA_META_VERSION,
    active_slot: u8 = 0,
    pending_slot: u8 = 0,
    trial_boot_pending: u8 = 0,
    trial_boot_attempts: u8 = 0,
    max_trial_boots: u8 = 2,
    _pad0: u8 = 0,
    security_epoch: u32 = 1,
    slot_a_ver: SemVer = .{ .major = 1, .minor = 0, .patch = 0 },
    slot_b_ver: SemVer = .{},
    min_version: SemVer = .{ .major = 1, .minor = 0, .patch = 0 },
    rollbacks_performed: u32 = 0,
    updates_confirmed: u32 = 0,
    crc32: u32 = 0,

    pub fn computeCrc(self: *const OtaBootMeta) u32 {
        const bytes = std.mem.asBytes(self);
        return std.hash.Crc32.hash(bytes[0 .. bytes.len - 4]);
    }

    pub fn isValid(self: *const OtaBootMeta) bool {
        if (self.magic != OTA_META_MAGIC or self.meta_version != OTA_META_VERSION) return false;
        if (self.active_slot > 1 or self.pending_slot > 1) return false;
        return self.crc32 == self.computeCrc();
    }

    pub fn seal(self: *OtaBootMeta) void {
        self.magic = OTA_META_MAGIC;
        self.meta_version = OTA_META_VERSION;
        self.crc32 = self.computeCrc();
    }

    pub fn activeSlotEnum(self: *const OtaBootMeta) OtaSlot {
        return if (self.active_slot == 0) .slot_a else .slot_b;
    }

    pub fn activeVersion(self: *const OtaBootMeta) SemVer {
        return if (self.active_slot == 0) self.slot_a_ver else self.slot_b_ver;
    }
};

pub const OtaFlashOps = struct {
    ptr: *anyopaque,
    slot_capacity: u32,
    eraseSlot: *const fn (ptr: *anyopaque, slot: OtaSlot) OtaManagerError!void,
    writeChunk: *const fn (ptr: *anyopaque, slot: OtaSlot, offset: u32, data: []const u8) OtaManagerError!void,
    readMeta: *const fn (ptr: *anyopaque, out: *OtaBootMeta) OtaManagerError!void,
    writeMeta: *const fn (ptr: *anyopaque, meta: *const OtaBootMeta) OtaManagerError!void,
};

pub const OtaSignatureVerifier = struct {
    ptr: *anyopaque,
    verify: *const fn (
        ptr: *anyopaque,
        sha256: *const [32]u8,
        signature: *const [64]u8,
        header: *const OtaImageHeader,
    ) bool,
};

/// Built-in fixed-buffer in-memory A/B flash backend for host tests & fault injection.
pub fn MemoryOtaFlash(comptime slot_cap: usize) type {
    return struct {
        const Self = @This();

        slots: [2][slot_cap]u8 = @splat(@splat(0xFF)),
        written_lens: [2]usize = .{ 0, 0 },
        meta: OtaBootMeta = initDefaultMeta(),
        fail_after_writes: ?u32 = null,
        write_calls: u32 = 0,
        erase_calls: [2]u32 = .{ 0, 0 },

        fn initDefaultMeta() OtaBootMeta {
            var m = OtaBootMeta{};
            m.seal();
            return m;
        }

        pub fn ops(self: *Self) OtaFlashOps {
            return .{
                .ptr = @ptrCast(self),
                .slot_capacity = @intCast(slot_cap),
                .eraseSlot = eraseFn,
                .writeChunk = writeFn,
                .readMeta = readMetaFn,
                .writeMeta = writeMetaFn,
            };
        }

        fn eraseFn(raw: *anyopaque, slot: OtaSlot) OtaManagerError!void {
            const self: *Self = @ptrCast(@alignCast(raw));
            const idx = @backingInt(slot);
            @memset(&self.slots[idx], 0xFF);
            self.written_lens[idx] = 0;
            self.erase_calls[idx] += 1;
        }

        fn writeFn(raw: *anyopaque, slot: OtaSlot, offset: u32, data: []const u8) OtaManagerError!void {
            const self: *Self = @ptrCast(@alignCast(raw));
            self.write_calls += 1;
            if (self.fail_after_writes) |limit| {
                if (self.write_calls > limit) return OtaManagerError.FlashFailed;
            }
            const end: u64 = @as(u64, offset) + @as(u64, data.len);
            if (end > slot_cap) return OtaManagerError.SlotFull;
            const idx = @backingInt(slot);
            @memcpy(self.slots[idx][offset .. offset + data.len], data);
            if (end > self.written_lens[idx]) self.written_lens[idx] = @intCast(end);
        }

        fn readMetaFn(raw: *anyopaque, out: *OtaBootMeta) OtaManagerError!void {
            const self: *Self = @ptrCast(@alignCast(raw));
            out.* = self.meta;
        }

        fn writeMetaFn(raw: *anyopaque, meta: *const OtaBootMeta) OtaManagerError!void {
            const self: *Self = @ptrCast(@alignCast(raw));
            self.meta = meta.*;
        }
    };
}

pub const StageState = enum(u8) {
    idle = 0,
    staging = 1,
    verified_ready = 2,
    trial_pending_confirm = 3,
    failed = 4,
};

pub const BootAuditResult = struct {
    active_slot: OtaSlot = .slot_a,
    trial_in_progress: bool = false,
    rolled_back: bool = false,
    meta_reinitialized: bool = false,
};

pub const OtaManager = struct {
    flash: OtaFlashOps,
    verifier: ?OtaSignatureVerifier = null,
    require_signature: bool = true,
    min_battery_pct: u8 = MIN_BATTERY_PCT,

    meta: OtaBootMeta = .{},
    state: StageState = .idle,
    staging_slot: OtaSlot = .slot_b,
    header: OtaImageHeader = .{},
    bytes_written: u32 = 0,
    hasher: std.crypto.hash.sha2.Sha256 = std.crypto.hash.sha2.Sha256.init(.{}),

    pub fn init(flash: OtaFlashOps, verifier: ?OtaSignatureVerifier, require_signature: bool) OtaManager {
        var mgr = OtaManager{
            .flash = flash,
            .verifier = verifier,
            .require_signature = require_signature,
        };
        mgr.meta.seal();
        return mgr;
    }

    /// Run at startup to load boot metadata and perform automatic rollback if a
    /// trial-boot firmware crashed into safe mode or exceeded `max_trial_boots`.
    pub fn onBoot(self: *OtaManager, crash: ?*const CrashRecovery) OtaManagerError!BootAuditResult {
        var loaded = OtaBootMeta{};
        try self.flash.readMeta(self.flash.ptr, &loaded);

        var reinit = false;
        if (!loaded.isValid()) {
            loaded = .{};
            loaded.seal();
            try self.flash.writeMeta(self.flash.ptr, &loaded);
            reinit = true;
        }

        var rolled_back = false;
        var trial_active = false;

        if (loaded.trial_boot_pending != 0) {
            loaded.trial_boot_attempts +|= 1;
            const crash_triggered = if (crash) |cr| (cr.mode == .safe_mode) else false;
            const attempts_exceeded = (loaded.trial_boot_attempts > loaded.max_trial_boots);

            if (crash_triggered or attempts_exceeded) {
                // Revert active slot back to the previously known-good slot!
                loaded.active_slot = @backingInt(loaded.activeSlotEnum().other());
                loaded.pending_slot = loaded.active_slot;
                loaded.trial_boot_pending = 0;
                loaded.trial_boot_attempts = 0;
                loaded.rollbacks_performed +|= 1;
                rolled_back = true;
                self.state = .idle;
            } else {
                trial_active = true;
                self.state = .trial_pending_confirm;
            }
            loaded.seal();
            try self.flash.writeMeta(self.flash.ptr, &loaded);
        } else {
            self.state = .idle;
        }

        self.meta = loaded;
        return .{
            .active_slot = self.meta.activeSlotEnum(),
            .trial_in_progress = trial_active,
            .rolled_back = rolled_back,
            .meta_reinitialized = reinit,
        };
    }

    /// Confirm the currently running trial-boot firmware after healthy uptime,
    /// permanently latching the new slot and advancing the anti-rollback floor.
    pub fn confirmTrialBoot(self: *OtaManager) OtaManagerError!void {
        if (self.meta.trial_boot_pending == 0) return OtaManagerError.InvalidState;
        self.meta.trial_boot_pending = 0;
        self.meta.trial_boot_attempts = 0;
        self.meta.updates_confirmed +|= 1;
        const active_ver = self.meta.activeVersion();
        if (self.meta.min_version.isOlderThan(active_ver)) {
            self.meta.min_version = active_ver;
        }
        self.meta.seal();
        try self.flash.writeMeta(self.flash.ptr, &self.meta);
        self.state = .idle;
    }

    /// Begin staging an OTA image into the inactive A/B slot after checking
    /// battery/charging, anti-rollback version & security epoch, and slot capacity.
    pub fn beginUpdate(self: *OtaManager, header: OtaImageHeader, power: PowerStatus) OtaManagerError!void {
        if (self.state == .trial_pending_confirm) return OtaManagerError.InvalidState;
        if (!power.charging and power.battery_pct < self.min_battery_pct) {
            return OtaManagerError.LowBattery;
        }
        if (header.security_epoch < self.meta.security_epoch) {
            return OtaManagerError.RollbackRejected;
        }
        if (header.version.isOlderThan(self.meta.min_version)) {
            return OtaManagerError.RollbackRejected;
        }
        if (header.image_size == 0 or header.image_size > self.flash.slot_capacity) {
            return OtaManagerError.SlotFull;
        }

        const target = self.meta.activeSlotEnum().other();
        try self.flash.eraseSlot(self.flash.ptr, target);

        self.staging_slot = target;
        self.header = header;
        self.bytes_written = 0;
        self.hasher = std.crypto.hash.sha2.Sha256.init(.{});
        self.state = .staging;
    }

    /// Stream an ordered firmware chunk into the inactive slot, updating SHA-256.
    pub fn writeChunk(self: *OtaManager, offset: u32, data: []const u8) OtaManagerError!void {
        if (self.state != .staging) return OtaManagerError.InvalidState;
        if (offset != self.bytes_written) return OtaManagerError.InvalidOffset;
        const end: u64 = @as(u64, offset) + @as(u64, data.len);
        if (end > self.header.image_size) return OtaManagerError.SizeMismatch;

        self.flash.writeChunk(self.flash.ptr, self.staging_slot, offset, data) catch |err| {
            self.state = .failed;
            return err;
        };
        self.hasher.update(data);
        self.bytes_written = @intCast(end);
    }

    /// Finalize SHA-256 and cryptographic signature verification, then atomically
    /// arm the inactive slot for trial boot on next reboot.
    pub fn finalizeAndArmTrialBoot(self: *OtaManager) OtaManagerError!void {
        if (self.state != .staging) return OtaManagerError.InvalidState;
        if (self.bytes_written != self.header.image_size) {
            self.state = .failed;
            return OtaManagerError.SizeMismatch;
        }

        var digest: [32]u8 = undefined;
        self.hasher.final(&digest);
        if (!std.mem.eql(u8, &digest, &self.header.expected_sha256)) {
            self.state = .failed;
            return OtaManagerError.HashMismatch;
        }

        if (self.verifier) |v| {
            if (!v.verify(v.ptr, &digest, &self.header.signature, &self.header)) {
                self.state = .failed;
                return OtaManagerError.SignatureInvalid;
            }
        } else if (self.require_signature) {
            self.state = .failed;
            return OtaManagerError.SignatureRequired;
        }

        // Arm the newly verified inactive slot as next trial-boot active slot.
        if (self.staging_slot == .slot_a) {
            self.meta.slot_a_ver = self.header.version;
        } else {
            self.meta.slot_b_ver = self.header.version;
        }
        self.meta.active_slot = @backingInt(self.staging_slot);
        self.meta.pending_slot = @backingInt(self.staging_slot);
        self.meta.trial_boot_pending = 1;
        self.meta.trial_boot_attempts = 0;
        self.meta.security_epoch = self.header.security_epoch;
        self.meta.seal();
        try self.flash.writeMeta(self.flash.ptr, &self.meta);
        self.state = .verified_ready;
    }

    pub fn abortUpdate(self: *OtaManager) void {
        if (self.state == .staging or self.state == .failed) {
            self.bytes_written = 0;
            self.state = .idle;
        }
    }

    pub fn progressPct(self: *const OtaManager) u8 {
        if (self.header.image_size == 0) return 0;
        return @intCast(@min((@as(u64, self.bytes_written) * 100) / self.header.image_size, 100));
    }
};

test "OtaManager full A/B signed update, SHA-256 verify, trial boot, and confirmation" {
    var flash = os.MemoryOtaFlash(4096){};
    var sig = SigMock{ .accept = true };
    var mgr = os.OtaManager.init(
        flash.ops(),
        .{ .ptr = @ptrCast(&sig), .verify = SigMock.verify },
        true,
    );

    const b0 = try mgr.onBoot(null);
    try testing.expectEqual(os.OtaSlot.slot_a, b0.active_slot);
    try testing.expect(!b0.trial_in_progress);

    var img: [1024]u8 = undefined;
    for (&img, 0..) |*b, i| b.* = @truncate(i *% 13 +% 7);
    const hdr = makeHeader(&img, .{ .major = 1, .minor = 2, .patch = 0 }, 2);

    // Unmeasured default PowerStatus{} (0%, not charging) fails closed; < 20% discharging rejected.
    try testing.expectError(
        os.OtaManagerError.LowBattery,
        mgr.beginUpdate(hdr, .{}),
    );
    try testing.expectError(
        os.OtaManagerError.LowBattery,
        mgr.beginUpdate(hdr, .{ .battery_pct = 19, .charging = false }),
    );
    try mgr.beginUpdate(hdr, .{ .battery_pct = 15, .charging = true });
    try testing.expectEqual(os.OtaSlot.slot_b, mgr.staging_slot);

    // Stream in 256-byte chunks (out-of-order offset rejected).
    try testing.expectError(os.OtaManagerError.InvalidOffset, mgr.writeChunk(128, img[0..128]));
    var off: u32 = 0;
    while (off < img.len) : (off += 256) {
        try mgr.writeChunk(off, img[off .. off + 256]);
    }
    try testing.expectEqual(@as(u8, 100), mgr.progressPct());

    try mgr.finalizeAndArmTrialBoot();
    try testing.expectEqual(os.StageState.verified_ready, mgr.state);
    try testing.expectEqual(@as(u8, 1), flash.meta.active_slot);
    try testing.expectEqual(@as(u8, 1), flash.meta.trial_boot_pending);

    // Reboot into Slot B trial boot -> confirm healthy -> Slot B locked & version floor raised!
    const b1 = try mgr.onBoot(null);
    try testing.expectEqual(os.OtaSlot.slot_b, b1.active_slot);
    try testing.expect(b1.trial_in_progress);
    try testing.expect(!b1.rolled_back);

    try mgr.confirmTrialBoot();
    try testing.expectEqual(@as(u8, 0), mgr.meta.trial_boot_pending);
    try testing.expectEqual(@as(u32, 1), mgr.meta.updates_confirmed);
    try testing.expectEqual(@as(u16, 2), mgr.meta.min_version.minor);

    // Anti-rollback blocks downgrading back to v1.1.0 or older security_epoch!
    const old_ver_hdr = makeHeader(&img, .{ .major = 1, .minor = 1, .patch = 9 }, 2);
    try testing.expectError(
        os.OtaManagerError.RollbackRejected,
        mgr.beginUpdate(old_ver_hdr, .{ .battery_pct = 90 }),
    );
    const old_epoch_hdr = makeHeader(&img, .{ .major = 1, .minor = 3, .patch = 0 }, 1);
    try testing.expectError(
        os.OtaManagerError.RollbackRejected,
        mgr.beginUpdate(old_epoch_hdr, .{ .battery_pct = 90 }),
    );
}

const testing = std.testing;
const os = @import("fw_os.zig");

fn makeHeader(payload: []const u8, ver: os.SemVer, epoch: u32) os.OtaImageHeader {
    var sha: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(payload, &sha, .{});
    var hdr = os.OtaImageHeader{
        .version = ver,
        .security_epoch = epoch,
        .image_size = @intCast(payload.len),
        .expected_sha256 = sha,
    };
    hdr.signature[0] = 0x55;
    hdr.signature[63] = 0xAA;
    return hdr;
}

const SigMock = struct {
    accept: bool = true,
    fn verify(raw: *anyopaque, _: *const [32]u8, sig: *const [64]u8, _: *const os.OtaImageHeader) bool {
        const self: *@This() = @ptrCast(@alignCast(raw));
        return self.accept and sig[0] == 0x55 and sig[63] == 0xAA;
    }
};

test "OtaManager handles interrupted flash write without disturbing active slot" {
    var flash = os.MemoryOtaFlash(2048){};
    var sig = SigMock{ .accept = true };
    var mgr = os.OtaManager.init(flash.ops(), .{ .ptr = @ptrCast(&sig), .verify = SigMock.verify }, true);
    _ = try mgr.onBoot(null);

    const img: [512]u8 = @splat(0x33);
    const hdr = makeHeader(&img, .{ .major = 1, .minor = 1, .patch = 0 }, 1);

    flash.fail_after_writes = 1; // 1st chunk succeeds, 2nd fails (power loss mid-download)
    try mgr.beginUpdate(hdr, .{ .battery_pct = 80 });
    try mgr.writeChunk(0, img[0..256]);
    try testing.expectError(os.OtaManagerError.FlashFailed, mgr.writeChunk(256, img[256..512]));
    try testing.expectEqual(os.StageState.failed, mgr.state);

    // Active slot in persistent boot meta remains untouched (Slot A, no trial pending).
    try testing.expectEqual(@as(u8, 0), flash.meta.active_slot);
    try testing.expectEqual(@as(u8, 0), flash.meta.trial_boot_pending);

    mgr.abortUpdate();
    try testing.expectEqual(os.StageState.idle, mgr.state);
}

test "OtaManager rejects bad SHA-256 and invalid signature before arming slot" {
    var flash = os.MemoryOtaFlash(2048){};
    var sig = SigMock{ .accept = false };
    var mgr = os.OtaManager.init(flash.ops(), .{ .ptr = @ptrCast(&sig), .verify = SigMock.verify }, true);
    _ = try mgr.onBoot(null);

    const img: [256]u8 = @splat(0x7E);
    var bad_sha_hdr = makeHeader(&img, .{ .major = 1, .minor = 1, .patch = 0 }, 1);
    bad_sha_hdr.expected_sha256[0] ^= 0xFF;

    try mgr.beginUpdate(bad_sha_hdr, .{ .battery_pct = 80 });
    try mgr.writeChunk(0, &img);
    try testing.expectError(os.OtaManagerError.HashMismatch, mgr.finalizeAndArmTrialBoot());
    try testing.expectEqual(@as(u8, 0), flash.meta.active_slot);

    mgr.abortUpdate();
    const good_sha_hdr = makeHeader(&img, .{ .major = 1, .minor = 1, .patch = 0 }, 1);
    try mgr.beginUpdate(good_sha_hdr, .{ .battery_pct = 80 });
    try mgr.writeChunk(0, &img);
    try testing.expectError(os.OtaManagerError.SignatureInvalid, mgr.finalizeAndArmTrialBoot());
    try testing.expectEqual(@as(u8, 0), flash.meta.active_slot);
}

test "OtaManager automatic rollback when CrashRecovery triggers safe mode on watchdog/boot-loop" {
    var flash = os.MemoryOtaFlash(2048){};
    var sig = SigMock{ .accept = true };
    var mgr = os.OtaManager.init(flash.ops(), .{ .ptr = @ptrCast(&sig), .verify = SigMock.verify }, true);
    _ = try mgr.onBoot(null);

    const img: [256]u8 = @splat(0x44);
    const hdr = makeHeader(&img, .{ .major = 2, .minor = 0, .patch = 0 }, 2);
    try mgr.beginUpdate(hdr, .{ .battery_pct = 90 });
    try mgr.writeChunk(0, &img);
    try mgr.finalizeAndArmTrialBoot();

    // Simulate watchdog boot-loop tripping CrashRecovery into safe mode!
    var noinit = os.NoinitCrashBlock{};
    var crash = os.CrashRecovery.init(&noinit, .{ .watchdog_safe_threshold = 2 });
    _ = crash.onBoot(.watchdog, false);
    const d_safe = crash.onBoot(.watchdog, false);
    try testing.expectEqual(os.BootMode.safe_mode, d_safe.mode);

    // OtaManager.onBoot sees safe_mode during trial boot -> automatically rolls back Slot B -> Slot A!
    const audit = try mgr.onBoot(&crash);
    try testing.expect(audit.rolled_back);
    try testing.expectEqual(os.OtaSlot.slot_a, audit.active_slot);
    try testing.expectEqual(@as(u32, 1), mgr.meta.rollbacks_performed);
    try testing.expectEqual(@as(u8, 0), mgr.meta.trial_boot_pending);
}
