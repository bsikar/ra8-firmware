//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the core RA8D2 MRAM driver (RA8FW-1529).
//! Owns g_flash_rt, g_flash_tag, internal cross-TU helpers (ra8_flash_internal.h),
//! and the SRAM-resident Code-MRAM block programming path.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const flash = @import("internal/flash.zig");

const ok = common.k_ra8_ok;
const hosted = common.hosted;
const sram_text = if (builtin.os.tag == .freestanding)
    ".sram_text"
else if (builtin.object_format == .macho)
    "__TEXT,__text"
else
    ".text";

const seam = struct {
    extern fn ra8_fake_mmio_poll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool;
};

extern fn ra8_log_emit_warn(tag: [*:0]const u8, message: [*:0]const u8) void;

pub export var g_flash_tag: [*:0]const u8 = "FLASH";
pub export var g_flash_rt: flash.Runtime = .{
    .cb = null,
    .user_ctx = null,
    .initialized = false,
    .prefetch_on = false,
    .win_low = 0,
    .win_high = 0,
};

var maci_cmd8_log: [flash.maci_log_cap]u8 = @splat(0);
var maci_cmd8_len: u32 = 0;
var maci_cmd16_log: [flash.maci_log_cap]u16 = @splat(0);
var maci_cmd16_len: u32 = 0;

fn maciLogReset() callconv(.c) void {
    maci_cmd8_len = 0;
    maci_cmd16_len = 0;
}

comptime {
    if (hosted) {
        @export(&maci_cmd8_log, .{ .name = "g_ra8_flash_maci_cmd8_log" });
        @export(&maci_cmd8_len, .{ .name = "g_ra8_flash_maci_cmd8_len" });
        @export(&maci_cmd16_log, .{ .name = "g_ra8_flash_maci_cmd16_log" });
        @export(&maci_cmd16_len, .{ .name = "g_ra8_flash_maci_cmd16_len" });
        @export(&maciLogReset, .{ .name = "ra8_flash_internal_maci_log_reset" });
    }
}

inline fn mramReg8(off: u16) *volatile u8 {
    return @ptrFromInt(flash.regAddr(off));
}

inline fn mramReg16(off: u16) *volatile u16 {
    return @ptrFromInt(flash.regAddr(off));
}

inline fn mramReg32(off: u16) *volatile u32 {
    return @ptrFromInt(flash.regAddr(off));
}

inline fn pollWaitBufferReady(limit: u32) u16 {
    const reg = mramReg8(flash.off_mrcps);
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if (flash.bufferReady(reg.*)) return ok;
    }
    return common.k_ra8_err_hw_timeout;
}

inline fn pollWaitCommitDone(limit: u32) u16 {
    const reg = mramReg8(flash.off_mrcps);
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if (flash.commitDone(reg.*)) return ok;
    }
    return common.k_ra8_err_hw_timeout;
}

inline fn setPrefetchInline(enable: bool) void {
    mramReg8(flash.off_mrcpfb).* = if (enable) 1 else 0;
    g_flash_rt.prefetch_on = enable;
}

inline fn setHspModeInline(enable: bool) void {
    mramReg8(flash.off_mrpsc).* = if (enable) flash.mrpsc_mhspen else 0;
}

inline fn setProgramGateInline(world: u8, enable: bool) void {
    const gate = flash.programGateReg(world, enable);
    mramReg16(gate.off).* = gate.value;
}

fn nullPtr(msg: [*:0]const u8) u16 {
    common.ra8_log_emit_error(g_flash_tag, msg);
    return common.k_ra8_err_null_ptr;
}

fn pollEntryMask(write_val: u16, mask: u16, expect_set: bool) u16 {
    const entry_reg = mramReg16(flash.off_mentryr);
    entry_reg.* = write_val;
    var i: u32 = 0;
    while (i < flash.pe_spin_limit) : (i += 1) {
        const cond = ((entry_reg.* & mask) != 0) == expect_set;
        if (if (hosted) seam.ra8_fake_mmio_poll(entry_reg, i, cond) else cond) return ok;
    }
    return common.k_ra8_err_hw_timeout;
}

export fn priv_ra8_flash_internal_wait_buffer_ready_call(limit: u32) u16 {
    return pollWaitBufferReady(limit);
}

export fn priv_ra8_flash_internal_wait_commit_done_call(limit: u32) u16 {
    return pollWaitCommitDone(limit);
}

export fn priv_ra8_flash_internal_wait_mrdy(limit: u32) u16 {
    const reg = mramReg32(flash.off_mstatr);
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if ((reg.* & flash.mstatr_mrdy) != 0) return ok;
    }
    return common.k_ra8_err_hw_timeout;
}

export fn priv_ra8_flash_internal_set_prefetch(enable: bool) void {
    setPrefetchInline(enable);
}

export fn priv_ra8_flash_internal_maci_cmd8(byte: u8) void {
    @as(*volatile u8, @ptrFromInt(flash.mram_cmd_base)).* = byte;
    if (comptime hosted) {
        if (maci_cmd8_len < flash.maci_log_cap) {
            maci_cmd8_log[maci_cmd8_len] = byte;
            maci_cmd8_len += 1;
        }
    }
}

export fn priv_ra8_flash_internal_maci_cmd16(half: u16) void {
    @as(*volatile u16, @ptrFromInt(flash.mram_cmd_base)).* = half;
    if (comptime hosted) {
        if (maci_cmd16_len < flash.maci_log_cap) {
            maci_cmd16_log[maci_cmd16_len] = half;
            maci_cmd16_len += 1;
        }
    }
}

export fn priv_ra8_flash_internal_window_allows_pure(addr: usize, len: u32, win_low: usize, win_high: usize) bool {
    return flash.windowAllows(addr, len, win_low, win_high);
}

export fn priv_ra8_flash_internal_window_allows(addr: usize, len: u32) bool {
    return flash.windowAllows(addr, len, g_flash_rt.win_low, g_flash_rt.win_high);
}

export fn ra8_flash_init(cfg_opt: ?*const flash.Cfg) u16 {
    const cfg = cfg_opt orelse return nullPtr("cfg must not be nullptr");
    if (!flash.validateInitFreq(cfg.mrcfreq_mhz, cfg.mrefreq_mhz)) {
        return common.k_ra8_err_invalid_arg;
    }
    setPrefetchInline(false);
    mramReg32(flash.off_mrcfreq).* = flash.mrcfreqWord(cfg.mrcfreq_mhz);
    mramReg32(flash.off_mrefreq).* = flash.mrefreqWord(cfg.mrefreq_mhz);
    mramReg16(flash.off_mrceecc).* = flash.mrceeccWord(cfg.ecc_encoder_enable);
    mramReg16(flash.off_mrcdecc).* = flash.mrcdeccWord(cfg.ecc_decoder_enable);
    setPrefetchInline(cfg.prefetch_en);
    setProgramGateInline(flash.world_ns, false);
    setProgramGateInline(flash.world_s, false);
    setHspModeInline(false);
    mramReg8(flash.off_mrcps).* = flash.mrcps_errors;
    mramReg8(flash.off_mrcraes).* = 0;
    mramReg8(flash.off_mreraes).* = 0;
    g_flash_rt.initialized = true;
    g_flash_rt.cb = null;
    g_flash_rt.user_ctx = null;
    common.ra8_log_emit_info_val(g_flash_tag, "flash_init mrcfreq", @as(u32, cfg.mrcfreq_mhz));
    return ok;
}

export fn ra8_flash_deinit() u16 {
    setProgramGateInline(flash.world_ns, false);
    setProgramGateInline(flash.world_s, false);
    setHspModeInline(false);
    mramReg16(flash.off_mentryr).* = flash.mentryr_read_mode;
    mramReg8(flash.off_mrcps).* = flash.mrcps_errors;
    setPrefetchInline(true);
    g_flash_rt.initialized = false;
    g_flash_rt.cb = null;
    g_flash_rt.user_ctx = null;
    return ok;
}

export fn ra8_flash_get_status(out_opt: ?*u8) u16 {
    const out = out_opt orelse return nullPtr("out_status must not be nullptr");
    out.* = mramReg8(flash.off_mrcps).*;
    return ok;
}

export fn ra8_flash_get_extended_status(out_opt: ?*flash.StatusExt) u16 {
    const out = out_opt orelse return nullPtr("out must not be nullptr");
    out.mrcps = mramReg8(flash.off_mrcps).*;
    out.mastat = mramReg8(flash.off_mastat).*;
    out.mrezs = mramReg8(flash.off_mrezs).*;
    out.mcmdr = mramReg16(flash.off_mcmdr).*;
    out.mstatr = mramReg32(flash.off_mstatr).*;
    return ok;
}

export fn ra8_flash_clear_status(mask: u8) u16 {
    if ((mask & ~flash.mrcps_errors) != 0) return common.k_ra8_err_invalid_arg;
    mramReg8(flash.off_mrcps).* = mask;
    return ok;
}

export fn ra8_flash_set_rww_disable(disable: bool) u16 {
    setPrefetchInline(!disable);
    return ok;
}

fn waitCommitDoneSram(limit: u32) linksection(sram_text) u16 {
    return pollWaitCommitDone(limit);
}

fn programWindowSram(mram_addr: u32, src: [*]const u8, len: u32, world: u8) linksection(sram_text) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    const saved_prefetch = g_flash_rt.prefetch_on;

    setPrefetchInline(false);
    setHspModeInline(true);
    setProgramGateInline(world, true);

    const dst: [*]volatile u8 = @ptrFromInt(@as(usize, mram_addr));
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        dst[i] = src[i];
    }

    common.dsb();
    mramReg16(flash.off_mrcflr).* = flash.mrcflr_key_flush;

    const err = waitCommitDoneSram(flash.busy_spin_limit);
    setProgramGateInline(world, false);
    setHspModeInline(false);
    setPrefetchInline(saved_prefetch);
    return err;
}

fn validateWriteBlockSram(mram_addr: u32, len: u32) linksection(sram_text) u16 {
    if (len == 0 or len > flash.write_size_bytes) return common.k_ra8_err_invalid_arg;
    const end_excl: u64 = @as(u64, mram_addr) + @as(u64, len);
    const code_lo: u64 = flash.code_start;
    const code_hi: u64 = flash.code_start + flash.code_size;
    if (@as(u64, mram_addr) < code_lo or end_excl > code_hi) return common.k_ra8_err_invalid_arg;
    const page_mask: u64 = flash.write_size_bytes - 1;
    if ((@as(u64, mram_addr) & ~page_mask) != ((end_excl - 1) & ~page_mask)) {
        return common.k_ra8_err_invalid_arg;
    }
    const win_low = g_flash_rt.win_low;
    const win_high = g_flash_rt.win_high;
    if (!(win_low == 0 and win_high == 0)) {
        if (@as(u64, mram_addr) < @as(u64, win_low) or end_excl > @as(u64, win_high)) {
            return common.k_ra8_err_out_of_range;
        }
    }
    return ok;
}

fn logFail(err: u16, msg: [*:0]const u8) u16 {
    common.ra8_log_emit_error(g_flash_tag, msg);
    common.ra8_log_emit_error_val(g_flash_tag, "Error", err);
    return err;
}

export fn ra8_flash_write_block(mram_addr: u32, src_opt: ?[*]const u8, len: u32, world: u8) linksection(sram_text) u16 {
    const src = src_opt orelse return nullPtr("src must not be nullptr");
    const v_err = validateWriteBlockSram(mram_addr, len);
    if (v_err != ok) return logFail(v_err, "flash_write: validate");

    const busy_err = pollWaitBufferReady(flash.busy_spin_limit);
    if (busy_err != ok) return logFail(busy_err, "flash_write: busy wait");

    const prog_err = programWindowSram(mram_addr, src, len, world);
    if (prog_err != ok) return logFail(prog_err, "flash_write: commit wait");

    const status = mramReg8(flash.off_mrcps).*;
    if ((status & flash.mrcps_errors) != 0) {
        mramReg8(flash.off_mrcps).* = flash.mrcps_errors;
        common.ra8_log_emit_error_val(g_flash_tag, "flash_write: hw error", @as(u32, status));
        return common.k_ra8_err_hw_error;
    }
    return ok;
}

export fn ra8_flash_erase_block(mram_addr: u32, world: u8) linksection(sram_text) u16 {
    if ((mram_addr & (flash.block_size_bytes - 1)) != 0) return common.k_ra8_err_invalid_arg;
    const local_ones: [flash.block_size_bytes]u8 = @splat(0xFF);
    return ra8_flash_write_block(mram_addr, &local_ones, flash.block_size_bytes, world);
}

export fn ra8_flash_block_protect_set(world: u8, lock: bool, permanent: bool) u16 {
    if (permanent and !lock) return common.k_ra8_err_invalid_arg;
    const reg = flash.blockProtectReg(world, lock);
    mramReg16(reg.off).* = reg.value;
    if (permanent) {
        ra8_log_emit_warn(g_flash_tag, "permanent block protect requires config-set");
    }
    return ok;
}

export fn ra8_flash_enter_pe_mode() u16 {
    setPrefetchInline(false);
    return pollEntryMask(flash.mentryr_pe_enter, flash.mentryr_pe_mode, true);
}

export fn ra8_flash_exit_pe_mode() u16 {
    const err = pollEntryMask(flash.mentryr_read_mode, flash.mentryr_pe_mode, false);
    if (err == ok) setPrefetchInline(g_flash_rt.prefetch_on);
    return err;
}

export fn ra8_flash_suspend() u16 {
    return pollEntryMask(flash.mentryr_pe_pause, flash.mentryr_pcka, true);
}

export fn ra8_flash_resume() u16 {
    return pollEntryMask(flash.mentryr_pe_resume, flash.mentryr_pcka, false);
}

export fn ra8_flash_lock_set(addr: usize, lock_bits: u16) u16 {
    const reg_off = flash.lockSetReg(addr, lock_bits) orelse return common.k_ra8_err_invalid_arg;
    mramReg16(reg_off).* = lock_bits;
    return ok;
}

export fn ra8_flash_force_stop() u16 {
    priv_ra8_flash_internal_maci_cmd8(flash.maci_cmd_forced_stop);
    const err = priv_ra8_flash_internal_wait_mrdy(flash.maci_spin_limit);
    if (err != ok) return err;
    if ((mramReg8(flash.off_mastat).* & flash.mastat_cmdlk) != 0) {
        return common.k_ra8_err_hw_error;
    }
    return ok;
}

export fn ra8_flash_reset() u16 {
    if (!g_flash_rt.initialized) {
        common.ra8_log_emit_error(g_flash_tag, "flash_reset before init");
        return common.k_ra8_err_not_initialized;
    }
    const err = ra8_flash_enter_pe_mode();
    if (err != ok) return err;
    const stop_err = ra8_flash_force_stop();
    priv_ra8_flash_internal_maci_cmd8(flash.maci_cmd_status_clear);
    _ = priv_ra8_flash_internal_wait_mrdy(flash.maci_spin_limit);
    const exit_err = ra8_flash_exit_pe_mode();
    if (stop_err != ok) return stop_err;
    return exit_err;
}
