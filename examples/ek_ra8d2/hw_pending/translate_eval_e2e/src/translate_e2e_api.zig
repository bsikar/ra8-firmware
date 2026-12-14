// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Single-module Zig entry point for `translate_eval_e2e` host tests.

pub const types = @import("translate_e2e_types.zig");
pub const core = @import("translate_e2e_core.zig");
pub const fixture = @import("translate_e2e_fixture.zig");

comptime {
    _ = core;
    _ = fixture;
}
