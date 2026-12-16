// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC vectors for `apps/shared_libs/fw_reflow/src/fw_reflow.c`.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_parse.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");

var s_engine: c.reflow_t = undefined;

test "reflow_parse_xhtml MC/DC: engine NULL || xhtml_buf NULL" {
    s_engine = std.mem.zeroes(c.reflow_t);
    const buf = [_]u8{0x20};

    // V1: both non-NULL. Decision F. Engine not initialized so the next
    // guard returns not_initialized; the line-62 decision is exercised
    // with outcome F.
    try testing.expectEqual(c.k_ra8_err_not_initialized, c.reflow_parse_xhtml(&s_engine, &buf, 1));

    // V2: engine NULL -> decision T -> null_ptr.
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_parse_xhtml(null, &buf, 1));

    // V3: xhtml_buf NULL -> decision T -> null_ptr.
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_parse_xhtml(&s_engine, null, 1));
}
