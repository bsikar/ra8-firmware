//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

pub const api = @import("soup_api.zig");
pub const soup = @import("alphabet_soup.zig");
pub const cli = @import("alphabet_soup_cli.zig");

comptime {
    _ = api;
    _ = soup;
    _ = cli;
}
