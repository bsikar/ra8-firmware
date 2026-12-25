//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace adapter delegating `ra8_target_model` to the external zero-dependency
//! leaf package pinned in root `build.zig.zon` (RA8FW-1934).

const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const dep = pb.b.dependency("ra8_target_model", .{});
    pb.exportModule("ra8_target_model", dep.module("ra8_target_model"));
    _ = pb.addStep("test", "ra8_target_model unit tests run in bsikar/ra8-target-model");
}
