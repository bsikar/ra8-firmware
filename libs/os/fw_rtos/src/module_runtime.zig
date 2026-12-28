//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `RMOD` relocatable module runtime helpers, `SVC` syscall stubs, `RMOD`
//! packer, `IpcQueuePool`, and `Armv8mPort` <-> `ModuleManager` wiring (`RA8FW-1621`).

const std = @import("std");
const cfg_mod = @import("config.zig");
const tcb_mod = @import("tcb.zig");
const grant_mod = @import("grant.zig");
const ml_mod = @import("module_loader.zig");
const arch_mod = @import("arch_armv8m.zig");

const SyscallKind = grant_mod.SyscallKind;
pub const ModuleHeader = ml_mod.ModuleHeader;
pub const RelocEntry = ml_mod.RelocEntry;

/// Argument block passed by pointer in `r1` for `SyscallKind.app_request`.
pub const AppRequestFrame = extern struct {
    request: u32 = 0,
    arg0: u32 = 0,
    arg1: u32 = 0,
    arg2: u32 = 0,
};

/// Queue occupancy snapshot returned via `SyscallKind.queue_info`.
pub const QueueInfo = extern struct {
    enqueued: u32 = 0,
    available: u32 = 0,
};

pub const QueueStatus = struct {
    pub const ok: i32 = 0;
    pub const empty: i32 = 0x0A;
    pub const full: i32 = 0x0B;
    pub const err: i32 = -1;
};

/// Kernel-managed bounded IPC message queue pool shared between privileged
/// kernel services and unprivileged `RMOD` modules over `SVC #2`.
pub fn IpcQueuePool(comptime max_queues: usize, comptime max_msg_bytes: usize, comptime depth: usize) type {
    const Slot = struct {
        active: bool = false,
        msg_bytes: u32 = 0,
        head: usize = 0,
        tail: usize = 0,
        count: usize = 0,
        buf: [depth][max_msg_bytes]u8 = @splat(@splat(0)),
    };

    return struct {
        const Self = @This();

        slots: [max_queues]Slot = @splat(.{}),

        pub fn init() Self {
            return .{};
        }

        pub fn reset(self: *Self) void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            self.slots = @splat(.{});
        }

        pub fn create(self: *Self, msg_bytes: u32) i32 {
            if (msg_bytes == 0 or msg_bytes > max_msg_bytes) return QueueStatus.err;
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            for (&self.slots, 0..) |*s, idx| {
                if (!s.active) {
                    s.* = .{
                        .active = true,
                        .msg_bytes = msg_bytes,
                    };
                    return @intCast(idx);
                }
            }
            return QueueStatus.err;
        }

        pub fn sendSlice(self: *Self, qid: u32, src: []const u8) i32 {
            if (qid >= max_queues) return QueueStatus.err;
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            const s = &self.slots[qid];
            if (!s.active or src.len < s.msg_bytes or src.len > max_msg_bytes) return QueueStatus.err;
            if (s.count >= depth) return QueueStatus.full;
            @memcpy(s.buf[s.tail][0..s.msg_bytes], src[0..s.msg_bytes]);
            s.tail = (s.tail + 1) % depth;
            s.count += 1;
            return QueueStatus.ok;
        }

        pub fn send(self: *Self, qid: u32, src: [*]const u8, len: u32) i32 {
            return self.sendSlice(qid, src[0..len]);
        }

        pub fn receiveSlice(self: *Self, qid: u32, dst: []u8) i32 {
            if (qid >= max_queues) return QueueStatus.err;
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            const s = &self.slots[qid];
            if (!s.active or dst.len < s.msg_bytes or dst.len > max_msg_bytes) return QueueStatus.err;
            if (s.count == 0) return QueueStatus.empty;
            @memcpy(dst[0..s.msg_bytes], s.buf[s.head][0..s.msg_bytes]);
            s.head = (s.head + 1) % depth;
            s.count -= 1;
            return QueueStatus.ok;
        }

        pub fn receive(self: *Self, qid: u32, dst: [*]u8, len: u32) i32 {
            return self.receiveSlice(qid, dst[0..len]);
        }

        pub fn infoGet(self: *const Self, qid: u32, out: *QueueInfo) i32 {
            if (qid >= max_queues) return QueueStatus.err;
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            const s = &self.slots[qid];
            if (!s.active) return QueueStatus.err;
            out.* = .{
                .enqueued = @intCast(s.count),
                .available = @intCast(depth - s.count),
            };
            return QueueStatus.ok;
        }
    };
}

/// Pack a `RMOD` relocatable image into `out_buf` and return the populated slice.
pub fn packImage(
    out_buf: []u8,
    params: struct {
        flags: u16 = 0,
        code: []const u8,
        data: []const u8 = &.{},
        bss_size: u32 = 0,
        entry_offset: u32 = 0,
        stack_size: u32 = 1024,
        relocs: []const RelocEntry = &.{},
        requested_caps: grant_mod.Capabilities = grant_mod.Capabilities.all_standard,
        priority: cfg_mod.Priority = cfg_mod.prio_normal,
        time_slice_ticks: u8 = 0,
    },
) ml_mod.LoaderError![]const u8 {
    if (params.code.len == 0) return ml_mod.LoaderError.InvalidSegmentSize;
    if (params.entry_offset >= params.code.len) return ml_mod.LoaderError.EntryOutOfBounds;
    if (params.stack_size < tcb_mod.min_stack_bytes) return ml_mod.LoaderError.InvalidSegmentSize;

    const payload_start: usize = @sizeOf(ModuleHeader);
    const reloc_bytes: usize = params.relocs.len * @sizeOf(RelocEntry);
    const code_start: usize = payload_start + reloc_bytes;
    const data_start: usize = code_start + params.code.len;
    const total_len: usize = data_start + params.data.len;
    if (out_buf.len < total_len) return ml_mod.LoaderError.ArenaTooSmall;

    for (params.relocs, 0..) |rel, idx| {
        const off = payload_start + idx * @sizeOf(RelocEntry);
        @memcpy(out_buf[off .. off + @sizeOf(RelocEntry)], std.mem.asBytes(&rel));
    }
    @memcpy(out_buf[code_start .. code_start + params.code.len], params.code);
    if (params.data.len > 0) {
        @memcpy(out_buf[data_start .. data_start + params.data.len], params.data);
    }

    const crc = ml_mod.crc32(out_buf[payload_start..total_len]);
    const hdr = ModuleHeader{
        .magic = ml_mod.module_magic,
        .abi_version = ml_mod.module_abi_version,
        .flags = params.flags,
        .code_size = @intCast(params.code.len),
        .data_size = @intCast(params.data.len),
        .bss_size = params.bss_size,
        .entry_offset = params.entry_offset,
        .stack_size = params.stack_size,
        .reloc_count = @intCast(params.relocs.len),
        .requested_caps = @bitCast(params.requested_caps),
        .priority = params.priority,
        .time_slice_ticks = params.time_slice_ticks,
        .payload_crc32 = crc,
    };
    @memcpy(out_buf[0..@sizeOf(ModuleHeader)], std.mem.asBytes(&hdr));
    return out_buf[0..total_len];
}

pub const QueueDispatchVtable = struct {
    ctx: *anyopaque,
    create: *const fn (ctx: *anyopaque, msg_bytes: u32) i32,
    send: *const fn (ctx: *anyopaque, qid: u32, src: []const u8) i32,
    receive: *const fn (ctx: *anyopaque, qid: u32, dst: []u8) i32,
    info_get: *const fn (ctx: *anyopaque, qid: u32, out: *QueueInfo) i32,
};

pub fn queueVtable(pool: anytype) QueueDispatchVtable {
    const P = @TypeOf(pool.*);
    const Adapt = struct {
        fn createFn(ctx: *anyopaque, msg_bytes: u32) i32 {
            const p: *P = @ptrCast(@alignCast(ctx));
            return p.create(msg_bytes);
        }
        fn sendFn(ctx: *anyopaque, qid: u32, src: []const u8) i32 {
            const p: *P = @ptrCast(@alignCast(ctx));
            return p.sendSlice(qid, src);
        }
        fn receiveFn(ctx: *anyopaque, qid: u32, dst: []u8) i32 {
            const p: *P = @ptrCast(@alignCast(ctx));
            return p.receiveSlice(qid, dst);
        }
        fn infoFn(ctx: *anyopaque, qid: u32, out: *QueueInfo) i32 {
            const p: *P = @ptrCast(@alignCast(ctx));
            return p.infoGet(qid, out);
        }
    };
    return .{
        .ctx = pool,
        .create = &Adapt.createFn,
        .send = &Adapt.sendFn,
        .receive = &Adapt.receiveFn,
        .info_get = &Adapt.infoFn,
    };
}

/// Bind a `ModuleManager(cfg)` to `Armv8mPort(cfg)` so `SVC_Handler` and
/// `MemManage_Handler` / `BusFault_Handler` dispatch directly into the module
/// manager with zero boilerplate in firmware images.
pub fn ModulePortBinding(comptime cfg: cfg_mod.KernelConfig) type {
    const Port = arch_mod.Armv8mPort(cfg);
    const Mgr = ml_mod.ModuleManager(cfg);

    return struct {
        pub var active_mgr: ?*Mgr = null;
        pub var active_queues: ?QueueDispatchVtable = null;

        pub fn bind(mgr: *Mgr) void {
            active_mgr = mgr;
            Port.bind(mgr.kernel);
            Port.svc_callback = &onSvc;
            Port.fault_handler = &onFault;
        }

        pub fn bindQueues(pool: anytype) void {
            active_queues = queueVtable(pool);
        }

        fn onSvc(svc_num: u8, frame: *tcb_mod.HardwareFrame) void {
            const mgr = active_mgr orelse return;
            const k = mgr.kernel;
            const tid = k.currentThread() orelse return;

            switch (svc_num) {
                @backingInt(arch_mod.SvcNumber.yield) => {
                    k.yield() catch {};
                },
                @backingInt(arch_mod.SvcNumber.module_syscall) => {
                    const kind = std.enums.fromInt(SyscallKind, frame.r0) orelse {
                        frame.r0 = @bitCast(@as(i32, -1));
                        return;
                    };
                    if (kind == .app_request) {
                        const tcb = k.tcbConst(tid) catch {
                            frame.r0 = @bitCast(@as(i32, -1));
                            return;
                        };
                        if (tcb.privilege == .unprivileged) {
                            if (tcb.module_id >= cfg.max_modules or !mgr.modules[tcb.module_id].active) {
                                frame.r0 = @bitCast(@as(i32, -2));
                                return;
                            }
                            const mod = &mgr.modules[tcb.module_id];
                            mod.grants.checkUserSpan(frame.r1, @sizeOf(AppRequestFrame), false) catch {
                                mgr.denied_syscall_count += 1;
                                frame.r0 = @bitCast(@as(i32, -3));
                                return;
                            };
                        }
                        if (frame.r1 == 0 or (frame.r1 % @alignOf(AppRequestFrame)) != 0) {
                            frame.r0 = @bitCast(@as(i32, -3));
                            return;
                        }
                        var req: AppRequestFrame = undefined;
                        const req_bytes: [*]const u8 = @ptrFromInt(frame.r1);
                        @memcpy(std.mem.asBytes(&req), req_bytes[0..@sizeOf(AppRequestFrame)]);
                        const handler = mgr.app_request_handler orelse {
                            frame.r0 = @bitCast(@as(i32, -6));
                            return;
                        };
                        const rc = handler(tcb.module_id, req.request, req.arg0, req.arg1, req.arg2);
                        frame.r0 = @bitCast(rc);
                        return;
                    }
                    const res = mgr.dispatchSyscall(tid, kind, frame.r1, frame.r2, frame.r3);
                    if (res.status < 0) {
                        frame.r0 = @bitCast(res.status);
                        return;
                    }
                    switch (kind) {
                        .queue_create => {
                            const qt = active_queues orelse {
                                frame.r0 = @bitCast(@as(i32, -6));
                                return;
                            };
                            frame.r0 = @bitCast(qt.create(qt.ctx, frame.r1));
                        },
                        .queue_send => {
                            const qt = active_queues orelse {
                                frame.r0 = @bitCast(@as(i32, -6));
                                return;
                            };
                            if (frame.r2 == 0 or frame.r3 == 0) {
                                frame.r0 = @bitCast(@as(i32, -3));
                                return;
                            }
                            const src: [*]const u8 = @ptrFromInt(frame.r2);
                            frame.r0 = @bitCast(qt.send(qt.ctx, frame.r1, src[0..frame.r3]));
                        },
                        .queue_recv => {
                            const qt = active_queues orelse {
                                frame.r0 = @bitCast(@as(i32, -6));
                                return;
                            };
                            if (frame.r2 == 0 or frame.r3 == 0) {
                                frame.r0 = @bitCast(@as(i32, -3));
                                return;
                            }
                            const dst: [*]u8 = @ptrFromInt(frame.r2);
                            frame.r0 = @bitCast(qt.receive(qt.ctx, frame.r1, dst[0..frame.r3]));
                        },
                        .queue_info => {
                            const qt = active_queues orelse {
                                frame.r0 = @bitCast(@as(i32, -6));
                                return;
                            };
                            if (frame.r2 == 0 or (frame.r2 % @alignOf(QueueInfo)) != 0) {
                                frame.r0 = @bitCast(@as(i32, -3));
                                return;
                            }
                            var local_info: QueueInfo = .{};
                            const rc = qt.info_get(qt.ctx, frame.r1, &local_info);
                            const out_bytes: [*]u8 = @ptrFromInt(frame.r2);
                            @memcpy(out_bytes[0..@sizeOf(QueueInfo)], std.mem.asBytes(&local_info));
                            frame.r0 = @bitCast(rc);
                        },
                        else => {
                            frame.r0 = if (kind == .ticks and res.status == 0) res.value else @bitCast(res.status);
                        },
                    }
                },
                else => {},
            }
        }

        fn onFault(
            frame: *tcb_mod.HardwareFrame,
            cfsr: u32,
            mmfar: u32,
            bfar: u32,
            shcsr: u32,
        ) bool {
            const mgr = active_mgr orelse return false;
            const tid = mgr.kernel.currentThread() orelse return false;
            const tcb = mgr.kernel.tcbConst(tid) catch return false;
            const info = ml_mod.FaultInfo{
                .thread_id = tid,
                .module_id = tcb.module_id,
                .pc = frame.pc,
                .shcsr = shcsr,
                .cfsr = cfsr,
                .mmfar = mmfar,
                .bfar = bfar,
                .control = tcb.arch.control_npriv,
            };
            return mgr.handleMemoryFault(tid, &info);
        }
    };
}

/// Unprivileged module-side syscall ABI (`SVC #2`).
pub const client = struct {
    pub fn syscall(kind: SyscallKind, arg0: u32, arg1: u32, arg2: u32) i32 {
        if (comptime cfg_mod.is_armv8m_target) {
            return asm volatile ("svc #2"
                : [ret] "={r0}" (-> i32),
                : [k] "{r0}" (@as(u32, @backingInt(kind))),
                  [a0] "{r1}" (arg0),
                  [a1] "{r2}" (arg1),
                  [a2] "{r3}" (arg2),
                : .{ .memory = true, .r12 = true, .lr = true });
        }
        return 0;
    }

    pub fn yield() void {
        if (comptime cfg_mod.is_armv8m_target) {
            asm volatile ("svc #1" ::: .{ .memory = true });
        }
    }

    pub fn sleep(sleep_ticks: u32) void {
        _ = syscall(.sleep, sleep_ticks, 0, 0);
    }

    pub fn ticks() u32 {
        return @bitCast(syscall(.ticks, 0, 0, 0));
    }

    pub fn exit(code: u32) noreturn {
        _ = syscall(.exit, code, 0, 0);
        while (true) {}
    }

    pub fn appRequest(request: u32, arg0: u32, arg1: u32, arg2: u32) i32 {
        const frame = AppRequestFrame{
            .request = request,
            .arg0 = arg0,
            .arg1 = arg1,
            .arg2 = arg2,
        };
        return syscall(.app_request, @intFromPtr(&frame), @sizeOf(AppRequestFrame), 0);
    }

    pub fn queueCreate(msg_bytes: u32) i32 {
        return syscall(.queue_create, msg_bytes, 0, 0);
    }

    pub fn queueSend(qid: u32, data: []const u8) i32 {
        return syscall(.queue_send, qid, @intFromPtr(data.ptr), @intCast(data.len));
    }

    pub fn queueReceive(qid: u32, buf: []u8) i32 {
        return syscall(.queue_recv, qid, @intFromPtr(buf.ptr), @intCast(buf.len));
    }

    pub fn queueInfo(qid: u32, info: *QueueInfo) i32 {
        return syscall(.queue_info, qid, @intFromPtr(info), 0);
    }
};
