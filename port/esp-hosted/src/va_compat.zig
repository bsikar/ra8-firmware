//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cross-ABI helpers for passing C `va_list` parameters across Zig `export fn`
//! boundaries on x86_64 SysV, ARM AAPCS, and AArch64 targets.

const std = @import("std");
const builtin = @import("builtin");

pub const pass_by_ptr = (builtin.cpu.arch == .x86_64 and builtin.os.tag != .windows);

pub const CValistParam = if (pass_by_ptr) *std.builtin.VaList else std.builtin.VaList;

pub fn copy(param: CValistParam) std.builtin.VaList {
    if (comptime pass_by_ptr) {
        return @cVaCopy(param);
    }
    var tmp = param;
    return @cVaCopy(&tmp);
}

pub fn fromLocal(ap: *std.builtin.VaList) CValistParam {
    return if (comptime pass_by_ptr) ap else ap.*;
}
