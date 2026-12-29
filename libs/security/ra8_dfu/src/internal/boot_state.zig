//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Torn-write-safe A/B trial boot-state record in dedicated code-MRAM pages
//! outside the never-written bootloader and outside both slot bodies/headers.
//!
//! Each write targets the copy slot that does NOT hold the current valid
//! record, erases that page to 0xFF (invalidating it first), and programs
//! the new 32-byte record with a trailing CRC32. Power loss at any point
//! during erase or program leaves the other intact copy as the valid source.

const std = @import("std");
const crc32 = @import("crc32");
const image = @import("image");
const slot = @import("slot");

/// Dedicated rewritable code-MRAM region above Slot B (`0x020FE000..0x02100000`).
pub const layout = struct {
    /// Base of the 8 KiB reserved boot-state MRAM region.
    pub const base: u32 = 0x020F_E000;
    /// Total reserved bytes (8 KiB at the top of 1 MiB code-MRAM).
    pub const size: u32 = 0x0000_2000;
    /// Ping-pong copy 0 page address.
    pub const copy0_addr: u32 = base;
    /// Ping-pong copy 1 page address.
    pub const copy1_addr: u32 = base + image.layout.page_size;
    /// Exclusive upper bound passed to `ra8_flash_set_window`.
    pub const window_end: u32 = base + (2 * image.layout.page_size);
    /// Record magic, "RA8B".
    pub const magic: u32 = 0x5241_3842;
    /// Default number of trial attempts for a newly committed slot.
    pub const default_tries: u8 = 3;
    /// Bytes covered by `crc32` (everything preceding the trailing `crc32`).
    pub const crc_span: usize = 28;
    /// Number of ping-pong copies.
    pub const copy_count: usize = 2;
    /// Erased byte value in MRAM.
    pub const erased_byte: u8 = 0xFF;
};

/// 32-byte boot-state record (`ra8_dfu_boot_state_t` in `ra8_dfu`).
pub const Record = extern struct {
    magic: u32,
    write_seq: u32,
    trial_slot: u8,
    tries_left: u8,
    confirmed: u8,
    reserved0: u8,
    slot_seq: u32,
    reserved1: u32,
    reserved2: u32,
    reserved3: u32,
    crc32: u32,
};

comptime {
    std.debug.assert(@sizeOf(Record) == image.layout.page_size);
    std.debug.assert(@offsetOf(Record, "crc32") == layout.crc_span);
    std.debug.assert(layout.base + layout.size == 0x0210_0000);
    std.debug.assert(layout.copy1_addr == layout.copy0_addr + @sizeOf(Record));
    std.debug.assert(layout.window_end == layout.copy1_addr + @sizeOf(Record));
}

/// Outcome of arbitrating between the two ping-pong copies.
pub const PickResult = struct {
    copy_index: u8,
    record: Record,
};

/// Address of copy `index` (0 or 1).
pub fn copyAddr(index: u8) error{InvalidArg}!u32 {
    return switch (index) {
        0 => layout.copy0_addr,
        1 => layout.copy1_addr,
        else => error.InvalidArg,
    };
}

/// Compute the IEEE CRC32 over the 28-byte payload preceding `crc32`.
pub fn payloadCrc(rec: *const Record) u32 {
    const bytes: [*]const u8 = @ptrCast(rec);
    return crc32.compute(bytes[0..layout.crc_span]);
}

/// Whether `rec` passes magic, non-zero generation, enum/bool range, and CRC.
pub fn isValid(rec: *const Record) bool {
    if (rec.magic != layout.magic) return false;
    if (rec.write_seq == 0) return false;
    if (rec.trial_slot > @backingInt(slot.Slot.none)) return false;
    if (rec.confirmed > 1) return false;
    return payloadCrc(rec) == rec.crc32;
}

/// Construct a CRC-protected boot-state record with the supplied sequence.
pub fn build(
    trial_slot: slot.Slot,
    tries_left: u8,
    confirmed: bool,
    slot_seq: u32,
    write_seq: u32,
) error{InvalidArg}!Record {
    if (write_seq == 0) return error.InvalidArg;
    var rec = Record{
        .magic = layout.magic,
        .write_seq = write_seq,
        .trial_slot = @backingInt(trial_slot),
        .tries_left = tries_left,
        .confirmed = @intFromBool(confirmed),
        .reserved0 = 0,
        .slot_seq = slot_seq,
        .reserved1 = 0,
        .reserved2 = 0,
        .reserved3 = 0,
        .crc32 = 0,
    };
    rec.crc32 = payloadCrc(&rec);
    return rec;
}

/// Wrap-aware generation comparison matching `planWrite`'s `maxInt(u32) -> 1` rollover.
fn isNewerOrEqual(a: u32, b: u32) bool {
    return (a -% b) < (@as(u32, 1) << 31);
}

/// Pick the newer valid copy, preferring copy 0 on a tie or `null` when both
/// copies fail validation.
pub fn pick(copy0: *const Record, copy1: *const Record) ?PickResult {
    const valid0 = isValid(copy0);
    const valid1 = isValid(copy1);
    if (!valid0 and !valid1) return null;
    if (valid0 and (!valid1 or isNewerOrEqual(copy0.write_seq, copy1.write_seq))) {
        return .{ .copy_index = 0, .record = copy0.* };
    }
    return .{ .copy_index = 1, .record = copy1.* };
}

/// Target copy slot and generation counter for the next torn-write-safe update.
pub const WritePlan = struct {
    copy_index: u8,
    write_seq: u32,
};

/// Select the alternate copy so the currently active valid record is never
/// overwritten in place.
pub fn planWrite(copy0: *const Record, copy1: *const Record) WritePlan {
    if (pick(copy0, copy1)) |active| {
        const next_idx: u8 = if (active.copy_index == 0) 1 else 0;
        const next_seq: u32 = if (active.record.write_seq == std.math.maxInt(u32))
            1
        else
            active.record.write_seq + 1;
        return .{ .copy_index = next_idx, .write_seq = next_seq };
    }
    return .{ .copy_index = 0, .write_seq = 1 };
}

/// Write a new record to the inactive ping-pong copy via `flash.programPage`.
/// `flash` is expected to erase to `0xFF` before programming the page.
pub fn writeRecord(
    flash: anytype,
    copy0: *const Record,
    copy1: *const Record,
    trial_slot: slot.Slot,
    tries_left: u8,
    confirmed: bool,
    slot_seq: u32,
) !PickResult {
    const plan = planWrite(copy0, copy1);
    const rec = try build(trial_slot, tries_left, confirmed, slot_seq, plan.write_seq);
    const addr = try copyAddr(plan.copy_index);
    const erased: [image.layout.page_size]u8 = @splat(layout.erased_byte);
    try flash.programPage(addr, &erased, std.mem.asBytes(&rec));
    return .{ .copy_index = plan.copy_index, .record = rec };
}

/// Erase both ping-pong copies to all-ones.
pub fn eraseAll(flash: anytype) !void {
    const erased: [image.layout.page_size]u8 = @splat(layout.erased_byte);
    try flash.programPage(layout.copy0_addr, &erased, &erased);
    try flash.programPage(layout.copy1_addr, &erased, &erased);
}

/// Action required by `ra8_dfu_confirm` for the active boot-state pair.
pub const ConfirmOutcome = enum {
    already_confirmed,
    write_required,
};

/// Result of checking whether a trial record can be confirmed.
pub const ConfirmPlan = struct {
    outcome: ConfirmOutcome,
    record: Record,
};

/// Inspect `(copy0, copy1)` and decide how `ra8_dfu_confirm` should proceed.
/// Accepts `tries_left == 0` because the payload executes its last try while
/// `tries_left` already reads zero in MRAM.
pub fn planConfirm(copy0: *const Record, copy1: *const Record) error{ NotFound, InvalidState }!ConfirmPlan {
    const active = pick(copy0, copy1) orelse return error.NotFound;
    if (active.record.trial_slot > @backingInt(slot.Slot.b)) return error.InvalidState;
    if (active.record.confirmed != 0) {
        return .{ .outcome = .already_confirmed, .record = active.record };
    }
    return .{ .outcome = .write_required, .record = active.record };
}

test "boot_state record matches one 32-byte MRAM page" {
    try std.testing.expectEqual(@as(usize, 32), @sizeOf(Record));
    try std.testing.expectEqual(@as(usize, image.layout.page_size), @sizeOf(Record));
    try std.testing.expectEqual(@as(usize, 28), @offsetOf(Record, "crc32"));
}

test "build rejects zero write_seq and validates normal records" {
    try std.testing.expectError(error.InvalidArg, boot_state.build(.a, 3, false, 1, 0));

    const rec = try boot_state.build(.b, 2, true, 9, 4);
    try std.testing.expect(boot_state.isValid(&rec));
    try std.testing.expectEqual(@backingInt(slot.Slot.b), rec.trial_slot);
    try std.testing.expectEqual(@as(u8, 2), rec.tries_left);
    try std.testing.expectEqual(@as(u8, 1), rec.confirmed);
    try std.testing.expectEqual(@as(u32, 9), rec.slot_seq);
    try std.testing.expectEqual(@as(u32, 4), rec.write_seq);
}

test "isValid rejects corrupt magic, zero write_seq, bad enum/bool, and bad CRC" {
    var rec = try boot_state.build(.a, 3, false, 7, 1);

    var bad_magic = rec;
    bad_magic.magic ^= 1;
    try std.testing.expect(!boot_state.isValid(&bad_magic));

    var bad_seq = rec;
    bad_seq.write_seq = 0;
    try std.testing.expect(!boot_state.isValid(&bad_seq));

    var bad_slot = rec;
    bad_slot.trial_slot = 3;
    bad_slot.crc32 = boot_state.payloadCrc(&bad_slot);
    try std.testing.expect(!boot_state.isValid(&bad_slot));

    var bad_conf = rec;
    bad_conf.confirmed = 2;
    bad_conf.crc32 = boot_state.payloadCrc(&bad_conf);
    try std.testing.expect(!boot_state.isValid(&bad_conf));

    rec.tries_left ^= 0x01;
    try std.testing.expect(!boot_state.isValid(&rec));
}

test "pick selects higher write_seq valid copy and tie goes to copy 0" {
    const erased_bytes: [32]u8 = @splat(0xFF);
    const erased: Record = std.mem.bytesToValue(Record, &erased_bytes);
    try std.testing.expectEqual(@as(?boot_state.PickResult, null), boot_state.pick(&erased, &erased));

    const r1 = try boot_state.build(.a, 3, false, 10, 1);
    const r2 = try boot_state.build(.a, 2, false, 10, 2);

    const p0 = boot_state.pick(&r1, &erased).?;
    try std.testing.expectEqual(@as(u8, 0), p0.copy_index);
    try std.testing.expectEqual(@as(u32, 1), p0.record.write_seq);

    const p1 = boot_state.pick(&erased, &r2).?;
    try std.testing.expectEqual(@as(u8, 1), p1.copy_index);
    try std.testing.expectEqual(@as(u32, 2), p1.record.write_seq);

    const newer_1 = boot_state.pick(&r1, &r2).?;
    try std.testing.expectEqual(@as(u8, 1), newer_1.copy_index);
    try std.testing.expectEqual(@as(u8, 2), newer_1.record.tries_left);

    const tie = boot_state.pick(&r2, &r2).?;
    try std.testing.expectEqual(@as(u8, 0), tie.copy_index);
}

test "ping-pong writes survive torn erase and torn program without losing active copy" {
    var model = FlashModel{};

    // First write lands on copy 0 (write_seq = 1).
    const first = try boot_state.writeRecord(
        &model,
        model.asRecord(0),
        model.asRecord(1),
        .b,
        3,
        false,
        12,
    );
    try std.testing.expectEqual(@as(u8, 0), first.copy_index);
    try std.testing.expectEqual(@as(u32, 1), first.record.write_seq);

    // Second write hits a torn write on copy 1 (partial bytes after erase).
    model.fail_on_op = model.ops;
    model.partial_on_fail = true;
    try std.testing.expectError(
        error.Flash,
        boot_state.writeRecord(&model, model.asRecord(0), model.asRecord(1), .b, 2, false, 12),
    );
    // Copy 0 remained untouched and still validates cleanly!
    const recovered = boot_state.pick(model.asRecord(0), model.asRecord(1)).?;
    try std.testing.expectEqual(@as(u8, 0), recovered.copy_index);
    try std.testing.expectEqual(@as(u8, 3), recovered.record.tries_left);
    try std.testing.expectEqual(@as(u32, 1), recovered.record.write_seq);

    // Retry succeeds cleanly on copy 1 with write_seq = 2.
    model.fail_on_op = null;
    const second = try boot_state.writeRecord(
        &model,
        model.asRecord(0),
        model.asRecord(1),
        .b,
        2,
        false,
        12,
    );
    try std.testing.expectEqual(@as(u8, 1), second.copy_index);
    try std.testing.expectEqual(@as(u32, 2), second.record.write_seq);

    // Corrupting copy 1 falls back cleanly to copy 0.
    model.copies[1][5] ^= 0x80;
    const after_rot = boot_state.pick(model.asRecord(0), model.asRecord(1)).?;
    try std.testing.expectEqual(@as(u8, 0), after_rot.copy_index);
    try std.testing.expectEqual(@as(u32, 1), after_rot.record.write_seq);

    // Erase all wipes both copies cleanly.
    try boot_state.eraseAll(&model);
    try std.testing.expectEqual(
        @as(?boot_state.PickResult, null),
        boot_state.pick(model.asRecord(0), model.asRecord(1)),
    );
}

test "decideWithState runs unconfirmed trial until tries run out then reverts" {
    const a_v1 = slot.Candidate{ .valid = true, .seq = 1 };
    const b_v2 = slot.Candidate{ .valid = true, .seq = 2 };
    const invalid = slot.Candidate{ .valid = false, .seq = 0 };

    // Null / untracked state keeps higher-seq-wins without trial.
    const no_state = slot.decideWithState(false, a_v1, b_v2, null);
    try std.testing.expectEqual(slot.Action.jump_b, no_state.action);
    try std.testing.expect(!no_state.is_trial);

    // Trigger overrides trial cleanly.
    const trial_b_3 = slot.TrialState{ .trial_slot = .b, .tries_left = 3, .confirmed = false };
    const trig = slot.decideWithState(true, a_v1, b_v2, trial_b_3);
    try std.testing.expectEqual(slot.Action.dfu, trig.action);
    try std.testing.expect(!trig.is_trial);

    // Unconfirmed newer slot B consumes tries 3 -> 2 -> 1 -> 0.
    const try1 = slot.decideWithState(false, a_v1, b_v2, trial_b_3);
    try std.testing.expectEqual(slot.Action.jump_b, try1.action);
    try std.testing.expect(try1.is_trial);
    try std.testing.expectEqual(@as(u8, 2), try1.next_tries);

    const last_try = slot.decideWithState(false, a_v1, b_v2, .{
        .trial_slot = .b,
        .tries_left = 1,
        .confirmed = false,
    });
    try std.testing.expectEqual(slot.Action.jump_b, last_try.action);
    try std.testing.expect(last_try.is_trial);
    try std.testing.expectEqual(@as(u8, 0), last_try.next_tries);

    // Tries exhausted: revert to older valid Slot A.
    const revert_a = slot.decideWithState(false, a_v1, b_v2, .{
        .trial_slot = .b,
        .tries_left = 0,
        .confirmed = false,
    });
    try std.testing.expectEqual(slot.Action.jump_a, revert_a.action);
    try std.testing.expect(!revert_a.is_trial);
    try std.testing.expectEqual(slot.Slot.b, revert_a.dfu_target);

    // Tries exhausted with no alternate slot: enter DFU.
    const no_alt = slot.decideWithState(false, invalid, b_v2, .{
        .trial_slot = .b,
        .tries_left = 0,
        .confirmed = false,
    });
    try std.testing.expectEqual(slot.Action.dfu, no_alt.action);
    try std.testing.expect(!no_alt.is_trial);

    // Confirmed slot keeps higher-sequence-wins without trial.
    const conf = slot.decideWithState(false, a_v1, b_v2, .{
        .trial_slot = .b,
        .tries_left = 0,
        .confirmed = true,
    });
    try std.testing.expectEqual(slot.Action.jump_b, conf.action);
    try std.testing.expect(!conf.is_trial);
}

test "planConfirm marks unconfirmed slots and stays idempotent once confirmed" {
    const erased_bytes: [32]u8 = @splat(0xFF);
    const erased: Record = std.mem.bytesToValue(Record, &erased_bytes);
    try std.testing.expectError(error.NotFound, boot_state.planConfirm(&erased, &erased));

    const none_slot = try boot_state.build(.none, 1, false, 0, 1);
    try std.testing.expectError(error.InvalidState, boot_state.planConfirm(&none_slot, &erased));

    // Even with tries_left == 0 on the final attempt, confirmation succeeds.
    const last_try = try boot_state.build(.a, 0, false, 4, 2);
    const p1 = try boot_state.planConfirm(&erased, &last_try);
    try std.testing.expectEqual(boot_state.ConfirmOutcome.write_required, p1.outcome);
    try std.testing.expectEqual(@backingInt(slot.Slot.a), p1.record.trial_slot);

    const confirmed = try boot_state.build(.a, 0, true, 4, 3);
    const p2 = try boot_state.planConfirm(&confirmed, &last_try);
    try std.testing.expectEqual(boot_state.ConfirmOutcome.already_confirmed, p2.outcome);
}

test "pick and writeRecord advance cleanly across maxInt(u32) -> 1 rollover" {
    var model = FlashModel{};
    const at_max = try boot_state.build(.a, 2, false, 7, std.math.maxInt(u32));
    @memcpy(&model.copies[0], std.mem.asBytes(&at_max));

    // Rollover write lands on copy 1 with write_seq = 1 and MUST beat copy 0 (0xFFFF_FFFF).
    const wrapped = try boot_state.writeRecord(
        &model,
        model.asRecord(0),
        model.asRecord(1),
        .a,
        1,
        false,
        7,
    );
    try std.testing.expectEqual(@as(u8, 1), wrapped.copy_index);
    try std.testing.expectEqual(@as(u32, 1), wrapped.record.write_seq);

    const picked = boot_state.pick(model.asRecord(0), model.asRecord(1)).?;
    try std.testing.expectEqual(@as(u8, 1), picked.copy_index);
    try std.testing.expectEqual(@as(u32, 1), picked.record.write_seq);
    try std.testing.expectEqual(@as(u8, 1), picked.record.tries_left);

    // Subsequent write targets copy 0 with write_seq = 2 and takes over cleanly.
    const next = try boot_state.writeRecord(
        &model,
        model.asRecord(0),
        model.asRecord(1),
        .a,
        0,
        true,
        7,
    );
    try std.testing.expectEqual(@as(u8, 0), next.copy_index);
    try std.testing.expectEqual(@as(u32, 2), next.record.write_seq);
    const picked2 = boot_state.pick(model.asRecord(0), model.asRecord(1)).?;
    try std.testing.expectEqual(@as(u8, 0), picked2.copy_index);
    try std.testing.expectEqual(@as(u32, 2), picked2.record.write_seq);
    try std.testing.expectEqual(@as(u8, 1), picked2.record.confirmed);
}

const boot_state = @This();

const FlashModel = struct {
    copies: [2][@sizeOf(Record)]u8 = @splat(@splat(layout.erased_byte)),
    ops: usize = 0,
    fail_on_op: ?usize = null,
    /// When true on a failing `programPage`, corrupt half the page after erasing
    /// to mimic power cutting off mid-program.
    partial_on_fail: bool = false,

    pub fn programPage(self: *FlashModel, addr: u32, erased: []const u8, body: []const u8) error{Flash}!void {
        const idx: usize = switch (addr) {
            layout.copy0_addr => 0,
            layout.copy1_addr => 1,
            else => return error.Flash,
        };
        const current_op = self.ops;
        self.ops += 1;
        if (self.fail_on_op) |target_op| {
            if (current_op == target_op) {
                @memcpy(&self.copies[idx], erased);
                if (self.partial_on_fail) {
                    @memcpy(self.copies[idx][0..12], body[0..12]);
                }
                return error.Flash;
            }
        }
        @memcpy(&self.copies[idx], erased);
        @memcpy(&self.copies[idx], body);
    }

    fn asRecord(self: *const FlashModel, idx: usize) *const Record {
        return @ptrCast(@alignCast(&self.copies[idx]));
    }
};
