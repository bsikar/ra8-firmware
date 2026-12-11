//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `if_ra8_uart`, the RA8 SCI_B adapter behind `fw_if_uart`.

comptime {
    _ = @import("uart_ra8_abi");
}
