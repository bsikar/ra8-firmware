//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test root for `libs/drivers/fw_audio/tests/lossy/` (RA8FW-1684 conformance & SNR
//! verification + RA8FW-1685 native Zig `std.testing.fuzz` targets).

comptime {
    _ = @import("conformance_snr.zig");
    _ = @import("fuzz.zig");
}
