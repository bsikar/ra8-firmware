// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Entry point aggregating the complete C6 link facade session and transport suites.

comptime {
    _ = @import("ra8_c6link_session_test.zig");
    _ = @import("ra8_c6link_transport_test.zig");
}
