//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_dfu` (zero `export fn` emissions).

pub const crc32 = @import("crc32");
pub const image = @import("image");
pub const slot = @import("slot");

pub const abi = struct {
    pub extern fn ra8_dfu_program_prepare(target: u8) callconv(.c) u16;
    pub extern fn ra8_dfu_program_image(target: u8, offset: u32, data: [*]const u8, len: u32) callconv(.c) u16;
    pub extern fn ra8_dfu_program_commit(target: u8, img_len: u32, seq: u32) callconv(.c) u16;
    pub extern fn ra8_dfu_slot_seq(which: u8, out_seq: *u32) callconv(.c) u16;
    pub extern fn ra8_dfu_other_slot(which: u8) callconv(.c) u8;
    pub extern fn ra8_dfu_slot_base(which: u8) callconv(.c) usize;
    pub extern fn ra8_dfu_run_target_valid(entry: u32, img_len: u32) callconv(.c) bool;
    pub extern fn ra8_dfu_launch_unverified(src: usize, img_len: u32, entry: u32) callconv(.c) void;
};
