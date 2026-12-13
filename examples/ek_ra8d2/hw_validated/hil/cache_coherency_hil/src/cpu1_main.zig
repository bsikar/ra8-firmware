//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU1 (Cortex-M33) cache-coherency responder.
//! [Ring 1 / app] {World: NS}

const k_shared_addr: usize = 0x22100000;
const k_delta: u32 = 0x30ED;

const CacheCoherencyShared = extern struct {
    ping_seq: u32,
    pong_seq: u32,
    ping_payload: u32,
    pong_payload: u32,
};

extern var g_ra8_ls_cpu1_stack_top: u32;
extern var g_ra8_ls_cpu1_data_start: u32;
extern var g_ra8_ls_cpu1_data_end: u32;
extern var g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern var g_ra8_ls_cpu1_bss_end: u32;

inline fn sharedBlock() *volatile CacheCoherencyShared {
    return @ptrFromInt(k_shared_addr);
}

fn cpu1Main() noreturn {
    const shared = sharedBlock();
    var last_observed: u32 = 0;

    while (true) {
        while (shared.ping_seq == last_observed) {
            asm volatile ("nop");
        }
        last_observed = shared.ping_seq;

        const got = shared.ping_payload;
        shared.pong_payload = got +% k_delta;
        asm volatile ("dsb" ::: .{ .memory = true });
        shared.pong_seq = last_observed;
    }
}

pub export fn cpu1_reset_handler() callconv(.c) noreturn {
    const data: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_start));
    const load: [*]const volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_load));
    const data_words = (@intFromPtr(&g_ra8_ls_cpu1_data_end) - @intFromPtr(&g_ra8_ls_cpu1_data_start)) / 4;
    for (0..data_words) |i| {
        data[i] = load[i];
    }

    const bss: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_bss_start));
    const bss_words = (@intFromPtr(&g_ra8_ls_cpu1_bss_end) - @intFromPtr(&g_ra8_ls_cpu1_bss_start)) / 4;
    for (0..bss_words) |i| {
        bss[i] = 0;
    }

    cpu1Main();
}

fn faultHandler() callconv(.c) noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

pub export const g_cpu1_vector_table: [8]?*const anyopaque linksection(".cpu1_vectors") = .{
    @ptrCast(&g_ra8_ls_cpu1_stack_top),
    @ptrCast(&cpu1_reset_handler),
    @ptrCast(&faultHandler),
    @ptrCast(&faultHandler),
    @ptrCast(&faultHandler),
    @ptrCast(&faultHandler),
    @ptrCast(&faultHandler),
    @ptrCast(&faultHandler),
};
