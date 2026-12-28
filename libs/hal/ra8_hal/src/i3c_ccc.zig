//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for I3C dynamic address assignment and CCC send/receive
//! (RA8FW-822). The descriptor words and FIFO packing are in
//! internal/i3c_ccc.zig.

const common = @import("hal_common.zig");
const ccc_ = @import("internal/i3c_ccc.zig");
const ctl = @import("internal/i3c_ctl.zig");

const tag = "I3C";
const Target = ccc_.Target;

comptime {
    if (@sizeOf(Target) != 9) @compileError("ra8_i3c_daa_target_t is 9 bytes");
}

const Mmio = common.FixedMmio(ctl.base);

/// Kept under its C name for the C unit tests.
export fn priv_ra8_i3c_internal_recv_ccc_invalid(addr_mask: u8, target: u8, max_len: u8) bool {
    return target > addr_mask or max_len == 0;
}

export fn ra8_i3c_dynamic_address_assign(targets: ?[*]Target, count: u8) u16 {
    const t = targets orelse return common.nullPtr(tag, "targets must not be nullptr");
    if (count == 0 or count > ccc_.max_targets) return common.err_invalid_arg;
    ccc_.daa(Mmio{}, t[0..count]);
    return common.ok;
}

export fn ra8_i3c_set_dynamic_address(static_addr: u8, dynamic_addr: u8) u16 {
    if (static_addr > ccc_.addr_mask or dynamic_addr > ccc_.addr_mask) return common.err_invalid_arg;
    ccc_.setdasa(Mmio{}, static_addr, dynamic_addr);
    return common.ok;
}

export fn ra8_i3c_reset_dynamic_addresses() u16 {
    ccc_.rstdaa(Mmio{});
    return common.ok;
}

export fn ra8_i3c_send_ccc(ccc: u8, target_addr: u8, payload: ?[*]const u8, len: u8) u16 {
    if (target_addr > ccc_.addr_mask) return common.err_invalid_arg;
    if (len > 0 and payload == null) return common.err_null_ptr;
    const bytes: []const u8 = if (payload) |p| p[0..len] else &.{};
    ccc_.send(Mmio{}, ccc, target_addr, bytes);
    return common.ok;
}

export fn ra8_i3c_recv_ccc(ccc: u8, target_addr: u8, buf: ?[*]u8, max_len: u8, got_len: ?*u8) u16 {
    const b = buf orelse return common.nullPtr(tag, "buf must not be nullptr");
    const got = got_len orelse return common.nullPtr(tag, "got_len must not be nullptr");
    if (ccc & ccc_.ccc_direct == 0) return common.err_invalid_arg;
    if (priv_ra8_i3c_internal_recv_ccc_invalid(ccc_.addr_mask, target_addr, max_len)) return common.err_invalid_arg;
    ccc_.recv(Mmio{}, ccc, target_addr, b[0..max_len]);
    got.* = max_len;
    return common.ok;
}
