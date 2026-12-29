//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TrustZone CMSE secure-gateway (`SG`) veneer wrapper and Non-Secure address
//! range verification (`TTA`) primitives for `libs/security/ra8_nsc` (RA8FW-1520 /
//! RA8FW-1541).
//!
//! When `nsc_options.trust_zone` is true on a Thumb target:
//! - `exportVeneer` emits the ARMv8.1-M naked CMSE entry sequence (`vstr FPCXTNS`,
//!   `push {r6, r7, lr}` for 16-byte / 8-byte AAPCS stack alignment,
//!   `bl <name>_body`, `pop {r6, r7, lr}`, `vscclrm`, `clrm`, `vldr FPCXTNS`,
//!   `bxns lr`) and exports
//!   both `__acle_se_<name>` and `<name>` at that entry so GNU `ld --cmse-implib`
//!   and `ld.lld --cmse-implib` synthesize the 8-byte `SG; B.W` stub in
//!   `.gnu.sgstubs` and populate `*_cmse_import.o`.
//! - `nsRangeR` / `nsRangeRW` execute `tta` on start/end addresses to reject any
//!   pointer/span that touches Secure memory or crosses SAU/IDAU/MPU boundaries.
//!
//! When `nsc_options.trust_zone` is false (single-world ARM or host tests):
//! - `exportVeneer` exports `<name>` directly with zero overhead.
//! - `nsRangeR` / `nsRangeRW` return `true` (matching `RA8_NSC_CHECK_NS_RANGE_*`).

const builtin = @import("builtin");
const nsc_options = @import("nsc_options");

pub const is_thumb = builtin.cpu.arch == .thumb or builtin.cpu.arch == .thumbeb;
pub const trust_zone: bool = nsc_options.trust_zone;

/// Bit 20 of `cmse_address_info_t.value`: Non-Secure read permitted (`NSR`).
const tt_nonsecure_read_bit: u32 = 1 << 20;

/// Bit 21 of `cmse_address_info_t.value`: Non-Secure read/write permitted (`NSRW`).
const tt_nonsecure_readwrite_bit: u32 = 1 << 21;

pub const ReturnKind = enum {
    u16_err,
    void_ret,
};

/// Pure decision logic for `cmse_check_address_range(p, len, CMSE_NONSECURE | ...)`,
/// split out so host unit tests can exercise every boundary case directly.
fn rangeAccepts(p: u32, len: u32, start_info: u32, last_info: u32, require_rw: bool) bool {
    if (p == 0 or len == 0) return false;
    const last = p +% len -% 1;
    if (last < p) return false;
    if ((last ^ p) >= 0x20 and last_info != start_info) return false;
    const perm_bit = if (require_rw) tt_nonsecure_readwrite_bit else tt_nonsecure_read_bit;
    return (start_info & perm_bit) != 0;
}

fn tta(addr: u32) u32 {
    return asm volatile ("tta %[out], %[in]"
        : [out] "=r" (-> u32),
        : [in] "r" (addr),
    );
}

fn checkNsRange(addr: usize, len: u32, require_rw: bool) bool {
    if (!trust_zone) return true;
    if (!is_thumb) @compileError("TrustZone CMSE range check requires Thumb target");
    const p: u32 = @truncate(addr);
    if (p == 0 or len == 0) return false;
    const last = p +% len -% 1;
    if (last < p) return false;
    const start_info = tta(p);
    const last_info = if ((last ^ p) >= 0x20) tta(last) else start_info;
    return rangeAccepts(p, len, start_info, last_info, require_rw);
}

/// Validate that `[ptr, ptr + len)` is readable from Non-Secure state.
pub inline fn nsRangeR(ptr: ?*const anyopaque, len: u32) bool {
    const p = ptr orelse return !trust_zone;
    return checkNsRange(@intFromPtr(p), len, false);
}

/// Validate that `[ptr, ptr + len)` is readable and writable from Non-Secure state.
pub inline fn nsRangeRW(ptr: ?*anyopaque, len: u32) bool {
    const p = ptr orelse return !trust_zone;
    return checkNsRange(@intFromPtr(p), len, true);
}

/// Export a Non-Secure Callable veneer symbol (`name`), wrapped in an ARMv8.1-M
/// CMSE SG entry (`__acle_se_<name>`) when `trust_zone` is true, or directly as
/// `<name>` otherwise.
pub fn exportVeneer(
    comptime name: []const u8,
    comptime body: anytype,
    comptime ret_kind: ReturnKind,
) void {
    if (trust_zone) {
        if (!is_thumb) @compileError("TrustZone SG veneer requires Thumb target");
        const body_name = name ++ "_body";
        @export(body, .{ .name = body_name });
        const clear_regs = switch (ret_kind) {
            .u16_err => "r1, r2, r3, ip, APSR",
            .void_ret => "r0, r1, r2, r3, ip, APSR",
        };
        // vstr FPCXTNS pushes 4 B; pushing 3 words (r6, r7, lr = 12 B) keeps
        // the Secure SP 8-byte aligned (16 B total) on entry to the AAPCS body.
        const asm_str =
            "vstr FPCXTNS, [sp, #-4]!\n" ++
            "push {r6, r7, lr}\n" ++
            "bl " ++ body_name ++ "\n" ++
            "pop {r6, r7, lr}\n" ++
            "vscclrm {s0-s15, VPR}\n" ++
            "clrm {" ++ clear_regs ++ "}\n" ++
            "vldr FPCXTNS, [sp], #4\n" ++
            "bxns lr\n";
        const s = struct {
            fn sgEntry() callconv(.naked) void {
                asm volatile (asm_str);
            }
        };
        @export(&s.sgEntry, .{ .name = "__acle_se_" ++ name });
        @export(&s.sgEntry, .{ .name = name });
    }
}

const std = @import("std");
const cmse = @This();

test "rangeAccepts rejects null or zero length" {
    try std.testing.expect(!cmse.rangeAccepts(0, 4, cmse.tt_nonsecure_read_bit, cmse.tt_nonsecure_read_bit, false));
    try std.testing.expect(!cmse.rangeAccepts(0x2000_0000, 0, cmse.tt_nonsecure_read_bit, cmse.tt_nonsecure_read_bit, false));
}

test "rangeAccepts rejects 32-bit wraparound" {
    const info = cmse.tt_nonsecure_read_bit | cmse.tt_nonsecure_readwrite_bit;
    try std.testing.expect(!cmse.rangeAccepts(0xFFFF_FFF0, 0x20, info, info, false));
    try std.testing.expect(cmse.rangeAccepts(0xFFFF_FFF0, 0x10, info, info, false));
}

test "rangeAccepts enforces matching TT info across 32-byte granules" {
    const ok = cmse.tt_nonsecure_read_bit;
    const other = ok | (1 << 8);
    // Same granule (< 0x20 xor): ignores mismatched last_info as caller wouldn't probe it.
    try std.testing.expect(cmse.rangeAccepts(0x2200_0000, 16, ok, other, false));
    // Crosses 32-byte boundary with different TT descriptors -> rejected.
    try std.testing.expect(!cmse.rangeAccepts(0x2200_0010, 32, ok, other, false));
    // Crosses 32-byte boundary with identical TT descriptor -> accepted.
    try std.testing.expect(cmse.rangeAccepts(0x2200_0010, 32, ok, ok, false));
}

test "rangeAccepts distinguishes read-only vs read-write NS permissions" {
    const ro = cmse.tt_nonsecure_read_bit;
    const rw = cmse.tt_nonsecure_read_bit | cmse.tt_nonsecure_readwrite_bit;
    try std.testing.expect(cmse.rangeAccepts(0x2200_0000, 4, ro, ro, false));
    try std.testing.expect(!cmse.rangeAccepts(0x2200_0000, 4, ro, ro, true));
    try std.testing.expect(cmse.rangeAccepts(0x2200_0000, 4, rw, rw, true));
    try std.testing.expect(!cmse.rangeAccepts(0x2200_0000, 4, 0, 0, false));
}
