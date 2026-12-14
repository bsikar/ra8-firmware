//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

pub const soup = @import("alphabet_soup.zig");
pub const cli = @import("alphabet_soup_cli.zig");

comptime {
    _ = soup;
    _ = cli;
}
