//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Concrete RA8 MRAM, xSPI NOR, and LPM/PWR adapters for `fw_log` (`RA8FW-2695`).
//!
//! Bridges `CrashDump` (`crashdump.Storage`), `RingLog` (`ring_log.FlashSink`),
//! and `PowerGovernor` (`power.Hooks`) directly to `ra8_hal` flash/xSPI/LPM
//! APIs with zero heap allocation and full Cortex-M85 freestanding support.

const std = @import("std");
const builtin = @import("builtin");
const crashdump = @import("crashdump.zig");
const ring_log = @import("ring_log.zig");
const power = @import("power.zig");

/// RA8D2 Code-MRAM minimum write/erase phrase size (HUM Ch 59).
pub const phrase_bytes: u32 = 32;
/// Default xSPI external NOR sector erase size (4 KiB).
pub const default_xspi_sector_bytes: u32 = 4096;
/// Default xSPI external NOR page program size (256 bytes).
pub const default_xspi_page_bytes: u32 = 256;

/// Code-MRAM security world selectors matching `ra8_hal` (`internal/flash.zig`).
pub const world_ns: u8 = 0;
pub const world_secure: u8 = 1;

/// `ra8_err_t` status codes used by HAL flash/LPM bindings.
pub const err_ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_hw_error: u16 = 0x204;
pub const err_out_of_range: u16 = 0x208;

pub const InitError = error{
    UnalignedAddress,
    UnalignedSize,
    RegionTooSmall,
    AddressOverflow,
    InvalidGeometry,
};

/// Low-level Code-MRAM operations vtable matching `ra8_hal` flash ABI.
pub const MramOps = struct {
    ctx: ?*anyopaque = null,
    eraseBlock: *const fn (ctx: ?*anyopaque, mram_addr: u32, world: u8) u16,
    writeBlock: *const fn (ctx: ?*anyopaque, mram_addr: u32, src: ?[*]const u8, len: u32, world: u8) u16,
    readMem: *const fn (ctx: ?*anyopaque, mram_addr: u32, dst: [*]u8, len: u32) u16,
    setWindow: ?*const fn (ctx: ?*anyopaque, low: usize, high: usize) u16 = null,

    /// Bind directly to `ra8_hal` (typed `ra8_hal.flash` facade or compatible test double).
    pub fn bindHal(comptime Hal: type) MramOps {
        const Flash = if (@hasDecl(Hal, "flash")) Hal.flash else Hal;
        const Impl = struct {
            fn erase(_: ?*anyopaque, mram_addr: u32, world: u8) u16 {
                if (@hasDecl(Flash, "eraseBlock")) return Flash.eraseBlock(mram_addr, world);
                return Flash.ra8_flash_erase_block(mram_addr, world);
            }

            fn write(_: ?*anyopaque, mram_addr: u32, src: ?[*]const u8, len: u32, world: u8) u16 {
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
                    return err_ok;
                }
                return err_hw_error;
            }

            fn window(_: ?*anyopaque, low: usize, high: usize) u16 {
                if (@hasDecl(Flash, "setWindow")) return Flash.setWindow(low, high);
                return Flash.ra8_flash_set_window(low, high);
            }
        };
        return .{
            .ctx = null,
            .eraseBlock = Impl.erase,
            .writeBlock = Impl.write,
            .readMem = Impl.read,
            .setWindow = if (@hasDecl(Flash, "setWindow") or @hasDecl(Flash, "ra8_flash_set_window")) Impl.window else null,
        };
    }
};

pub const MramConfig = struct {
    /// Physical Code-MRAM region start address (must be 32-byte aligned).
    base_addr: u32,
    /// Region size in bytes (must be a non-zero multiple of 32 bytes).
    size_bytes: u32,
    /// Security world selector (`world_ns` or `world_secure`).
    world: u8 = world_secure,
    /// When true and `setWindow` is wired, fences writes to `[base_addr, base_addr + size_bytes)`.
    enforce_window: bool = false,
};

/// Concrete RA8 Code-MRAM persistent store for `CrashDump` and `RingLog`.
///
/// Enforces region bounds and 32-byte MRAM phrase boundaries on every write so
/// `ra8_flash_write_block` never receives a cross-phrase write.
pub const MramStore = struct {
    cfg: MramConfig,
    ops: MramOps,
    erase_ops: u32 = 0,
    write_ops: u32 = 0,
    read_ops: u32 = 0,
    last_hal_err: u16 = err_ok,

    pub fn init(cfg: MramConfig, ops: MramOps) InitError!MramStore {
        if ((cfg.base_addr & (phrase_bytes - 1)) != 0) return error.UnalignedAddress;
        if (cfg.size_bytes == 0 or (cfg.size_bytes & (phrase_bytes - 1)) != 0) return error.UnalignedSize;
        if (cfg.size_bytes < crashdump.header_bytes + crashdump.crc_bytes) return error.RegionTooSmall;
        _ = std.math.add(u32, cfg.base_addr, cfg.size_bytes) catch return error.AddressOverflow;
        return .{
            .cfg = cfg,
            .ops = ops,
        };
    }

    pub fn initHal(comptime Hal: type, cfg: MramConfig) InitError!MramStore {
        return init(cfg, MramOps.bindHal(Hal));
    }

    pub fn capacity(self: *const MramStore) usize {
        return self.cfg.size_bytes;
    }

    pub fn lastHalError(self: *const MramStore) u16 {
        return self.last_hal_err;
    }

    fn applyWindow(self: *MramStore) bool {
        if (!self.cfg.enforce_window) return true;
        const set_win = self.ops.setWindow orelse return true;
        const low: usize = self.cfg.base_addr;
        const high: usize = low + @as(usize, self.cfg.size_bytes);
        const rc = set_win(self.ops.ctx, low, high);
        self.last_hal_err = rc;
        return rc == err_ok;
    }

    pub fn eraseRange(self: *MramStore, offset: u32, len: usize) bool {
        const len_u32 = std.math.cast(u32, len) orelse return false;
        const end_off = std.math.add(u32, offset, len_u32) catch return false;
        if (end_off > self.cfg.size_bytes) return false;
        if (len_u32 == 0) return true;
        if (!self.applyWindow()) return false;

        const aligned_start = offset & ~(phrase_bytes - 1);
        const aligned_end = std.mem.alignForward(u32, end_off, phrase_bytes);
        if (aligned_end > self.cfg.size_bytes) return false;

        var cursor = aligned_start;
        while (cursor < aligned_end) : (cursor += phrase_bytes) {
            const addr = self.cfg.base_addr + cursor;
            const rc = self.ops.eraseBlock(self.ops.ctx, addr, self.cfg.world);
            self.last_hal_err = rc;
            if (rc != err_ok) return false;
            self.erase_ops +|= 1;
        }
        return true;
    }

    pub fn eraseAll(self: *MramStore) bool {
        return self.eraseRange(0, self.cfg.size_bytes);
    }

    pub fn writeBytes(self: *MramStore, offset: u32, data: []const u8) bool {
        const len_u32 = std.math.cast(u32, data.len) orelse return false;
        const end_off = std.math.add(u32, offset, len_u32) catch return false;
        if (end_off > self.cfg.size_bytes) return false;
        if (data.len == 0) return true;
        if (!self.applyWindow()) return false;

        var pos: usize = 0;
        var cur_off: u32 = offset;
        while (pos < data.len) {
            const addr = self.cfg.base_addr + cur_off;
            const phrase_off = addr & (phrase_bytes - 1);
            const phrase_rem: usize = @intCast(phrase_bytes - phrase_off);
            const take: usize = @min(data.len - pos, phrase_rem);

            const rc = self.ops.writeBlock(
                self.ops.ctx,
                addr,
                data[pos..].ptr,
                @intCast(take),
                self.cfg.world,
            );
            self.last_hal_err = rc;
            if (rc != err_ok) return false;
            self.write_ops +|= 1;
            pos += take;
            cur_off += @intCast(take);
        }
        return true;
    }

    pub fn readBytes(self: *MramStore, offset: u32, out: []u8) bool {
        const len_u32 = std.math.cast(u32, out.len) orelse return false;
        const end_off = std.math.add(u32, offset, len_u32) catch return false;
        if (end_off > self.cfg.size_bytes) return false;
        if (out.len == 0) return true;

        const addr = self.cfg.base_addr + offset;
        const rc = self.ops.readMem(self.ops.ctx, addr, out.ptr, len_u32);
        self.last_hal_err = rc;
        if (rc != err_ok) return false;
        self.read_ops +|= 1;
        return true;
    }

    fn storageEraseAll(ctx: ?*anyopaque) bool {
        const raw = ctx orelse return false;
        const self: *MramStore = @ptrCast(@alignCast(raw));
        return self.eraseAll();
    }

    fn storageWrite(ctx: ?*anyopaque, offset: u32, data: []const u8) bool {
        const raw = ctx orelse return false;
        const self: *MramStore = @ptrCast(@alignCast(raw));
        return self.writeBytes(offset, data);
    }

    fn storageRead(ctx: ?*anyopaque, offset: u32, out: []u8) bool {
        const raw = ctx orelse return false;
        const self: *MramStore = @ptrCast(@alignCast(raw));
        return self.readBytes(offset, out);
    }

    fn sinkEraseRange(ctx: ?*anyopaque, offset: u32, len: usize) bool {
        const raw = ctx orelse return false;
        const self: *MramStore = @ptrCast(@alignCast(raw));
        return self.eraseRange(offset, len);
    }

    /// Return a `crashdump.Storage` vtable backed by this MRAM region.
    pub fn crashStorage(self: *MramStore) crashdump.Storage {
        return .{
            .ctx = self,
            .capacity = self.cfg.size_bytes,
            .eraseFn = storageEraseAll,
            .writeFn = storageWrite,
            .readFn = storageRead,
        };
    }

    /// Return a `ring_log.FlashSink` vtable backed by this MRAM region.
    pub fn ringFlashSink(self: *MramStore) ring_log.FlashSink {
        return .{
            .ctx = self,
            .eraseFn = sinkEraseRange,
            .writeFn = storageWrite,
        };
    }

    pub fn recordCrashDump(self: *MramStore, dump: *const crashdump.CrashDump) crashdump.PersistError!usize {
        return crashdump.recordToStorage(self.crashStorage(), dump);
    }

    pub fn loadCrashDump(self: *MramStore) (crashdump.PersistError || crashdump.DecodeError)!crashdump.CrashDump {
        return crashdump.loadFromStorage(self.crashStorage());
    }

    pub fn hasValidCrashDump(self: *MramStore) bool {
        return crashdump.hasValidDump(self.crashStorage());
    }

    pub fn clearCrashDump(self: *MramStore) crashdump.PersistError!void {
        return crashdump.clearStorage(self.crashStorage());
    }
};

/// Low-level xSPI external NOR flash operations matching `ra8_hal` xSPI ABI.
pub const XspiNorOps = struct {
    ctx: ?*anyopaque = null,
    eraseSector: *const fn (ctx: ?*anyopaque, instance: u8, flash_off: u32) u16,
    programPage: *const fn (ctx: ?*anyopaque, instance: u8, flash_off: u32, data: ?[*]const u8, len: u32) u16,
    readFlash: *const fn (ctx: ?*anyopaque, instance: u8, flash_off: u32, dst: ?[*]u8, len: u32) u16,

    /// Bind directly to `ra8_hal` xSPI NOR functions.
    pub fn bindHal(comptime Hal: type) XspiNorOps {
        const Xspi = if (@hasDecl(Hal, "xspi")) Hal.xspi else Hal;
        const Impl = struct {
            fn erase(_: ?*anyopaque, instance: u8, flash_off: u32) u16 {
                if (@hasDecl(Xspi, "flashEraseSector")) return Xspi.flashEraseSector(instance, flash_off);
                return Xspi.ra8_xspi_flash_erase_sector(instance, flash_off);
            }
            fn prog(_: ?*anyopaque, instance: u8, flash_off: u32, data: ?[*]const u8, len: u32) u16 {
                if (@hasDecl(Xspi, "flashProgram")) return Xspi.flashProgram(instance, flash_off, data, len);
                return Xspi.ra8_xspi_flash_program(instance, flash_off, data, len);
            }
            fn read(_: ?*anyopaque, instance: u8, flash_off: u32, dst: ?[*]u8, len: u32) u16 {
                if (@hasDecl(Xspi, "flashRead")) return Xspi.flashRead(instance, flash_off, dst, len);
                return Xspi.ra8_xspi_flash_read(instance, flash_off, dst, len);
            }
        };
        return .{
            .ctx = null,
            .eraseSector = Impl.erase,
            .programPage = Impl.prog,
            .readFlash = Impl.read,
        };
    }
};

pub const XspiNorConfig = struct {
    instance: u8 = 0,
    base_offset: u32,
    size_bytes: u32,
    sector_bytes: u32 = default_xspi_sector_bytes,
    page_bytes: u32 = default_xspi_page_bytes,
};

/// Concrete xSPI external NOR flash store for `CrashDump` and `RingLog`.
pub const XspiNorStore = struct {
    cfg: XspiNorConfig,
    ops: XspiNorOps,
    erase_sectors: u32 = 0,
    program_calls: u32 = 0,
    last_hal_err: u16 = err_ok,

    pub fn init(cfg: XspiNorConfig, ops: XspiNorOps) InitError!XspiNorStore {
        if (cfg.sector_bytes == 0 or !std.math.isPowerOfTwo(cfg.sector_bytes)) return error.InvalidGeometry;
        if (cfg.page_bytes == 0 or !std.math.isPowerOfTwo(cfg.page_bytes)) return error.InvalidGeometry;
        if (cfg.page_bytes > cfg.sector_bytes) return error.InvalidGeometry;
        if ((cfg.base_offset & (cfg.sector_bytes - 1)) != 0) return error.UnalignedAddress;
        if (cfg.size_bytes == 0 or (cfg.size_bytes & (cfg.sector_bytes - 1)) != 0) return error.UnalignedSize;
        if (cfg.size_bytes < crashdump.header_bytes + crashdump.crc_bytes) return error.RegionTooSmall;
        _ = std.math.add(u32, cfg.base_offset, cfg.size_bytes) catch return error.AddressOverflow;
        return .{ .cfg = cfg, .ops = ops };
    }

    pub fn initHal(comptime Hal: type, cfg: XspiNorConfig) InitError!XspiNorStore {
        return init(cfg, XspiNorOps.bindHal(Hal));
    }

    pub fn eraseRange(self: *XspiNorStore, offset: u32, len: usize) bool {
        const len_u32 = std.math.cast(u32, len) orelse return false;
        const end_off = std.math.add(u32, offset, len_u32) catch return false;
        if (end_off > self.cfg.size_bytes) return false;
        if (len_u32 == 0) return true;

        const aligned_start = offset & ~(self.cfg.sector_bytes - 1);
        const aligned_end = std.mem.alignForward(u32, end_off, self.cfg.sector_bytes);
        if (aligned_end > self.cfg.size_bytes) return false;

        var cursor = aligned_start;
        while (cursor < aligned_end) : (cursor += self.cfg.sector_bytes) {
            const rc = self.ops.eraseSector(self.ops.ctx, self.cfg.instance, self.cfg.base_offset + cursor);
            self.last_hal_err = rc;
            if (rc != err_ok) return false;
            self.erase_sectors +|= 1;
        }
        return true;
    }

    pub fn writeBytes(self: *XspiNorStore, offset: u32, data: []const u8) bool {
        const len_u32 = std.math.cast(u32, data.len) orelse return false;
        const end_off = std.math.add(u32, offset, len_u32) catch return false;
        if (end_off > self.cfg.size_bytes) return false;
        if (data.len == 0) return true;

        var pos: usize = 0;
        var cur_off: u32 = offset;
        while (pos < data.len) {
            const flash_off = self.cfg.base_offset + cur_off;
            const page_off = flash_off & (self.cfg.page_bytes - 1);
            const page_rem: usize = @intCast(self.cfg.page_bytes - page_off);
            const take: usize = @min(data.len - pos, page_rem);

            const rc = self.ops.programPage(
                self.ops.ctx,
                self.cfg.instance,
                flash_off,
                data[pos..].ptr,
                @intCast(take),
            );
            self.last_hal_err = rc;
            if (rc != err_ok) return false;
            self.program_calls +|= 1;
            pos += take;
            cur_off += @intCast(take);
        }
        return true;
    }

    pub fn readBytes(self: *XspiNorStore, offset: u32, out: []u8) bool {
        const len_u32 = std.math.cast(u32, out.len) orelse return false;
        const end_off = std.math.add(u32, offset, len_u32) catch return false;
        if (end_off > self.cfg.size_bytes) return false;
        if (out.len == 0) return true;

        const rc = self.ops.readFlash(self.ops.ctx, self.cfg.instance, self.cfg.base_offset + offset, out.ptr, len_u32);
        self.last_hal_err = rc;
        return rc == err_ok;
    }

    fn storageEraseAll(ctx: ?*anyopaque) bool {
        const raw = ctx orelse return false;
        const self: *XspiNorStore = @ptrCast(@alignCast(raw));
        return self.eraseRange(0, self.cfg.size_bytes);
    }

    fn storageWrite(ctx: ?*anyopaque, offset: u32, data: []const u8) bool {
        const raw = ctx orelse return false;
        const self: *XspiNorStore = @ptrCast(@alignCast(raw));
        return self.writeBytes(offset, data);
    }

    fn storageRead(ctx: ?*anyopaque, offset: u32, out: []u8) bool {
        const raw = ctx orelse return false;
        const self: *XspiNorStore = @ptrCast(@alignCast(raw));
        return self.readBytes(offset, out);
    }

    fn sinkEraseRange(ctx: ?*anyopaque, offset: u32, len: usize) bool {
        const raw = ctx orelse return false;
        const self: *XspiNorStore = @ptrCast(@alignCast(raw));
        return self.eraseRange(offset, len);
    }

    pub fn crashStorage(self: *XspiNorStore) crashdump.Storage {
        return .{
            .ctx = self,
            .capacity = self.cfg.size_bytes,
            .eraseFn = storageEraseAll,
            .writeFn = storageWrite,
            .readFn = storageRead,
        };
    }

    pub fn ringFlashSink(self: *XspiNorStore) ring_log.FlashSink {
        return .{
            .ctx = self,
            .eraseFn = sinkEraseRange,
            .writeFn = storageWrite,
        };
    }
};

/// RA8 LPM mode encodings matching `ra8_hal/src/internal/lpm.zig`.
pub const lpm_mode_sleep: u8 = 0;
pub const lpm_mode_deep_sleep: u8 = 2;
pub const lpm_mode_sw_standby: u8 = 8;

/// Low-level RA8 LPM / PWR operations matching `ra8_hal.lpm` / `ra8_hal`.
pub const LpmOps = struct {
    ctx: ?*anyopaque = null,
    enterSleep: *const fn (ctx: ?*anyopaque, mode: u8) u16,
    enterDeepStandby: ?*const fn (ctx: ?*anyopaque) u16 = null,
    setWakeupSources: ?*const fn (ctx: ?*anyopaque, wupen0: u32, wupen1: u32) u16 = null,

    /// Bind directly to `ra8_hal` (`ra8_hal.lpm` facade or `ra8_hal`).
    pub fn bindHal(comptime Hal: type) LpmOps {
        const Impl = struct {
            fn sleep(_: ?*anyopaque, mode: u8) u16 {
                if (@hasDecl(Hal, "lpm") and @hasDecl(Hal.lpm, "enterSleep")) {
                    return Hal.lpm.enterSleep(mode);
                }
                const Abi = Hal;
                return Abi.ra8_lpm_enter_sleep(mode);
            }

            fn deepStandby(_: ?*anyopaque) u16 {
                if (@hasDecl(Hal, "lpm") and @hasDecl(Hal.lpm, "enterDeepStandby")) {
                    return Hal.lpm.enterDeepStandby();
                }
                const Abi = Hal;
                return Abi.ra8_lpm_enter_deep_standby();
            }

            fn wakeup(_: ?*anyopaque, wupen0: u32, wupen1: u32) u16 {
                if (@hasDecl(Hal, "lpm") and @hasDecl(Hal.lpm, "setWakeupSources")) {
                    return Hal.lpm.setWakeupSources(wupen0, wupen1);
                }
                const Abi = Hal;
                return Abi.ra8_lpm_set_wakeup_sources(wupen0, wupen1);
            }
        };
        const Abi = Hal;
        const has_deep = (@hasDecl(Hal, "lpm") and @hasDecl(Hal.lpm, "enterDeepStandby")) or
            @hasDecl(Abi, "ra8_lpm_enter_deep_standby");
        const has_wake = (@hasDecl(Hal, "lpm") and @hasDecl(Hal.lpm, "setWakeupSources")) or
            @hasDecl(Abi, "ra8_lpm_set_wakeup_sources");
        return .{
            .ctx = null,
            .enterSleep = Impl.sleep,
            .enterDeepStandby = if (has_deep) Impl.deepStandby else null,
            .setWakeupSources = if (has_wake) Impl.wakeup else null,
        };
    }
};

pub const LpmAdapterConfig = struct {
    wakeup_wupen0: u32 = 0,
    wakeup_wupen1: u32 = 0,
    light_sleep_mode: u8 = lpm_mode_sleep,
    deep_sleep_mode: u8 = lpm_mode_deep_sleep,
    allow_deep_standby: bool = true,
    allow_hibernation: bool = true,
    /// Optional board-level prepare veto callback (e.g. active DMA / USB).
    boardPrepareFn: ?*const fn (ctx: ?*anyopaque, from: power.PowerState, to: power.PowerState) bool = null,
    /// Optional board-level resume callback (e.g. re-enabling peripheral clocks).
    boardResumeFn: ?*const fn (ctx: ?*anyopaque, from: power.PowerState, reason: power.WakeReason) void = null,
    board_ctx: ?*anyopaque = null,
};

/// Concrete `power.Hooks` adapter driving RA8 LPM sleep and deep-standby modes.
pub const Ra8LpmAdapter = struct {
    ops: LpmOps,
    cfg: LpmAdapterConfig = .{},
    sleep_entries: u32 = 0,
    deep_sleep_entries: u32 = 0,
    deep_standby_entries: u32 = 0,
    resumes: u32 = 0,
    last_hal_err: u16 = err_ok,

    pub fn init(ops: LpmOps, cfg: LpmAdapterConfig) Ra8LpmAdapter {
        return .{ .ops = ops, .cfg = cfg };
    }

    pub fn initHal(comptime Hal: type, cfg: LpmAdapterConfig) Ra8LpmAdapter {
        return init(LpmOps.bindHal(Hal), cfg);
    }

    fn prepareHook(ctx: ?*anyopaque, from: power.PowerState, to: power.PowerState) bool {
        const raw = ctx orelse return false;
        const self: *Ra8LpmAdapter = @ptrCast(@alignCast(raw));
        if (to == .deep_sleep and !self.cfg.allow_deep_standby) return false;
        if (to == .hibernation and !self.cfg.allow_hibernation) return false;
        if (self.cfg.boardPrepareFn) |board_prepare| {
            if (!board_prepare(self.cfg.board_ctx, from, to)) return false;
        }
        if (to == .deep_sleep or to == .hibernation) {
            if (self.ops.setWakeupSources) |set_wake| {
                const rc = set_wake(self.ops.ctx, self.cfg.wakeup_wupen0, self.cfg.wakeup_wupen1);
                self.last_hal_err = rc;
                if (rc != err_ok) return false;
            }
        }
        return true;
    }

    fn enterHook(ctx: ?*anyopaque, state: power.PowerState) void {
        const raw = ctx orelse return;
        const self: *Ra8LpmAdapter = @ptrCast(@alignCast(raw));
        switch (state) {
            .active => {},
            .light_sleep => {
                self.last_hal_err = self.ops.enterSleep(self.ops.ctx, self.cfg.light_sleep_mode);
                if (self.last_hal_err == err_ok) self.sleep_entries +|= 1;
            },
            .deep_sleep => {
                self.last_hal_err = self.ops.enterSleep(self.ops.ctx, self.cfg.deep_sleep_mode);
                if (self.last_hal_err == err_ok) self.deep_sleep_entries +|= 1;
            },
            .hibernation => {
                if (self.ops.enterDeepStandby) |deep| {
                    self.last_hal_err = deep(self.ops.ctx);
                    if (self.last_hal_err == err_ok) self.deep_standby_entries +|= 1;
                } else {
                    self.last_hal_err = self.ops.enterSleep(self.ops.ctx, self.cfg.deep_sleep_mode);
                    if (self.last_hal_err == err_ok) self.deep_sleep_entries +|= 1;
                }
            },
        }
    }

    fn resumeHook(ctx: ?*anyopaque, from: power.PowerState, reason: power.WakeReason) void {
        const raw = ctx orelse return;
        const self: *Ra8LpmAdapter = @ptrCast(@alignCast(raw));
        self.resumes +|= 1;
        if (self.cfg.boardResumeFn) |board_resume| {
            board_resume(self.cfg.board_ctx, from, reason);
        }
    }

    pub fn powerHooks(self: *Ra8LpmAdapter) power.Hooks {
        return .{
            .ctx = self,
            .prepareFn = prepareHook,
            .enterFn = enterHook,
            .resumeFn = resumeHook,
        };
    }
};

// ============================================================================
// Unit tests
// ============================================================================

const MockMramHw = struct {
    const base_addr: u32 = 0x020F_0000;
    const region_size: usize = 4096;

    mem: [region_size]u8 = @splat(0xFF),
    erased_phrases: [region_size / phrase_bytes]bool = @splat(true),
    win_low: usize = 0,
    win_high: usize = 0,
    fail_after_writes: ?u32 = null,
    torn_write_bytes: ?usize = null,
    writes: u32 = 0,
    cross_boundary_violations: u32 = 0,

    fn offsetFor(self: *const MockMramHw, addr: u32, len: u32) ?usize {
        _ = self;
        if (addr < base_addr) return null;
        const off: usize = addr - base_addr;
        if (off + len > region_size) return null;
        return off;
    }

    fn eraseBlock(ctx: ?*anyopaque, mram_addr: u32, _: u8) u16 {
        const self: *MockMramHw = @ptrCast(@alignCast(ctx.?));
        if ((mram_addr & (phrase_bytes - 1)) != 0) return err_invalid_arg;
        const off = self.offsetFor(mram_addr, phrase_bytes) orelse return err_out_of_range;
        @memset(self.mem[off .. off + phrase_bytes], 0xFF);
        self.erased_phrases[off / phrase_bytes] = true;
        return err_ok;
    }

    fn writeBlock(ctx: ?*anyopaque, mram_addr: u32, src_opt: ?[*]const u8, len: u32, _: u8) u16 {
        const self: *MockMramHw = @ptrCast(@alignCast(ctx.?));
        const src = src_opt orelse return err_invalid_arg;
        if (len == 0 or len > phrase_bytes) return err_invalid_arg;
        // Enforce RA8D2 Code-MRAM single-phrase boundary rule (validateWriteBlockSram).
        const start_phrase = mram_addr & ~(phrase_bytes - 1);
        const end_phrase = (mram_addr + len - 1) & ~(phrase_bytes - 1);
        if (start_phrase != end_phrase) {
            self.cross_boundary_violations += 1;
            return err_invalid_arg;
        }
        if (self.win_low != 0 or self.win_high != 0) {
            if (mram_addr < self.win_low or @as(usize, mram_addr) + len > self.win_high) {
                return err_out_of_range;
            }
        }
        const off = self.offsetFor(mram_addr, len) orelse return err_out_of_range;
        if (self.fail_after_writes) |lim| {
            if (self.writes >= lim) {
                if (self.torn_write_bytes) |partial| {
                    const n = @min(partial, @as(usize, len));
                    @memcpy(self.mem[off .. off + n], src[0..n]);
                }
                return err_hw_error;
            }
        }
        @memcpy(self.mem[off .. off + len], src[0..len]);
        self.erased_phrases[off / phrase_bytes] = false;
        self.writes += 1;
        return err_ok;
    }

    fn readMem(ctx: ?*anyopaque, mram_addr: u32, dst: [*]u8, len: u32) u16 {
        const self: *MockMramHw = @ptrCast(@alignCast(ctx.?));
        const off = self.offsetFor(mram_addr, len) orelse return err_out_of_range;
        @memcpy(dst[0..len], self.mem[off .. off + len]);
        return err_ok;
    }

    fn setWindow(ctx: ?*anyopaque, low: usize, high: usize) u16 {
        const self: *MockMramHw = @ptrCast(@alignCast(ctx.?));
        self.win_low = low;
        self.win_high = high;
        return err_ok;
    }

    fn ops(self: *MockMramHw) MramOps {
        return .{
            .ctx = self,
            .eraseBlock = eraseBlock,
            .writeBlock = writeBlock,
            .readMem = readMem,
            .setWindow = setWindow,
        };
    }
};

test "MramStore validates geometry and rejects unaligned or undersized regions" {
    var hw = MockMramHw{};
    try std.testing.expectError(error.UnalignedAddress, MramStore.init(.{
        .base_addr = MockMramHw.base_addr + 4,
        .size_bytes = 1024,
    }, hw.ops()));
    try std.testing.expectError(error.UnalignedSize, MramStore.init(.{
        .base_addr = MockMramHw.base_addr,
        .size_bytes = 1000,
    }, hw.ops()));
    try std.testing.expectError(error.RegionTooSmall, MramStore.init(.{
        .base_addr = MockMramHw.base_addr,
        .size_bytes = 64,
    }, hw.ops()));
    try std.testing.expectError(error.AddressOverflow, MramStore.init(.{
        .base_addr = 0xFFFF_FE00,
        .size_bytes = 1024,
    }, hw.ops()));
}

test "MramStore persists CrashDump across 32-byte phrase boundaries and recovers cleanly" {
    var hw = MockMramHw{};
    var store = try MramStore.init(.{
        .base_addr = MockMramHw.base_addr,
        .size_bytes = 2048,
        .world = world_secure,
        .enforce_window = true,
    }, hw.ops());

    var dump = crashdump.CrashDump{
        .boot_count = 11,
        .uptime_us = 42_000_123,
        .active_task_id = 3,
        .exc_number = 5,
        .fault_kind = .bus_fault,
        .regs = .{ .pc = 0x0200_4210, .sp = 0x2201_F000, .lr = 0x0200_1001 },
        .fault = .{ .cfsr = (1 << 9) | (1 << 15), .bfar = 0x4013_F010 },
    };
    dump.setTaskName("brew_pid");
    var stack_sample: [77]u8 = undefined;
    for (&stack_sample, 0..) |*b, idx| b.* = @truncate(idx * 5 + 3);
    dump.setStackSlice(0x2201_F000, &stack_sample);

    const written = try store.recordCrashDump(&dump);
    try std.testing.expectEqual(crashdump.header_bytes + stack_sample.len + crashdump.crc_bytes, written);
    try std.testing.expectEqual(@as(u32, 0), hw.cross_boundary_violations);
    try std.testing.expectEqual(@as(usize, MockMramHw.base_addr), hw.win_low);
    try std.testing.expectEqual(@as(usize, MockMramHw.base_addr + 2048), hw.win_high);
    try std.testing.expect(store.hasValidCrashDump());

    const loaded = try store.loadCrashDump();
    try std.testing.expectEqual(@as(u32, 11), loaded.boot_count);
    try std.testing.expectEqualStrings("brew_pid", loaded.taskName());
    try std.testing.expectEqual(@as(u32, 0x0200_4210), loaded.regs.pc);
    try std.testing.expectEqualSlices(u8, &stack_sample, loaded.stackSlice());

    try store.clearCrashDump();
    try std.testing.expect(!store.hasValidCrashDump());
}

test "MramStore rejects torn power-loss crashdump writes (header and payload) and recovers cleanly" {
    var hw = MockMramHw{
        .fail_after_writes = 4, // 128 + 11 = 139 bytes -> tears mid-header before stack_len (offset 172)
        .torn_write_bytes = 11,
    };
    var store = try MramStore.init(.{
        .base_addr = MockMramHw.base_addr,
        .size_bytes = 1024,
    }, hw.ops());

    var dump = crashdump.CrashDump{
        .boot_count = 2,
        .uptime_us = 88_000,
        .fault_kind = .hard_fault,
    };
    dump.setTaskName("ota_mgr");
    var stack_bytes: [64]u8 = undefined;
    for (&stack_bytes, 0..) |*b, i| b.* = @truncate(i ^ 0x5A);
    dump.setStackSlice(0x2200_8000, &stack_bytes);

    // 1. Mid-header power loss leaves erased 0xFFFF fields -> InvalidHeader.
    try std.testing.expectError(error.WriteFailed, store.recordCrashDump(&dump));
    try std.testing.expectEqual(err_hw_error, store.lastHalError());
    try std.testing.expect(!store.hasValidCrashDump());
    try std.testing.expectError(error.InvalidHeader, store.loadCrashDump());

    // 2. Mid-payload power loss (after full 176B header is written) -> ChecksumMismatch.
    hw.writes = 0;
    hw.fail_after_writes = 6; // 192 + 5 = 197 bytes -> header intact, stack/CRC torn
    hw.torn_write_bytes = 5;
    try std.testing.expectError(error.WriteFailed, store.recordCrashDump(&dump));
    try std.testing.expect(!store.hasValidCrashDump());
    try std.testing.expectError(error.ChecksumMismatch, store.loadCrashDump());

    // 3. After power returns, a fresh record erases and writes cleanly.
    hw.fail_after_writes = null;
    hw.torn_write_bytes = null;
    _ = try store.recordCrashDump(&dump);
    try std.testing.expect(store.hasValidCrashDump());
    const recovered = try store.loadCrashDump();
    try std.testing.expectEqualStrings("ota_mgr", recovered.taskName());
    try std.testing.expectEqualSlices(u8, &stack_bytes, recovered.stackSlice());
}

test "MramStore supports RingLog panicFlush and unaligned offset chunking" {
    var hw = MockMramHw{};
    var store = try MramStore.init(.{
        .base_addr = MockMramHw.base_addr,
        .size_bytes = 2048,
    }, hw.ops());

    var logger = ring_log.RingLog(8).init(.debug);
    _ = logger.log(1000, .info, .kernel, 1, "mram ring boot");
    _ = logger.log(2000, .err, .ota, 4, "rollback armed");

    const flush_res = try logger.panicFlush(store.ringFlashSink(), 64, 1024);
    try std.testing.expectEqual(@as(u32, 2), flush_res.entries_written);
    try std.testing.expectEqual(@as(u32, 0), hw.cross_boundary_violations);

    var raw: [1024]u8 = undefined;
    try std.testing.expect(store.readBytes(64, raw[0..flush_res.bytes_written]));
    var decoded: [4]ring_log.Entry = undefined;
    const summary = try ring_log.parseFlushed(raw[0..flush_res.bytes_written], &decoded);
    try std.testing.expectEqual(@as(u32, 2), summary.total_entries);
    try std.testing.expectEqualStrings("mram ring boot", decoded[0].message());
    try std.testing.expectEqualStrings("rollback armed", decoded[1].message());
}

test "XspiNorStore handles 4KiB sector erase and 256B page-chunked crashdump persistence" {
    const MockXspi = struct {
        data: [8192]u8 = @splat(0xFF),
        page_violations: u32 = 0,

        fn erase(ctx: ?*anyopaque, _: u8, off: u32) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if ((off & 4095) != 0 or off + 4096 > self.data.len) return err_invalid_arg;
            @memset(self.data[off .. off + 4096], 0xFF);
            return err_ok;
        }

        fn program(ctx: ?*anyopaque, _: u8, off: u32, src_opt: ?[*]const u8, len: u32) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            const src = src_opt orelse return err_invalid_arg;
            if (len == 0 or off + len > self.data.len) return err_invalid_arg;
            if ((off & ~@as(u32, 255)) != ((off + len - 1) & ~@as(u32, 255))) {
                self.page_violations += 1;
                return err_invalid_arg;
            }
            @memcpy(self.data[off .. off + len], src[0..len]);
            return err_ok;
        }

        fn read(ctx: ?*anyopaque, _: u8, off: u32, dst_opt: ?[*]u8, len: u32) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            const dst = dst_opt orelse return err_invalid_arg;
            if (off + len > self.data.len) return err_out_of_range;
            @memcpy(dst[0..len], self.data[off .. off + len]);
            return err_ok;
        }
    };

    var xspi_hw = MockXspi{};
    var store = try XspiNorStore.init(.{
        .instance = 0,
        .base_offset = 4096,
        .size_bytes = 4096,
    }, .{
        .ctx = &xspi_hw,
        .eraseSector = MockXspi.erase,
        .programPage = MockXspi.program,
        .readFlash = MockXspi.read,
    });

    var dump = crashdump.CrashDump{
        .boot_count = 3,
        .fault_kind = .watchdog,
    };
    dump.setTaskName("epd_task");
    var stack_bytes: [300]u8 = undefined;
    for (&stack_bytes, 0..) |*b, idx| b.* = @truncate(idx ^ 0xA5);
    dump.setStackSlice(0x2201_0000, &stack_bytes);

    _ = try crashdump.recordToStorage(store.crashStorage(), &dump);
    try std.testing.expectEqual(@as(u32, 0), xspi_hw.page_violations);
    try std.testing.expectEqual(@as(u32, 1), store.erase_sectors);

    const loaded = try crashdump.loadFromStorage(store.crashStorage());
    try std.testing.expectEqualStrings("epd_task", loaded.taskName());
    try std.testing.expectEqualSlices(u8, &stack_bytes, loaded.stackSlice());
}

test "Ra8LpmAdapter binds HAL sleep/deep-standby hooks into PowerGovernor" {
    const FakeHal = struct {
        var sleep_calls: u32 = 0;
        var last_sleep_mode: u8 = 0xFF;
        var deep_standby_calls: u32 = 0;
        var last_wupen0: u32 = 0;
        var last_wupen1: u32 = 0;

        pub const lpm = struct {
            pub fn enterSleep(mode: u8) u16 {
                sleep_calls += 1;
                last_sleep_mode = mode;
                return err_ok;
            }
            pub fn enterDeepStandby() u16 {
                deep_standby_calls += 1;
                return err_ok;
            }
            pub fn setWakeupSources(w0: u32, w1: u32) u16 {
                last_wupen0 = w0;
                last_wupen1 = w1;
                return err_ok;
            }
        };
    };

    FakeHal.sleep_calls = 0;
    FakeHal.last_sleep_mode = 0xFF;
    FakeHal.deep_standby_calls = 0;
    FakeHal.last_wupen0 = 0;
    FakeHal.last_wupen1 = 0;

    var adapter = Ra8LpmAdapter.initHal(FakeHal, .{
        .wakeup_wupen0 = 0x0001_0004,
        .wakeup_wupen1 = 0x0000_0020,
        .allow_deep_standby = true,
        .allow_hibernation = true,
    });

    var gov = try power.Governor.init(.{
        .light_sleep_idle_us = 1_000,
        .deep_sleep_idle_us = 10_000,
        .hibernation_idle_us = 100_000,
    }, adapter.powerHooks(), 0);

    const s1 = gov.stepIdle(2_000, 2_000);
    try std.testing.expectEqual(power.PowerState.light_sleep, s1.current);
    try std.testing.expectEqual(@as(u32, 1), FakeHal.sleep_calls);
    try std.testing.expectEqual(lpm_mode_sleep, FakeHal.last_sleep_mode);

    const s2 = gov.stepIdle(20_000, 15_000);
    try std.testing.expectEqual(power.PowerState.deep_sleep, s2.current);
    try std.testing.expectEqual(@as(u32, 2), FakeHal.sleep_calls);
    try std.testing.expectEqual(lpm_mode_deep_sleep, FakeHal.last_sleep_mode);
    try std.testing.expectEqual(@as(u32, 0x0001_0004), FakeHal.last_wupen0);
    try std.testing.expectEqual(@as(u32, 0x0000_0020), FakeHal.last_wupen1);

    const s3 = gov.stepIdle(200_000, 150_000);
    try std.testing.expectEqual(power.PowerState.hibernation, s3.current);
    try std.testing.expectEqual(@as(u32, 1), FakeHal.deep_standby_calls);

    gov.wake(250_000, .rtc);
    try std.testing.expectEqual(@as(u32, 1), adapter.resumes);

    // Hibernation veto check when disallowed.
    adapter.cfg.allow_hibernation = false;
    const vetoed = gov.stepIdle(400_000, 150_000);
    try std.testing.expect(vetoed.vetoed);
}

test "MramOps.bindHal resolves ra8_hal declarations cleanly" {
    const FakeHal = struct {
        var buf: [512]u8 = @splat(0xFF);
        pub const flash = struct {
            pub fn eraseBlock(addr: u32, _: u8) u16 {
                const off = addr - 0x020F_0000;
                @memset(buf[off .. off + phrase_bytes], 0xFF);
                return err_ok;
            }
            pub fn writeBlock(addr: u32, src: ?[*]const u8, len: u32, _: u8) u16 {
                const off = addr - 0x020F_0000;
                @memcpy(buf[off .. off + len], src.?[0..len]);
                return err_ok;
            }
            pub fn ra8_flash_read_mem(addr: u32, dst: [*]u8, len: u32) u16 {
                const off = addr - 0x020F_0000;
                @memcpy(dst[0..len], buf[off .. off + len]);
                return err_ok;
            }
            pub fn setWindow(_: usize, _: usize) u16 {
                return err_ok;
            }
        };
    };

    var store = try MramStore.initHal(FakeHal, .{
        .base_addr = 0x020F_0000,
        .size_bytes = 512,
        .enforce_window = true,
    });
    var dump = crashdump.CrashDump{ .boot_count = 9, .fault_kind = .panic };
    dump.setTaskName("hal_bind");
    _ = try store.recordCrashDump(&dump);
    const out = try store.loadCrashDump();
    try std.testing.expectEqual(@as(u32, 9), out.boot_count);
    try std.testing.expectEqualStrings("hal_bind", out.taskName());
}
