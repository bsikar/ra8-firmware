// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Root archive exporting all `fw_if_fs` contract and cursor test helpers.

comptime {
    _ = @import("fw_if_fs_contract_test.zig");
    _ = @import("fw_if_fs_cursor_test.zig");
}
