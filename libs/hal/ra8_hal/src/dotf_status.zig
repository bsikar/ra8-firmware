//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `dotf_status` forwarding to `direct/dotf_status.zig`.

const impl = @import("direct/dotf_status.zig");

export fn ra8_dotf_run_self_test(channel: u8, out_status: ?*u32) u16 {
    return impl.ra8_dotf_run_self_test(channel, out_status);
}

export fn ra8_dotf_get_status(channel: u8, out_mask: ?*u32) u16 {
    return impl.ra8_dotf_get_status(channel, out_mask);
}
