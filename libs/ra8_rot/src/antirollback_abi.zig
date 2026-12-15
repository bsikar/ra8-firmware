//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C membrane for anti-rollback: the four symbols
//! `libs/ra8_dfu/inc/ra8_dfu_antirollback.h` declares, and the hardware
//! `ARC_SEC`-backed default store behind them.
//!
//! The pure policy and increment sequencing live in `internal/antirollback.zig`.
//! On freestanding targets the default store reads and monotonically increments
//! the dedicated 64-bit hardware Secure Anti-Rollback Counter (`ARC_SEC` at
//! `0x02F2_7E00`, values `0..64`, HUM Ch 7.2.22 p 296 and Ch 59.7.4) through
//! `ra8_flash_arc_read` / `ra8_flash_arc_increment`. On host targets an in-RAM
//! 64-step monotonic shadow exercises the exact same sequencing contract.

const builtin = @import("builtin");
const ar = @import("antirollback");

/// Off-target host builds use an in-RAM 64-step `ARC_SEC` shadow; freestanding
/// RA8 target builds invoke the real `ra8_flash_arc_*` HAL entry points.
const off_target = builtin.target.os.tag != .freestanding;

const tag: [*:0]const u8 = "ROLLBACK";

const ra8_log_emit_error = @import("ra8_core").log.emitError;
const hal_abi = @import("ra8_hal").abi;
const ra8_flash_arc_read = hal_abi.ra8_flash_arc_read;
const ra8_flash_arc_increment = hal_abi.ra8_flash_arc_increment;

/// Mirrors `ra8_rot_antirollback_store_t`: two function pointers, either of
/// which a caller may leave null, which is why the membrane checks both.
pub const Store = extern struct {
    read: ?*const fn (out_min_version: ?*u32) callconv(.c) u16,
    commit: ?*const fn (new_version: u32) callconv(.c) u16,
};

// ---------------------------------------------------------------- durable --

/// Host-test RAM shadow of the 64-bit hardware `ARC_SEC` counter (`0..64`).
var host_arc_sec: u32 = 0;

/// Off-target backend modeling the monotonic `ARC_SEC` hardware counter.
const HostArcBackend = struct {
    pub fn readArc(_: @This(), counter: u8, out_count: *u32) u16 {
        if (counter != ar.ArcSec.id) return ar.Err.invalid_arg;
        out_count.* = host_arc_sec;
        return ar.Err.ok;
    }

    pub fn incrementArc(_: @This(), counter: u8) u16 {
        if (counter != ar.ArcSec.id) return ar.Err.invalid_arg;
        if (host_arc_sec >= ar.ArcSec.max_version) return ar.Err.out_of_range;
        host_arc_sec += 1;
        return ar.Err.ok;
    }
};

/// On-target backend driving the hardware `ARC_SEC` counter (`0x02F2_7E00`)
/// through `libs/ra8_hal` (`ra8_flash_arc_read` / `ra8_flash_arc_increment`).
const HwArcBackend = struct {
    pub fn readArc(_: @This(), counter: u8, out_count: *u32) u16 {
        return ra8_flash_arc_read(counter, out_count);
    }

    pub fn incrementArc(_: @This(), counter: u8) u16 {
        return ra8_flash_arc_increment(counter);
    }
};

const default_backend = if (off_target) HostArcBackend{} else HwArcBackend{};

// ------------------------------------------------------------ default store --

fn defaultRead(out_min_version: ?*u32) callconv(.c) u16 {
    const out = out_min_version orelse {
        ra8_log_emit_error(tag, "anti-rollback: out_min_version is NULL");
        return ar.Err.null_ptr;
    };
    const err = ar.readArcFloor(default_backend, out);
    if (err != ar.Err.ok) {
        ra8_log_emit_error(tag, "anti-rollback: ARC_SEC read failed");
    }
    return err;
}

fn defaultCommit(new_version: u32) callconv(.c) u16 {
    const err = ar.commitArcFloor(default_backend, new_version);
    if (err != ar.Err.ok) {
        ra8_log_emit_error(tag, "anti-rollback: ARC_SEC commit failed");
    }
    return err;
}

const default_store: Store = .{ .read = defaultRead, .commit = defaultCommit };

// -------------------------------------------------------------- the exports --

pub export fn ra8_rot_antirollback_check(image_version: u32, stored_min_version: u32) u16 {
    if (!ar.accepts(image_version, stored_min_version)) {
        ra8_log_emit_error(tag, "anti-rollback: image version below stored minimum");
        return ar.Err.validation_failed;
    }
    return ar.Err.ok;
}

fn verifyWithPolicy(store: ?*const Store, image_version: u32, commit_floor: bool) u16 {
    const s = store orelse {
        ra8_log_emit_error(tag, "anti-rollback: store is NULL");
        return ar.Err.null_ptr;
    };
    const read = s.read orelse {
        ra8_log_emit_error(tag, "anti-rollback: store->read is NULL");
        return ar.Err.null_ptr;
    };
    const commit: *const fn (new_version: u32) callconv(.c) u16 = if (commit_floor)
        s.commit orelse {
            ra8_log_emit_error(tag, "anti-rollback: store->commit is NULL");
            return ar.Err.null_ptr;
        }
    else
        undefined;

    // A read fault is default-deny: without a floor there is nothing to
    // enforce the policy against.
    var stored_min: u32 = 0;
    const read_err = read(&stored_min);
    if (read_err != ar.Err.ok) {
        ra8_log_emit_error(tag, "anti-rollback: stored-version read failed");
        return read_err;
    }

    const policy_err = ra8_rot_antirollback_check(image_version, stored_min);
    if (policy_err != ar.Err.ok) {
        ra8_log_emit_error(tag, "anti-rollback: downgrade rejected");
        return policy_err;
    }

    if (!commit_floor) return ar.Err.ok;

    // Confirmed launch accepted: advance the durable counter. A commit fault is
    // default-deny too, so a floor that could not be written never launches.
    const commit_err = commit(image_version);
    if (commit_err != ar.Err.ok) {
        ra8_log_emit_error(tag, "anti-rollback: counter commit failed");
        return commit_err;
    }
    return ar.Err.ok;
}

pub export fn ra8_rot_antirollback_verify(store: ?*const Store, image_version: u32) u16 {
    return verifyWithPolicy(store, image_version, true);
}

pub export fn ra8_rot_antirollback_verify_no_commit(store: ?*const Store, image_version: u32) u16 {
    return verifyWithPolicy(store, image_version, false);
}

pub export fn ra8_rot_antirollback_default_store() *const Store {
    return &default_store;
}
