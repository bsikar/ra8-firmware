//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `if_ra8_i2c`, the RA8 IIC adapter behind `fw_if_i2c`.

comptime {
    _ = @import("i2c_ra8_abi");
}
