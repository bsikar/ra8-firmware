//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A archive-owner bridge for `ra8_net_pal` (to be deleted in W5C):
//! exports `ra8_net_pal_send_frame`, `ra8_net_pal_recv_frame`, and
//! `ra8_net_pal_state` for untouched `ra8_io.a` / `ra8_nsc.a` consumers, and
//! resolves the shared `ra8_net_pal_state` singleton via `@extern` when
//! `build_config.use_archive_state` is set.

const builtin = @import("builtin");
const build_config = @import("build_config");
const net_pal = @import("net_pal.zig");

pub const use_archive_state = @hasDecl(build_config, "use_archive_state") and build_config.use_archive_state;

pub fn archiveState() *net_pal.State {
    return @extern(*const fn () callconv(.c) *net_pal.State, .{ .name = "ra8_net_pal_state" })();
}

fn bridgeSendFrame(frame: ?[*]const u8, len: u16) callconv(.c) u16 {
    return net_pal.sendFrame(frame, len);
}

fn bridgeRecvFrame(out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) u16 {
    return net_pal.recvFrame(out_buf, inout_len);
}

fn bridgeState() callconv(.c) *net_pal.State {
    return &net_pal.local_state;
}

pub fn registerExports() void {
    comptime {
        if (!builtin.is_test) {
            if (use_archive_state) {
                @export(&bridgeState, .{ .name = "ra8_net_pal_state", .linkage = .weak });
            } else {
                @export(&bridgeSendFrame, .{ .name = "ra8_net_pal_send_frame" });
                @export(&bridgeRecvFrame, .{ .name = "ra8_net_pal_recv_frame" });
                @export(&bridgeState, .{ .name = "ra8_net_pal_state" });
            }
        }
    }
}
