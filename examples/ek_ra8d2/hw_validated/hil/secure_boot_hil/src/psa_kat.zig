//! Test-only deterministic RNG provider for tf-psa-crypto software backend.

const k_psa_success: i32 = 0;
const k_shim_lcg_mul: u32 = 1664525;
const k_shim_lcg_add: u32 = 1013904223;
const k_shim_seed: u32 = 0x1234ABCD;
const k_shim_top_shift: u5 = 24;

var s_rng_state: u32 = k_shim_seed;

export fn mbedtls_psa_external_get_random(
    context: ?*anyopaque,
    output: [*]u8,
    output_size: usize,
    output_length: *usize,
) callconv(.c) i32 {
    _ = context;
    var i: usize = 0;
    while (i < output_size) : (i += 1) {
        s_rng_state = (s_rng_state *% k_shim_lcg_mul) +% k_shim_lcg_add;
        output[i] = @as(u8, @intCast(s_rng_state >> k_shim_top_shift));
    }
    output_length.* = output_size;
    return k_psa_success;
}
