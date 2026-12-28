//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root module for `fw_tls` (pure Zig; no C-ABI exports).

pub const tls = @import("tls.zig");
pub const abi = tls.abi;
pub const crypto = tls.crypto;
pub const crypto_api = tls.crypto_api;
