//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the core RA8D2 MRAM driver (RA8FW-1529).
//! Owns `ra8_flash_rt`, tag, internal cross-unit helpers,
//! and the SRAM-resident Code-MRAM block programming path.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("hal_common.zig");
const flash = @import("internal/flash.zig");
const arc = @import("internal/flash_arc.zig");
const cfgset = @import("internal/flash_cfgset.zig");
const flash_rt = @import("flash_rt.zig");

const ok = common.ok;
const hosted = common.hosted;
const sram_text = if (builtin.os.tag == .freestanding)
    ".sram_text"
else if (builtin.object_format == .macho)
    "__TEXT,__text"
else
    ".text";

const tag: [:0]const u8 = "FLASH";
pub var ra8_flash_rt: flash.Runtime = .{
    .cb = null,
    .user_ctx = null,
    .initialized = false,
    .prefetch_on = false,
    .win_low = 0,
    .win_high = 0,
};

pub var maci_cmd8_log: [flash.maci_log_cap]u8 = @splat(0);
pub var maci_cmd8_len: u32 = 0;
pub var maci_cmd16_log: [flash.maci_log_cap]u16 = @splat(0);
pub var maci_cmd16_len: u32 = 0;

pub fn maciLogReset() void {
    maci_cmd8_len = 0;
    maci_cmd16_len = 0;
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
    return common.err_hw_timeout;
}

inline fn pollWaitCommitDone(limit: u32) u16 {
    const reg = mramReg8(flash.off_mrcps);
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if (flash.commitDone(reg.*)) return ok;
    }
    return common.err_hw_timeout;
}

inline fn setPrefetchInline(enable: bool) void {
    mramReg8(flash.off_mrcpfb).* = if (enable) 1 else 0;
    ra8_flash_rt.prefetch_on = enable;
}

inline fn setHspModeInline(enable: bool) void {
    mramReg8(flash.off_mrpsc).* = if (enable) flash.mrpsc_mhspen else 0;
}

inline fn setProgramGateInline(world: u8, enable: bool) void {
    const gate = flash.programGateReg(world, enable);
    mramReg16(gate.off).* = gate.value;
}

fn pollEntryMask(write_val: u16, mask: u16, expect_set: bool) u16 {
    const entry_reg = mramReg16(flash.off_mentryr);
    entry_reg.* = write_val;
    var i: u32 = 0;
    while (i < flash.pe_spin_limit) : (i += 1) {
        const cond = ((entry_reg.* & mask) != 0) == expect_set;
        if (common.mmioPoll(entry_reg, i, cond)) return ok;
    }
    return common.err_hw_timeout;
}

fn flash_internal_wait_mrdy(limit: u32) u16 {
    const reg = mramReg32(flash.off_mstatr);
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if ((reg.* & flash.mstatr_mrdy) != 0) return ok;
    }
    return common.err_hw_timeout;
}

fn ra8_flash_maci_cmd8(byte: u8) void {
    @as(*volatile u8, @ptrFromInt(flash.mram_cmd_base)).* = byte;
    if (comptime hosted) {
        if (maci_cmd8_len < flash.maci_log_cap) {
            maci_cmd8_log[maci_cmd8_len] = byte;
            maci_cmd8_len += 1;
        }
    }
}

fn ra8_flash_maci_cmd16(half: u16) void {
    @as(*volatile u16, @ptrFromInt(flash.mram_cmd_base)).* = half;
    if (comptime hosted) {
        if (maci_cmd16_len < flash.maci_log_cap) {
            maci_cmd16_log[maci_cmd16_len] = half;
            maci_cmd16_len += 1;
        }
    }
}

pub fn ra8_flash_init(cfg_opt: ?*const flash.Cfg) u16 {
    const cfg = cfg_opt orelse return common.nullPtr(tag, "cfg must not be nullptr");
    if (!flash.validateInitFreq(cfg.mrcfreq_mhz, cfg.mrefreq_mhz)) {
        return common.err_invalid_arg;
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
    ra8_flash_rt.initialized = true;
    ra8_flash_rt.cb = null;
    ra8_flash_rt.user_ctx = null;
    common.logInfoVal(tag, "flash_init mrcfreq", @as(u32, cfg.mrcfreq_mhz));
    return ok;
}

pub fn ra8_flash_deinit() u16 {
    setProgramGateInline(flash.world_ns, false);
    setProgramGateInline(flash.world_s, false);
    setHspModeInline(false);
    mramReg16(flash.off_mentryr).* = flash.mentryr_read_mode;
    mramReg8(flash.off_mrcps).* = flash.mrcps_errors;
    setPrefetchInline(true);
    ra8_flash_rt.initialized = false;
    ra8_flash_rt.cb = null;
    ra8_flash_rt.user_ctx = null;
    return ok;
}

pub fn ra8_flash_get_status(out_opt: ?*u8) u16 {
    const out = out_opt orelse return common.nullPtr(tag, "out_status must not be nullptr");
    out.* = mramReg8(flash.off_mrcps).*;
    return ok;
}

pub fn ra8_flash_get_extended_status(out_opt: ?*flash.StatusExt) u16 {
    const out = out_opt orelse return common.nullPtr(tag, "out must not be nullptr");
    out.mrcps = mramReg8(flash.off_mrcps).*;
    out.mastat = mramReg8(flash.off_mastat).*;
    out.mrezs = mramReg8(flash.off_mrezs).*;
    out.mcmdr = mramReg16(flash.off_mcmdr).*;
    out.mstatr = mramReg32(flash.off_mstatr).*;
    return ok;
}

pub fn ra8_flash_clear_status(mask: u8) u16 {
    if ((mask & ~flash.mrcps_errors) != 0) return common.err_invalid_arg;
    mramReg8(flash.off_mrcps).* = mask;
    return ok;
}

pub fn ra8_flash_set_rww_disable(disable: bool) u16 {
    setPrefetchInline(!disable);
    return ok;
}

// SCB / MPU addresses for inline SRAM/ITCM cache & MPU maintenance during
// Code-MRAM writes (must stay inline so no branch returns to MRAM while the
// program gate is open, RA8FW-2193).
const scb_ccr_addr: usize = 0xE000_ED14;
const scb_ctr_addr: usize = 0xE000_ED7C;
const mpu_ctrl_addr: usize = 0xE000_ED94;
const scb_iciallu_addr: usize = 0xE000_EF50;
const scb_dcimvac_addr: usize = 0xE000_EF5C;
const scb_dccmvac_addr: usize = 0xE000_EF68;
const scb_ccr_dc_bit: u32 = 1 << 16;
const scb_ccr_ic_bit: u32 = 1 << 17;
const mpu_ctrl_enable_bit: u32 = 1 << 0;

inline fn sramDsb() void {
    if (comptime builtin.os.tag == .freestanding) {
        asm volatile ("dsb 0xF" ::: .{ .memory = true });
    }
}

inline fn sramIsb() void {
    if (comptime builtin.os.tag == .freestanding) {
        asm volatile ("isb 0xF" ::: .{ .memory = true });
    }
}

inline fn mpuSaveAndDisableSram() u32 {
    if (comptime builtin.os.tag != .freestanding) return 0;
    const reg: *volatile u32 = @ptrFromInt(mpu_ctrl_addr);
    const saved = reg.*;
    if ((saved & mpu_ctrl_enable_bit) != 0) {
        sramDsb();
        reg.* = 0;
        sramDsb();
        sramIsb();
    }
    return saved;
}

inline fn mpuRestoreSram(saved: u32) void {
    if (comptime builtin.os.tag != .freestanding) return;
    if ((saved & mpu_ctrl_enable_bit) != 0) {
        const reg: *volatile u32 = @ptrFromInt(mpu_ctrl_addr);
        sramDsb();
        reg.* = saved;
        sramDsb();
        sramIsb();
    }
}

inline fn dcacheLineBytesSram() usize {
    if (comptime builtin.os.tag != .freestanding) return 32;
    const ctr = @as(*const volatile u32, @ptrFromInt(scb_ctr_addr)).*;
    const dminline: u5 = @truncate((ctr >> 16) & 0x0F);
    return @as(usize, 4) << dminline;
}

inline fn dcacheMaintRangeSram(reg_addr: usize, addr: u32, len: usize) void {
    if (comptime builtin.os.tag != .freestanding) return;
    if (len == 0) return;
    const ccr = @as(*const volatile u32, @ptrFromInt(scb_ccr_addr)).*;
    if ((ccr & scb_ccr_dc_bit) == 0) return;
    const line = dcacheLineBytesSram();
    const mask = line - 1;
    var cur: usize = @as(usize, addr) & ~mask;
    const end: usize = @as(usize, addr) + len;
    const maint_reg: *volatile u32 = @ptrFromInt(reg_addr);
    sramDsb();
    while (cur < end) : (cur += line) {
        maint_reg.* = @truncate(cur);
    }
    sramDsb();
}

inline fn icacheInvalidateAllSram() void {
    if (comptime builtin.os.tag != .freestanding) return;
    const ccr = @as(*const volatile u32, @ptrFromInt(scb_ccr_addr)).*;
    if ((ccr & scb_ccr_ic_bit) == 0) return;
    sramDsb();
    @as(*volatile u32, @ptrFromInt(scb_iciallu_addr)).* = 0;
    sramDsb();
    sramIsb();
}

noinline fn waitCommitDoneSram(limit: u32) linksection(sram_text) u16 {
    return pollWaitCommitDone(limit);
}

noinline fn programWindowSram(mram_addr: u32, src: []const u8, world: u8) linksection(sram_text) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    const saved_prefetch = ra8_flash_rt.prefetch_on;

    // Region 0 of the boot MPU maps Code MRAM read-only; temporarily disable
    // the MPU while interrupts are masked so programming stores do not fault
    // with DACCVIOL, then restore MPU_CTRL before returning (RA8FW-2193).
    const saved_mpu = mpuSaveAndDisableSram();
    defer mpuRestoreSram(saved_mpu);

    setPrefetchInline(false);
    setHspModeInline(true);
    setProgramGateInline(world, true);

    const dst: [*]volatile u8 = @ptrFromInt(@as(usize, mram_addr));
    for (src, 0..) |byte, i| {
        dst[i] = byte;
    }

    // Code MRAM is Normal WBWA; clean D-cache lines covering the write window
    // before pulsing MRCFLR so written bytes reach the MRAM write buffer.
    dcacheMaintRangeSram(scb_dccmvac_addr, mram_addr, src.len);
    sramDsb();
    mramReg16(flash.off_mrcflr).* = flash.mrcflr_key_flush;

    const err = waitCommitDoneSram(flash.busy_spin_limit);
    setProgramGateInline(world, false);
    setHspModeInline(false);
    setPrefetchInline(saved_prefetch);

    // Invalidate D-cache over the committed range and I-cache globally so
    // subsequent reads and fetches observe the newly programmed MRAM words.
    dcacheMaintRangeSram(scb_dcimvac_addr, mram_addr, src.len);
    icacheInvalidateAllSram();
    return err;
}

noinline fn validateWriteBlockSram(mram_addr: u32, len: u32) linksection(sram_text) u16 {
    if (len == 0 or len > flash.write_size_bytes) return common.err_invalid_arg;
    const end_excl: u64 = @as(u64, mram_addr) + @as(u64, len);
    const code_lo: u64 = flash.code_start;
    const code_hi: u64 = flash.code_start + flash.code_size;
    if (@as(u64, mram_addr) < code_lo or end_excl > code_hi) return common.err_invalid_arg;
    const page_mask: u64 = flash.write_size_bytes - 1;
    if ((@as(u64, mram_addr) & ~page_mask) != ((end_excl - 1) & ~page_mask)) {
        return common.err_invalid_arg;
    }
    const win_low = ra8_flash_rt.win_low;
    const win_high = ra8_flash_rt.win_high;
    if (!(win_low == 0 and win_high == 0)) {
        if (@as(u64, mram_addr) < @as(u64, win_low) or end_excl > @as(u64, win_high)) {
            return common.err_out_of_range;
        }
    }
    return ok;
}

fn logFail(err: u16, msg: [:0]const u8) u16 {
    common.logError(tag, msg);
    common.logErrorVal(tag, "Error", err);
    return err;
}

pub fn ra8_flash_write_block(mram_addr: u32, src_opt: ?[*]const u8, len: u32, world: u8) linksection(sram_text) u16 {
    const src = src_opt orelse return common.nullPtr(tag, "src must not be nullptr");
    const v_err = validateWriteBlockSram(mram_addr, len);
    if (v_err != ok) return logFail(v_err, "flash_write: validate");

    const busy_err = pollWaitBufferReady(flash.busy_spin_limit);
    if (busy_err != ok) return logFail(busy_err, "flash_write: busy wait");

    const prog_err = programWindowSram(mram_addr, src[0..len], world);
    if (prog_err != ok) return logFail(prog_err, "flash_write: commit wait");

    const status = mramReg8(flash.off_mrcps).*;
    if ((status & flash.mrcps_errors) != 0) {
        mramReg8(flash.off_mrcps).* = flash.mrcps_errors;
        common.logErrorVal(tag, "flash_write: hw error", @as(u32, status));
        return common.err_hw_error;
    }
    return ok;
}

pub fn ra8_flash_erase_block(mram_addr: u32, world: u8) linksection(sram_text) u16 {
    if ((mram_addr & (flash.block_size_bytes - 1)) != 0) return common.err_invalid_arg;
    const local_ones: [flash.block_size_bytes]u8 = @splat(0xFF);
    return ra8_flash_write_block(mram_addr, &local_ones, flash.block_size_bytes, world);
}

pub fn ra8_flash_block_protect_set(world: u8, lock: bool, permanent: bool) u16 {
    if (permanent and !lock) return common.err_invalid_arg;
    const reg = flash.blockProtectReg(world, lock);
    mramReg16(reg.off).* = reg.value;
    if (permanent) {
        common.logWarn(tag, "permanent block protect requires config-set");
    }
    return ok;
}

pub fn ra8_flash_enter_pe_mode() u16 {
    // Disable hardware prefetch during P/E without overwriting ra8_flash_rt.prefetch_on
    // so ra8_flash_exit_pe_mode restores the caller's configured prefetch state.
    mramReg8(flash.off_mrcpfb).* = 0;
    return pollEntryMask(flash.mentryr_pe_enter, flash.mentryr_pe_mode, true);
}

pub fn ra8_flash_exit_pe_mode() u16 {
    const err = pollEntryMask(flash.mentryr_read_mode, flash.mentryr_pe_mode, false);
    if (err == ok) setPrefetchInline(ra8_flash_rt.prefetch_on);
    return err;
}

pub fn ra8_flash_suspend() u16 {
    return pollEntryMask(flash.mentryr_pe_pause, flash.mentryr_pcka, true);
}

pub fn ra8_flash_resume() u16 {
    return pollEntryMask(flash.mentryr_pe_resume, flash.mentryr_pcka, false);
}

pub fn ra8_flash_lock_set(addr: usize, lock_bits: u16) u16 {
    const reg_off = flash.lockSetReg(addr, lock_bits) orelse return common.err_invalid_arg;
    mramReg16(reg_off).* = lock_bits;
    return ok;
}

pub fn ra8_flash_force_stop() u16 {
    ra8_flash_maci_cmd8(flash.maci_cmd_forced_stop);
    const err = flash_internal_wait_mrdy(flash.maci_spin_limit);
    if (err != ok) return err;
    if ((mramReg8(flash.off_mastat).* & flash.mastat_cmdlk) != 0) {
        return common.err_hw_error;
    }
    return ok;
}

pub fn ra8_flash_reset() u16 {
    if (!ra8_flash_rt.initialized) {
        common.logError(tag, "flash_reset before init");
        return common.err_not_initialized;
    }
    const err = ra8_flash_enter_pe_mode();
    if (err != ok) return err;
    const stop_err = ra8_flash_force_stop();
    ra8_flash_maci_cmd8(flash.maci_cmd_status_clear);
    _ = flash_internal_wait_mrdy(flash.maci_spin_limit);
    const exit_err = ra8_flash_exit_pe_mode();
    if (stop_err != ok) return stop_err;
    return exit_err;
}

fn waitMrdyInternal(limit: u32) u16 {
    const reg: *volatile u32 = @ptrFromInt(flash.regAddr(flash.off_mstatr));
    var i: u32 = 0;
    while (i < limit) : (i += 1) {
        if ((reg.* & flash.mstatr_mrdy) != 0) return common.ok;
    }
    return common.err_hw_timeout;
}

fn cfgRead32(a: usize) u32 {
    return @as(*volatile u32, @ptrFromInt(a)).*;
}

fn notReady(msg: [:0]const u8) bool {
    return !flash_rt.ready(msg);
}

/// MCNTSELR, the counter command, the 0xD0 trailer, MRDY, then CMDLK.
fn counterCmd(sel: u8, cmd: u8) u16 {
    common.AbsMmio.write8(.{}, arc.mram_base + arc.off_mcntselr, sel & arc.mcntselr_mask);
    ra8_flash_maci_cmd8(cmd);
    ra8_flash_maci_cmd8(arc.cmd_final);
    const err = waitMrdyInternal(arc.spin_limit);
    if (err != common.ok) return err;
    if (common.AbsMmio.read8(.{}, arc.mram_base + arc.off_mastat) & arc.mastat_cmdlk != 0) return common.err_hw_error;
    return common.ok;
}

/// Read a counter; for OEMBL the caller already holds PE mode.
fn readLocked(id: u8, out: *u32) u16 {
    if (id == arc.arc_oembl) {
        const err = counterCmd(arc.mcntselr(id), arc.cmd_read);
        if (err != common.ok) return err;
        const lo = common.AbsMmio.read32(.{}, arc.mram_base + arc.off_mcntdtr0);
        const hi = common.AbsMmio.read32(.{}, arc.mram_base + arc.off_mcntdtr1);
        out.* = @popCount(lo) + @as(u32, @popCount(hi));
        return common.ok;
    }
    out.* = arc.ofsCount(common.AbsMmio{}, id);
    return common.ok;
}

pub fn ra8_flash_arc_increment(counter: u8) u16 {
    if (counter >= arc.arc_count) return common.err_invalid_arg;
    if (notReady("arc_inc before init")) return common.err_not_initialized;
    var err = ra8_flash_enter_pe_mode();
    if (err != common.ok) return err;
    var cur: u32 = 0;
    err = readLocked(counter, &cur);
    if (err == common.ok) {
        const max = arc.maxCount(counter, common.AbsMmio.read16(.{}, arc.arccs_addr));
        err = if (cur >= max) common.err_out_of_range else counterCmd(arc.mcntselr(counter), arc.cmd_increment);
    }
    const exit_err = ra8_flash_exit_pe_mode();
    return if (err == common.ok) exit_err else err;
}

pub fn ra8_flash_arc_read(counter: u8, out_count: ?*u32) u16 {
    const out = out_count orelse {
        _ = flash_rt.present(null, "out_count must not be nullptr");
        return common.err_null_ptr;
    };
    if (counter >= arc.arc_count) return common.err_invalid_arg;
    if (notReady("arc_read before init")) return common.err_not_initialized;
    if (counter != arc.arc_oembl) return readLocked(counter, out);
    const err = ra8_flash_enter_pe_mode();
    if (err != common.ok) return err;
    const r = readLocked(counter, out);
    const exit_err = ra8_flash_exit_pe_mode();
    return if (r != common.ok) r else exit_err;
}

pub fn ra8_flash_set_startup_area(target: u8, temporary: bool) u16 {
    if (target > cfgset.startup_max) return common.err_invalid_arg;
    var err = ra8_flash_enter_pe_mode();
    if (err != common.ok) return err;
    if (temporary) {
        const msuacr: *volatile u16 = @ptrFromInt(cfgset.reg(cfgset.off_msuacr));
        msuacr.* = cfgset.msuacrWord(target);
    } else {
        const words = cfgset.startupWords(target);
        err = ra8_flash_config_set_write(cfgset.startup_addr, &words);
    }
    const exit_err = ra8_flash_exit_pe_mode();
    return if (err != common.ok) err else exit_err;
}

pub fn ra8_flash_get_startup_area(out_btflg: ?*u8, out_fspr: ?*u8) u16 {
    const btflg = out_btflg orelse {
        _ = flash_rt.present(out_btflg, "out_btflg must not be nullptr");
        return common.err_null_ptr;
    };
    const fspr = out_fspr orelse {
        _ = flash_rt.present(out_fspr, "out_fspr must not be nullptr");
        return common.err_null_ptr;
    };
    const flags = cfgset.startupFlags(cfgRead32(cfgset.reg(cfgset.off_msuasmon)));
    btflg.* = flags.btflg;
    fspr.* = flags.fspr;
    return common.ok;
}

pub fn ra8_flash_config_set_write(target_addr: u32, words: ?[*]const u16) u16 {
    const word_ptr = words orelse {
        _ = flash_rt.present(words, "words must not be nullptr");
        return common.err_null_ptr;
    };
    const r = cfgset.region(target_addr);
    if (r == .none) return common.err_invalid_arg;
    @as(*volatile u32, @ptrFromInt(cfgset.reg(cfgset.off_msaddr))).* = target_addr;
    ra8_flash_maci_cmd8(cfgset.opener(r));
    ra8_flash_maci_cmd8(cfgset.cmd_word_count);
    for (word_ptr[0..cfgset.word_count]) |w| ra8_flash_maci_cmd16(w);
    ra8_flash_maci_cmd8(cfgset.cmd_final);
    const err = waitMrdyInternal(cfgset.maci_spin_limit);
    if (err != common.ok) return err;
    if (cfgRead32(cfgset.reg(cfgset.off_mstatr)) & cfgset.mstatr_any_err != 0) return common.err_hw_error;
    return common.ok;
}

pub fn ra8_flash_extra_mram_write(mram_addr: u32, src: ?[*]const u8, len: u32) u16 {
    const src_ptr = src orelse {
        _ = flash_rt.present(src, "src must not be nullptr");
        return common.err_null_ptr;
    };
    if (!cfgset.writeOk(mram_addr, len)) return common.err_invalid_arg;
    var err = ra8_flash_enter_pe_mode();
    if (err != common.ok) return err;
    const bytes = src_ptr[0..len];
    var done: u32 = 0;
    while (done < len) : (done = @min(len, done +| cfgset.set_bytes)) {
        const dst_addr = std.math.add(u32, mram_addr, done) catch {
            err = common.err_invalid_arg;
            break;
        };
        const words = cfgset.packWords(bytes, done);
        err = ra8_flash_config_set_write(dst_addr, &words);
        if (err != common.ok) break;
    }
    const exit_err = ra8_flash_exit_pe_mode();
    return if (err != common.ok) err else exit_err;
}

pub fn ra8_flash_extra_mram_erase(mram_addr: u32) u16 {
    if (mram_addr & (cfgset.page_bytes - 1) != 0) return common.err_invalid_arg;
    const ones: [cfgset.page_bytes]u8 = @splat(0xFF);
    return ra8_flash_extra_mram_write(mram_addr, &ones, cfgset.page_bytes);
}
