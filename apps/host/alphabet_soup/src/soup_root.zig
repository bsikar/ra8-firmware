//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

pub const abi = @import("soup_abi.zig");
pub const soup = @import("alphabet_soup.zig");
pub const cli = @import("alphabet_soup_cli.zig");

comptime {
    _ = abi;
    _ = soup;
    _ = cli;
}
