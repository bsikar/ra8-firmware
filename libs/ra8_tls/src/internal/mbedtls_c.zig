//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig Mbed TLS 4.x ABI declarations implemented by `ra8_zig_tls_mbedtls`
//! and `ra8_zig_tls_compat`.

pub const c = struct {
    pub const mbedtls_x509_buf = extern struct {
        tag: c_int = 0,
        len: usize = 0,
        p: ?[*]u8 = null,
    };
    pub const mbedtls_x509_crt = extern struct {
        raw: mbedtls_x509_buf = .{},
        opaque_bytes: [2048]u8 = @splat(0),
    };
    pub const mbedtls_ssl_context = extern struct {
        opaque_words: [8]u64 = @splat(0),
    };
    pub const mbedtls_ssl_config = extern struct {
        opaque_words: [16]u64 = @splat(0),
    };

    pub const SendFn = *const fn (?*anyopaque, [*c]const u8, usize) callconv(.c) c_int;
    pub const RecvFn = *const fn (?*anyopaque, [*c]u8, usize) callconv(.c) c_int;
    pub const RecvTimeoutFn = *const fn (?*anyopaque, [*c]u8, usize, u32) callconv(.c) c_int;

    pub const PSA_SUCCESS: i32 = 0;
    pub const MBEDTLS_ERR_SSL_WANT_READ: c_int = -0x6900;
    pub const MBEDTLS_ERR_SSL_WANT_WRITE: c_int = -0x6880;
    pub const MBEDTLS_ERR_SSL_INTERNAL_ERROR: c_int = -0x6C00;
    pub const MBEDTLS_ERR_SSL_PEER_CLOSE_NOTIFY: c_int = -0x7880;

    pub const MBEDTLS_SSL_IS_CLIENT: c_int = 0;
    pub const MBEDTLS_SSL_TRANSPORT_STREAM: c_int = 0;
    pub const MBEDTLS_SSL_PRESET_DEFAULT: c_int = 0;

    pub const MBEDTLS_SSL_VERIFY_NONE: c_int = 0;
    pub const MBEDTLS_SSL_VERIFY_OPTIONAL: c_int = 1;
    pub const MBEDTLS_SSL_VERIFY_REQUIRED: c_int = 2;

    pub extern fn psa_crypto_init() callconv(.c) i32;
    pub extern fn mbedtls_ssl_conf_authmode(*mbedtls_ssl_config, c_int) callconv(.c) void;
    pub extern fn mbedtls_x509_crt_init(*mbedtls_x509_crt) callconv(.c) void;
    pub extern fn mbedtls_x509_crt_free(*mbedtls_x509_crt) callconv(.c) void;
    pub extern fn mbedtls_x509_crt_parse(*mbedtls_x509_crt, [*]const u8, usize) callconv(.c) c_int;
    pub extern fn mbedtls_ssl_conf_ca_chain(*mbedtls_ssl_config, *mbedtls_x509_crt, ?*anyopaque) callconv(.c) void;
    pub extern fn mbedtls_ssl_init(*mbedtls_ssl_context) callconv(.c) void;
    pub extern fn mbedtls_ssl_free(*mbedtls_ssl_context) callconv(.c) void;
    pub extern fn mbedtls_ssl_config_init(*mbedtls_ssl_config) callconv(.c) void;
    pub extern fn mbedtls_ssl_config_free(*mbedtls_ssl_config) callconv(.c) void;
    pub extern fn mbedtls_ssl_config_defaults(*mbedtls_ssl_config, c_int, c_int, c_int) callconv(.c) c_int;
    pub extern fn mbedtls_ssl_setup(*mbedtls_ssl_context, *const mbedtls_ssl_config) callconv(.c) c_int;
    pub extern fn mbedtls_ssl_set_hostname(*mbedtls_ssl_context, [*:0]const u8) callconv(.c) c_int;
    pub extern fn mbedtls_ssl_set_bio(*mbedtls_ssl_context, ?*anyopaque, ?SendFn, ?RecvFn, ?RecvTimeoutFn) callconv(.c) void;
    pub extern fn mbedtls_ssl_handshake(*mbedtls_ssl_context) callconv(.c) c_int;
    pub extern fn mbedtls_ssl_write(*mbedtls_ssl_context, [*]const u8, usize) callconv(.c) c_int;
    pub extern fn mbedtls_ssl_read(*mbedtls_ssl_context, [*]u8, usize) callconv(.c) c_int;
    pub extern fn mbedtls_ssl_get_ciphersuite(*mbedtls_ssl_context) callconv(.c) ?[*:0]const u8;
    pub extern fn mbedtls_ssl_get_ciphersuite_id_from_ssl(*mbedtls_ssl_context) callconv(.c) c_int;
    pub extern fn mbedtls_ssl_get_verify_result(*mbedtls_ssl_context) callconv(.c) u32;
};

pub const psa_success = c.PSA_SUCCESS;
pub const want_read = c.MBEDTLS_ERR_SSL_WANT_READ;
pub const want_write = c.MBEDTLS_ERR_SSL_WANT_WRITE;
pub const internal_error = c.MBEDTLS_ERR_SSL_INTERNAL_ERROR;
pub const peer_close_notify = c.MBEDTLS_ERR_SSL_PEER_CLOSE_NOTIFY;
pub const is_client = c.MBEDTLS_SSL_IS_CLIENT;
pub const transport_stream = c.MBEDTLS_SSL_TRANSPORT_STREAM;
pub const preset_default = c.MBEDTLS_SSL_PRESET_DEFAULT;
pub const verify_none = c.MBEDTLS_SSL_VERIFY_NONE;
pub const verify_optional = c.MBEDTLS_SSL_VERIFY_OPTIONAL;
pub const verify_required = c.MBEDTLS_SSL_VERIFY_REQUIRED;
