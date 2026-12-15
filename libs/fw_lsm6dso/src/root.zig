//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `fw_lsm6dso`. The driver membrane and the house-I2C
//! binder live in separate files, so each needs an explicit comptime reference
//! or its exports never reach the static library.

comptime {
    _ = @import("fw_lsm6dso_abi.zig");
    _ = @import("fw_lsm6dso_bind_abi.zig");
}
