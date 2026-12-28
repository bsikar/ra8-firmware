// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig DFU test helpers for `tests/misc/tests/ra8_dfu_*.zig`.

const std = @import("std");
const err = @import("fw_core").err;
const ra8_dfu = @import("ra8_dfu");

pub const Ra8Err = err.Err;
pub const ok = err.ok;
pub const invalid_arg = err.invalid_arg;
pub const invalid_state = err.invalid_state;
pub const not_found = err.not_found;
pub const crc_mismatch = err.crc_mismatch;
pub const validation_failed = err.validation_failed;
pub const null_ptr = err.null_ptr;

// ---- ra8_dfu -------------------------------------------------------------
pub const ra8_dfu_slot_a_base: u32 = 0x02020000;
pub const ra8_dfu_slot_b_base: u32 = 0x0208F000;
pub const ra8_dfu_page_size: u32 = 0x00000020;
pub const ra8_dfu_img_max: u32 = 0x0006EFE0;
pub const ra8_dfu_hdr_offset: u32 = 0x0006EFE0;
pub const ra8_dfu_hdr_magic: u32 = 0x52413844;
pub const ra8_dfu_run_base: u32 = 0x22020000;

pub const Ra8DfuSlot = u8;
pub const ra8_dfu_slot_a: Ra8DfuSlot = 0;
pub const ra8_dfu_slot_b: Ra8DfuSlot = 1;
pub const ra8_dfu_slot_none: Ra8DfuSlot = 2;

pub const ra8_dfu_boot_state_crc_span: u32 = 28;
pub const ra8_dfu_boot_state_default_tries: u32 = 3;

pub const Ra8DfuBootState = extern struct {
    magic: u32 = 0,
    write_seq: u32 = 0,
    trial_slot: u8 = 0,
    tries_left: u8 = 0,
    confirmed: u8 = 0,
    reserved0: u8 = 0,
    slot_seq: u32 = 0,
    reserved1: u32 = 0,
    reserved2: u32 = 0,
    reserved3: u32 = 0,
    crc32: u32 = 0,
};

pub const Ra8DfuAction = u8;
pub const ra8_dfu_action_dfu: Ra8DfuAction = 0;
pub const ra8_dfu_action_jump_a: Ra8DfuAction = 1;
pub const ra8_dfu_action_jump_b: Ra8DfuAction = 2;

pub const Ra8DfuImgHdr = extern struct {
    magic: u32 = 0,
    seq: u32 = 0,
    img_len: u32 = 0,
    img_crc32: u32 = 0,
    entry: u32 = 0,
    rsv0: u32 = 0,
    rsv1: u32 = 0,
    rsv2: u32 = 0,
};

pub const Ra8DfuBootPlan = extern struct {
    action: Ra8DfuAction = 0,
    is_trial: bool = false,
    next_tries: u8 = 0,
    dfu_target: Ra8DfuSlot = 0,
};

pub const Ra8DfuBundleCrypto = extern struct {
    sha256_init: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    sha256_update: ?*const fn (?*anyopaque, ?[*]const u8, u32) callconv(.c) Ra8Err = null,
    sha256_final: ?*const fn (?*anyopaque, ?[*]u8) callconv(.c) Ra8Err = null,
    ecdsa_verify: ?*const fn (?*anyopaque, u32, ?[*]const u8, ?[*]const u8, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8DfuBundleRollback = extern struct {
    read_floor: ?*const fn (?*anyopaque, ?*u32) callconv(.c) Ra8Err = null,
    commit_floor: ?*const fn (?*anyopaque, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_dfu_crc32 = ra8_dfu.abi.ra8_dfu_crc32;
pub fn ra8_dfu_hdr_valid(hdr: ?*const Ra8DfuImgHdr, computed_crc: u32) bool {
    return ra8_dfu.abi.ra8_dfu_hdr_valid(@ptrCast(@alignCast(hdr)), computed_crc);
}
pub const ra8_dfu_run_target_valid = ra8_dfu.abi.ra8_dfu_run_target_valid;
pub const ra8_dfu_launch_unverified = ra8_dfu.abi.ra8_dfu_launch_unverified;
pub fn ra8_dfu_select_slot(a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32) Ra8DfuSlot {
    return ra8_dfu.abi.ra8_dfu_select_slot(a_valid, a_seq, b_valid, b_seq);
}
pub fn ra8_dfu_boot_decide(dfu_trigger: bool, a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32) Ra8DfuAction {
    return ra8_dfu.abi.ra8_dfu_boot_decide(dfu_trigger, a_valid, a_seq, b_valid, b_seq);
}
pub fn ra8_dfu_boot_decide_trial(dfu_trigger: bool, a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32, state: ?*const Ra8DfuBootState, out_plan: ?*Ra8DfuBootPlan) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_decide_trial(dfu_trigger, a_valid, a_seq, b_valid, b_seq, @ptrCast(@alignCast(state)), @ptrCast(@alignCast(out_plan)));
}
pub const ra8_dfu_slot_base = ra8_dfu.abi.ra8_dfu_slot_base;
pub const ra8_dfu_other_slot = ra8_dfu.abi.ra8_dfu_other_slot;
pub fn ra8_dfu_read_header(slot: Ra8DfuSlot, out_hdr: ?*Ra8DfuImgHdr) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_read_header(@fromBackingInt(slot), @ptrCast(@alignCast(out_hdr)));
}
pub fn ra8_dfu_slot_valid(slot: Ra8DfuSlot) bool {
    return ra8_dfu.abi.ra8_dfu_slot_valid(@fromBackingInt(slot));
}
pub const ra8_dfu_slot_seq = ra8_dfu.abi.ra8_dfu_slot_seq;
pub const ra8_dfu_program_prepare = ra8_dfu.abi.ra8_dfu_program_prepare;
pub const ra8_dfu_program_image = ra8_dfu.abi.ra8_dfu_program_image;
pub const ra8_dfu_program_commit = ra8_dfu.abi.ra8_dfu_program_commit;
pub fn ra8_dfu_program_verify(slot: Ra8DfuSlot) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_program_verify(@fromBackingInt(slot));
}
pub fn ra8_dfu_boot_state_valid(state: ?*const Ra8DfuBootState) bool {
    return ra8_dfu.abi.ra8_dfu_boot_state_valid(@ptrCast(@alignCast(state)));
}
pub fn ra8_dfu_boot_state_prepare(trial_slot: Ra8DfuSlot, tries_left: u8, confirmed: bool, slot_seq: u32, write_seq: u32, out_state: ?*Ra8DfuBootState) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_state_prepare(trial_slot, tries_left, confirmed, slot_seq, write_seq, @ptrCast(@alignCast(out_state)));
}
pub fn ra8_dfu_boot_state_pick(copy0: ?*const Ra8DfuBootState, copy1: ?*const Ra8DfuBootState, out_state: ?*Ra8DfuBootState, out_copy_idx: ?*u8) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_state_pick(@ptrCast(@alignCast(copy0)), @ptrCast(@alignCast(copy1)), @ptrCast(@alignCast(out_state)), out_copy_idx);
}
pub fn ra8_dfu_boot_state_read(out_state: ?*Ra8DfuBootState) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_state_read(@ptrCast(@alignCast(out_state)));
}
pub fn ra8_dfu_boot_state_write(trial_slot: Ra8DfuSlot, tries_left: u8, confirmed: bool, slot_seq: u32) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_state_write(trial_slot, tries_left, confirmed, slot_seq);
}
pub const ra8_dfu_boot_state_erase_all = ra8_dfu.abi.ra8_dfu_boot_state_erase_all;
pub const ra8_dfu_confirm = ra8_dfu.abi.ra8_dfu_confirm;
pub fn ra8_dfu_set_bundle_hooks(crypto: ?*const Ra8DfuBundleCrypto, pubkey_handle: u32, rollback: ?*const Ra8DfuBundleRollback) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_set_bundle_hooks(@ptrCast(@alignCast(crypto)), pubkey_handle, @ptrCast(@alignCast(rollback)));
}
pub fn testCorruptCopy(copy_idx: u8, raw32: [*]const u8) Ra8Err {
    return ra8_dfu.boot_state_api.testCorruptCopy(copy_idx, @ptrCast(raw32));
}
pub const testResetStore = ra8_dfu.boot_state_api.testResetStore;

// ABI layout assertions
comptime {
    std.debug.assert(@sizeOf(Ra8DfuBootState) == 32);
    std.debug.assert(@sizeOf(Ra8DfuImgHdr) == 32);
    std.debug.assert(@sizeOf(Ra8DfuBootPlan) == 4);
}
