const k_shim_lcg_mul: u32 = 1664525;
const k_shim_lcg_add: u32 = 1013904223;
const k_shim_seed: u32 = 0x1234ABCD;
const k_shim_top_shift: u5 = 24;

var s_rng_state: u32 = k_shim_seed;

pub export fn mbedtls_psa_external_get_random(_: ?*anyopaque, output: [*]u8, output_size: usize, output_length: *usize) callconv(.c) i32 {
    for (0..output_size) |i| {
        s_rng_state = s_rng_state *% k_shim_lcg_mul +% k_shim_lcg_add;
        output[i] = @truncate(s_rng_state >> k_shim_top_shift);
    }
    output_length.* = output_size;
    return 0;
}
