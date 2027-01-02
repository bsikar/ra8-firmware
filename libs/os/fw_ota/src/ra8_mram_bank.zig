//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Concrete RA8 Code-MRAM A/B dual-bank writer, startup-area swap trigger,
//! and WDT0/IWDT trial-boot confirm/rollback adapter for `fw_ota` (`RA8FW-2695`).
//!
//! Wires real `FlashIface` and `TrialWdtIface` callbacks so `fw_ota` and
//! `ota_pipeline` execute full MRAM erase/program/verify/swap and trial-boot
//! confirm/rollback without `not_supported` fallbacks or heap allocation.

const std = @import("std");
const builtin = @import("builtin");
const impl = @import("internal/root.zig");
const ota = @import("ota.zig");
const bn = @import("bundle");

/// RA8D2 / RA8P1 Code-MRAM geometry constants (HUM Ch 7 & Ch 59).
pub const code_mram_base: u32 = 0x0200_0000;
pub const code_mram_size: u32 = 0x0010_0000;
pub const phrase_bytes: u32 = 32;

/// Default 1 MiB Code-MRAM A/B split (512 KiB per bank).
pub const default_bank_a_addr: u32 = 0x0200_0000;
pub const default_bank_b_addr: u32 = 0x0208_0000;
pub const default_bank_size: u32 = 0x0008_0000;

/// Startup-area bank indices matching `ra8_flash_set_startup_area`.
pub const bank_a: u8 = 0; // Default startup area (BTFLG = 1)
pub const bank_b: u8 = 1; // Alternate startup area (BTFLG = 0)

/// Code-MRAM security world selectors matching `ra8_hal`.
pub const world_ns: u8 = 0;
pub const world_secure: u8 = 1;

/// Cortex-M SCB AIRCR register for software system reset.
const scb_aircr_addr: usize = 0xE000_ED0C;
const scb_aircr_vectkey_sysresetreq: u32 = 0x05FA_0004;

/// Mirrors `ra8_hal` `wdt_ctrl.Cfg` (`ra8_wdt_cfg_t`).
pub const WdtCfg = extern struct {
    timeout: u8,
    clock_div: u8,
    window_start: u8,
    window_end: u8,
    on_expiry: u8,
    stop_in_sleep: u8,
};

/// Mirrors `ra8_hal` `flash.Cfg` (`ra8_flash_cfg_t`).
pub const FlashCfg = extern struct {
    mrcfreq_mhz: u16 = 250,
    mrefreq_mhz: u8 = 125,
    prefetch_en: bool = true,
    ecc_encoder_enable: bool = true,
    ecc_decoder_enable: bool = true,
};

/// Select legal RA8 WDTCR TOPS/CKS codes meeting or exceeding `timeout_ms` at `pclkb_hz`.
pub fn wdtCfgForTimeoutMs(timeout_ms: u32, pclkb_hz: u32) WdtCfg {
    const hz: u64 = if (pclkb_hz == 0) 60_000_000 else pclkb_hz;
    const desired_cycles: u64 = (@as(u64, @max(timeout_ms, 1)) * hz) / 1000;

    const DivChoice = struct { code: u8, div: u64 };
    const divs = [_]DivChoice{
        .{ .code = 0x1, .div = 4 },
        .{ .code = 0x4, .div = 64 },
        .{ .code = 0xF, .div = 128 },
        .{ .code = 0x6, .div = 512 },
        .{ .code = 0x7, .div = 2048 },
        .{ .code = 0x8, .div = 8192 },
    };
    const TopsChoice = struct { code: u8, cycles: u64 };
    const tops_list = [_]TopsChoice{
        .{ .code = 0, .cycles = 1024 },
        .{ .code = 1, .cycles = 4096 },
        .{ .code = 2, .cycles = 8192 },
        .{ .code = 3, .cycles = 16384 },
    };

    var best_tops: u8 = 3;
    var best_div: u8 = 0x8;
    var found = false;
    var best_total: u64 = std.math.maxInt(u64);

    for (divs) |d| {
        for (tops_list) |t| {
            const total = d.div * t.cycles;
            if (total >= desired_cycles and total < best_total) {
                best_total = total;
                best_tops = t.code;
                best_div = d.code;
                found = true;
            }
        }
    }

    if (!found) {
        best_tops = 3;
        best_div = 0x8;
    }

    return .{
        .timeout = best_tops,
        .clock_div = best_div,
        .window_start = 3, // 100% open window
        .window_end = 3, // 0% end (full refresh window)
        .on_expiry = 1, // Internal reset on underflow
        .stop_in_sleep = 1, // Pause counter in sleep
    };
}

/// Low-level RA8 Code-MRAM + WDT0/IWDT hardware operations vtable.
pub const MramHalOps = struct {
    ctx: ?*anyopaque = null,
    open: ?*const fn (ctx: ?*anyopaque) u16 = null,
    setWindow: ?*const fn (ctx: ?*anyopaque, low: usize, high: usize) u16 = null,
    eraseBlock: *const fn (ctx: ?*anyopaque, mram_addr: u32, world: u8) u16,
    writeBlock: *const fn (ctx: ?*anyopaque, mram_addr: u32, src: [*]const u8, len: u32, world: u8) u16,
    readMem: *const fn (ctx: ?*anyopaque, mram_addr: u32, dst: [*]u8, len: u32) u16,
    setStartupArea: *const fn (ctx: ?*anyopaque, target: u8, temporary: bool) u16,
    getStartupArea: ?*const fn (ctx: ?*anyopaque, out_btflg: *u8, out_fspr: *u8) u16 = null,
    wdtArm: *const fn (ctx: ?*anyopaque, timeout_ms: u32) u16,
    wdtRefresh: *const fn (ctx: ?*anyopaque) u16,
    systemReset: ?*const fn (ctx: ?*anyopaque) void = null,

    /// Bind directly to `ra8_hal` (typed `ra8_hal.{flash,wdt,iwdt}` facades or compatible test double).
    pub fn bindHal(comptime Hal: type) MramHalOps {
        const Flash = if (@hasDecl(Hal, "flash")) Hal.flash else Hal;
        const Wdt = if (@hasDecl(Hal, "wdt")) Hal.wdt else Hal;
        const Iwdt = if (@hasDecl(Hal, "iwdt")) Hal.iwdt else Hal;
        const Impl = struct {
            const default_flash_cfg: FlashCfg = .{};

            fn openHw(_: ?*anyopaque) u16 {
                if (@hasDecl(Flash, "open")) return Flash.open(@ptrCast(&default_flash_cfg));
                if (@hasDecl(Flash, "init")) return Flash.init(@ptrCast(&default_flash_cfg));
                if (@hasDecl(Flash, "ra8_flash_open")) return Flash.ra8_flash_open(&default_flash_cfg);
                if (@hasDecl(Flash, "ra8_flash_init")) return Flash.ra8_flash_init(&default_flash_cfg);
                return impl.err.ok;
            }

            fn setWin(_: ?*anyopaque, low: usize, high: usize) u16 {
                if (@hasDecl(Flash, "setWindow")) return Flash.setWindow(low, high);
                return Flash.ra8_flash_set_window(low, high);
            }

            fn erase(_: ?*anyopaque, mram_addr: u32, world: u8) u16 {
                if (@hasDecl(Flash, "eraseBlock")) return Flash.eraseBlock(mram_addr, world);
                return Flash.ra8_flash_erase_block(mram_addr, world);
            }

            fn write(_: ?*anyopaque, mram_addr: u32, src: [*]const u8, len: u32, world: u8) u16 {
                if (@hasDecl(Flash, "writeBlock")) return Flash.writeBlock(mram_addr, src, len, world);
                return Flash.ra8_flash_write_block(mram_addr, src, len, world);
            }

            fn read(_: ?*anyopaque, mram_addr: u32, dst: [*]u8, len: u32) u16 {
                if (@hasDecl(Flash, "ra8_flash_read_mem")) {
                    return Flash.ra8_flash_read_mem(mram_addr, dst, len);
                }
                if (builtin.os.tag == .freestanding) {
                    const src: [*]const volatile u8 = @ptrFromInt(@as(usize, mram_addr));
                    for (0..len) |i| {
                        dst[i] = src[i];
                    }
                    return impl.err.ok;
                }
                return impl.err.hw_error;
            }

            fn setStartup(_: ?*anyopaque, target: u8, temporary: bool) u16 {
                if (@hasDecl(Flash, "setStartupArea")) return Flash.setStartupArea(target, temporary);
                return Flash.ra8_flash_set_startup_area(target, temporary);
            }

            fn getStartup(_: ?*anyopaque, out_btflg: *u8, out_fspr: *u8) u16 {
                if (@hasDecl(Flash, "getStartupArea")) return Flash.getStartupArea(out_btflg, out_fspr);
                return Flash.ra8_flash_get_startup_area(out_btflg, out_fspr);
            }

            fn armWdt(_: ?*anyopaque, timeout_ms: u32) u16 {
                const wcfg = wdtCfgForTimeoutMs(timeout_ms, 60_000_000);
                if (@hasDecl(Wdt, "init")) return Wdt.init(@ptrCast(&wcfg));
                if (@hasDecl(Wdt, "ra8_wdt_init")) return Wdt.ra8_wdt_init(&wcfg);
                if (@hasDecl(Iwdt, "init")) return Iwdt.init();
                if (@hasDecl(Iwdt, "ra8_iwdt_init")) return Iwdt.ra8_iwdt_init();
                return impl.err.ok;
            }

            fn refreshWdt(_: ?*anyopaque) u16 {
                if (@hasDecl(Wdt, "refreshDeferred")) {
                    Wdt.refreshDeferred();
                    return impl.err.ok;
                }
                if (@hasDecl(Wdt, "ra8_wdt_refresh_deferred")) {
                    Wdt.ra8_wdt_refresh_deferred();
                    return impl.err.ok;
                }
                if (@hasDecl(Iwdt, "refreshDeferred")) {
                    Iwdt.refreshDeferred();
                    return impl.err.ok;
                }
                if (@hasDecl(Iwdt, "ra8_iwdt_refresh_deferred")) {
                    Iwdt.ra8_iwdt_refresh_deferred();
                    return impl.err.ok;
                }
                return impl.err.hw_error;
            }

            fn doReset(_: ?*anyopaque) void {
                if (builtin.os.tag == .freestanding and builtin.cpu.arch == .thumb) {
                    asm volatile ("dsb sy" ::: .{ .memory = true });
                    const aircr: *volatile u32 = @ptrFromInt(scb_aircr_addr);
                    aircr.* = scb_aircr_vectkey_sysresetreq;
                    asm volatile ("dsb sy" ::: .{ .memory = true });
                }
            }
        };

        return .{
            .ctx = null,
            .open = if (@hasDecl(Flash, "open") or @hasDecl(Flash, "init") or @hasDecl(Flash, "ra8_flash_open") or @hasDecl(Flash, "ra8_flash_init")) Impl.openHw else null,
            .setWindow = if (@hasDecl(Flash, "setWindow") or @hasDecl(Flash, "ra8_flash_set_window")) Impl.setWin else null,
            .eraseBlock = Impl.erase,
            .writeBlock = Impl.write,
            .readMem = Impl.read,
            .setStartupArea = Impl.setStartup,
            .getStartupArea = if (@hasDecl(Flash, "getStartupArea") or @hasDecl(Flash, "ra8_flash_get_startup_area")) Impl.getStartup else null,
            .wdtArm = Impl.armWdt,
            .wdtRefresh = Impl.refreshWdt,
            .systemReset = Impl.doReset,
        };
    }
};

/// Dual-bank A/B layout in RA8 Code-MRAM.
pub const BankLayout = struct {
    bank_a_addr: u32 = default_bank_a_addr,
    bank_b_addr: u32 = default_bank_b_addr,
    bank_size_bytes: u32 = default_bank_size,
    active_bank: u8 = bank_a,
    world: u8 = world_secure,

    pub fn validate(self: BankLayout) u16 {
        if (self.active_bank != bank_a and self.active_bank != bank_b) return impl.err.invalid_arg;
        if (self.bank_size_bytes == 0 or (self.bank_size_bytes & (phrase_bytes - 1)) != 0) return impl.err.invalid_size;
        if ((self.bank_a_addr & (phrase_bytes - 1)) != 0) return impl.err.invalid_arg;
        if ((self.bank_b_addr & (phrase_bytes - 1)) != 0) return impl.err.invalid_arg;

        const a_end = std.math.add(u32, self.bank_a_addr, self.bank_size_bytes) catch return impl.err.invalid_size;
        const b_end = std.math.add(u32, self.bank_b_addr, self.bank_size_bytes) catch return impl.err.invalid_size;

        // Disallow overlapping A and B banks.
        const no_overlap = (a_end <= self.bank_b_addr) or (b_end <= self.bank_a_addr);
        if (!no_overlap) return impl.err.invalid_arg;
        return impl.err.ok;
    }

    pub fn bankAddr(self: BankLayout, bank_index: u8) ?u32 {
        return switch (bank_index) {
            bank_a => self.bank_a_addr,
            bank_b => self.bank_b_addr,
            else => null,
        };
    }

    pub fn activeBankAddr(self: BankLayout) u32 {
        return if (self.active_bank == bank_a) self.bank_a_addr else self.bank_b_addr;
    }

    pub fn inactiveBankIndex(self: BankLayout) u8 {
        return if (self.active_bank == bank_a) bank_b else bank_a;
    }

    pub fn inactiveBankAddr(self: BankLayout) u32 {
        return if (self.active_bank == bank_a) self.bank_b_addr else self.bank_a_addr;
    }

    pub fn containsInInactiveBank(self: BankLayout, addr: u32, len: u32) bool {
        const base = self.inactiveBankAddr();
        const bank_end = std.math.add(u32, base, self.bank_size_bytes) catch return false;
        const req_end = std.math.add(u32, addr, len) catch return false;
        return addr >= base and req_end <= bank_end;
    }
};

/// Concrete RA8 Code-MRAM A/B OTA bank & trial-boot WDT adapter.
pub const MramBankAdapter = struct {
    layout: BankLayout,
    ops: MramHalOps,
    opened: bool = false,
    confirmed: bool = false,
    rolled_back: bool = false,
    last_startup_target: ?u8 = null,
    last_startup_temporary: bool = false,
    erase_phrases: u32 = 0,
    program_phrases: u32 = 0,
    readback_bytes: u64 = 0,
    wdt_arm_calls: u32 = 0,
    wdt_refresh_calls: u32 = 0,
    last_hal_err: u16 = impl.err.ok,

    pub fn init(layout: BankLayout, ops: MramHalOps) error{InvalidLayout}!MramBankAdapter {
        if (layout.validate() != impl.err.ok) return error.InvalidLayout;
        return .{
            .layout = layout,
            .ops = ops,
        };
    }

    pub fn initHal(comptime Hal: type, layout: BankLayout) error{InvalidLayout}!MramBankAdapter {
        return init(layout, MramHalOps.bindHal(Hal));
    }

    /// Query `MSUASMON.BTFLG` via `ra8_flash_get_startup_area` to detect which
    /// bank booted (`BTFLG == 1` -> bank A / default; `BTFLG == 0` -> bank B / alternate).
    pub fn detectActiveBank(self: *MramBankAdapter) u16 {
        const get_sa = self.ops.getStartupArea orelse return impl.err.not_supported;
        var btflg: u8 = 0;
        var fspr: u8 = 0;
        const rc = get_sa(self.ops.ctx, &btflg, &fspr);
        self.last_hal_err = rc;
        if (rc != impl.err.ok) return rc;
        self.layout.active_bank = if (btflg != 0) bank_a else bank_b;
        return impl.err.ok;
    }

    fn ensureWindow(self: *MramBankAdapter) u16 {
        if (!self.opened) {
            if (self.ops.open) |open_fn| {
                const rc = open_fn(self.ops.ctx);
                self.last_hal_err = rc;
                if (rc != impl.err.ok) return rc;
            }
            self.opened = true;
        }
        if (self.ops.setWindow) |set_win| {
            const low: usize = self.layout.inactiveBankAddr();
            const high: usize = low + @as(usize, self.layout.bank_size_bytes);
            const rc = set_win(self.ops.ctx, low, high);
            self.last_hal_err = rc;
            if (rc != impl.err.ok) return rc;
        }
        return impl.err.ok;
    }

    pub fn eraseInactive(self: *MramBankAdapter, addr: u32, len: u32) u16 {
        if (len == 0) return impl.err.ok;
        if (!self.layout.containsInInactiveBank(addr, len)) return impl.err.invalid_size;
        const win_rc = self.ensureWindow();
        if (win_rc != impl.err.ok) return win_rc;

        const bank_base = self.layout.inactiveBankAddr();
        const bank_end = bank_base + self.layout.bank_size_bytes;
        const aligned_start = addr & ~(phrase_bytes - 1);
        const aligned_end = std.mem.alignForward(u32, addr + len, phrase_bytes);
        if (aligned_start < bank_base or aligned_end > bank_end) return impl.err.invalid_size;

        var cursor = aligned_start;
        while (cursor < aligned_end) : (cursor += phrase_bytes) {
            const rc = self.ops.eraseBlock(self.ops.ctx, cursor, self.layout.world);
            self.last_hal_err = rc;
            if (rc != impl.err.ok) return rc;
            self.erase_phrases +|= 1;
        }
        return impl.err.ok;
    }

    pub fn programInactive(self: *MramBankAdapter, addr: u32, data: [*]const u8, len: u32) u16 {
        if (len == 0) return impl.err.ok;
        if (!self.layout.containsInInactiveBank(addr, len)) return impl.err.invalid_size;
        const win_rc = self.ensureWindow();
        if (win_rc != impl.err.ok) return win_rc;

        var pos: u32 = 0;
        var cur_addr = addr;
        while (pos < len) {
            const phrase_off = cur_addr & (phrase_bytes - 1);
            const phrase_rem = phrase_bytes - phrase_off;
            const take: u32 = @min(len - pos, phrase_rem);

            const rc = self.ops.writeBlock(
                self.ops.ctx,
                cur_addr,
                data + pos,
                take,
                self.layout.world,
            );
            self.last_hal_err = rc;
            if (rc != impl.err.ok) return rc;
            self.program_phrases +|= 1;
            pos += take;
            cur_addr += take;
        }
        return impl.err.ok;
    }

    pub fn readbackInactive(self: *MramBankAdapter, addr: u32, dst: [*]u8, len: u32) u16 {
        if (len == 0) return impl.err.ok;
        if (!self.layout.containsInInactiveBank(addr, len)) return impl.err.invalid_size;
        const rc = self.ops.readMem(self.ops.ctx, addr, dst, len);
        self.last_hal_err = rc;
        if (rc == impl.err.ok) self.readback_bytes +|= len;
        return rc;
    }

    pub fn setStartupBank(self: *MramBankAdapter, target_bank: u8, temporary: bool) u16 {
        if (target_bank != bank_a and target_bank != bank_b) return impl.err.invalid_arg;
        const rc = self.ops.setStartupArea(self.ops.ctx, target_bank, temporary);
        self.last_hal_err = rc;
        if (rc == impl.err.ok) {
            self.last_startup_target = target_bank;
            self.last_startup_temporary = temporary;
        }
        return rc;
    }

    /// Permanently commit `active_bank` in OFS BTFLG (`temporary = false`).
    pub fn confirmBank(self: *MramBankAdapter, active_bank: u8) u16 {
        const rc = self.setStartupBank(active_bank, false);
        if (rc == impl.err.ok) {
            self.confirmed = true;
            self.rolled_back = false;
        }
        return rc;
    }

    /// Durably revert startup bank to `fallback_bank` (`temporary = false`).
    pub fn rollbackBank(self: *MramBankAdapter, fallback_bank: u8) u16 {
        const rc = self.setStartupBank(fallback_bank, false);
        if (rc == impl.err.ok) {
            self.rolled_back = true;
            self.confirmed = false;
        }
        return rc;
    }

    // --- `fw_ota.FlashIface` callbacks ---

    fn eraseCb(ctx: ?*anyopaque, addr: u32, len: u32) u16 {
        const raw = ctx orelse return impl.err.null_ptr;
        const self: *MramBankAdapter = @ptrCast(@alignCast(raw));
        return self.eraseInactive(addr, len);
    }

    fn programCb(ctx: ?*anyopaque, addr: u32, data: [*]const u8, len: u32) u16 {
        const raw = ctx orelse return impl.err.null_ptr;
        const self: *MramBankAdapter = @ptrCast(@alignCast(raw));
        return self.programInactive(addr, data, len);
    }

    fn setStartupCb(ctx: ?*anyopaque, bank_index: u8, enable: bool) u16 {
        const raw = ctx orelse return impl.err.null_ptr;
        const self: *MramBankAdapter = @ptrCast(@alignCast(raw));
        // During OTA commit (`enable == true`), arm temporary startup-area swap
        // so trial-boot WDT confirmation promotes it permanently on healthy boot.
        return self.setStartupBank(bank_index, enable);
    }

    fn readbackCb(ctx: ?*anyopaque, addr: u32, dst: [*]u8, len: u32) u16 {
        const raw = ctx orelse return impl.err.null_ptr;
        const self: *MramBankAdapter = @ptrCast(@alignCast(raw));
        return self.readbackInactive(addr, dst, len);
    }

    // --- `fw_ota.TrialWdtIface` callbacks ---

    fn armWdtCb(ctx: ?*anyopaque, timeout_ms: u32) u16 {
        const raw = ctx orelse return impl.err.null_ptr;
        const self: *MramBankAdapter = @ptrCast(@alignCast(raw));
        const rc = self.ops.wdtArm(self.ops.ctx, timeout_ms);
        self.last_hal_err = rc;
        if (rc == impl.err.ok) self.wdt_arm_calls +|= 1;
        return rc;
    }

    fn refreshWdtCb(ctx: ?*anyopaque) u16 {
        const raw = ctx orelse return impl.err.null_ptr;
        const self: *MramBankAdapter = @ptrCast(@alignCast(raw));
        const rc = self.ops.wdtRefresh(self.ops.ctx);
        self.last_hal_err = rc;
        if (rc == impl.err.ok) self.wdt_refresh_calls +|= 1;
        return rc;
    }

    fn confirmBankCb(ctx: ?*anyopaque, active_bank: u8) u16 {
        const raw = ctx orelse return impl.err.null_ptr;
        const self: *MramBankAdapter = @ptrCast(@alignCast(raw));
        return self.confirmBank(active_bank);
    }

    fn rollbackBankCb(ctx: ?*anyopaque, fallback_bank: u8) u16 {
        const raw = ctx orelse return impl.err.null_ptr;
        const self: *MramBankAdapter = @ptrCast(@alignCast(raw));
        return self.rollbackBank(fallback_bank);
    }

    /// Build a concrete `fw_ota.FlashIface` targeting the inactive Code-MRAM bank.
    pub fn flashIface(self: *MramBankAdapter) impl.FlashIface {
        return .{
            .erase = eraseCb,
            .program = programCb,
            .set_startup = setStartupCb,
            .readback = readbackCb,
            .inactive_bank_addr = self.layout.inactiveBankAddr(),
            .bank_size_bytes = self.layout.bank_size_bytes,
            .inactive_bank_index = self.layout.inactiveBankIndex(),
            .ctx = self,
        };
    }

    /// Build a concrete `fw_ota.TrialWdtIface` wired to WDT0/IWDT and Code-MRAM
    /// startup-area confirm/rollback (eliminating `not_supported` in `ota_pipeline`).
    pub fn trialWdtIface(
        self: *MramBankAdapter,
        timeout_ms: u32,
        max_trial_ticks: u32,
    ) impl.TrialWdtIface {
        return .{
            .arm = armWdtCb,
            .refresh = refreshWdtCb,
            .confirm_bank = confirmBankCb,
            .rollback_bank = rollbackBankCb,
            .active_bank_index = self.layout.active_bank,
            .fallback_bank_index = self.layout.inactiveBankIndex(),
            .timeout_ms = timeout_ms,
            .max_trial_ticks = max_trial_ticks,
            .ctx = self,
        };
    }

    /// Wire both `cfg.flash` and `cfg.trial_wdt` on an `fw_ota.Cfg`.
    pub fn wireCfg(
        self: *MramBankAdapter,
        cfg: *impl.Cfg,
        timeout_ms: u32,
        max_trial_ticks: u32,
    ) void {
        cfg.flash = self.flashIface();
        cfg.trial_wdt = self.trialWdtIface(timeout_ms, max_trial_ticks);
    }
};

// ============================================================================
// Unit tests
// ============================================================================

const SimCodeMram = struct {
    const bank_size: u32 = 8192;
    const bank_a_addr: u32 = 0x0200_0000;
    const bank_b_addr: u32 = 0x0200_2000;

    bank_a_mem: [bank_size]u8 = @splat(0xAA),
    bank_b_mem: [bank_size]u8 = @splat(0xFF),
    win_low: usize = 0,
    win_high: usize = 0,
    btflg: u8 = 1, // 1 = bank A default, 0 = bank B alternate
    startup_calls: u32 = 0,
    last_target: u8 = 0xFF,
    last_temporary: bool = false,
    wdt_armed_ms: u32 = 0,
    wdt_refreshes: u32 = 0,
    boundary_violations: u32 = 0,
    active_bank_writes: u32 = 0,

    fn sliceFor(self: *SimCodeMram, addr: u32, len: u32) ?[]u8 {
        if (addr >= bank_a_addr and addr + len <= bank_a_addr + bank_size) {
            const off = addr - bank_a_addr;
            return self.bank_a_mem[off .. off + len];
        }
        if (addr >= bank_b_addr and addr + len <= bank_b_addr + bank_size) {
            const off = addr - bank_b_addr;
            return self.bank_b_mem[off .. off + len];
        }
        return null;
    }

    fn setWindow(ctx: ?*anyopaque, low: usize, high: usize) u16 {
        const self: *SimCodeMram = @ptrCast(@alignCast(ctx.?));
        self.win_low = low;
        self.win_high = high;
        return impl.err.ok;
    }

    fn eraseBlock(ctx: ?*anyopaque, mram_addr: u32, _: u8) u16 {
        const self: *SimCodeMram = @ptrCast(@alignCast(ctx.?));
        if ((mram_addr & (phrase_bytes - 1)) != 0) return impl.err.invalid_arg;
        if (self.win_low != 0 or self.win_high != 0) {
            if (mram_addr < self.win_low or mram_addr + phrase_bytes > self.win_high) return impl.err.invalid_size;
        }
        const dst = self.sliceFor(mram_addr, phrase_bytes) orelse return impl.err.invalid_size;
        @memset(dst, 0xFF);
        return impl.err.ok;
    }

    fn writeBlock(ctx: ?*anyopaque, mram_addr: u32, src: [*]const u8, len: u32, _: u8) u16 {
        const self: *SimCodeMram = @ptrCast(@alignCast(ctx.?));
        if (len == 0 or len > phrase_bytes) return impl.err.invalid_arg;
        if ((mram_addr & ~(phrase_bytes - 1)) != ((mram_addr + len - 1) & ~(phrase_bytes - 1))) {
            self.boundary_violations += 1;
            return impl.err.invalid_arg;
        }
        if (self.win_low != 0 or self.win_high != 0) {
            if (mram_addr < self.win_low or mram_addr + len > self.win_high) return impl.err.invalid_size;
        }
        const dst = self.sliceFor(mram_addr, len) orelse return impl.err.invalid_size;
        @memcpy(dst, src[0..len]);
        return impl.err.ok;
    }

    fn readMem(ctx: ?*anyopaque, mram_addr: u32, dst: [*]u8, len: u32) u16 {
        const self: *SimCodeMram = @ptrCast(@alignCast(ctx.?));
        const src = self.sliceFor(mram_addr, len) orelse return impl.err.invalid_size;
        @memcpy(dst[0..len], src);
        return impl.err.ok;
    }

    fn setStartupArea(ctx: ?*anyopaque, target: u8, temporary: bool) u16 {
        const self: *SimCodeMram = @ptrCast(@alignCast(ctx.?));
        if (target > bank_b) return impl.err.invalid_arg;
        self.startup_calls += 1;
        self.last_target = target;
        self.last_temporary = temporary;
        if (!temporary) {
            self.btflg = if (target == bank_a) 1 else 0;
        }
        return impl.err.ok;
    }

    fn getStartupArea(ctx: ?*anyopaque, out_btflg: *u8, out_fspr: *u8) u16 {
        const self: *SimCodeMram = @ptrCast(@alignCast(ctx.?));
        out_btflg.* = self.btflg;
        out_fspr.* = 1;
        return impl.err.ok;
    }

    fn wdtArm(ctx: ?*anyopaque, timeout_ms: u32) u16 {
        const self: *SimCodeMram = @ptrCast(@alignCast(ctx.?));
        self.wdt_armed_ms = timeout_ms;
        return impl.err.ok;
    }

    fn wdtRefresh(ctx: ?*anyopaque) u16 {
        const self: *SimCodeMram = @ptrCast(@alignCast(ctx.?));
        self.wdt_refreshes += 1;
        return impl.err.ok;
    }

    fn ops(self: *SimCodeMram) MramHalOps {
        return .{
            .ctx = self,
            .setWindow = setWindow,
            .eraseBlock = eraseBlock,
            .writeBlock = writeBlock,
            .readMem = readMem,
            .setStartupArea = setStartupArea,
            .getStartupArea = getStartupArea,
            .wdtArm = wdtArm,
            .wdtRefresh = wdtRefresh,
        };
    }

    fn layout(active: u8) BankLayout {
        return .{
            .bank_a_addr = bank_a_addr,
            .bank_b_addr = bank_b_addr,
            .bank_size_bytes = bank_size,
            .active_bank = active,
            .world = world_secure,
        };
    }
};

test "BankLayout rejects overlapping banks, unaligned addresses, and invalid bank index" {
    var sim = SimCodeMram{};
    try std.testing.expectError(error.InvalidLayout, MramBankAdapter.init(.{
        .bank_a_addr = 0x0200_0000,
        .bank_b_addr = 0x0200_1000,
        .bank_size_bytes = 0x2000,
        .active_bank = bank_a,
    }, sim.ops()));
    try std.testing.expectError(error.InvalidLayout, MramBankAdapter.init(.{
        .bank_a_addr = 0x0200_0004,
        .bank_b_addr = 0x0200_2000,
        .bank_size_bytes = 0x2000,
        .active_bank = bank_a,
    }, sim.ops()));
    try std.testing.expectError(error.InvalidLayout, MramBankAdapter.init(.{
        .bank_a_addr = 0x0200_0000,
        .bank_b_addr = 0x0200_2000,
        .bank_size_bytes = 0x2000,
        .active_bank = 2,
    }, sim.ops()));
}

test "MramBankAdapter protects active bank and splits unaligned writes into 32-byte phrases" {
    var sim = SimCodeMram{};
    var adapter = try MramBankAdapter.init(SimCodeMram.layout(bank_a), sim.ops());

    // Attempting to erase or program active bank A must fail closed.
    var payload: [99]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @truncate(i * 3 + 7);
    try std.testing.expectEqual(impl.err.invalid_size, adapter.eraseInactive(SimCodeMram.bank_a_addr, 64));
    try std.testing.expectEqual(impl.err.invalid_size, adapter.programInactive(SimCodeMram.bank_a_addr, &payload, payload.len));

    // Programming inactive bank B at an unaligned offset splits across 32B boundaries cleanly.
    const dst_addr = SimCodeMram.bank_b_addr + 5;
    try std.testing.expectEqual(impl.err.ok, adapter.eraseInactive(dst_addr, payload.len));
    try std.testing.expectEqual(impl.err.ok, adapter.programInactive(dst_addr, &payload, payload.len));
    try std.testing.expectEqual(@as(u32, 0), sim.boundary_violations);

    var readback: [99]u8 = @splat(0);
    try std.testing.expectEqual(impl.err.ok, adapter.readbackInactive(dst_addr, &readback, readback.len));
    try std.testing.expectEqualSlices(u8, &payload, &readback);
    // Active bank A remained untouched.
    try std.testing.expectEqual(@as(u8, 0xAA), sim.bank_a_mem[0]);
}

test "MramBankAdapter drives full fw_ota RA8U bundle staging, swap, trial confirm, and rollback" {
    const TestStream = struct {
        data: []const u8 = &.{},
        pos: usize = 0,
        sha: std.crypto.hash.sha2.Sha256 = undefined,
        resets: u32 = 0,

        fn open(ctx: ?*anyopaque, _: [*:0]const u8, out_len: *u32) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.pos = 0;
            out_len.* = @intCast(self.data.len);
            return impl.err.ok;
        }
        fn read(ctx: ?*anyopaque, dst: [*]u8, cap: u32, out_got: *u32) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            const rem = self.data.len - self.pos;
            const n = @min(@as(usize, cap), rem);
            @memcpy(dst[0..n], self.data[self.pos..][0..n]);
            self.pos += n;
            out_got.* = @intCast(n);
            return impl.err.ok;
        }
        fn close(_: ?*anyopaque) u16 {
            return impl.err.ok;
        }
        fn shaInit(ctx: ?*anyopaque) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.sha = std.crypto.hash.sha2.Sha256.init(.{});
            return impl.err.ok;
        }
        fn shaUpdate(ctx: ?*anyopaque, data: [*]const u8, len: u32) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.sha.update(data[0..len]);
            return impl.err.ok;
        }
        fn shaFinal(ctx: ?*anyopaque, out: [*]u8) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            var digest: [32]u8 = undefined;
            self.sha.final(&digest);
            @memcpy(out[0..32], &digest);
            return impl.err.ok;
        }
        fn ecdsaVerify(_: ?*anyopaque, _: u32, _: [*]const u8, _: [*]const u8, _: u32) u16 {
            return impl.err.ok;
        }
    };

    const ResetSpy = struct {
        var count: u32 = 0;
        fn hook() void {
            count += 1;
        }
    };

    // Build a valid single-image RA8U bundle.
    var app_img: [384]u8 = undefined;
    for (&app_img, 0..) |*b, i| b.* = @truncate(i * 11 + 1);
    const pay_off: u32 = bn.expectedPayloadsOffset(1);
    const total: u32 = @intCast(std.mem.alignForward(usize, pay_off + app_img.len, bn.page_align));
    var bundle_buf: [1024]u8 = @splat(0);
    var app_sha: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(&app_img, &app_sha, .{});

    const hdr = bn.Header{
        .magic = bn.magic,
        .format_version = bn.format_version,
        .header_bytes = bn.header_bytes,
        .bundle_version = 3,
        .image_count = 1,
        .flags = 0,
        .total_bytes = total,
        .payloads_offset = pay_off,
        .sig_len = bn.sig_slot_bytes,
        .reserved = 0,
    };
    const desc = bn.ImageDesc{
        .target = @backingInt(bn.Target.fw_app),
        .format = @backingInt(bn.PayloadFmt.rot1_img),
        .flags = 0,
        .image_version = 3,
        .compat_proto_ver = 1,
        .offset = pay_off,
        .size = app_img.len,
        .reserved0 = 0,
        .reserved1 = 0,
        .sha256 = app_sha,
    };
    @memcpy(bundle_buf[0..@sizeOf(bn.Header)], std.mem.asBytes(&hdr));
    @memcpy(bundle_buf[bn.header_bytes..][0..@sizeOf(bn.ImageDesc)], std.mem.asBytes(&desc));
    @memset(bundle_buf[bn.header_bytes + bn.desc_bytes ..][0..bn.sig_slot_bytes], 0x42);
    @memcpy(bundle_buf[pay_off..][0..app_img.len], &app_img);

    // --- Phase 1: Booted from Bank A, stage RA8U bundle to Bank B and temporary-swap ---
    var sim = SimCodeMram{ .btflg = 1 };
    var adapter = try MramBankAdapter.init(SimCodeMram.layout(bank_b), sim.ops());
    try std.testing.expectEqual(impl.err.ok, adapter.detectActiveBank());
    try std.testing.expectEqual(bank_a, adapter.layout.active_bank);

    var stream = TestStream{ .data = bundle_buf[0..total] };
    ResetSpy.count = 0;
    _ = ota.deinit();
    defer _ = ota.deinit();

    var cfg = impl.Cfg{
        .pubkey_handle = 1,
        .net = .{ .open = TestStream.open, .read = TestStream.read, .close = TestStream.close, .ctx = &stream },
        .crypto = .{
            .sha256_init = TestStream.shaInit,
            .sha256_update = TestStream.shaUpdate,
            .sha256_final = TestStream.shaFinal,
            .ecdsa_verify = TestStream.ecdsaVerify,
            .ctx = &stream,
        },
        .reset_hook = ResetSpy.hook,
    };
    const murl = "https://ota.local/manifest.json";
    @memcpy(cfg.manifest_url[0..murl.len], murl);
    adapter.wireCfg(&cfg, impl.default_trial_wdt_timeout_ms, 3);

    try std.testing.expectEqual(impl.err.ok, ota.init(&cfg));

    var manifest = impl.Manifest{
        .image_size_bytes = total,
        .signature_len = bn.sig_slot_bytes,
    };
    @memcpy(manifest.version[0..5], "3.0.0");
    @memcpy(manifest.image_url[0..11], "bundle.ra8u");

    try std.testing.expectEqual(impl.err.ok, ota.downloadToInactiveBank(&manifest));
    try std.testing.expectEqualSlices(u8, &app_img, sim.bank_b_mem[0..app_img.len]);
    try std.testing.expectEqual(impl.err.ok, ota.verifySignature(&manifest));
    try std.testing.expectEqual(impl.err.ok, ota.commitAndReboot());
    try std.testing.expectEqual(bank_b, sim.last_target);
    try std.testing.expect(sim.last_temporary);
    try std.testing.expectEqual(@as(u32, 1), ResetSpy.count);

    // --- Phase 2: Post-swap trial boot on Bank B -> WDT arm, feed, and permanent confirm ---
    _ = ota.deinit();
    var trial_adapter = try MramBankAdapter.init(SimCodeMram.layout(bank_b), sim.ops());
    trial_adapter.wireCfg(&cfg, impl.default_trial_wdt_timeout_ms, 3);
    try std.testing.expectEqual(impl.err.ok, ota.init(&cfg));

    try std.testing.expectEqual(impl.err.ok, ota.beginTrialBoot());
    try std.testing.expectEqual(impl.default_trial_wdt_timeout_ms, sim.wdt_armed_ms);
    try std.testing.expectEqual(impl.err.ok, ota.tickTrialBoot());
    try std.testing.expectEqual(@as(u32, 1), sim.wdt_refreshes);

    try std.testing.expectEqual(impl.err.ok, ota.confirmTrialBoot());
    try std.testing.expect(trial_adapter.confirmed);
    try std.testing.expectEqual(bank_b, sim.last_target);
    try std.testing.expect(!sim.last_temporary);
    try std.testing.expectEqual(@as(u8, 0), sim.btflg); // BTFLG=0 => Bank B persistent!

    // Verify ota_pipeline session commit.confirm & commit.rollback hooks resolve (no not_supported).
    const pl_commit = ota.pipelineState().session.cfg.commit;
    try std.testing.expectEqual(impl.err.ok, pl_commit.confirm.?(pl_commit.ctx));
    try std.testing.expectEqual(impl.err.ok, pl_commit.rollback.?(pl_commit.ctx, 0));
    try std.testing.expectEqual(bank_a, sim.last_target);
    try std.testing.expect(!sim.last_temporary);

    // --- Phase 3: Trial countdown expiry triggers automatic rollback to Bank A + reset ---
    _ = ota.deinit();
    var rb_adapter = try MramBankAdapter.init(SimCodeMram.layout(bank_b), sim.ops());
    rb_adapter.wireCfg(&cfg, impl.default_trial_wdt_timeout_ms, 2);
    try std.testing.expectEqual(impl.err.ok, ota.init(&cfg));

    try std.testing.expectEqual(impl.err.ok, ota.beginTrialBoot());
    try std.testing.expectEqual(impl.err.ok, ota.tickTrialBoot());
    try std.testing.expectEqual(impl.err.timeout, ota.tickTrialBoot());
    try std.testing.expect(rb_adapter.rolled_back);
    try std.testing.expectEqual(bank_a, sim.last_target);
    try std.testing.expect(!sim.last_temporary);
    try std.testing.expectEqual(@as(u8, 1), sim.btflg); // BTFLG=1 => Bank A restored!
    try std.testing.expectEqual(@as(u32, 2), ResetSpy.count);
}

test "wdtCfgForTimeoutMs produces legal WDTCR TOPS/CKS codes and bindHal resolves ra8_hal" {
    const cfg_short = wdtCfgForTimeoutMs(100, 60_000_000);
    try std.testing.expect(cfg_short.timeout <= 3);
    try std.testing.expectEqual(@as(u8, 1), cfg_short.on_expiry);

    const cfg_long = wdtCfgForTimeoutMs(5000, 60_000_000);
    try std.testing.expectEqual(@as(u8, 3), cfg_long.timeout);
    try std.testing.expectEqual(@as(u8, 0x8), cfg_long.clock_div);

    const FakeHal = struct {
        var opened: u32 = 0;
        var startup_bank: u8 = 0xFF;
        var wdt_inits: u32 = 0;
        var wdt_kicks: u32 = 0;

        pub const flash = struct {
            pub fn open(_: ?*const anyopaque) u16 {
                opened += 1;
                return impl.err.ok;
            }
            pub fn setWindow(_: usize, _: usize) u16 {
                return impl.err.ok;
            }
            pub fn eraseBlock(_: u32, _: u8) u16 {
                return impl.err.ok;
            }
            pub fn writeBlock(_: u32, _: ?[*]const u8, _: u32, _: u8) u16 {
                return impl.err.ok;
            }
            pub fn ra8_flash_read_mem(_: u32, dst: [*]u8, len: u32) u16 {
                @memset(dst[0..len], 0x55);
                return impl.err.ok;
            }
            pub fn setStartupArea(target: u8, _: bool) u16 {
                startup_bank = target;
                return impl.err.ok;
            }
            pub fn getStartupArea(out_btflg: ?*anyopaque, out_fspr: ?*anyopaque) u16 {
                @as(*u8, @ptrCast(out_btflg.?)).* = 1;
                @as(*u8, @ptrCast(out_fspr.?)).* = 1;
                return impl.err.ok;
            }
        };
        pub const wdt = struct {
            pub fn init(_: ?*const anyopaque) u16 {
                wdt_inits += 1;
                return impl.err.ok;
            }
            pub fn refreshDeferred() void {
                wdt_kicks += 1;
            }
        };
    };

    FakeHal.opened = 0;
    FakeHal.startup_bank = 0xFF;
    FakeHal.wdt_inits = 0;
    FakeHal.wdt_kicks = 0;

    var adapter = try MramBankAdapter.initHal(FakeHal, SimCodeMram.layout(bank_a));
    try std.testing.expectEqual(impl.err.ok, adapter.detectActiveBank());
    try std.testing.expectEqual(impl.err.ok, adapter.eraseInactive(SimCodeMram.bank_b_addr, 64));
    try std.testing.expectEqual(@as(u32, 1), FakeHal.opened);

    const tw = adapter.trialWdtIface(impl.default_trial_wdt_timeout_ms, 5);
    try std.testing.expectEqual(impl.err.ok, tw.arm.?(tw.ctx, tw.timeout_ms));
    try std.testing.expectEqual(impl.err.ok, tw.refresh.?(tw.ctx));
    try std.testing.expectEqual(impl.err.ok, tw.confirm_bank.?(tw.ctx, bank_b));
    try std.testing.expectEqual(@as(u32, 1), FakeHal.wdt_inits);
    try std.testing.expectEqual(@as(u32, 1), FakeHal.wdt_kicks);
    try std.testing.expectEqual(bank_b, FakeHal.startup_bank);
}
