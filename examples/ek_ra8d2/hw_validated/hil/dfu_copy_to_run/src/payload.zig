const k_payload_probe_sentinel: usize = 0x22010000;
const k_payload_probe_counter: usize = 0x22010004;
const k_payload_sentinel_value: u32 = 0x9710C0DE;

extern var g_ra8_ls_stack_top: u32;

export fn payload_reset() callconv(.c) noreturn {
    const sentinel: *volatile u32 = @ptrFromInt(k_payload_probe_sentinel);
    sentinel.* = k_payload_sentinel_value;
    const counter: *volatile u32 = @ptrFromInt(k_payload_probe_counter);
    counter.* = 0;
    while (true) {
        counter.* = counter.* +% 1;
    }
}

export const s_vectors: [2]*const anyopaque linksection(".vectors") = .{
    @ptrCast(&g_ra8_ls_stack_top),
    @ptrCast(&payload_reset),
};
