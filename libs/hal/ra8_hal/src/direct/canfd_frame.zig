//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_canfd_transmit / _receive / _get_error_state (RA8FW-587).

const common = @import("../hal_common.zig");
const frame = @import("../internal/canfd_frame.zig");
const timing = @import("../internal/canfd_timing.zig");

const tag = "CANFD";

/// Volatile byte and word access at a CANFD channel base.
const Mmio = common.OffsetMmio;

/// RA8_CHECK_NULL_PTR: log `msg` and return null_ptr.
fn mmio(channel: u8) ?Mmio {
    const base = timing.channelBase(channel) orelse return null;
    return .{ .base = base };
}

pub fn ra8_canfd_transmit(channel: u8, f: ?*const frame.Frame) u16 {
    const regs = mmio(channel) orelse return common.nullPtr(tag, "channel out of range");
    const p = f orelse return common.nullPtr(tag, "frame must not be nullptr");
    return frame.transmit(regs, p);
}

pub fn ra8_canfd_receive(channel: u8, out: ?*frame.Frame) u16 {
    const regs = mmio(channel) orelse return common.nullPtr(tag, "channel out of range");
    const p = out orelse return common.nullPtr(tag, "out_frame must not be nullptr");
    return frame.receive(regs, p);
}

pub fn ra8_canfd_get_error_state(channel: u8, tx_err: ?*u8, rx_err: ?*u8) u16 {
    const regs = mmio(channel) orelse return common.nullPtr(tag, "channel out of range");
    const tx = tx_err orelse return common.nullPtr(tag, "tx_err must not be nullptr");
    const rx = rx_err orelse return common.nullPtr(tag, "rx_err must not be nullptr");
    const c = frame.errorCounters(regs);
    tx.* = c.tec;
    rx.* = c.rec;
    return common.ok;
}
