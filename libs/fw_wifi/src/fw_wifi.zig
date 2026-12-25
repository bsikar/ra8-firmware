//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `fw_wifi` (zero `export fn` emissions).

const impl = @import("internal/root.zig");
const types = @import("fw_wifi_types.zig");

pub const mac_bytes = impl.mac_bytes;
pub const Mac = impl.Mac;
pub const Lease = impl.Lease;
pub const IpBindFn = types.IpBindFn;
pub const Backend = types.Backend;
pub const Config = types.Config;

test "fw_wifi facade re-exports expected MAC length and types" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(usize, 6), mac_bytes);
    try testing.expectEqual(@sizeOf(impl.Mac), @sizeOf(Mac));
    try testing.expectEqual(@sizeOf(types.Config), @sizeOf(Config));
}
