//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: secure-side logging.

const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag = "NSCLOG";
const ra8_nsc_log_msg_max_len: u32 = 128;

fn safeStrcpy(dst: *[ra8_nsc_log_msg_max_len]u8, src: [*]const u8) void {
    var i: usize = 0;
    while (i < ra8_nsc_log_msg_max_len - 1) : (i += 1) {
        const c = src[i];
        dst[i] = c;
        if (c == 0) return;
    }
    dst[ra8_nsc_log_msg_max_len - 1] = 0;
}

// Permanent TrustZone CMSE NSC entry veneer(s) (AAPCS across SG gateway).
pub fn logEmit(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) abi.Err {
    const tag_ptr = tag orelse {
        abi.ra8_log_emit_error(s_tag, "log_emit: tag");
        return abi.null_ptr;
    };
    const msg_ptr = message orelse {
        abi.ra8_log_emit_error(s_tag, "log_emit: message");
        return abi.null_ptr;
    };
    if (!cmse.nsRangeR(tag_ptr, ra8_nsc_log_msg_max_len)) return abi.invalid_arg;
    if (!cmse.nsRangeR(msg_ptr, ra8_nsc_log_msg_max_len)) return abi.invalid_arg;
    var tag_scratch: [ra8_nsc_log_msg_max_len]u8 = @splat(0);
    var msg_scratch: [ra8_nsc_log_msg_max_len]u8 = @splat(0);
    safeStrcpy(&tag_scratch, @ptrCast(tag_ptr));
    safeStrcpy(&msg_scratch, @ptrCast(msg_ptr));
    abi.ra8_log_emit_info(@ptrCast(&tag_scratch), @ptrCast(&msg_scratch));
    return abi.ok;
}

comptime {
    cmse.exportVeneer("ra8_nsc_log_emit", &logEmit, .u16_err);
}
