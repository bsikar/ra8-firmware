//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace adapter delegating `fw_rpc` to the external zero-dependency leaf
//! package pinned in root `build.zig.zon` (RA8FW-1934).

const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const dep = pb.b.dependency("fw_rpc", .{});
    pb.exportModule("fw_rpc", dep.module("fw_rpc"));
    _ = pb.addStep("test", "fw_rpc unit tests run in bsikar/fw-rpc");
}
