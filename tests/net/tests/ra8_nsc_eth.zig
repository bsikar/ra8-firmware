//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC unit test for libs/security/ra8_nsc/src/ra8_nsc_eth.zig
//! (`ra8_nsc_eth_send` length validator).

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_nsc = @import("ra8_nsc");
const fw_err = fw_core.err;

const test_eth_len_ok: u16 = 64;
const test_eth_len_zero: u16 = 0;
const test_eth_len_max: u16 = 1518;
const test_eth_len_over: u16 = 1519;

// MC/DC:
// Decision: `ra8_nsc_eth_send` line 53,
// `if ((len == 0U) || (len > (uint16_t)k_ra8_nsc_eth_frame_max))`
// (libs/security/ra8_nsc/src/ra8_nsc_eth.zig). 2 conditions, `||`.
// N+1 = 3 vectors:
// - V1: len=64   -> C1=F, C2=F -> dec F (proceeds; tail call fails with non-invalid_arg)
// - V2: len=0    -> C1=T (short-circuits) -> dec T -> invalid_arg
// - V3: len=1519 -> C1=F, C2=T -> dec T -> invalid_arg
// V1+V3 vary C2 only; V1+V2 vary C1 only. DO-178C 6.4.4.3 minimal MC/DC subset.
test "ra8_nsc_eth_send MC/DC: length validator OR" {
    const frame: [1600]u8 = @splat(0);

    // V1: valid length -> validator dec F. PAL is not initialized in this TU,
    // so the tail call returns a non-invalid_arg error.
    const v1 = ra8_nsc.ra8_nsc_eth_send(&frame, test_eth_len_ok);
    try std.testing.expect(v1 != fw_err.invalid_arg);

    // V2: len=0 -> dec T via C1 -> invalid_arg.
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_eth_send(&frame, test_eth_len_zero),
    );

    // V3: len=1519 (one past max) -> dec T via C2 -> invalid_arg.
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_eth_send(&frame, test_eth_len_over),
    );

    // Bonus: maximum still accepted (confirms `>` is strict).
    const v_max = ra8_nsc.ra8_nsc_eth_send(&frame, test_eth_len_max);
    try std.testing.expect(v_max != fw_err.invalid_arg);
}
