//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig archive root for `libs/core/if`. All production dispatch lives in
//! `internal/*.zig` (exposed via `fw_if_api`). Temporary C-ABI `export fn`
//! wrappers are isolated in `compat_exports.zig` (to be deleted in W5C).

const api = @import("fw_if_api");
const impl = api.fs;

pub const core = api.err;
pub const Err = impl.Err;
pub const NamespaceIface = impl.NamespaceIface;
pub const StreamIface = impl.StreamIface;
pub const TransactionIface = impl.TransactionIface;
pub const ValidateFn = impl.ValidateFn;
pub const Namespace = impl.Namespace;
pub const StreamPort = impl.StreamPort;
pub const TransactionPort = impl.TransactionPort;
pub const Fs = impl.Fs;
pub const File = impl.File;
pub const Dir = impl.Dir;
pub const Transaction = impl.Transaction;

pub const path_policy = @import("ra8_path.zig");
pub const clock_facade = @import("fw_if_clock.zig");
pub const timer_facade = @import("fw_if_timer.zig");
pub const pwm_facade = @import("fw_if_pwm.zig");
pub const rng_facade = @import("fw_if_rng.zig");
pub const gpio_facade = @import("fw_if_gpio.zig");
pub const uart_facade = @import("fw_if_uart.zig");
pub const spi_facade = @import("fw_if_spi.zig");
pub const i2c_facade = @import("fw_if_i2c.zig");
pub const dma_facade = @import("fw_if_dma.zig");

pub const fw_fs_path_validate = impl.fw_fs_path_validate;
pub const fw_fs_bind = impl.fw_fs_bind;
pub const fw_fs_get_caps = impl.fw_fs_get_caps;
pub const fw_fs_stat = impl.fw_fs_stat;
pub const fw_fs_listdir = impl.fw_fs_listdir;
pub const fw_fs_mkdir = impl.fw_fs_mkdir;
pub const fw_fs_unlink = impl.fw_fs_unlink;
pub const fw_fs_rmdir = impl.fw_fs_rmdir;
pub const fw_fs_rename = impl.fw_fs_rename;
pub const fw_fs_space = impl.fw_fs_space;
pub const fw_fs_dir_open = impl.fw_fs_dir_open;
pub const fw_fs_dir_next = impl.fw_fs_dir_next;
pub const fw_fs_dir_close = impl.fw_fs_dir_close;
pub const fw_fs_open = impl.fw_fs_open;
pub const fw_fs_read = impl.fw_fs_read;
pub const fw_fs_write = impl.fw_fs_write;
pub const fw_fs_seek = impl.fw_fs_seek;
pub const fw_fs_tell = impl.fw_fs_tell;
pub const fw_fs_file_size = impl.fw_fs_file_size;
pub const fw_fs_sync = impl.fw_fs_sync;
pub const fw_fs_close = impl.fw_fs_close;
pub const fw_fs_transaction_begin = impl.fw_fs_transaction_begin;
pub const fw_fs_transaction_write = impl.fw_fs_transaction_write;
pub const fw_fs_transaction_seek = impl.fw_fs_transaction_seek;
pub const fw_fs_transaction_validate = impl.fw_fs_transaction_validate;
pub const fw_fs_transaction_commit = impl.fw_fs_transaction_commit;
pub const fw_fs_transaction_abort = impl.fw_fs_transaction_abort;

comptime {
    _ = @import("compat_exports.zig");
}
