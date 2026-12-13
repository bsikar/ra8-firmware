const k_bg_sram_base: usize = 0x22100000;
const k_bg_m33_signature: u32 = 0x33330033;
const k_bg_target_count: u32 = 1000;

const dualcore_bg_t = extern struct {
    counter: u32,
    done: u32,
    m33_sig: u32,
};

extern var g_ra8_ls_cpu1_stack_top: u32;
extern var g_ra8_ls_cpu1_data_start: u32;
extern var g_ra8_ls_cpu1_data_end: u32;
extern var g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern var g_ra8_ls_cpu1_bss_end: u32;

fn dualcore_bg() *volatile dualcore_bg_t {
    return @ptrFromInt(k_bg_sram_base);
}

fn cpu1_main() noreturn {
    const bg = dualcore_bg();
    bg.m33_sig = k_bg_m33_signature;
    asm volatile ("dsb" ::: .{ .memory = true });

    var i: u32 = 0;
    while (i < k_bg_target_count) : (i += 1) {
        bg.counter = bg.counter +% 1;
    }

    asm volatile ("dsb" ::: .{ .memory = true });
    bg.done = 1;

    while (true) {
        asm volatile ("nop");
    }
}

export fn cpu1_reset_handler() callconv(.c) noreturn {
    var dst: [*]volatile u32 = @ptrCast(&g_ra8_ls_cpu1_data_start);
    var src: [*]const u32 = @ptrCast(&g_ra8_ls_cpu1_data_load);
    const data_end: usize = @intFromPtr(&g_ra8_ls_cpu1_data_end);
    while (@intFromPtr(dst) < data_end) {
        dst[0] = src[0];
        dst += 1;
        src += 1;
    }

    var bss: [*]volatile u32 = @ptrCast(&g_ra8_ls_cpu1_bss_start);
    const bss_end: usize = @intFromPtr(&g_ra8_ls_cpu1_bss_end);
    while (@intFromPtr(bss) < bss_end) {
        bss[0] = 0;
        bss += 1;
    }

    cpu1_main();
}

fn cpu1_fault_handler() callconv(.c) noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

export const g_cpu1_vector_table: [8]*const anyopaque linksection(".cpu1_vectors") = .{
    @ptrCast(&g_ra8_ls_cpu1_stack_top),
    @ptrCast(&cpu1_reset_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
    @ptrCast(&cpu1_fault_handler),
};
