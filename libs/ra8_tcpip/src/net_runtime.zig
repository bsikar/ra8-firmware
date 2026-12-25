//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

pub const net_pool = @import("net_pool.zig");
pub const net_ip = @import("net_ip.zig");
pub const net_sock = @import("net_sock.zig");

comptime {
    _ = @import("net_types");
    _ = net_pool;
    _ = net_ip;
    _ = net_sock;
}
