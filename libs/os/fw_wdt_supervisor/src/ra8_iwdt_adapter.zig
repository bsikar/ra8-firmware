//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Concrete RA8 IWDT / WDT hardware refresh adapter and `fw_rtos` hook adapter
//! for `fw_wdt_supervisor` (`RA8FW-2695`).
//!
//! Zero heap allocation; compiles cleanly for freestanding Cortex-M85 targets.

const std = @import("std");
const builtin = @import("builtin");
const wdt = @import("wdt_supervisor.zig");

/// RA8D2 / RA8P1 watchdog MMIO base addresses (HUM Ch 27 & Ch 28).
pub const iwdt_base: usize = 0x4020_2200;
pub const wdt0_base: usize = 0x4020_2600;
pub const wdt1_base: usize = 0x4020_2700;

/// Register offsets shared by RA8 IWDT and WDT0/WDT1 blocks.
pub const off_rr: usize = 0x00;
pub const off_sr: usize = 0x04;

/// Mandatory two-byte refresh sequence written to IWDTRR / WDTRR.
pub const refresh_seq_a: u8 = 0x00;
pub const refresh_seq_b: u8 = 0xFF;

/// Status register bit definitions (IWDTSR / WDTSR).
pub const sr_counter_mask: u16 = 0x3FFF;
pub const sr_underflow_flag: u16 = 0x4000;
pub const sr_refresh_err_flag: u16 = 0x8000;
pub const sr_status_all: u16 = sr_underflow_flag | sr_refresh_err_flag;

pub const err_ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_not_supported: u16 = 0x107;

pub const WatchdogKind = enum(u8) {
    iwdt = 0,
    wdt0 = 1,
    wdt1 = 2,

    pub fn baseAddr(self: WatchdogKind) usize {
        return switch (self) {
            .iwdt => iwdt_base,
            .wdt0 => wdt0_base,
            .wdt1 => wdt1_base,
        };
    }
};

/// Low-level hardware watchdog operations vtable.
pub const WdtOps = struct {
    ctx: ?*anyopaque = null,
    initFn: ?*const fn (ctx: ?*anyopaque) u16 = null,
    refreshFn: *const fn (ctx: ?*anyopaque) void,
    getStatusFn: ?*const fn (ctx: ?*anyopaque, out_mask: *u16) u16 = null,
    clearStatusFn: ?*const fn (ctx: ?*anyopaque) u16 = null,
    getCounterFn: ?*const fn (ctx: ?*anyopaque, out_count: *u16) u16 = null,

    /// Bind directly to `ra8_hal` (accepting `@import("ra8_hal")` or `@import("ra8_hal").abi`).
    /// Prefers the typed `ra8_hal.iwdt` / `ra8_hal.wdt` facades when present and
    /// falls back cleanly to `ra8_hal.abi` or direct freestanding MMIO.
    pub fn bindHal(comptime Hal: type, comptime kind: WatchdogKind) WdtOps {
        const Abi = if (@hasDecl(Hal, "abi")) Hal.abi else Hal;
        const has_iwdt_facade = @hasDecl(Hal, "iwdt");
        const has_wdt_facade = @hasDecl(Hal, "wdt");
        const Impl = struct {
            fn initHw(_: ?*anyopaque) u16 {
                return switch (kind) {
                    .iwdt => if (has_iwdt_facade and @hasDecl(Hal.iwdt, "init"))
                        Hal.iwdt.init()
                    else if (@hasDecl(Abi, "ra8_iwdt_init"))
                        Abi.ra8_iwdt_init()
                    else
                        err_ok,
                    .wdt0, .wdt1 => err_ok,
                };
            }

            fn refresh(_: ?*anyopaque) void {
                switch (kind) {
                    .iwdt => {
                        if (has_iwdt_facade and @hasDecl(Hal.iwdt, "refreshDeferred")) {
                            Hal.iwdt.refreshDeferred();
                        } else if (@hasDecl(Abi, "ra8_iwdt_refresh_deferred")) {
                            Abi.ra8_iwdt_refresh_deferred();
                        } else if (@hasDecl(Hal, "regs") and @hasDecl(Hal.regs, "iwdt") and @hasDecl(Hal.regs.iwdt, "ra8_iwdt_refresh")) {
                            Hal.regs.iwdt.ra8_iwdt_refresh();
                        } else if (builtin.os.tag == .freestanding) {
                            const rr: *volatile u8 = @ptrFromInt(iwdt_base + off_rr);
                            rr.* = refresh_seq_a;
                            rr.* = refresh_seq_b;
                        }
                    },
                    .wdt0 => {
                        if (has_wdt_facade and @hasDecl(Hal.wdt, "refreshDeferred")) {
                            Hal.wdt.refreshDeferred();
                        } else if (@hasDecl(Abi, "ra8_wdt_refresh_deferred")) {
                            Abi.ra8_wdt_refresh_deferred();
                        } else if (@hasDecl(Abi, "ra8_wdt_refresh_for")) {
                            _ = Abi.ra8_wdt_refresh_for(0);
                        } else if (builtin.os.tag == .freestanding) {
                            const rr: *volatile u8 = @ptrFromInt(wdt0_base + off_rr);
                            rr.* = refresh_seq_a;
                            rr.* = refresh_seq_b;
                        }
                    },
                    .wdt1 => {
                        if (has_wdt_facade and @hasDecl(Hal.wdt, "refreshFor")) {
                            _ = Hal.wdt.refreshFor(1);
                        } else if (@hasDecl(Abi, "ra8_wdt_refresh_for")) {
                            _ = Abi.ra8_wdt_refresh_for(1);
                        } else if (builtin.os.tag == .freestanding) {
                            const rr: *volatile u8 = @ptrFromInt(wdt1_base + off_rr);
                            rr.* = refresh_seq_a;
                            rr.* = refresh_seq_b;
                        }
                    },
                }
            }

            fn getStatus(_: ?*anyopaque, out_mask: *u16) u16 {
                return switch (kind) {
                    .iwdt => if (has_iwdt_facade and @hasDecl(Hal.iwdt, "getStatus"))
                        Hal.iwdt.getStatus(out_mask)
                    else if (@hasDecl(Abi, "ra8_iwdt_get_status"))
                        Abi.ra8_iwdt_get_status(out_mask)
                    else if (builtin.os.tag == .freestanding) blk: {
                        const sr: *volatile u16 = @ptrFromInt(iwdt_base + off_sr);
                        out_mask.* = sr.* & sr_status_all;
                        break :blk err_ok;
                    } else err_not_supported,
                    .wdt0 => if (has_wdt_facade and @hasDecl(Hal.wdt, "getStatus"))
                        Hal.wdt.getStatus(out_mask)
                    else if (@hasDecl(Abi, "ra8_wdt_get_status"))
                        Abi.ra8_wdt_get_status(out_mask)
                    else if (builtin.os.tag == .freestanding) blk: {
                        const sr: *volatile u16 = @ptrFromInt(wdt0_base + off_sr);
                        out_mask.* = sr.* & sr_status_all;
                        break :blk err_ok;
                    } else err_not_supported,
                    .wdt1 => if (has_wdt_facade and @hasDecl(Hal.wdt, "getStatusFor"))
                        Hal.wdt.getStatusFor(1, out_mask)
                    else if (builtin.os.tag == .freestanding) blk: {
                        const sr: *volatile u16 = @ptrFromInt(wdt1_base + off_sr);
                        out_mask.* = sr.* & sr_status_all;
                        break :blk err_ok;
                    } else err_not_supported,
                };
            }

            fn clearStatus(_: ?*anyopaque) u16 {
                return switch (kind) {
                    .iwdt => if (has_iwdt_facade and @hasDecl(Hal.iwdt, "clearStatus"))
                        Hal.iwdt.clearStatus()
                    else if (@hasDecl(Abi, "ra8_iwdt_clear_status"))
                        Abi.ra8_iwdt_clear_status()
                    else if (builtin.os.tag == .freestanding) blk: {
                        const sr: *volatile u16 = @ptrFromInt(iwdt_base + off_sr);
                        sr.* = 0;
                        break :blk err_ok;
                    } else err_not_supported,
                    .wdt0 => if (has_wdt_facade and @hasDecl(Hal.wdt, "clearStatus"))
                        Hal.wdt.clearStatus()
                    else if (@hasDecl(Abi, "ra8_wdt_clear_status"))
                        Abi.ra8_wdt_clear_status()
                    else if (builtin.os.tag == .freestanding) blk: {
                        const sr: *volatile u16 = @ptrFromInt(wdt0_base + off_sr);
                        sr.* = 0;
                        break :blk err_ok;
                    } else err_not_supported,
                    .wdt1 => if (has_wdt_facade and @hasDecl(Hal.wdt, "clearStatusFor"))
                        Hal.wdt.clearStatusFor(1)
                    else if (builtin.os.tag == .freestanding) blk: {
                        const sr: *volatile u16 = @ptrFromInt(wdt1_base + off_sr);
                        sr.* = 0;
                        break :blk err_ok;
                    } else err_not_supported,
                };
            }

            fn getCounter(_: ?*anyopaque, out_count: *u16) u16 {
                return switch (kind) {
                    .iwdt => if (has_iwdt_facade and @hasDecl(Hal.iwdt, "getCounter"))
                        Hal.iwdt.getCounter(out_count)
                    else if (@hasDecl(Abi, "ra8_iwdt_get_counter"))
                        Abi.ra8_iwdt_get_counter(out_count)
                    else if (builtin.os.tag == .freestanding) blk: {
                        const sr: *volatile u16 = @ptrFromInt(iwdt_base + off_sr);
                        out_count.* = sr.* & sr_counter_mask;
                        break :blk err_ok;
                    } else err_not_supported,
                    .wdt0 => if (has_wdt_facade and @hasDecl(Hal.wdt, "getCounter"))
                        Hal.wdt.getCounter(out_count)
                    else if (@hasDecl(Abi, "ra8_wdt_get_counter"))
                        Abi.ra8_wdt_get_counter(out_count)
                    else if (builtin.os.tag == .freestanding) blk: {
                        const sr: *volatile u16 = @ptrFromInt(wdt0_base + off_sr);
                        out_count.* = sr.* & sr_counter_mask;
                        break :blk err_ok;
                    } else err_not_supported,
                    .wdt1 => if (has_wdt_facade and @hasDecl(Hal.wdt, "getCounterFor"))
                        Hal.wdt.getCounterFor(1, out_count)
                    else if (builtin.os.tag == .freestanding) blk: {
                        const sr: *volatile u16 = @ptrFromInt(wdt1_base + off_sr);
                        out_count.* = sr.* & sr_counter_mask;
                        break :blk err_ok;
                    } else err_not_supported,
                };
            }
        };

        return .{
            .ctx = null,
            .initFn = Impl.initHw,
            .refreshFn = Impl.refresh,
            .getStatusFn = Impl.getStatus,
            .clearStatusFn = Impl.clearStatus,
            .getCounterFn = Impl.getCounter,
        };
    }

    /// Direct register-window operations targeting an RA8 IWDT / WDT MMIO block
    /// (real hardware base on freestanding, or a caller-supplied fake register
    /// buffer in host tests).
    pub fn mmioWindow(base: *volatile anyopaque) WdtOps {
        const Impl = struct {
            fn baseAddrOf(ctx: ?*anyopaque) usize {
                return @intFromPtr(ctx.?);
            }

            fn refresh(ctx: ?*anyopaque) void {
                const rr: *volatile u8 = @ptrFromInt(baseAddrOf(ctx) + off_rr);
                rr.* = refresh_seq_a;
                rr.* = refresh_seq_b;
            }

            fn getStatus(ctx: ?*anyopaque, out_mask: *u16) u16 {
                const sr: *volatile u16 = @ptrFromInt(baseAddrOf(ctx) + off_sr);
                out_mask.* = sr.* & sr_status_all;
                return err_ok;
            }

            fn clearStatus(ctx: ?*anyopaque) u16 {
                const sr: *volatile u16 = @ptrFromInt(baseAddrOf(ctx) + off_sr);
                // UNDFF and REFEF are write-0-to-clear; CNTVAL[13:0] is read-only.
                sr.* = 0;
                return err_ok;
            }

            fn getCounter(ctx: ?*anyopaque, out_count: *u16) u16 {
                const sr: *volatile u16 = @ptrFromInt(baseAddrOf(ctx) + off_sr);
                out_count.* = sr.* & sr_counter_mask;
                return err_ok;
            }
        };

        return .{
            .ctx = @volatileCast(base),
            .initFn = null,
            .refreshFn = Impl.refresh,
            .getStatusFn = Impl.getStatus,
            .clearStatusFn = Impl.clearStatus,
            .getCounterFn = Impl.getCounter,
        };
    }
};

/// Active hardware watchdog adapter wired into `fw_wdt_supervisor.Cfg.refresh`.
pub const IwdtAdapter = struct {
    ops: WdtOps,
    kind: WatchdogKind = .iwdt,
    refresh_count: u32 = 0,
    fault_events: u32 = 0,
    last_status_mask: u16 = 0,
    inhibit_on_fault: bool = false,
    fault_latched: bool = false,

    var active_adapter: ?*IwdtAdapter = null;

    pub fn init(kind: WatchdogKind, ops: WdtOps) IwdtAdapter {
        return .{
            .ops = ops,
            .kind = kind,
        };
    }

    pub fn initHal(comptime Hal: type, comptime kind: WatchdogKind) IwdtAdapter {
        return init(kind, WdtOps.bindHal(Hal, kind));
    }

    /// Initialize underlying hardware watchdog (when supported) and latch any
    /// pre-existing underflow / refresh error status flags.
    pub fn startHardware(self: *IwdtAdapter) u16 {
        if (self.ops.initFn) |init_fn| {
            const rc = init_fn(self.ops.ctx);
            if (rc != err_ok) return rc;
        }
        _ = self.pollStatus();
        return err_ok;
    }

    /// Read current watchdog status flags (`UNDFF` / `REFEF`) and update fault state.
    pub fn pollStatus(self: *IwdtAdapter) u16 {
        const get_status = self.ops.getStatusFn orelse return 0;
        var mask: u16 = 0;
        if (get_status(self.ops.ctx, &mask) != err_ok) return self.last_status_mask;
        self.last_status_mask = mask & sr_status_all;
        if (self.last_status_mask != 0) {
            self.fault_latched = true;
            self.fault_events +|= 1;
        }
        return self.last_status_mask;
    }

    /// Clear latched hardware status flags and reset software fault latch.
    pub fn clearFaults(self: *IwdtAdapter) u16 {
        self.fault_latched = false;
        self.last_status_mask = 0;
        const clear_fn = self.ops.clearStatusFn orelse return err_ok;
        return clear_fn(self.ops.ctx);
    }

    pub fn readCounter(self: *const IwdtAdapter) ?u16 {
        const get_cnt = self.ops.getCounterFn orelse return null;
        var cnt: u16 = 0;
        if (get_cnt(self.ops.ctx, &cnt) != err_ok) return null;
        return cnt & sr_counter_mask;
    }

    /// Issue a hardware watchdog refresh unless fault-inhibited.
    pub fn refreshNow(self: *IwdtAdapter) void {
        _ = self.pollStatus();
        if (self.inhibit_on_fault and self.fault_latched) return;
        self.ops.refreshFn(self.ops.ctx);
        self.refresh_count +|= 1;
    }

    /// Bind this instance as the active global refresh target for `fw_wdt_supervisor`.
    pub fn bindGlobal(self: *IwdtAdapter) void {
        active_adapter = self;
    }

    /// Unbind the global refresh target.
    pub fn unbindGlobal() void {
        active_adapter = null;
    }

    /// `fw_wdt_supervisor.RefreshFn`-compatible callback forwarding to the bound adapter.
    pub fn globalRefreshHook() void {
        if (active_adapter) |adapter| {
            adapter.refreshNow();
        }
    }

    /// Bind this adapter as the supervisor's hardware refresh hook and call `fw_wdt_supervisor.init`.
    pub fn installSupervisor(self: *IwdtAdapter, cfg: wdt.Cfg) wdt.Error!void {
        var wired = cfg;
        wired.refresh = globalRefreshHook;
        self.bindGlobal();
        errdefer unbindGlobal();
        try wdt.init(wired);
    }
};

/// Structural adapter bridging `fw_rtos.FwOsRuntime(cfg)` (which exposes
/// `MutexStorage`, `ThreadStorage`, `ThreadCfgC`, `mutexInit`, `mutexDeinit`,
/// `mutexLock`, `mutexUnlock`, `threadCreate`, `threadDelete`, `threadSleepMs`,
/// `uptimeMs`, `tickHz`) directly into `fw_wdt_supervisor.RtosHooks`.
pub fn FwRtosHooksAdapter(comptime RuntimeType: type) type {
    const MutexParam = @typeInfo(@TypeOf(RuntimeType.mutexInit)).@"fn".param_types[0].?;
    const MutexStorageT = @typeInfo(@typeInfo(MutexParam).optional.child).pointer.child;
    const ThreadParam = @typeInfo(@TypeOf(RuntimeType.threadCreate)).@"fn".param_types[0].?;
    const ThreadStorageT = @typeInfo(@typeInfo(ThreadParam).optional.child).pointer.child;
    const ThreadCfgParam = @typeInfo(@TypeOf(RuntimeType.threadCreate)).@"fn".param_types[1].?;
    const ThreadCfgT = @typeInfo(@typeInfo(ThreadCfgParam).optional.child).pointer.child;

    return struct {
        // On freestanding targets `wdt_supervisor`'s `MutexBlock` (`[16]u64`) and
        // `ThreadBlock` (`[32]u64`) match `fw_rtos` storage layouts verbatim. On
        // host targets `wdt_supervisor` shrinks them to 4-byte sentinels, so host
        // simulations route through properly-aligned backing blocks here.
        const use_host_backing = builtin.os.tag != .freestanding;
        var host_mutex: MutexStorageT = .{};
        var host_thread: ThreadStorageT = .{};

        fn mutexPtr(mutex: *anyopaque) *MutexStorageT {
            if (use_host_backing) return &host_mutex;
            return @ptrCast(@alignCast(mutex));
        }

        fn threadPtr(thread: *anyopaque) *ThreadStorageT {
            if (use_host_backing) return &host_thread;
            return @ptrCast(@alignCast(thread));
        }

        fn mutexInit(mutex: *anyopaque, recursive: bool) u16 {
            return RuntimeType.mutexInit(mutexPtr(mutex), recursive);
        }

        fn mutexDeinit(mutex: *anyopaque) u16 {
            return RuntimeType.mutexDeinit(mutexPtr(mutex));
        }

        fn mutexLock(mutex: *anyopaque, timeout_ms: u32) u16 {
            return RuntimeType.mutexLock(mutexPtr(mutex), timeout_ms);
        }

        fn mutexUnlock(mutex: *anyopaque) u16 {
            return RuntimeType.mutexUnlock(mutexPtr(mutex));
        }

        fn threadTrampoline(arg: ?*anyopaque) void {
            const raw = arg orelse return;
            const entry: *const fn () void = @ptrCast(@alignCast(raw));
            entry();
        }

        fn threadCreate(thread: *anyopaque, entry: *const fn () void, stack: []u8, priority: u32) u16 {
            const tcfg = ThreadCfgT{
                .name = "wdt_sup",
                .entry = threadTrampoline,
                .arg = @ptrCast(@constCast(entry)),
                .stack = stack.ptr,
                .stack_bytes = stack.len,
                .priority = priority,
            };
            return RuntimeType.threadCreate(threadPtr(thread), &tcfg);
        }

        fn threadDelete(thread: *anyopaque) u16 {
            return RuntimeType.threadDelete(threadPtr(thread));
        }

        fn threadSleepMs(ms: u32) void {
            RuntimeType.threadSleepMs(ms);
        }

        fn uptimeMs() u32 {
            return RuntimeType.uptimeMs();
        }

        /// Build a `fw_wdt_supervisor.RtosHooks` struct backed by `RuntimeType`.
        /// Since `RuntimeType.uptimeMs()` already returns milliseconds, `ms_per_tick` is 1.
        pub fn hooks() wdt.RtosHooks {
            return .{
                .mutex_init = mutexInit,
                .mutex_deinit = mutexDeinit,
                .mutex_lock = mutexLock,
                .mutex_unlock = mutexUnlock,
                .thread_create = threadCreate,
                .thread_delete = threadDelete,
                .thread_sleep_ms = threadSleepMs,
                .uptime_ms = uptimeMs,
                .ms_per_tick = 1,
            };
        }

        /// Install these `fw_rtos` hooks into `fw_wdt_supervisor`.
        pub fn install() void {
            wdt.setRtosHooks(hooks());
        }
    };
}

// ============================================================================
// Unit tests
// ============================================================================

test "WdtOps.mmioWindow writes 0x00 then 0xFF and clears W0C status flags" {
    var regs: [12]u8 align(4) = @splat(0);
    std.mem.writeInt(u16, regs[off_sr..][0..2], sr_underflow_flag | 0x0123, .little);

    var adapter = IwdtAdapter.init(.iwdt, WdtOps.mmioWindow(@ptrCast(&regs)));
    try std.testing.expectEqual(@as(?u16, 0x0123), adapter.readCounter());
    try std.testing.expectEqual(sr_underflow_flag, adapter.pollStatus());
    try std.testing.expect(adapter.fault_latched);

    // When inhibit_on_fault is set, hardware refresh is suppressed until faults are cleared.
    adapter.inhibit_on_fault = true;
    adapter.refreshNow();
    try std.testing.expectEqual(@as(u32, 0), adapter.refresh_count);
    try std.testing.expectEqual(@as(u8, 0), regs[off_rr]);

    try std.testing.expectEqual(err_ok, adapter.clearFaults());
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, regs[off_sr..][0..2], .little));
    try std.testing.expect(!adapter.fault_latched);

    adapter.refreshNow();
    try std.testing.expectEqual(@as(u32, 1), adapter.refresh_count);
    try std.testing.expectEqual(refresh_seq_b, regs[off_rr]);
}

test "IwdtAdapter and FwRtosHooksAdapter gate hardware refresh on thread deadlines" {
    const FakeRtos = struct {
        pub const MutexStorage = extern struct { storage: [16]u64 = @splat(0) };
        pub const ThreadStorage = extern struct { storage: [32]u64 = @splat(0) };
        pub const ThreadCfgC = extern struct {
            name: ?[*:0]const u8 = null,
            entry: ?*const fn (?*anyopaque) void = null,
            arg: ?*anyopaque = null,
            stack: ?*anyopaque = null,
            stack_bytes: usize = 0,
            priority: u32 = 2,
        };

        var now_ms: u32 = 0;
        var mutex_inits: u32 = 0;
        var mutex_locks: u32 = 0;
        var mutex_unlocks: u32 = 0;
        var threads_created: u32 = 0;
        var last_entry: ?*const fn (?*anyopaque) void = null;
        var last_arg: ?*anyopaque = null;

        pub fn reset() void {
            now_ms = 0;
            mutex_inits = 0;
            mutex_locks = 0;
            mutex_unlocks = 0;
            threads_created = 0;
            last_entry = null;
            last_arg = null;
        }

        pub fn mutexInit(_: ?*MutexStorage, _: bool) u16 {
            mutex_inits += 1;
            return err_ok;
        }
        pub fn mutexDeinit(_: ?*MutexStorage) u16 {
            return err_ok;
        }
        pub fn mutexLock(_: ?*MutexStorage, _: u32) u16 {
            mutex_locks += 1;
            return err_ok;
        }
        pub fn mutexUnlock(_: ?*MutexStorage) u16 {
            mutex_unlocks += 1;
            return err_ok;
        }
        pub fn threadCreate(_: ?*ThreadStorage, tcfg: ?*const ThreadCfgC) u16 {
            threads_created += 1;
            if (tcfg) |c| {
                last_entry = c.entry;
                last_arg = c.arg;
            }
            return err_ok;
        }
        pub fn threadDelete(_: ?*ThreadStorage) u16 {
            return err_ok;
        }
        pub fn threadSleepMs(_: u32) void {}
        pub fn uptimeMs() u32 {
            return now_ms;
        }
    };

    const MockWdt = struct {
        kicks: u32 = 0,
        fn refresh(ctx: ?*anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.kicks += 1;
        }
    };

    wdt.deinit();
    FakeRtos.reset();
    FwRtosHooksAdapter(FakeRtos).install();
    defer {
        wdt.deinit();
        IwdtAdapter.unbindGlobal();
        wdt.setRtosHooks(null);
    }

    var hw = MockWdt{};
    var adapter = IwdtAdapter.init(.iwdt, .{
        .ctx = &hw,
        .refreshFn = MockWdt.refresh,
    });

    var stack: [512]u8 align(8) = @splat(0);
    try adapter.installSupervisor(.{
        .stack = &stack,
        .priority = 6,
        .refresh_period_ms = 50,
    });
    try std.testing.expectEqual(@as(u32, 1), FakeRtos.mutex_inits);

    FakeRtos.now_ms = 1000;
    const h_pid = try wdt.registerThread("pid_loop", 200);
    const h_net = try wdt.registerThread("c6_net", 500);
    try wdt.start();
    try std.testing.expectEqual(@as(u32, 1), FakeRtos.threads_created);
    try std.testing.expect(FakeRtos.last_entry != null);
    try std.testing.expect(FakeRtos.last_arg != null);

    // Within both deadlines -> hardware IWDT refreshed.
    FakeRtos.now_ms = 1150;
    try std.testing.expect(try wdt.tick());
    try std.testing.expectEqual(@as(u32, 1), hw.kicks);
    try std.testing.expectEqual(@as(u32, 1), adapter.refresh_count);

    // pid_loop misses 200ms deadline (1201 > 1000 + 200) -> refresh withheld!
    FakeRtos.now_ms = 1201;
    try std.testing.expect(!try wdt.tick());
    try std.testing.expectEqual(@as(u32, 1), hw.kicks);

    // Checking in only c6_net is not enough while pid_loop is still overdue.
    try wdt.checkin(h_net);
    try std.testing.expect(!try wdt.tick());
    try std.testing.expectEqual(@as(u32, 1), hw.kicks);

    // Once pid_loop checks in, hardware refreshes resume.
    try wdt.checkin(h_pid);
    try std.testing.expect(try wdt.tick());
    try std.testing.expectEqual(@as(u32, 2), hw.kicks);
}

test "WdtOps.bindHal resolves IWDT, WDT0, and WDT1 declarations cleanly" {
    const FakeHal = struct {
        var iwdt_kicks: u32 = 0;
        var wdt0_kicks: u32 = 0;
        var wdt1_kicks: u32 = 0;
        pub const abi = struct {
            pub fn ra8_iwdt_init() u16 {
                return err_ok;
            }
            pub fn ra8_iwdt_refresh_deferred() void {
                iwdt_kicks += 1;
            }
            pub fn ra8_wdt_refresh_deferred() void {
                wdt0_kicks += 1;
            }
            pub fn ra8_wdt_refresh_for(which: u8) u16 {
                if (which == 1) wdt1_kicks += 1;
                return err_ok;
            }
        };
    };

    FakeHal.iwdt_kicks = 0;
    FakeHal.wdt0_kicks = 0;
    FakeHal.wdt1_kicks = 0;

    var iw = IwdtAdapter.initHal(FakeHal, .iwdt);
    try std.testing.expectEqual(err_ok, iw.startHardware());
    iw.refreshNow();
    try std.testing.expectEqual(@as(u32, 1), FakeHal.iwdt_kicks);

    var w0 = IwdtAdapter.initHal(FakeHal, .wdt0);
    w0.refreshNow();
    try std.testing.expectEqual(@as(u32, 1), FakeHal.wdt0_kicks);

    var w1 = IwdtAdapter.initHal(FakeHal, .wdt1);
    w1.refreshNow();
    try std.testing.expectEqual(@as(u32, 1), FakeHal.wdt1_kicks);
}
