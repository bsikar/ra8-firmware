//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure anti-rollback policy and hardware ARC_SEC sequencing logic, with no
//! global state and no direct MMIO in it.
//!
//! The durable monotonic counter is the RA8D2 hardware Secure Anti-Rollback
//! Counter (`ARC_SEC` at `0x02F2_7E00`, 64-bit, values `0..64`, HUM Ch 7.2.22
//! p 296 and Ch 59.7.4). By keeping both the version comparison and the
//! step-by-step increment sequencing parameterized over an injected ARC
//! backend, `tests/antirollback_test.zig` can drive every happy, boundary, and
//! fault path deterministically on the host.

/// `ra8_err_t` codes (`libs/ra8_core/inc/ra8_err.h`).
pub const Err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const out_of_range: u16 = 0x208;
    pub const validation_failed: u16 = 0x501;
    pub const null_ptr: u16 = 0x504;
};

/// Hardware Secure Anti-Rollback Counter (`ARC_SEC`) constants
/// (HUM Ch 7.2.22 "ARC_SEC : Anti-Rollback Counter Secure" p 296,
/// HUM Ch 59.7.4 "MACI Anti-Rollback Counter Commands").
pub const ArcSec = struct {
    /// `k_ra8_flash_arc_sec` (`libs/ra8_hal/inc/ra8_flash_types.h`).
    pub const id: u8 = 0;
    /// Memory-mapped base address of the 64-bit `ARC_SEC` counter words.
    pub const addr: usize = 0x02F2_7E00;
    /// Maximum monotonic version representable in 64-bit `ARC_SEC` (`0..64`).
    pub const max_version: u32 = 64;
};

/// The pure downgrade policy. A strictly older image carries since-patched
/// defects and is denied; newer or equal is not a downgrade. Equal is
/// deliberately accepted so a same-version re-flash still boots.
pub fn accepts(image_version: u32, stored_min_version: u32) bool {
    return image_version >= stored_min_version;
}

/// Whether an accepted version has to be written down. The counter only ever
/// advances, so committing a version at or below the floor is a no-op and
/// costs no hardware increment cycle.
pub fn needsCommit(new_version: u32, stored: u32) bool {
    return new_version > stored;
}

/// Whether `version` fits inside the 64-bit `ARC_SEC` monotonic capacity.
pub fn fitsArcSec(version: u32) bool {
    return version <= ArcSec.max_version;
}

/// Number of hardware `ARC_SEC` increments required to advance monotonically
/// from `current` to `target`.
///
/// Returns `null` if either `current` or `target` exceeds `ArcSec.max_version`,
/// `0` if `target <= current` (monotonic no-op: never decrements), and
/// `target - current` (`1..=64`) otherwise.
pub fn stepsToAdvance(current: u32, target: u32) ?u32 {
    if (!fitsArcSec(current) or !fitsArcSec(target)) return null;
    if (!needsCommit(target, current)) return 0;
    return target - current;
}

/// Read the current monotonic floor from an `ARC_SEC` backend.
///
/// Any backend error or out-of-range hardware count (`> 64`) fails closed
/// without modifying `out_min_version`.
pub fn readArcFloor(backend: anytype, out_min_version: *u32) u16 {
    var count: u32 = 0;
    const err = backend.readArc(ArcSec.id, &count);
    if (err != Err.ok) return err;
    if (!fitsArcSec(count)) return Err.out_of_range;
    out_min_version.* = count;
    return Err.ok;
}

/// Advance the monotonic `ARC_SEC` counter from its current count to
/// `new_version` by issuing one `incrementArc(ArcSec.id)` call per step.
///
/// Fails closed with `Err.out_of_range` if `new_version > 64` or if the
/// counter reports an out-of-range value. Never decrements; committing a
/// version at or below the current count is a no-op (`Err.ok`). Any read or
/// increment fault aborts immediately and propagates the error code.
pub fn commitArcFloor(backend: anytype, new_version: u32) u16 {
    if (!fitsArcSec(new_version)) return Err.out_of_range;

    var current: u32 = 0;
    const read_err = backend.readArc(ArcSec.id, &current);
    if (read_err != Err.ok) return read_err;

    const steps = stepsToAdvance(current, new_version) orelse return Err.out_of_range;
    var step: u32 = 0;
    while (step < steps and step < ArcSec.max_version) : (step += 1) {
        const inc_err = backend.incrementArc(ArcSec.id);
        if (inc_err != Err.ok) return inc_err;
    }
    return Err.ok;
}
