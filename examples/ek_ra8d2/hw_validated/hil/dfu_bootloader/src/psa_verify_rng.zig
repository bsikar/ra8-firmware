const PSA_ERROR_INSUFFICIENT_ENTROPY: i32 = -148;

pub fn mbedtls_psa_external_get_random(
    context: ?*anyopaque,
    output: ?[*]u8,
    output_size: usize,
    output_length: ?*usize,
) callconv(.c) i32 {
    _ = context;
    _ = output;
    _ = output_size;
    if (output_length) |ptr| {
        ptr.* = 0;
    }
    return PSA_ERROR_INSUFFICIENT_ENTROPY;
}

pub fn mbedtls_ms_time() callconv(.c) u64 {
    return 0;
}
