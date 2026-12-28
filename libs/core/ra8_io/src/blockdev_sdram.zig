//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_sdram` (RA8FW-697): the 64 MiB SDRAM window
//! as a ramdisk. Validates the block count, brings the controller up, then
//! hands the window to the RAM backend, which owns the vtable and state.
//! `bd` and `state`
//! stay opaque here; only ra8_io_blockdev_ram reads their layout.

const io_hooks = @import("io_hooks.zig");
const io_blockdev_ram = @import("ra8_io_blockdev_ram.zig");

const tag = "ra8_io_blockdev_sdram";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_invalid_size: u16 = 0x105;
pub const err_null_ptr: u16 = 0x504;

/// ra8_sdramc_regs: ra8_sdram_base_addr, ra8_sdram_size_bytes.
pub const window_base: usize = 0x68000000;
pub const window_bytes: u32 = 0x04000000;
/// ra8_io_blockdev: ra8_io_block_size_bytes.
pub const block_bytes: u32 = 512;

pub const min_blocks: u32 = 1;
pub const max_blocks: u32 = window_bytes / block_bytes;

comptime {
    if (window_bytes % block_bytes != 0) @compileError("window is not whole blocks");
    if (max_blocks != 131072) @compileError("64 MiB / 512 must be 131072");
}

fn ra8_sdramc_init() u16 {
    return io_hooks.sdram.init();
}
fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn ra8_log_emit_error_val(t: [*:0]const u8, m: [*:0]const u8, v: u32) void {
    io_hooks.log.emit_error_val(t, m, v);
}

pub fn ra8_io_blockdev_sdram_init(bd: ?*anyopaque, state: ?*anyopaque, block_count: u32) u16 {
    const device = bd orelse {
        ra8_log_emit_error(tag, "bd must not be nullptr");
        return err_null_ptr;
    };
    const ram_state = state orelse {
        ra8_log_emit_error(tag, "state must not be nullptr");
        return err_null_ptr;
    };
    if (block_count < min_blocks) return err_invalid_size;
    if (block_count > max_blocks) return err_invalid_size;
    const rc = ra8_sdramc_init();
    if (rc != ok) {
        ra8_log_emit_error(tag, "sdram bring-up");
        ra8_log_emit_error_val(tag, "Error", @as(u32, rc));
        return rc;
    }
    const window: [*]u8 = @ptrFromInt(window_base);
    return io_blockdev_ram.ra8_io_blockdev_ram_init(@ptrCast(@alignCast(device)), @ptrCast(@alignCast(ram_state)), window, block_count, false);
}
