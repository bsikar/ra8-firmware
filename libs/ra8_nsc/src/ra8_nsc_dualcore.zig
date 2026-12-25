//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers for dual-core M33 hold-page and M85 sleep handoff.

const builtin = @import("builtin");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const freestanding = builtin.os.tag == .freestanding;
const s_tag: [*:0]const u8 = "NSC_DC";

inline fn nullErr(msg: [*:0]const u8) abi.Err {
    abi.ra8_log_emit_error(s_tag, msg);
    return abi.k_ra8_err_null_ptr;
}

const k_dc_cpu1_mram_base: usize = 0x020C_0000;
const k_dc_cpu1_mram_end: usize = 0x0210_0000;
const k_dc_sram3_mbox_base: usize = 0x2218_0000;
const k_dc_cpu1_sram_lo: usize = 0x2219_0000;
const k_dc_cpu1_stack_top: usize = 0x221A_0000;
const k_dc_prcr_s_addr: usize = 0x4001_E3FA;
const k_dc_cpscu_bussara: usize = 0x4000_8100;
const k_dc_cpscu_bussarb: usize = 0x4000_8104;
const k_dc_cpscu_bussarc: usize = 0x4000_8110;
const k_dc_cpscu_mmpusara: usize = 0x4000_8130;
const k_dc_cpscu_mmpusarb: usize = 0x4000_8134;
const k_dc_cpscu_cpusar: usize = 0x4000_8170;
const k_dc_cpscu_ipcsar: usize = 0x4000_8610;
const k_dc_cpscu_ipcpar: usize = 0x4000_8614;
const k_dc_pmsar0_addr: usize = 0x4040_0D30;
const k_dc_pmsar6_addr: usize = 0x4040_0D48;

const k_dc_sram3_ns_boundary: u32 = 0x0018_0000;
const k_dc_sram_bank_sram3: u8 = 3;
const k_dc_prcr_open_prc4: u16 = 0xA510;
const k_dc_prcr_lock_all: u16 = 0xA500;
const k_dc_bussar_ns_masters: u32 = 0x0000_0001;
const k_dc_mmpusar_all_ns: u32 = 0xFFFF_FFFF;
const k_dc_cpusar_default: u32 = 0x0000_0000;
const k_dc_ipcsar_ch0_ch2_ns: u32 = 0x0005_0000;
const k_dc_ipcpar_priv_only: u32 = 0x0000_0000;
const k_dc_pmsar0_sw1_sw2_msk: u16 = 0x0300;
const k_dc_pmsar6_led1_msk: u16 = 0x0001;
const k_dc_ipc_ch_cpu1_to_0: u8 = 0;
const k_dc_ipc_ch_cpu0_to_1: u8 = 2;
const k_dc_mbox_words: u32 = 12;
const k_dc_max_wake_iters_cap: u32 = 4096;

const k_ra8_ipc_event_none: u32 = 0;
const k_ra8_ipc_event_irq0: u32 = 1;
const k_ra8_ipc_irq_event_0: u8 = 0;
const k_ra8_ipc_unit_ipc0: u8 = 0;
const k_ra8_isr_prio_default: u8 = 8;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_clock_hoco: u8 = 1;
const k_ra8_sleep_mode_sleep: u8 = 0;

const IpcCallback = fn (ctx: ?*anyopaque, channel: u8, event_id: u8) callconv(.c) void;

extern fn ra8_hw_dsb() callconv(.c) void;
extern fn ra8_sram_set_boundary(bank: u8, boundary: u32) callconv(.c) abi.Err;
extern fn ra8_cpu1_release(entry: ?*anyopaque, sp: ?*anyopaque) callconv(.c) abi.Err;
extern fn ra8_ipc_init(cfg: *const abi.IpcConfig) callconv(.c) abi.Err;
extern fn ra8_ipc_attach_event_handler(
    channel: u8,
    event_id: u8,
    cb: ?*const IpcCallback,
    ctx: ?*anyopaque,
) callconv(.c) abi.Err;
extern fn ra8_ipc_install_isr(unit: u8, prio: u8) callconv(.c) abi.Err;
extern fn ra8_ipc_send_event(channel: u8, event_id: u8) callconv(.c) abi.Err;
extern fn ra8_lpm_prcr_unlock() callconv(.c) abi.Err;
extern fn ra8_lpm_prcr_relock() callconv(.c) abi.Err;
extern fn ra8_lpm_init(cfg: *const abi.LpmConfig) callconv(.c) abi.Err;
extern fn ra8_lpm_set_clock_stop(clock: u8, stop: bool) callconv(.c) abi.Err;
extern fn ra8_lpm_enter_sleep(mode: u8) callconv(.c) abi.Err;

var s_ipc0_wake_flag: u32 = 0;
var s_lpm_ready: bool = false;

fn wakeFlagPtr() *volatile u32 {
    return @ptrCast(&s_ipc0_wake_flag);
}

fn hwDsb() void {
    if (freestanding) {
        asm volatile ("dsb 0xF" ::: .{ .memory = true });
    } else {
        ra8_hw_dsb();
    }
}

fn mmioRead16(addr: usize) u16 {
    const p: *const volatile u16 = @ptrFromInt(addr);
    return p.*;
}

fn mmioWrite16(addr: usize, val: u16) void {
    const p: *volatile u16 = @ptrFromInt(addr);
    p.* = val;
}

fn mmioWrite32(addr: usize, val: u32) void {
    const p: *volatile u32 = @ptrFromInt(addr);
    p.* = val;
}

fn prcrSarOpen() void {
    mmioWrite16(k_dc_prcr_s_addr, k_dc_prcr_open_prc4);
    hwDsb();
}

fn prcrSarClose() void {
    mmioWrite16(k_dc_prcr_s_addr, k_dc_prcr_lock_all);
    hwDsb();
}

fn validateCpu1Image(mram_base: usize, stack_top: usize) abi.Err {
    if (mram_base != k_dc_cpu1_mram_base) return abi.k_ra8_err_invalid_arg;
    if (stack_top != k_dc_cpu1_stack_top) return abi.k_ra8_err_invalid_arg;

    const vec: [*]const volatile u32 = @ptrFromInt(mram_base);
    const sp: usize = vec[0];
    const rst: usize = vec[1] & ~@as(usize, 1);
    const sp_ok = sp > k_dc_cpu1_sram_lo and sp <= stack_top and (sp & 7) == 0;
    const rst_ok = rst >= k_dc_cpu1_mram_base and rst < k_dc_cpu1_mram_end;
    if (!sp_ok or !rst_ok) return abi.k_ra8_err_not_supported;
    return abi.k_ra8_ok;
}

fn ipc0WakeCb(ctx: ?*anyopaque, channel: u8, event_id: u8) callconv(.c) void {
    _ = ctx;
    _ = channel;
    _ = event_id;
    wakeFlagPtr().* = 1;
}

fn armIpc() abi.Err {
    const rx_cfg = abi.IpcConfig{
        .channel = k_dc_ipc_ch_cpu1_to_0,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = k_ra8_ipc_event_irq0,
    };
    const tx_cfg = abi.IpcConfig{
        .channel = k_dc_ipc_ch_cpu0_to_1,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = k_ra8_ipc_event_none,
    };

    var err = ra8_ipc_init(&rx_cfg);
    if (err != abi.k_ra8_ok) return err;
    err = ra8_ipc_init(&tx_cfg);
    if (err != abi.k_ra8_ok) return err;
    err = ra8_ipc_attach_event_handler(k_dc_ipc_ch_cpu1_to_0, k_ra8_ipc_irq_event_0, &ipc0WakeCb, null);
    if (err != abi.k_ra8_ok) return err;
    return ra8_ipc_install_isr(k_ra8_ipc_unit_ipc0, k_ra8_isr_prio_default);
}

fn configureSecurity() abi.Err {
    prcrSarOpen();
    const err = ra8_sram_set_boundary(k_dc_sram_bank_sram3, k_dc_sram3_ns_boundary);
    if (err == abi.k_ra8_ok) {
        mmioWrite32(k_dc_cpscu_bussara, k_dc_bussar_ns_masters);
        mmioWrite32(k_dc_cpscu_bussarb, k_dc_bussar_ns_masters);
        mmioWrite32(k_dc_cpscu_bussarc, k_dc_bussar_ns_masters);
        mmioWrite32(k_dc_cpscu_cpusar, k_dc_cpusar_default);
        mmioWrite32(k_dc_cpscu_mmpusara, k_dc_mmpusar_all_ns);
        mmioWrite32(k_dc_cpscu_mmpusarb, k_dc_mmpusar_all_ns);
        mmioWrite32(k_dc_cpscu_ipcsar, k_dc_ipcsar_ch0_ch2_ns);
        mmioWrite32(k_dc_cpscu_ipcpar, k_dc_ipcpar_priv_only);
        mmioWrite16(k_dc_pmsar6_addr, mmioRead16(k_dc_pmsar6_addr) | k_dc_pmsar6_led1_msk);
    }
    prcrSarClose();
    return err;
}

fn setSwitchesNs(allow_ns: bool) void {
    prcrSarOpen();
    var val = mmioRead16(k_dc_pmsar0_addr);
    if (allow_ns) {
        val |= k_dc_pmsar0_sw1_sw2_msk;
    } else {
        val &= ~k_dc_pmsar0_sw1_sw2_msk;
    }
    mmioWrite16(k_dc_pmsar0_addr, val);
    _ = mmioRead16(k_dc_pmsar0_addr);
    prcrSarClose();
}

fn ensureLpmReady() abi.Err {
    if (s_lpm_ready) return abi.k_ra8_ok;
    var err = ra8_lpm_prcr_unlock();
    if (err != abi.k_ra8_ok) return err;
    const cfg = abi.LpmConfig{
        .opa_bus_keep = true,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
    };
    err = ra8_lpm_init(&cfg);
    _ = ra8_lpm_prcr_relock();
    if (err == abi.k_ra8_ok) s_lpm_ready = true;
    return err;
}

fn setHocoStop(stop: bool) abi.Err {
    var err = ra8_lpm_prcr_unlock();
    if (err != abi.k_ra8_ok) return err;
    err = ra8_lpm_set_clock_stop(k_ra8_lpm_clock_hoco, stop);
    _ = ra8_lpm_prcr_relock();
    return err;
}

fn startM33(cpu1_mram_base: usize, cpu1_stack_top: usize) callconv(.c) abi.Err {
    var err = validateCpu1Image(cpu1_mram_base, cpu1_stack_top);
    if (err != abi.k_ra8_ok) return err;
    err = armIpc();
    if (err != abi.k_ra8_ok) return err;
    err = configureSecurity();
    if (err != abi.k_ra8_ok) return err;

    const mbox: [*]volatile u32 = @ptrFromInt(k_dc_sram3_mbox_base);
    var i: u32 = 0;
    while (i < k_dc_mbox_words) : (i += 1) {
        mbox[i] = 0;
    }

    wakeFlagPtr().* = 0;
    hwDsb();
    return ra8_cpu1_release(@ptrFromInt(cpu1_mram_base), @ptrFromInt(cpu1_stack_top));
}

fn parkM85(max_wake_iters: u32, out_woken: ?*u32) callconv(.c) abi.Err {
    const woken_ptr = out_woken orelse return nullErr("park_m85: out_woken");
    if (max_wake_iters < 1 or max_wake_iters > k_dc_max_wake_iters_cap) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(woken_ptr, @sizeOf(u32))) return abi.k_ra8_err_invalid_arg;

    woken_ptr.* = 0;
    var err = ensureLpmReady();
    if (err != abi.k_ra8_ok) return err;

    setSwitchesNs(true);
    const stop_err = setHocoStop(true);
    if (stop_err == abi.k_ra8_ok) {
        err = ra8_lpm_prcr_unlock();
        if (err == abi.k_ra8_ok) {
            var iter: u32 = 0;
            while (iter < max_wake_iters) : (iter += 1) {
                if (wakeFlagPtr().* != 0) {
                    woken_ptr.* = 1;
                    wakeFlagPtr().* = 0;
                    break;
                }
                err = ra8_lpm_enter_sleep(k_ra8_sleep_mode_sleep);
                if (err != abi.k_ra8_ok) break;
                if (wakeFlagPtr().* != 0) {
                    woken_ptr.* = 1;
                    wakeFlagPtr().* = 0;
                    break;
                }
            }
            _ = ra8_lpm_prcr_relock();
        }
        _ = setHocoStop(false);
    } else {
        err = stop_err;
    }

    setSwitchesNs(false);
    return err;
}

fn notifyCpu1() callconv(.c) abi.Err {
    hwDsb();
    return ra8_ipc_send_event(k_dc_ipc_ch_cpu0_to_1, k_ra8_ipc_irq_event_0);
}

comptime {
    cmse.exportVeneer("ra8_nsc_dualcore_start_m33", &startM33, .u16_err);
    cmse.exportVeneer("ra8_nsc_dualcore_park_m85", &parkM85, .u16_err);
    cmse.exportVeneer("ra8_nsc_dualcore_notify_cpu1", &notifyCpu1, .u16_err);
}
