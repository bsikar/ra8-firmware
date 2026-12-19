//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Aggregator root for `libs/fw_audio/tests/harness/` integration suites.

test {
    _ = @import("sink_test.zig");
    _ = @import("gapless_test.zig");
    _ = @import("profiler_test.zig");
}
