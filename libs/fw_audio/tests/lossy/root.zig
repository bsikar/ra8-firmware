//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test root for `libs/fw_audio/tests/lossy/` (RA8FW-1684 conformance & SNR
//! verification + RA8FW-1685 native Zig `std.testing.fuzz` targets).

comptime {
    _ = @import("conformance_snr_test.zig");
    _ = @import("fuzz_test.zig");
}
