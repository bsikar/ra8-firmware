//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_dotf_install_key / set_iv / rotate_key (RA8FW-840). The
//! logic is in internal/dotf_key.zig; the state table is defined in
//! dotf_state.zig.

const common = @import("hal_common.zig");
const key = @import("internal/dotf_key.zig");
const power = @import("internal/dotf_power.zig");
const state = @import("internal/dotf_state.zig");
const Regs = @import("dotf_regs.zig").Regs;

const tag = "DOTF";

inline fn ra8_dotf_state_ptr() *[power.channel_count]state.ChanState {
    return @ptrCast(@alignCast(@import("dotf_state.zig").ra8_dotf_state_slot.ptr()));
}

pub fn ra8_dotf_install_key(channel: u8, handle: ?*const state.KeyHandle) u16 {
    const h = handle orelse return common.nullPtr(tag, "handle must not be nullptr");
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    const err = key.installKey(&ra8_dotf_state_ptr().*[channel], Regs.of(channel), h);
    if (err == common.ok) common.logInfoVal(tag, "install_key channel", channel);
    return err;
}

pub fn ra8_dotf_set_iv(channel: u8, iv_words: ?*const key.Iv) u16 {
    const iv = iv_words orelse return common.nullPtr(tag, "iv_words must not be nullptr");
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    key.setIv(&ra8_dotf_state_ptr().*[channel], Regs.of(channel), iv);
    return common.ok;
}

pub fn ra8_dotf_rotate_key(channel: u8, new_handle: ?*const state.KeyHandle, iv_words: ?*const key.Iv) u16 {
    const h = new_handle orelse return common.nullPtr(tag, "new_handle must not be nullptr");
    const err = if (power.channelInRange(channel)) key.validateRotate(&ra8_dotf_state_ptr().*[channel], h) else common.err_invalid_arg;
    if (err != common.ok) {
        // RA8_RETURN_ON_ERROR: message, then the code.
        common.logError(tag, "rotate_key: validation failed");
        common.logErrorVal(tag, "Error", err);
        return err;
    }
    key.rotate(&ra8_dotf_state_ptr().*[channel], Regs.of(channel), h, iv_words);
    common.logInfoVal(tag, "rotate_key channel", channel);
    return common.ok;
}
