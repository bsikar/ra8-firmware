//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A->W5C host-test log stub for standalone `ra8_rot` unit tests.
//!
//! Needed only while `fw_core.log.emitError` still resolves via C-ABI symbol
//! `ra8_log_emit_error` when `ra8_rot` tests run without linking `libfw_core.a`.
//!
//! W5C removal: delete once `fw_core` dissolves `extern fn ra8_log_emit_error`.

const builtin = @import("builtin");

fn testLogEmitError(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}

comptime {
    if (builtin.is_test) {
        @export(&testLogEmitError, .{ .name = "ra8_log_emit_error", .linkage = .weak });
    }
}
