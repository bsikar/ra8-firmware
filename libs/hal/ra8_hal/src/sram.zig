//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ra8_sram control calls (RA8FW-798).
//! The logic is in internal/sram.zig. The security setters and handler
//! table are in sram_security.zig.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const sram = @import("internal/sram.zig");
const sram_sec = @import("internal/sram_security.zig");

const tag = "SRAM";
const ok = sram.codes.ok;
const invalid_arg = sram.codes.invalid_arg;

const ErrFn = *const fn (ctx: ?*anyopaque, bank: u8, is_2bit: bool, err_addr: usize) callconv(.c) void;

inline fn ra8_sram_on_error_ptr() *?ErrFn {
    return @ptrCast(@alignCast(@import("sram_security.zig").ra8_sram_on_error_slot.ptr()));
}
inline fn ra8_sram_on_error_ctx_ptr() *?*anyopaque {
    return @ptrCast(@alignCast(@import("sram_security.zig").ra8_sram_on_error_ctx_slot.ptr()));
}
inline fn ra8_sram_on_error_bank_ptr() *[sram.bank_count]?ErrFn {
    return @ptrCast(@alignCast(@import("sram_security.zig").ra8_sram_on_error_bank_slot.ptr()));
}
inline fn ra8_sram_on_error_bank_ctx_ptr() *[sram.bank_count]?*anyopaque {
    return @ptrCast(@alignCast(@import("sram_security.zig").ra8_sram_on_error_bank_ctx_slot.ptr()));
}

const scb_ccr_addr: usize = 0xE000_ED14;
const scb_ccr_dc_bit: u32 = 1 << 16;
const scb_dccimvac_addr: usize = 0xE000_EF70;
const dcache_line_mask: usize = ~@as(usize, 31);

const Hw = struct {
    fn at(comptime T: type, a: usize) *volatile T {
        return @ptrFromInt(a);
    }
    pub const read8 = common.AbsMmio.read8;
    pub const read16 = common.AbsMmio.read16;
    pub const read32 = common.AbsMmio.read32;
    pub fn read64(_: Hw, a: usize) u64 {
        return at(u64, a).*;
    }
    pub const write8 = common.AbsMmio.write8;
    pub const write16 = common.AbsMmio.write16;
    pub const write32 = common.AbsMmio.write32;
    pub fn write64(_: Hw, a: usize, v: u64) void {
        at(u64, a).* = v;
    }
    /// HUM Ch 58.3.4 Fig 58.2 p 3539: full data synchronization barrier between
    /// peripheral control writes and SRAM data/ECC accesses.
    pub fn dmb(_: Hw) void {
        if (comptime builtin.cpu.arch != .thumb) return;
        asm volatile ("dsb 0xF" ::: .{ .memory = true });
        asm volatile ("isb 0xF" ::: .{ .memory = true });
    }
    /// Clean and invalidate the D-cache line if CCR.DC is enabled so ECC
    /// self-test accesses always reach physical SRAM rather than L1 cache.
    pub fn flushLine(_: Hw, a: usize) void {
        if (comptime builtin.cpu.arch != .thumb) return;
        if ((at(u32, scb_ccr_addr).* & scb_ccr_dc_bit) != 0) {
            at(u32, scb_dccimvac_addr).* = @truncate(a & dcache_line_mask);
            asm volatile ("dsb 0xF" ::: .{ .memory = true });
        }
    }
};

const hw = Hw{};

/// RA8_RETURN_ON_ERROR: the message, then the code.
fn failed(rc: u16, msg: [:0]const u8) bool {
    if (rc == ok) return false;
    common.logError(tag, msg);
    common.logErrorVal(tag, "Error", rc);
    return true;
}

fn nullFail(msg: [:0]const u8) u16 {
    common.logError(tag, msg);
    return sram.codes.null_ptr;
}

fn validateAndUngate(c: *const sram.Config) u16 {
    for (c.banks, 0..) |b, i| {
        const rc: u16 = if (sram.bankCfgOk(b, @intCast(i))) ok else invalid_arg;
        if (failed(rc, "ra8_sram_init: bad bank cfg")) return rc;
    }
    for (0..sram.bank_count) |i| {
        const rc = common.ra8_mstp_enable(@intCast(i));
        if (failed(rc, "ra8_sram_init: mstp enable")) return rc;
    }
    return ok;
}

pub fn ra8_sram_init(cfg: ?*const sram.Config) u16 {
    const c = cfg orelse return nullFail("cfg must not be nullptr");
    const rc = validateAndUngate(c);
    if (failed(rc, "ra8_sram_init: validate/ungate")) return rc;
    if (c.apply_security) sram.applySecurity(hw, c.security);
    sram.applyBanks(hw, c.*);
    hw.write16(sram.reg.esclr, sram.err_all);
    common.logInfo(tag, "ra8_sram_init done");
    return ok;
}

pub fn ra8_sram_deinit() u16 {
    const irq = common.irqSave();
    sram.deinitRegs(hw);
    ra8_sram_on_error_ptr().* = null;
    ra8_sram_on_error_ctx_ptr().* = null;
    for (0..sram.bank_count) |i| {
        ra8_sram_on_error_bank_ptr().*[i] = null;
        ra8_sram_on_error_bank_ctx_ptr().*[i] = null;
    }
    common.irqRestore(irq);
    for (0..sram.bank_count) |i| _ = common.ra8_mstp_disable(@intCast(i));
    return ok;
}

pub fn ra8_sram_enter_stop(bank: u8) u16 {
    if (!sram.bankOk(bank)) return invalid_arg;
    return common.ra8_mstp_disable(bank);
}

pub fn ra8_sram_exit_stop(bank: u8) u16 {
    if (!sram.bankOk(bank)) return invalid_arg;
    return common.ra8_mstp_enable(bank);
}

pub fn ra8_sram_set_mode(bank: u8, cfg: ?*const sram.BankCfg) u16 {
    const c = cfg orelse return nullFail("cfg must not be nullptr");
    if (!sram.bankOk(bank)) return invalid_arg;
    if (!sram.bankCfgOk(c.*, bank)) {
        _ = failed(invalid_arg, "ra8_sram_set_mode: bad bank cfg");
        return invalid_arg;
    }
    sram.writeEccrgn(hw, bank, c.eccrgn);
    sram.writeCr(hw, bank, sram.encodeCr(c.*));
    return ok;
}

pub fn ra8_sram_set_eccrgn(bank: u8, region: u8) u16 {
    if (!sram.bankOk(bank) or region > sram.maxRgn(bank)) return invalid_arg;
    sram.writeEccrgn(hw, bank, region);
    return ok;
}

pub fn ra8_sram_set_wait_state_for_clock(iclk_hz: u32, iclk_max_hz: u32) u16 {
    if (iclk_hz == 0 or iclk_max_hz == 0) return invalid_arg;
    sram.writeWtsc(hw, sram.wtscFor(iclk_hz, iclk_max_hz));
    return ok;
}

pub fn ra8_sram_get_status(out: ?*sram_sec.Status) u16 {
    const o = out orelse return nullFail("out must not be nullptr");
    o.* = sram.readStatus(hw);
    return ok;
}

pub fn ra8_sram_clear_status(esr_mask: u16) u16 {
    if (esr_mask & ~sram.err_all != 0) return invalid_arg;
    hw.write16(sram.reg.esclr, esr_mask);
    hw.dmb();
    return ok;
}

pub fn ra8_sram_clear_address(bank: u8, slot: u8) u16 {
    if (!sram.bankOk(bank) or slot > 1) return invalid_arg;
    hw.write16(sram.reg.esclr, sram.errBit(bank, slot));
    return ok;
}

pub fn ra8_sram_zero_init_bank(bank: u8) u16 {
    if (!sram.bankOk(bank)) return invalid_arg;
    sram.zeroInit(hw, bank);
    return ok;
}

pub fn ra8_sram_self_test(bank: u8, probe_offset: u32, inject_two_bit: bool, out_caught: ?*bool) u16 {
    const o = out_caught orelse return nullFail("out_caught must not be nullptr");
    if (!sram.bankOk(bank)) return invalid_arg;
    if (probe_offset & 7 != 0 or probe_offset >= sram.bankSize(bank)) return invalid_arg;
    o.* = false;
    o.* = sram.selfTest(hw, bank, probe_offset, inject_two_bit);
    return ok;
}

pub fn ra8_sram_get_bank_info(bank: u8, out: ?*sram.BankInfo) u16 {
    const o = out orelse return nullFail("out must not be nullptr");
    if (!sram.bankOk(bank)) return invalid_arg;
    o.* = sram.bankInfo(bank);
    return ok;
}
