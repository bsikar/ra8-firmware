//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `if_ra8_dma`, the RA8 DMAC0 adapter behind `fw_if_dma`.

comptime {
    _ = @import("dma_ra8_abi");
}
