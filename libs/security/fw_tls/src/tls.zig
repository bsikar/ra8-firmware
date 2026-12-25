//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig TLS 1.3 (RFC 8446), X.509 v3 verifier, and RSIP/software crypto
//! module surface exported by `fw_tls` without pulling C-ABI log externs.

pub const crypto = @import("internal/core/crypto.zig");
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

pub const abi = struct {
    pub extern fn fw_tls_global_init() callconv(.c) u16;
    pub extern fn fw_tls_global_deinit() callconv(.c) u16;
    pub extern fn fw_tls_session_open(out_session: ?*?*anyopaque, config: ?*const anyopaque) callconv(.c) u16;
    pub extern fn fw_tls_session_close(session: ?*anyopaque) callconv(.c) u16;
    pub extern fn fw_tls_handshake(session: ?*anyopaque) callconv(.c) u16;
    pub extern fn fw_tls_send(session: ?*anyopaque, buf: ?[*]const u8, len: usize, out_sent: ?*usize) callconv(.c) u16;
    pub extern fn fw_tls_recv(session: ?*anyopaque, buf: ?[*]u8, len: usize, out_received: ?*usize) callconv(.c) u16;
    pub extern fn fw_tls_get_cipher_suite(session: ?*anyopaque, out_id: ?*u16, out_name: ?[*]u8, name_cap: usize) callconv(.c) u16;
    pub extern fn fw_tls_get_verify_result(session: ?*anyopaque, out_flags: ?*u32) callconv(.c) u16;
    pub extern fn fw_tls_mss_clamp(mtu: u16, out_mss: ?*u16) callconv(.c) u16;
};

test {
    _ = crypto;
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
