//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85) ping-pong demo against CPU1 (Cortex-M33).
//! [Ring 1 / app] {World: NS}

const k_ra8_ok: u16 = 0;
const k_shared_addr: usize = 0x22100000;
const k_magic_ping: u32 = 0x1234;
const k_magic_pong: u32 = 0x4321;
const k_poll_budget: u32 = 2000000;
const k_err_none: u32 = 0xFFFFFFFF;

const Cpu1PingpongShared = extern struct {
    ping_seq: u32,
    pong_seq: u32,
    ping_payload: u32,
    pong_payload: u32,
};

pub export var g_cpu1_pingpong_match: u32 = 0;
pub export var g_cpu1_pingpong_mismatch: u32 = 0;
pub export var g_cpu1_pingpong_step: u32 = 0;
pub export var g_cpu1_pingpong_release_err: u32 = k_err_none;

extern var g_ra8_ls_cpu1_mram_start: u32;
extern var g_ra8_ls_cpu1_stack_top: u32;

extern fn ra8_cpu1_release(vtor_addr: ?*const u32, sp_addr: ?*const u32) callconv(.c) u16;

inline fn sharedBlock() *volatile Cpu1PingpongShared {
    return @ptrFromInt(k_shared_addr);
}

fn waitForPong(shared: *const volatile Cpu1PingpongShared, target: u32) bool {
    var i: u32 = 0;
    while (i < k_poll_budget) : (i += 1) {
        if (shared.pong_seq == target) return true;
    }
    return false;
}

pub export fn main() callconv(.c) void {
    const shared = sharedBlock();
    shared.ping_seq = 0;
    shared.pong_seq = 0;
    shared.ping_payload = 0;
    shared.pong_payload = 0;
    asm volatile ("dsb" ::: .{ .memory = true });

    @as(*volatile u32, @ptrCast(&g_cpu1_pingpong_step)).* = 1;
    const err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    @as(*volatile u32, @ptrCast(&g_cpu1_pingpong_release_err)).* = err;
    @as(*volatile u32, @ptrCast(&g_cpu1_pingpong_step)).* = 2;
    if (err != k_ra8_ok) {
        while (true) {
            asm volatile ("nop");
        }
    }

    @as(*volatile u32, @ptrCast(&g_cpu1_pingpong_step)).* = 3;
    var next_seq: u32 = 1;

    while (true) {
        @as(*volatile u32, @ptrCast(&g_cpu1_pingpong_step)).* = 4;
        shared.ping_payload = k_magic_ping;
        asm volatile ("dsb" ::: .{ .memory = true });
        shared.ping_seq = next_seq;

        if (!waitForPong(shared, next_seq)) {
            const p: *volatile u32 = @ptrCast(&g_cpu1_pingpong_mismatch);
            p.* +%= 1;
            next_seq +%= 1;
            continue;
        }
        if (shared.pong_payload != k_magic_pong) {
            const p: *volatile u32 = @ptrCast(&g_cpu1_pingpong_mismatch);
            p.* +%= 1;
            next_seq +%= 1;
            continue;
        }
        const p: *volatile u32 = @ptrCast(&g_cpu1_pingpong_match);
        p.* +%= 1;
        next_seq +%= 1;
    }
}
