//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Single build-graph root for the dedicated tools/host_ar test modules.

comptime {
    _ = @import("macos_host.zig");
    _ = @import("macho.zig");
    _ = @import("ar.zig");
}
