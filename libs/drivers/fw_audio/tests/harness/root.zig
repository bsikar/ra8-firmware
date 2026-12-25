//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Aggregator root for `libs/drivers/fw_audio/tests/harness/` integration suites.

test {
    _ = @import("sink.zig");
    _ = @import("gapless.zig");
}
