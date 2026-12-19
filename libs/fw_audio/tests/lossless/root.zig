//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test suite entry point for `fw_audio` lossless decoders (RA8FW-1665..1675).

comptime {
    _ = @import("golden_test.zig");
    _ = @import("mve_parity_test.zig");
    _ = @import("fuzz_test.zig");
}
