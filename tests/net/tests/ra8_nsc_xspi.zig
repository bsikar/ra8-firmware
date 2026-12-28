//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC unit test for libs/security/ra8_nsc/src/ra8_nsc_xspi.zig
//! (`ra8_nsc_xspi_read` length validator).

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_nsc = @import("ra8_nsc");
const fw_err = fw_core.err;

const t_dst_cap: usize = 5000;
const test_xspi_len_ok: u32 = 256;
const test_xspi_len_zero: u32 = 0;
const test_xspi_len_max: u32 = 4096;
const test_xspi_len_over: u32 = 4097;
const test_xspi_offset: u32 = 0;

// MC/DC:
// Decision: `ra8_nsc_xspi_read` line 67,
// `if ((len == 0U) || (len > k_ra8_nsc_xspi_max_read))`
// (libs/security/ra8_nsc/src/ra8_nsc_xspi.zig). 2 conditions, `||`.
// N+1 = 3 vectors:
// - V1: len=256  -> C1=F, C2=F -> dec F (validator accepts; tail call fails non-invalid_arg)
// - V2: len=0    -> C1=T (short-circuits) -> dec T -> invalid_arg
// - V3: len=4097 -> C1=F, C2=T -> dec T -> invalid_arg
// V1+V3 vary C2 only; V1+V2 vary C1 only. DO-178C 6.4.4.3 minimal MC/DC subset.
test "ra8_nsc_xspi_read MC/DC: length validator OR" {
    var dst: [t_dst_cap]u8 = @splat(0);

    // V1: valid length -> dec F. XSPI driver not initialized in this TU,
    // so the tail call returns a non-invalid_arg error.
    const v1 = ra8_nsc.ra8_nsc_xspi_read(test_xspi_offset, &dst, test_xspi_len_ok);
    try std.testing.expect(v1 != fw_err.invalid_arg);

    // V2: len=0 -> dec T via C1 -> invalid_arg.
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_xspi_read(test_xspi_offset, &dst, test_xspi_len_zero),
    );

    // V3: len=4097 (one past max) -> dec T via C2 -> invalid_arg.
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_xspi_read(test_xspi_offset, &dst, test_xspi_len_over),
    );

    // Bonus: maximum still accepted (confirms `>` is strict).
    const v_max = ra8_nsc.ra8_nsc_xspi_read(test_xspi_offset, &dst, test_xspi_len_max);
    try std.testing.expect(v_max != fw_err.invalid_arg);
}
