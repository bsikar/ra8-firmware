//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: secure-side logging.

const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCLOG";
const k_ra8_nsc_log_msg_max_len: u32 = 128;

var s_tag_scratch: [k_ra8_nsc_log_msg_max_len]u8 = @splat(0);
var s_msg_scratch: [k_ra8_nsc_log_msg_max_len]u8 = @splat(0);

fn safeStrcpy(dst: *[k_ra8_nsc_log_msg_max_len]u8, src: [*]const u8) void {
    var i: usize = 0;
    while (i < k_ra8_nsc_log_msg_max_len - 1) : (i += 1) {
        const c = src[i];
        dst[i] = c;
        if (c == 0) return;
    }
    dst[k_ra8_nsc_log_msg_max_len - 1] = 0;
}

fn logEmit(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) abi.Err {
    if (abi.checkNullPtr(tag, s_tag, "log_emit: tag")) |err| return err;
    if (abi.checkNullPtr(message, s_tag, "log_emit: message")) |err| return err;
    if (!cmse.nsRangeR(tag, k_ra8_nsc_log_msg_max_len)) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeR(message, k_ra8_nsc_log_msg_max_len)) return abi.k_ra8_err_invalid_arg;
    safeStrcpy(&s_tag_scratch, @ptrCast(tag.?));
    safeStrcpy(&s_msg_scratch, @ptrCast(message.?));
    abi.ra8_log_emit_info(@ptrCast(&s_tag_scratch), @ptrCast(&s_msg_scratch));
    return abi.k_ra8_ok;
}

comptime {
    cmse.exportVeneer("ra8_nsc_log_emit", &logEmit, .u16_err);
}
