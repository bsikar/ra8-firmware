//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Per-app secure-boot wiring for cpu1_pingpong_ipc.
//! [Ring 1 / Boot] {World: S}

const boot_options = @import("boot_options");
const tz = @import("ra8_tz_secure_boot");

const k_ra8_ok: u32 = 0;
const k_ra8_err_invalid_state: u32 = 0x104;

const k_ns_vector_table_addr: usize = 0x12080000;

const k_prcr_s_addr: usize = 0x4001E3FA;
const k_prcr_unlock_lpm_sar: u16 = 0xA512;
const k_prcr_lock_all: u16 = 0xA500;

const Ra8TzIpcTargetAttr = extern struct {
    world: u8 = 0,
    access: u8 = 0,
};

const Ra8TzIpcAttribution = extern struct {
    target: [8]Ra8TzIpcTargetAttr = @splat(.{}),
};

extern const g_ra8_ls_cpu1_mram_start: u32;
extern const g_ra8_ls_cpu1_stack_top: u32;

const ra8_tz_secure_boot_sau_init = tz.abi.ra8_tz_secure_boot_sau_init;
fn ra8_tz_secure_boot_get_step() u8 {
    return tz.abi.ra8_tz_secure_boot_get_step();
}
fn ra8_tz_ipc_attribution_cpu1_pingpong(out_cfg: *Ra8TzIpcAttribution) u16 {
    return tz.abi.ra8_tz_ipc_attribution_cpu1_pingpong(@ptrCast(@alignCast(out_cfg)));
}
fn ra8_tz_secure_boot_security_init_map(cfg: *const Ra8TzIpcAttribution) u16 {
    return tz.abi.ra8_tz_secure_boot_security_init_map(@ptrCast(@alignCast(cfg)));
}
const ra8_tz_secure_boot_jump_ns = tz.abi.ra8_tz_secure_boot_jump_ns;
extern fn ra8_cpu1_release(entry_addr: *const anyopaque, sp: *const anyopaque) callconv(.c) u16;
extern fn ra8_log_emit_error_val(tag: [*:0]const u8, msg: [*:0]const u8, val: u32) callconv(.c) void;

pub export var g_cpu1_pingpong_ipc_ipcsar_post: u32 = 0;
pub export var g_cpu1_pingpong_ipc_tz_step: u8 = 0;
pub export var g_cpu1_pingpong_ipc_cpu1_release_err: u32 = 0xFFFFFFFF;

fn write32(addr: usize, val: u32) void {
    @as(*volatile u32, @ptrFromInt(addr)).* = val;
}

fn read32(addr: usize) u32 {
    return @as(*volatile u32, @ptrFromInt(addr)).*;
}

fn write16(addr: usize, val: u16) void {
    @as(*volatile u16, @ptrFromInt(addr)).* = val;
}

fn releaseCpu1() void {
    const rel_post: *volatile u32 = &g_cpu1_pingpong_ipc_cpu1_release_err;
    rel_post.* = 0xDEADBEEF;

    var rel_err: u32 = k_ra8_err_invalid_state;
    write16(k_prcr_s_addr, k_prcr_unlock_lpm_sar);
    write32(0x40008100, 0x00000001); // BUSSARA
    write32(0x40008104, 0x00000001); // BUSSARB
    write32(0x40008110, 0x00000001); // BUSSARC
    write32(0x40008170, 0x00000000); // CPUSAR
    write32(0x40008130, 0xFFFFFFFF); // MMPUSARA
    write32(0x40008134, 0xFFFFFFFF); // MMPUSARB

    rel_err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    write16(k_prcr_s_addr, k_prcr_lock_all);

    rel_post.* = rel_err;
}

export fn ra8_trustzone_init() callconv(.c) void {
    const step_post: *volatile u8 = &g_cpu1_pingpong_ipc_tz_step;
    const ipcsar_post: *volatile u32 = &g_cpu1_pingpong_ipc_ipcsar_post;

    if (!boot_options.trust_zone) {
        step_post.* = 0;
        ipcsar_post.* = 0;
        return;
    }

    const err = ra8_tz_secure_boot_sau_init();
    if (err != k_ra8_ok) {
        ra8_log_emit_error_val("CPU1IPC", "sau_init failed", err);
        step_post.* = ra8_tz_secure_boot_get_step();
        return;
    }

    var ipc_map: Ra8TzIpcAttribution = .{};
    const map_err = ra8_tz_ipc_attribution_cpu1_pingpong(&ipc_map);
    if (map_err != k_ra8_ok) {
        ra8_log_emit_error_val("CPU1IPC", "ipc attribution map failed", map_err);
        step_post.* = ra8_tz_secure_boot_get_step();
        return;
    }

    const sec_err = ra8_tz_secure_boot_security_init_map(&ipc_map);
    if (sec_err != k_ra8_ok) {
        ra8_log_emit_error_val("CPU1IPC", "security_init failed", sec_err);
        step_post.* = ra8_tz_secure_boot_get_step();
        return;
    }

    ipcsar_post.* = read32(0x40008610);
    step_post.* = ra8_tz_secure_boot_get_step();

    releaseCpu1();

    const ns_vt: [*]const u32 = @ptrFromInt(k_ns_vector_table_addr);
    const jump_err = ra8_tz_secure_boot_jump_ns(ns_vt);
    if (jump_err != k_ra8_ok) {
        ra8_log_emit_error_val("CPU1IPC", "jump_ns denied", jump_err);
        step_post.* = ra8_tz_secure_boot_get_step();
        return;
    }
}
