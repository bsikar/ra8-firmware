//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `if_ra8_rng`, the RA8 RSIP TRNG adapter behind `fw_if_rng`.

comptime {
    _ = @import("rng_ra8_abi");
}
