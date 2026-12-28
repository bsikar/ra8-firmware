// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig root module exposing all `fw_if_fs` contract and cursor test helpers.

pub const contract = @import("fw_if_fs_contract.zig");
pub const cursor = @import("fw_if_fs_cursor.zig");

pub const ra8_test_fw_if_fs_check_contract_guards = contract.ra8_test_fw_if_fs_check_contract_guards;
pub const ra8_test_fw_if_fs_vfs_init_guards = contract.ra8_test_fw_if_fs_vfs_init_guards;
pub const fw_if_fs_test_directory_cursors = cursor.fw_if_fs_test_directory_cursors;
