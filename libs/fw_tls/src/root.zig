//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for the consolidated pure-Zig `fw_tls` library.
//! Referencing `abi` keeps the ten exported `ra8_tls_*` C entry points
//! reachable to linkers consuming static library `fw_tls`.

pub const abi = @import("fw_tls_abi.zig");

comptime {
    _ = abi;
}
