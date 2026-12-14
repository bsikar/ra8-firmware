//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for the consolidated pure-Zig `ra8_tls` library.
//! Referencing `abi` keeps the ten exported `ra8_tls_*` C entry points
//! reachable to linkers consuming static library `ra8_tls`.

const tls = @import("tls.zig");

pub const abi = @import("ra8_tls_abi.zig");

pub const crypto = tls.crypto;
pub const rsip_backend = tls.rsip_backend;
pub const asn1 = tls.asn1;
pub const x509 = tls.x509;
pub const x509_verify = tls.x509_verify;
pub const key_schedule = tls.key_schedule;
pub const record = tls.record;
pub const handshake = tls.handshake;
pub const client = tls.client;
pub const server = tls.server;

comptime {
    _ = abi;
}
