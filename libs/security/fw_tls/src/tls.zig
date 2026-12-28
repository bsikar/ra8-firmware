//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig TLS 1.3 (RFC 8446), X.509 v3 verifier, session facade, and
//! RSIP/software crypto provider module exported by `fw_tls`.

pub const crypto = @import("internal/core/crypto.zig");
pub const crypto_api = @import("internal/core/crypto_api.zig");
pub const rsip_backend = @import("internal/core/rsip_backend.zig");
pub const asn1 = @import("internal/core/asn1.zig");
pub const x509 = @import("internal/core/x509.zig");
pub const x509_verify = @import("internal/core/x509_verify.zig");
pub const key_schedule = @import("internal/core/key_schedule.zig");
pub const record = @import("internal/core/record.zig");
pub const handshake = @import("internal/core/handshake.zig");
pub const mtls = @import("internal/core/mtls.zig");
pub const resumption = @import("internal/core/resumption.zig");
pub const client = @import("internal/core/client.zig");
pub const server = @import("internal/core/server.zig");
pub const cfg = @import("internal/cfg.zig");
pub const facade = @import("internal/facade.zig");
pub const mss = @import("internal/mss.zig");
pub const vocab = @import("internal/vocab.zig");

/// Direct Zig session API (zero `extern fn` / C-ABI indirection).
pub const abi = @import("tls_api.zig");

test {
    _ = crypto;
    _ = crypto_api;
    _ = rsip_backend;
    _ = asn1;
    _ = x509;
    _ = x509_verify;
    _ = key_schedule;
    _ = record;
    _ = handshake;
    _ = mtls;
    _ = resumption;
    _ = client;
    _ = server;
}
