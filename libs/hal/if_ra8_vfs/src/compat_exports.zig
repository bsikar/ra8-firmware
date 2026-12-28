//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility export table for `if_ra8_vfs` symbols still
//! linked by external C-ABI callers (`tests/support/zig/*`).
//! Scheduled for deletion in W5C once all callers use `@import("if_ra8_vfs")`.

const vfs = @import("fw_if_fs_ra8_vfs.zig");

export fn fw_fs_ra8_vfs_init(
    out: ?*vfs.Fs,
    state_arg: ?*vfs.State,
    cfg_arg: ?*const vfs.Config,
) u16 {
    return vfs.fw_fs_ra8_vfs_init(out, state_arg, cfg_arg);
}
