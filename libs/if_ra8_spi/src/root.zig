//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `if_ra8_spi`, the RA8 SPI_B adapter behind `fw_if_spi`.

comptime {
    _ = @import("spi_ra8_abi");
}
