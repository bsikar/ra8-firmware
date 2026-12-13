//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding bounded-buffer Zig crypto provider, RSIP hardware hooks,
//! ASN.1 DER / X.509 v3 verifier, and RFC 8446 TLS 1.3 stack.

pub const crypto = @import("crypto.zig");
pub const rsip_backend = @import("rsip_backend.zig");
pub const asn1 = @import("asn1.zig");
pub const x509 = @import("x509.zig");
pub const x509_verify = @import("x509_verify.zig");
pub const key_schedule = @import("key_schedule.zig");
pub const record = @import("record.zig");
pub const handshake = @import("handshake.zig");
pub const client = @import("client.zig");
pub const server = @import("server.zig");

test {
    _ = crypto;
    _ = rsip_backend;
    _ = asn1;
    _ = x509;
    _ = x509_verify;
    _ = key_schedule;
    _ = record;
    _ = handshake;
    _ = client;
    _ = server;
}
