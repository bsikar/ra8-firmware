//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Integration test root for `libs/fw_reader`.

test {
    _ = @import("facade.zig");
    _ = @import("cache_prerender.zig");
    _ = @import("dict.zig");
    _ = @import("bench.zig");
}
