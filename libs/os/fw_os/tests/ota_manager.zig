//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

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
