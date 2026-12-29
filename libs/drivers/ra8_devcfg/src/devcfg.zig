//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI membrane for `ra8_devcfg`. The record codec and
//! the validation rules live in `internal/root.zig`; this file owns the
//! injected store seam, the module cache, the argument guards and the
//! `ra8_err` mapping the C implementation exposed.
//!
//! No HAL header is reachable from here. The durable medium is touched only
//! through the two function pointers in `ra8_devcfg_store`, which is what
//! keeps the resolver and the commit path host-testable without MMIO. The
//! production extra-MRAM binding stays in its own translation unit.
//!
//! Guard order is part of the contract: the null-argument vectors in
//! `tests/misc/tests/ra8_devcfg.zig` tell `null_ptr` from `not_initialized`
//! by which check fires first, so the checks below run in exactly the order
//! the C wrote them.

const builtin = @import("builtin");
const std = @import("std");
const build_config = @import("build_config");
const implementation = @import("internal/root.zig");
const hal_abi = @import("ra8_hal").abi;

/// Decoded per-unit payload.
pub const constants = implementation;
pub const Body = implementation.Body;
/// Decoded record: body plus header discriminators.
pub const Record = implementation.Record;
/// Factory authorization token.
pub const FactoryToken = implementation.FactoryToken;

/// Per-record status flags.
pub const flag_provisioned = implementation.flag_provisioned;
pub const flag_vcom_valid = implementation.flag_vcom_valid;
pub const flag_touch_valid = implementation.flag_touch_valid;

/// Subset of `ra8_err` this library returns.
pub const CfgError = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    invalid_state = 0x104,
    not_initialized = 0x10F,
    access_denied = 0x112,
    validation_failed = 0x501,
    null_ptr = 0x504,
};

/// Raw `ra8_err` as it crosses the ABI, so a store seam may hand back any
/// code in the repo's error space and have it propagate unchanged.
pub const RawErr = u16;

/// Backing-store read seam.
pub const ReadFn = *const fn (offset: u32, dst: [*]u8, len: u32) RawErr;
/// Backing-store write seam.
pub const WriteFn = *const fn (offset: u32, src: [*]const u8, len: u32) RawErr;

/// Dependency-injection vtable for the record backing store
///.
pub const Store = extern struct {
    read: ?ReadFn = null,
    write: ?WriteFn = null,
};

const fw_core = @import("fw_core");

const tag = "DEVCFG";

comptime {
    if (@sizeOf(CfgError) != 2) @compileError("CfgError width");
    if (@backingInt(CfgError.ok) != 0) @compileError("ok value");
    if (@backingInt(CfgError.invalid_arg) != 0x103) @compileError("invalid_arg");
    if (@backingInt(CfgError.invalid_state) != 0x104) @compileError("invalid_state");
    if (@backingInt(CfgError.not_initialized) != 0x10F) @compileError("not_initialized");
    if (@backingInt(CfgError.access_denied) != 0x112) @compileError("access_denied");
    if (@backingInt(CfgError.validation_failed) != 0x501) @compileError("validation");
    if (@backingInt(CfgError.null_ptr) != 0x504) @compileError("null_ptr");

    // Pointer-width aware, so the same asserts hold for the 64-bit host build
    // and the 32-bit Arm cross build.
    const word = @sizeOf(usize);
    if (@offsetOf(Store, "write") != word) @compileError("store write offset");
    if (@sizeOf(Store) != word * 2) @compileError("store size");
}

/// Module cache state established by `ra8_devcfg_load`.
const State = enum(u8) {
    unloaded = 0,
    loaded = 1,
    unprovisioned = 2,
};

var s_state: State = .unloaded;
var s_record: Record = .{};
var s_challenge_nonce: [implementation.token_nonce_len]u8 = @splat(0);
var s_challenge_active: bool = false;
/// Hardware TRNG / CSPRNG callback matching `ra8_rsip_trng_read`.
pub const EntropyFn = *const fn (out: [*]u8, len: u32) RawErr;

var s_test_pubkey: ?[implementation.token_pubkey_len]u8 = null;
var s_entropy_fn: ?EntropyFn = null;
var s_test_entropy_seed: ?u64 = null;

/// Install a custom CSPRNG/TRNG provider for provisioning challenge nonces.
/// Pass `null` to use `ra8_rsip_trng_read` on target (or OS CSPRNG on host).
pub fn setEntropyFn(cb: ?EntropyFn) void {
    @atomicStore(?EntropyFn, &s_entropy_fn, cb, .release);
}

/// Explicit host-unit-test-only deterministic seed hook (no-op on freestanding
/// or non-test builds). Pass `null` to restore OS CSPRNG.
pub fn setTestEntropySeed(seed: ?u64) void {
    if (comptime builtin.is_test and builtin.target.os.tag != .freestanding) {
        s_test_entropy_seed = seed;
    }
}

fn fillChallengeEntropy(out: *[implementation.token_nonce_len]u8) bool {
    if (@atomicLoad(?EntropyFn, &s_entropy_fn, .acquire)) |cb| {
        if (cb(out, implementation.token_nonce_len) == raw(.ok)) {
            return true;
        }
        std.crypto.secureZero(u8, out);
        return false;
    }
    if (comptime builtin.target.os.tag == .freestanding) {
        if (hal_abi.ra8_rsip_trng_read(out, implementation.token_nonce_len) == raw(.ok)) {
            return true;
        }
        std.crypto.secureZero(u8, out);
        return false;
    }
    if (comptime builtin.is_test) {
        if (s_test_entropy_seed) |seed| {
            var msg: [24]u8 = undefined;
            @memcpy(msg[0..16], "ra8_devcfg_test!");
            std.mem.writeInt(u64, msg[16..24], seed, .little);
            var digest: [32]u8 = undefined;
            std.crypto.hash.sha2.Sha256.hash(&msg, &digest, .{});
            @memcpy(out, digest[0..implementation.token_nonce_len]);
            s_test_entropy_seed = seed +% 1;
            return true;
        }
    }
    var threaded: std.Io.Threaded = .init_single_threaded;
    threaded.io().random(out);
    return true;
}

fn raw(err: CfgError) RawErr {
    return @backingInt(err);
}

/// Read one copy through the store and validate it. A read fault or blank
/// window is "copy absent", so the resolver falls through rather than failing
/// the whole load; it never fabricates a record.
fn probe(read: ReadFn, offset: u32, out: *Record) bool {
    var buf: [implementation.record_len]u8 = @splat(0);
    if (read(offset, &buf, implementation.record_len) != raw(.ok)) {
        return false;
    }
    if (!implementation.copyValid(&buf)) {
        return false;
    }
    implementation.deserialize(&buf, out);
    return true;
}

/// Load and resolve the device configuration record from both copies.
pub fn ra8_devcfg_load(store: ?*const Store) RawErr {
    const s = store orelse {
        fw_core.logError(tag, "load: store null");
        return raw(.null_ptr);
    };
    const read = s.read orelse {
        fw_core.logError(tag, "load: store->read null");
        return raw(.null_ptr);
    };

    var rec0: Record = .{};
    var rec1: Record = .{};
    const valid0 = probe(read, implementation.copy0_off, &rec0);
    const valid1 = probe(read, implementation.copy1_off, &rec1);

    if (valid0 and valid1) {
        // Both survive -- the higher sequence is the newer record; a tie takes 0.
        s_record = if (implementation.seqNewerOrEq(rec0.seq, rec1.seq)) rec0 else rec1;
    } else if (valid0) {
        s_record = rec0;
    } else if (valid1) {
        s_record = rec1;
    } else {
        s_state = .unprovisioned;
        fw_core.logWarn(tag, "no valid device config -- UNPROVISIONED");
        return raw(.validation_failed);
    }
    s_state = .loaded;
    return raw(.ok);
}

/// Fetch the validated panel VCOM magnitude in millivolts. Any error means
/// INV-VCOM-1 forbids driving the panel.
pub fn ra8_devcfg_get_vcom_mv(out_mv: ?*u16) RawErr {
    const out = out_mv orelse {
        fw_core.logError(tag, "get_vcom: out_mv null");
        return raw(.null_ptr);
    };
    if (s_state != .loaded) {
        return raw(.not_initialized);
    }
    if ((s_record.flags & implementation.flag_vcom_valid) == 0) {
        fw_core.logError(tag, "VCOM not marked valid -- refuse the panel");
        return raw(.validation_failed);
    }
    const mv = s_record.body.panel_vcom_mv;
    if (!implementation.vcomInRange(mv)) {
        fw_core.logError(tag, "VCOM out of plausible range -- refuse the panel");
        return raw(.validation_failed);
    }
    out.* = mv;
    return raw(.ok);
}

/// Expose the decoded body of the loaded record. The pointer aliases the
/// module cache and stays valid until the next load or reset.
pub fn ra8_devcfg_get_body(out_body: ?*?*const Body) RawErr {
    const out = out_body orelse {
        fw_core.logError(tag, "get_body: out_body null");
        return raw(.null_ptr);
    };
    if (s_state != .loaded) {
        return raw(.not_initialized);
    }
    out.* = &s_record.body;
    return raw(.ok);
}

/// Report whether neither record copy is valid: the provisioning gate. True
/// before any load has run, too.
pub fn ra8_devcfg_is_blank() bool {
    return s_state != .loaded;
}

/// Commit a new record to the stale copy slot with header-last ordering, so a
/// power cut before the header lands leaves that slot header-invalid and the
/// other copy the sole survivor.
pub fn ra8_devcfg_commit(store: ?*const Store, rec: ?*const Record) RawErr {
    const s = store orelse {
        fw_core.logError(tag, "commit: store null");
        return raw(.null_ptr);
    };
    const read = s.read orelse {
        fw_core.logError(tag, "commit: store->read null");
        return raw(.null_ptr);
    };
    const write = s.write orelse {
        fw_core.logError(tag, "commit: store->write null");
        return raw(.null_ptr);
    };
    const record = rec orelse {
        fw_core.logError(tag, "commit: rec null");
        return raw(.null_ptr);
    };

    if (s_state == .loaded and (s_record.flags & implementation.flag_provisioned) != 0) {
        fw_core.logError(tag, "commit: unit already provisioned -- re-entry refused");
        return raw(.access_denied);
    }

    var cur0: Record = .{};
    var cur1: Record = .{};
    const valid0 = probe(read, implementation.copy0_off, &cur0);
    const valid1 = probe(read, implementation.copy1_off, &cur1);
    if ((valid0 and (cur0.flags & implementation.flag_provisioned) != 0) or
        (valid1 and (cur1.flags & implementation.flag_provisioned) != 0))
    {
        fw_core.logError(tag, "commit: store holds provisioned record -- refused");
        return raw(.access_denied);
    }
    const seq0: u32 = if (valid0) cur0.seq else 0;
    const seq1: u32 = if (valid1) cur1.seq else 0;
    const new_seq = implementation.nextSeq(valid0, seq0, valid1, seq1);
    const target = implementation.targetOffset(valid0, seq0, valid1, seq1);

    var buf: [implementation.record_len]u8 = @splat(0);
    implementation.serialize(record, new_seq, &buf);

    const body_err = write(
        target + implementation.hdr_bytes,
        buf[implementation.hdr_bytes..].ptr,
        implementation.body_bytes,
    );
    if (body_err != raw(.ok)) {
        fw_core.logError(tag, "commit: body write failed");
        fw_core.logErrorVal(tag, "Error", body_err);
        return body_err;
    }
    const hdr_err = write(target, &buf, implementation.hdr_bytes);
    if (hdr_err != raw(.ok)) {
        fw_core.logError(tag, "commit: header write failed");
        fw_core.logErrorVal(tag, "Error", hdr_err);
        return hdr_err;
    }
    return raw(.ok);
}

/// Drop the cached record so a later load re-resolves from scratch. Touches no
/// backing store.
pub fn ra8_devcfg_reset() void {
    s_state = .unloaded;
    s_record = .{};
    s_challenge_active = false;
    std.crypto.secureZero(u8, &s_challenge_nonce);
    s_test_pubkey = null;
}

/// Request an anti-replay challenge nonce for virgin factory provisioning.
/// Permanently refuses if the unit is already provisioned (gate closed).
pub fn ra8_devcfg_get_provision_challenge(out_nonce: ?[*]u8) RawErr {
    const out = out_nonce orelse {
        fw_core.logError(tag, "get_challenge: out_nonce null");
        return raw(.null_ptr);
    };
    if (s_state == .loaded and (s_record.flags & implementation.flag_provisioned) != 0) {
        fw_core.logError(tag, "get_challenge: unit already provisioned -- permanently refused");
        return raw(.access_denied);
    }
    if (!s_challenge_active) {
        var nonce: [implementation.token_nonce_len]u8 = @splat(0);
        defer std.crypto.secureZero(u8, &nonce);
        if (!fillChallengeEntropy(&nonce)) {
            fw_core.logError(tag, "get_challenge: entropy unavailable -- fail closed");
            return raw(.not_initialized);
        }
        @memcpy(&s_challenge_nonce, &nonce);
        s_challenge_active = true;
    }
    @memcpy(out[0..implementation.token_nonce_len], &s_challenge_nonce);
    return raw(.ok);
}

/// Execute factory provisioning on a virgin unit using an authenticated token.
/// Permanently refuses re-entry if the unit is already provisioned.
pub fn ra8_devcfg_provision(
    store: ?*const Store,
    rec: ?*const Record,
    token: ?*const implementation.FactoryToken,
) RawErr {
    const s = store orelse {
        fw_core.logError(tag, "provision: store null");
        return raw(.null_ptr);
    };
    const read = s.read orelse {
        fw_core.logError(tag, "provision: store->read null");
        return raw(.null_ptr);
    };
    const write = s.write orelse {
        fw_core.logError(tag, "provision: store->write null");
        return raw(.null_ptr);
    };
    const record = rec orelse {
        fw_core.logError(tag, "provision: rec null");
        return raw(.null_ptr);
    };
    const tok = token orelse {
        fw_core.logError(tag, "provision: token null");
        return raw(.null_ptr);
    };

    // Gate 1: Permanently refuse re-entry if already provisioned in memory cache.
    if (s_state == .loaded and (s_record.flags & implementation.flag_provisioned) != 0) {
        fw_core.logError(tag, "provision: permanently locked -- unit already provisioned");
        return raw(.access_denied);
    }

    // Check existing store copies: if either copy is valid and marked provisioned, refuse!
    var cur0: Record = .{};
    var cur1: Record = .{};
    const valid0 = probe(read, implementation.copy0_off, &cur0);
    const valid1 = probe(read, implementation.copy1_off, &cur1);
    if ((valid0 and (cur0.flags & implementation.flag_provisioned) != 0) or
        (valid1 and (cur1.flags & implementation.flag_provisioned) != 0))
    {
        fw_core.logError(tag, "provision: store holds provisioned record -- permanently refused");
        return raw(.access_denied);
    }

    // Gate 2: Challenge must be active
    if (!s_challenge_active) {
        fw_core.logError(tag, "provision: no active challenge -- request challenge first");
        return raw(.access_denied);
    }

    // Copy caller-owned inputs once to close TOCTOU window between verify and write.
    const local_rec = record.*;
    var local_tok = tok.*;
    defer std.crypto.secureZero(u8, std.mem.asBytes(&local_tok));

    // Never silently trust the RFC 8032 test vector pubkey on freestanding silicon.
    const pubkey = s_test_pubkey orelse blk: {
        if (comptime builtin.target.os.tag == .freestanding) {
            s_challenge_active = false;
            std.crypto.secureZero(u8, &s_challenge_nonce);
            fw_core.logError(tag, "provision: no production factory pubkey configured");
            return raw(.access_denied);
        }
        break :blk implementation.default_factory_pubkey;
    };

    // Gate 3: Cryptographic & parameter token verification
    const verified = implementation.verifyToken(&local_tok, &local_rec, &s_challenge_nonce, &pubkey);

    // Active challenge nonce is consumed on every attempt (anti-replay)
    s_challenge_active = false;
    std.crypto.secureZero(u8, &s_challenge_nonce);

    if (!verified) {
        fw_core.logError(tag, "provision: token verification failed (forged, tampered, or replayed)");
        return raw(.validation_failed);
    }

    // Mark record as provisioned
    var rec_to_commit = local_rec;
    rec_to_commit.flags |= implementation.flag_provisioned;

    const seq0: u32 = if (valid0) cur0.seq else 0;
    const seq1: u32 = if (valid1) cur1.seq else 0;
    const new_seq = implementation.nextSeq(valid0, seq0, valid1, seq1);
    const target = implementation.targetOffset(valid0, seq0, valid1, seq1);

    var buf: [implementation.record_len]u8 = @splat(0);
    implementation.serialize(&rec_to_commit, new_seq, &buf);

    // 1. Write signature headroom (64 bytes) to target + record_len
    const sig_err = write(
        target + implementation.record_len,
        &local_tok.signature,
        implementation.sig_headroom,
    );
    if (sig_err != raw(.ok)) {
        fw_core.logError(tag, "provision: signature write failed");
        fw_core.logErrorVal(tag, "Error", sig_err);
        return sig_err;
    }

    // 2. Write body bytes (96 bytes) to target + hdr_bytes
    const body_err = write(
        target + implementation.hdr_bytes,
        buf[implementation.hdr_bytes..].ptr,
        implementation.body_bytes,
    );
    if (body_err != raw(.ok)) {
        fw_core.logError(tag, "provision: body write failed");
        fw_core.logErrorVal(tag, "Error", body_err);
        return body_err;
    }

    // 3. Write header page (32 bytes) LAST to target
    const hdr_err = write(target, &buf, implementation.hdr_bytes);
    if (hdr_err != raw(.ok)) {
        fw_core.logError(tag, "provision: header write failed");
        fw_core.logErrorVal(tag, "Error", hdr_err);
        return hdr_err;
    }

    // Adopt provisioned record into module cache
    s_record = rec_to_commit;
    s_record.seq = new_seq;
    s_record.schema_version = implementation.schema_ver;
    s_state = .loaded;

    fw_core.logWarn(tag, "factory provisioning SUCCESS");
    return raw(.ok);
}

/// Helper for factory fixtures and tests to build and sign a factory token.
pub fn ra8_devcfg_build_token(
    rec: ?*const Record,
    nonce: ?[*]const u8,
    secret_key: ?[*]const u8,
    out_token: ?*implementation.FactoryToken,
) RawErr {
    const record = rec orelse return raw(.null_ptr);
    const non = nonce orelse return raw(.null_ptr);
    const key = secret_key orelse return raw(.null_ptr);
    const tok = out_token orelse return raw(.null_ptr);

    const ok = implementation.signToken(
        record,
        non[0..implementation.token_nonce_len],
        key[0..64],
        tok,
    );
    if (!ok) return raw(.invalid_arg);
    return raw(.ok);
}

/// Test-only hook to override the factory verification public key.
pub fn ra8_devcfg_set_token_pubkey_for_test(pubkey_32: ?[*]const u8) void {
    if (pubkey_32) |p| {
        var k: [implementation.token_pubkey_len]u8 = undefined;
        @memcpy(&k, p[0..implementation.token_pubkey_len]);
        s_test_pubkey = k;
    } else {
        s_test_pubkey = null;
    }
}

/// Test-only hook to inject a deterministic challenge nonce.
pub fn ra8_devcfg_set_challenge_for_test(nonce: ?[*]const u8) void {
    if (nonce) |n| {
        @memcpy(&s_challenge_nonce, n[0..implementation.token_nonce_len]);
        s_challenge_active = true;
    } else {
        s_challenge_active = false;
        std.crypto.secureZero(u8, &s_challenge_nonce);
    }
}

pub const ra8_devcfg_default_store = @import("store_extra_mram.zig").ra8_devcfg_default_store;

comptime {
    // The production extra-MRAM binding keeps its own file, as its own
    // translation unit did. Reference it here so the archive still exports
    // `ra8_devcfg_default_store` alongside the membrane above.
    _ = @import("store_extra_mram.zig");
}

test {
    _ = abi_tests;
}

const abi_tests = struct {
    const abi = @import("devcfg.zig");

    const region: u32 = 448; // copy1_off (0x100) + slot (192)
    const blank_byte: u8 = 0xFF;
    const copy0_off: u32 = 0x40;
    const slot_bytes: u32 = 192;
    const off_magic: u32 = 0;
    const off_schema: u32 = 4;
    const off_reclen: u32 = 6;
    const off_serial: u32 = 32;

    const ok: abi.RawErr = 0;
    const err_not_initialized: abi.RawErr = 0x10F;
    const err_hw: abi.RawErr = 0x204;
    const err_out_of_range: abi.RawErr = 0x208;
    const err_validation_failed: abi.RawErr = 0x501;
    const err_null_ptr: abi.RawErr = 0x504;

    var mem: [region]u8 = @splat(blank_byte);
    var write_budget: i32 = -1;

    fn mockRead(offset: u32, dst: [*]u8, len: u32) abi.RawErr {
        if (offset + len > region) return err_out_of_range;
        @memcpy(dst[0..len], mem[offset..][0..len]);
        return ok;
    }

    fn mockWrite(offset: u32, src: [*]const u8, len: u32) abi.RawErr {
        if (offset + len > region) return err_out_of_range;
        if (write_budget == 0) return err_hw;
        if (write_budget > 0) write_budget -= 1;
        @memcpy(mem[offset..][0..len], src[0..len]);
        return ok;
    }

    fn failingRead(offset: u32, dst: [*]u8, len: u32) abi.RawErr {
        _ = offset;
        _ = dst;
        _ = len;
        return err_hw;
    }

    const mock: abi.Store = .{ .read = mockRead, .write = mockWrite };

    fn blankMock() void {
        @memset(&mem, blank_byte);
        write_budget = -1;
        abi.ra8_devcfg_reset();
    }

    fn makeRecord(vcom: u16, flags: u32) abi.Record {
        var rec: abi.Record = .{};
        @memcpy(rec.body.serial[0..7], "SN-0001");
        @memcpy(rec.body.panel_serial[0..8], "PANEL-01");
        @memcpy(rec.body.panel_lut_id[0..4], "M641");
        for (&rec.body.touch_cal, 0..) |*byte, i| byte.* = @intCast(i);
        rec.body.mfg_date = 20260723;
        rec.body.device_key_id = 0xDEADBEEF;
        rec.body.hw_rev = 2;
        rec.body.fixture_id = 7;
        rec.body.panel_vcom_mv = vcom;
        rec.flags = flags;
        return rec;
    }

    fn pokeCopy0(field_off: u32, value: u8) void {
        mem[copy0_off + field_off] = value;
    }

    test "commit then load reproduces every body field" {
        blankMock();
        const rec = makeRecord(1530, abi.flag_provisioned | abi.flag_vcom_valid);
        try std.testing.expectEqual(ok, abi.ra8_devcfg_commit(&mock, &rec));
        try std.testing.expectEqual(ok, abi.ra8_devcfg_load(&mock));

        var body: ?*const abi.Body = null;
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_body(&body));
        const b = body.?;
        try std.testing.expectEqualSlices(u8, &rec.body.serial, &b.serial);
        try std.testing.expectEqualSlices(u8, &rec.body.panel_serial, &b.panel_serial);
        try std.testing.expectEqualSlices(u8, &rec.body.panel_lut_id, &b.panel_lut_id);
        try std.testing.expectEqualSlices(u8, &rec.body.touch_cal, &b.touch_cal);
        try std.testing.expectEqual(@as(u32, 20260723), b.mfg_date);
        try std.testing.expectEqual(@as(u32, 0xDEADBEEF), b.device_key_id);
        try std.testing.expectEqual(@as(u16, 2), b.hw_rev);
        try std.testing.expectEqual(@as(u16, 7), b.fixture_id);
        try std.testing.expectEqual(@as(u16, 1530), b.panel_vcom_mv);
        try std.testing.expect(!abi.ra8_devcfg_is_blank());
    }

    test "a blank window resolves to UNPROVISIONED" {
        blankMock();
        try std.testing.expectEqual(err_validation_failed, abi.ra8_devcfg_load(&mock));
        try std.testing.expect(abi.ra8_devcfg_is_blank());
    }

    test "a corrupt magic word rejects the copy" {
        blankMock();
        const rec = makeRecord(1530, abi.flag_vcom_valid);
        try std.testing.expectEqual(ok, abi.ra8_devcfg_commit(&mock, &rec));
        abi.ra8_devcfg_reset();
        pokeCopy0(off_magic, mem[copy0_off] ^ 0x01);
        try std.testing.expectEqual(err_validation_failed, abi.ra8_devcfg_load(&mock));
    }

    test "a future schema rejects the copy" {
        blankMock();
        const rec = makeRecord(1530, abi.flag_vcom_valid);
        _ = abi.ra8_devcfg_commit(&mock, &rec);
        pokeCopy0(off_schema, 99);
        try std.testing.expectEqual(err_validation_failed, abi.ra8_devcfg_load(&mock));
    }

    test "a wrong record_len rejects the copy" {
        blankMock();
        const rec = makeRecord(1530, abi.flag_vcom_valid);
        _ = abi.ra8_devcfg_commit(&mock, &rec);
        pokeCopy0(off_reclen, mem[copy0_off + off_reclen] ^ 0x01);
        try std.testing.expectEqual(err_validation_failed, abi.ra8_devcfg_load(&mock));
    }

    test "a single-bit body corruption fails the CRC gate" {
        blankMock();
        const rec = makeRecord(1530, abi.flag_vcom_valid);
        _ = abi.ra8_devcfg_commit(&mock, &rec);
        pokeCopy0(off_serial, mem[copy0_off + off_serial] ^ 0x01);
        try std.testing.expectEqual(err_validation_failed, abi.ra8_devcfg_load(&mock));
        try std.testing.expect(abi.ra8_devcfg_is_blank());
    }

    test "both copies valid: the higher sequence wins, in both directions" {
        blankMock();
        const r0 = makeRecord(1530, abi.flag_vcom_valid);
        const r1 = makeRecord(1670, abi.flag_vcom_valid);
        var mv: u16 = 0;

        try std.testing.expectEqual(ok, abi.ra8_devcfg_commit(&mock, &r0)); // copy0, seq1
        try std.testing.expectEqual(ok, abi.ra8_devcfg_commit(&mock, &r1)); // copy1, seq2
        try std.testing.expectEqual(ok, abi.ra8_devcfg_load(&mock));
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_vcom_mv(&mv));
        try std.testing.expectEqual(@as(u16, 1670), mv);

        // The third commit overwrites the older slot, so copy 0 becomes newest.
        try std.testing.expectEqual(ok, abi.ra8_devcfg_commit(&mock, &r0)); // copy0, seq3
        try std.testing.expectEqual(ok, abi.ra8_devcfg_load(&mock));
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_vcom_mv(&mv));
        try std.testing.expectEqual(@as(u16, 1530), mv);
    }

    test "only copy 1 valid: copy 1 is used" {
        blankMock();
        const r0 = makeRecord(1530, abi.flag_vcom_valid);
        const r1 = makeRecord(1670, abi.flag_vcom_valid);
        _ = abi.ra8_devcfg_commit(&mock, &r0);
        _ = abi.ra8_devcfg_commit(&mock, &r1);
        @memset(mem[copy0_off..][0..slot_bytes], blank_byte);
        var mv: u16 = 0;
        try std.testing.expectEqual(ok, abi.ra8_devcfg_load(&mock));
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_vcom_mv(&mv));
        try std.testing.expectEqual(@as(u16, 1670), mv);
    }

    test "only copy 0 valid: copy 0 is used" {
        blankMock();
        const r0 = makeRecord(1530, abi.flag_vcom_valid);
        _ = abi.ra8_devcfg_commit(&mock, &r0);
        var mv: u16 = 0;
        try std.testing.expectEqual(ok, abi.ra8_devcfg_load(&mock));
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_vcom_mv(&mv));
        try std.testing.expectEqual(@as(u16, 1530), mv);
    }

    test "a torn header write leaves the previous copy the sole survivor" {
        blankMock();
        const good = makeRecord(1530, abi.flag_vcom_valid);
        const next = makeRecord(1670, abi.flag_vcom_valid);
        try std.testing.expectEqual(ok, abi.ra8_devcfg_commit(&mock, &good));

        write_budget = 1; // allow the body write, fail the header write
        try std.testing.expectEqual(err_hw, abi.ra8_devcfg_commit(&mock, &next));

        write_budget = -1;
        var mv: u16 = 0;
        try std.testing.expectEqual(ok, abi.ra8_devcfg_load(&mock));
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_vcom_mv(&mv));
        try std.testing.expectEqual(@as(u16, 1530), mv);
    }

    test "a body write fault propagates and leaves nothing loadable" {
        blankMock();
        const rec = makeRecord(1530, abi.flag_vcom_valid);
        write_budget = 0;
        try std.testing.expectEqual(err_hw, abi.ra8_devcfg_commit(&mock, &rec));
        write_budget = -1;
        try std.testing.expectEqual(err_validation_failed, abi.ra8_devcfg_load(&mock));
    }

    test "a read fault marks both copies absent rather than failing hard" {
        blankMock();
        const faulty: abi.Store = .{ .read = failingRead, .write = mockWrite };
        try std.testing.expectEqual(err_validation_failed, abi.ra8_devcfg_load(&faulty));
        try std.testing.expect(abi.ra8_devcfg_is_blank());
    }

    test "get_vcom_mv refuses before a load" {
        abi.ra8_devcfg_reset();
        var mv: u16 = 0;
        try std.testing.expectEqual(err_not_initialized, abi.ra8_devcfg_get_vcom_mv(&mv));
    }

    test "get_vcom_mv refuses when the valid flag is clear" {
        blankMock();
        const rec = makeRecord(1530, abi.flag_provisioned);
        _ = abi.ra8_devcfg_commit(&mock, &rec);
        try std.testing.expectEqual(ok, abi.ra8_devcfg_load(&mock));
        var mv: u16 = 0;
        try std.testing.expectEqual(err_validation_failed, abi.ra8_devcfg_get_vcom_mv(&mv));
    }

    test "get_vcom_mv refuses values outside the plausible window" {
        for ([_]u16{ 100, 5000, 0, 0xFFFF }) |bad| {
            blankMock();
            const rec = makeRecord(bad, abi.flag_vcom_valid);
            _ = abi.ra8_devcfg_commit(&mock, &rec);
            _ = abi.ra8_devcfg_load(&mock);
            var mv: u16 = 0;
            try std.testing.expectEqual(err_validation_failed, abi.ra8_devcfg_get_vcom_mv(&mv));
            try std.testing.expectEqual(@as(u16, 0), mv); // untouched on error
        }
    }

    test "get_vcom_mv accepts both window edges" {
        for ([_]u16{ 500, 4000 }) |edge| {
            blankMock();
            const rec = makeRecord(edge, abi.flag_vcom_valid);
            _ = abi.ra8_devcfg_commit(&mock, &rec);
            _ = abi.ra8_devcfg_load(&mock);
            var mv: u16 = 0;
            try std.testing.expectEqual(ok, abi.ra8_devcfg_get_vcom_mv(&mv));
            try std.testing.expectEqual(edge, mv);
        }
    }

    test "every public entry rejects a null argument" {
        const no_read: abi.Store = .{ .read = null, .write = mockWrite };
        const no_write: abi.Store = .{ .read = mockRead, .write = null };
        const rec = makeRecord(1530, abi.flag_vcom_valid);

        try std.testing.expectEqual(err_null_ptr, abi.ra8_devcfg_load(null));
        try std.testing.expectEqual(err_null_ptr, abi.ra8_devcfg_load(&no_read));
        try std.testing.expectEqual(err_null_ptr, abi.ra8_devcfg_get_vcom_mv(null));
        try std.testing.expectEqual(err_null_ptr, abi.ra8_devcfg_get_body(null));
        try std.testing.expectEqual(err_null_ptr, abi.ra8_devcfg_commit(null, &rec));
        try std.testing.expectEqual(err_null_ptr, abi.ra8_devcfg_commit(&no_read, &rec));
        try std.testing.expectEqual(err_null_ptr, abi.ra8_devcfg_commit(&no_write, &rec));
        try std.testing.expectEqual(err_null_ptr, abi.ra8_devcfg_commit(&mock, null));
    }

    test "the null guard runs ahead of the not-initialized guard" {
        abi.ra8_devcfg_reset();
        try std.testing.expectEqual(err_null_ptr, abi.ra8_devcfg_get_body(null));
        var body: ?*const abi.Body = null;
        try std.testing.expectEqual(err_not_initialized, abi.ra8_devcfg_get_body(&body));
        try std.testing.expect(body == null);
    }

    test "reset returns the module to the never-loaded state" {
        blankMock();
        const rec = makeRecord(1530, abi.flag_vcom_valid);
        _ = abi.ra8_devcfg_commit(&mock, &rec);
        try std.testing.expectEqual(ok, abi.ra8_devcfg_load(&mock));
        try std.testing.expect(!abi.ra8_devcfg_is_blank());

        abi.ra8_devcfg_reset();
        try std.testing.expect(abi.ra8_devcfg_is_blank());
        var mv: u16 = 0;
        try std.testing.expectEqual(err_not_initialized, abi.ra8_devcfg_get_vcom_mv(&mv));
        var body: ?*const abi.Body = null;
        try std.testing.expectEqual(err_not_initialized, abi.ra8_devcfg_get_body(&body));
    }

    test "the cached body follows the newest committed record" {
        blankMock();
        const r0 = makeRecord(1530, abi.flag_vcom_valid);
        var r1 = makeRecord(1670, abi.flag_vcom_valid);
        r1.body.hw_rev = 9;
        _ = abi.ra8_devcfg_commit(&mock, &r0);
        _ = abi.ra8_devcfg_commit(&mock, &r1);
        _ = abi.ra8_devcfg_load(&mock);

        var body: ?*const abi.Body = null;
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_body(&body));
        try std.testing.expectEqual(@as(u16, 9), body.?.hw_rev);
        try std.testing.expectEqual(@as(u16, 1670), body.?.panel_vcom_mv);
    }

    test "commit writes the body before the header" {
        blankMock();
        const rec = makeRecord(1530, abi.flag_vcom_valid);
        write_budget = 1; // only the first write lands
        _ = abi.ra8_devcfg_commit(&mock, &rec);
        // The body span carries the record; the header page is still blank.
        try std.testing.expectEqual(blank_byte, mem[copy0_off + off_magic]);
        try std.testing.expect(mem[copy0_off + off_serial] != blank_byte);
    }

    test "challenge entropy wires EntropyFn, fails closed on error, and isolates host test seed" {
        const MockEntropy = struct {
            fn okFill(out: [*]u8, len: u32) abi.RawErr {
                for (0..len) |i| out[i] = @truncate(0x90 + i);
                return ok;
            }
            fn failFill(out: [*]u8, len: u32) abi.RawErr {
                for (0..len) |i| out[i] = 0xEE;
                return 0x107;
            }
        };

        blankMock();
        defer {
            abi.setEntropyFn(null);
            abi.setTestEntropySeed(null);
            abi.ra8_devcfg_reset();
        }

        // Failing entropy source must fail closed with not_initialized.
        abi.setEntropyFn(MockEntropy.failFill);
        var nonce: [16]u8 = @splat(0x55);
        try std.testing.expectEqual(err_not_initialized, abi.ra8_devcfg_get_provision_challenge(&nonce));

        // Working entropy callback supplies challenge nonce.
        abi.setEntropyFn(MockEntropy.okFill);
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_provision_challenge(&nonce));
        try std.testing.expectEqual(@as(u8, 0x90), nonce[0]);
        try std.testing.expectEqual(@as(u8, 0x9F), nonce[15]);

        // Host-only deterministic seed produces repeatable nonces across resets.
        abi.setEntropyFn(null);
        abi.ra8_devcfg_reset();
        abi.setTestEntropySeed(0x1234_5678);
        var d1: [16]u8 = undefined;
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_provision_challenge(&d1));
        abi.ra8_devcfg_reset();
        abi.setTestEntropySeed(0x1234_5678);
        var d2: [16]u8 = undefined;
        try std.testing.expectEqual(ok, abi.ra8_devcfg_get_provision_challenge(&d2));
        try std.testing.expectEqualSlices(u8, &d1, &d2);
    }
};
