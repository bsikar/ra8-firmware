// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_log_host_safety.c`.

const std = @import("std");
const c = @import("core_if_test_compat");

test "unbound hosted logger drops without ITM access" {
    _ = std;
    c.ra8_log_set_byte_sink(null, null);
    c.ra8_log_init();
    c.ra8_log_emit_error("HOST", "plain");
    c.ra8_log_emit_warn_val("HOST", "valued", 1);
}
