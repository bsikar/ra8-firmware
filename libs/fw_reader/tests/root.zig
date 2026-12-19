//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Integration test root for `libs/fw_reader`.

test {
    _ = @import("facade_test.zig");
    _ = @import("cache_prerender_test.zig");
    _ = @import("dict_test.zig");
    _ = @import("bench_test.zig");
}
