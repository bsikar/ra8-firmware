//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OS-isolated Supervisor + Persistent `N`-Worker Pool (`ra8_eil --worker`,
//! RFC 0002 Rev 2 §3.1):
//! - Spawns `N` persistent child processes via `std.process.spawn` (works on
//!   Linux, macOS, and Windows; zero multi-threaded `fork()` UB).
//! - Framed `fw_rpc.frame` pipe IPC (`RunCase`, heartbeat `Progress`, `CaseResult`).
//! - Worker stderr drained into a bounded ring buffer preserving Zig panic traces.
//! - Wall-clock & heartbeat watchdog (`SIGABRT` -> 250 ms -> `SIGKILL`) isolates
//!   panics, SIGSEGV, OOM, and hangs to a single case and auto-respawns the worker.

const std = @import("std");
const builtin = @import("builtin");
const ipc = @import("ipc.zig");
const os_limits = @import("os_limits.zig");
const manifest_loader = @import("manifest_loader.zig");
const runner = @import("runner.zig");
const reports = @import("reports.zig");

pub const SupervisorOptions = struct {
    worker_exe: []const u8,
    workers: usize = 0, // 0 => auto (CPU count, capped at cases.len)
    mem_limit_bytes: u64 = os_limits.default_worker_mem_limit_bytes,
    case_timeout_ms: u64 = 90_000,
    heartbeat_timeout_ms: u64 = 10_000,
    artifacts_dir: ?[]const u8 = null,
    sd_fixture_dir: ?[]const u8 = null,
};

pub const WorkerRequest = struct {
    case_index: u32,
    case: manifest_loader.CaseSpec,
    artifacts_dir: ?[]const u8 = null,
    sd_fixture_dir: ?[]const u8 = null,
};

/// Persistent OS worker event loop (`ra8_eil --worker`).
pub fn runWorkerLoop(
    gpa: std.mem.Allocator,
    io: std.Io,
    mem_limit_bytes: u64,
) !u8 {
    os_limits.applyWorkerMemoryLimit(mem_limit_bytes);

    var in_buf: [8192]u8 = undefined;
    var out_buf: [8192]u8 = undefined;
    var stdin = std.Io.File.stdin().readerStreaming(io, &in_buf);
    var stdout = std.Io.File.stdout().writerStreaming(io, &out_buf);
    var bundles_written: u32 = 0;

    while (true) {
        const frame_opt = ipc.readFrame(gpa, &stdin.interface) catch |err| {
            std.debug.print("ra8_eil worker: readFrame error: {s}\n", .{@errorName(err)});
            return 1;
        };
        const frame = frame_opt orelse return 0;
        defer frame.deinit(gpa);

        switch (frame.kind) {
            .shutdown => return 0,
            .run_case => {
                var arena_state: std.heap.ArenaAllocator = .init(gpa);
                defer arena_state.deinit();
                const arena = arena_state.allocator();

                const parsed = std.json.parseFromSlice(WorkerRequest, arena, frame.payload, .{ .ignore_unknown_fields = true }) catch |err| {
                    const resp = ipc.WorkerResponse{
                        .case_index = 0,
                        .verdict = .crash,
                        .failure_class = "ipc_decode",
                        .detail = @errorName(err),
                    };
                    const bytes = try ipc.encodeResponseJson(arena, resp);
                    try ipc.writeFrameRaw(&stdout.interface, .case_result, bytes);
                    continue;
                };
                const req = parsed.value;

                // Optional selftest fault injection (used exclusively by supervisor isolation tests).
                if (req.case.selftest_fault) |fault| {
                    triggerSelftestFault(gpa, io, fault);
                }

                const HeartbeatCtx = struct {
                    writer: *std.Io.Writer,
                    case_index: u32,
                    last_ns: u64 = 0,
                    last_retired: u64 = 0,
                    fn onProgress(raw: ?*anyopaque, retired: u64, vns: u64) void {
                        const self: *@This() = @ptrCast(@alignCast(raw.?));
                        if (vns >= self.last_ns +| 100_000_000 or retired >= self.last_retired +| 1_000_000) {
                            self.last_ns = vns;
                            self.last_retired = retired;
                            ipc.writeFrameStruct(ipc.ProgressMsg, self.writer, .progress, .{
                                .case_index = self.case_index,
                                .retired_instructions = retired,
                                .virtual_ns = vns,
                            }) catch {};
                        }
                    }
                };
                var hb = HeartbeatCtx{ .writer = &stdout.interface, .case_index = req.case_index };

                const resp = runner.executeCase(arena, io, req.case, req.case_index, .{
                    .artifacts_dir = req.artifacts_dir,
                    .bundles_written = &bundles_written,
                    .sd_fixture_dir = req.sd_fixture_dir,
                    .progress_ctx = &hb,
                    .progress_fn = HeartbeatCtx.onProgress,
                }) catch |err| ipc.WorkerResponse{
                    .case_index = req.case_index,
                    .verdict = .fail,
                    .failure_class = "runner_error",
                    .detail = @errorName(err),
                };

                const resp_bytes = try ipc.encodeResponseJson(arena, resp);
                try ipc.writeFrameRaw(&stdout.interface, .case_result, resp_bytes);
            },
            else => {},
        }
    }
}

fn triggerSelftestFault(gpa: std.mem.Allocator, io: std.Io, kind: []const u8) void {
    if (std.mem.eql(u8, kind, "panic")) {
        @panic("ra8_eil intentional selftest worker panic");
    } else if (std.mem.eql(u8, kind, "segv")) {
        if (builtin.os.tag == .linux or builtin.os.tag == .macos) {
            const c = struct {
                extern "c" fn raise(sig: c_int) c_int;
            };
            _ = c.raise(11); // SIGSEGV
        }
        std.process.abort();
    } else if (std.mem.eql(u8, kind, "oom")) {
        var chunks: std.ArrayList([]u8) = .empty;
        while (true) {
            const blk = gpa.alloc(u8, 128 * 1024 * 1024) catch {
                std.debug.print("ra8_eil selftest worker OOM caught cleanly\n", .{});
                std.process.exit(137);
            };
            blk[0] = 0xA5;
            chunks.append(gpa, blk) catch std.process.exit(137);
        }
    } else if (std.mem.eql(u8, kind, "hang")) {
        while (true) {
            io.sleep(std.Io.Duration.fromMilliseconds(50), .awake) catch {};
        }
    }
}

const WorkerSlot = struct {
    child: std.process.Child,
    job: os_limits.JobGuard = .{},
    alive: bool = false,
    stderr_ring: os_limits.StderrRing = .{},
    stderr_mu: std.Io.Mutex = .init,
    stderr_thread: ?std.Thread = null,
    io: std.Io,

    fn spawn(
        self: *WorkerSlot,
        io: std.Io,
        worker_exe: []const u8,
        mem_limit_bytes: u64,
    ) !void {
        var mem_buf: [32]u8 = undefined;
        const mem_arg = try std.fmt.bufPrint(&mem_buf, "{d}", .{mem_limit_bytes});
        const argv = [_][]const u8{ worker_exe, "--worker", "--mem-limit-bytes", mem_arg };

        self.io = io;
        self.stderr_ring.clear();
        self.child = try std.process.spawn(io, .{
            .argv = &argv,
            .stdin = .pipe,
            .stdout = .pipe,
            .stderr = .pipe,
        });
        self.job = os_limits.JobGuard.attach(self.child.id, mem_limit_bytes);
        self.alive = true;
        self.stderr_thread = try std.Thread.spawn(.{}, drainStderr, .{self});
    }

    fn drainStderr(self: *WorkerSlot) void {
        const err_file = self.child.stderr orelse return;
        var buf: [2048]u8 = undefined;
        var reader = err_file.readerStreaming(self.io, &buf);
        var chunk: [512]u8 = undefined;
        while (true) {
            const n = reader.interface.readSliceShort(&chunk) catch break;
            if (n == 0) break;
            self.stderr_mu.lockUncancelable(self.io);
            self.stderr_ring.append(chunk[0..n]);
            self.stderr_mu.unlock(self.io);
        }
    }

    fn killAndReap(self: *WorkerSlot) void {
        if (!self.alive) return;
        self.alive = false;
        if (self.child.id) |id| {
            os_limits.terminateWithStackTrace(id, self.io);
        }
        _ = self.child.wait(self.io) catch {};
        if (self.stderr_thread) |t| {
            t.join();
            self.stderr_thread = null;
        }
        self.job.deinit();
    }

    fn shutdownClean(self: *WorkerSlot) void {
        if (!self.alive) return;
        self.alive = false;
        if (self.child.stdin) |sin| {
            var wbuf: [128]u8 = undefined;
            var w = sin.writerStreaming(self.io, &wbuf);
            ipc.writeFrameRaw(&w.interface, .shutdown, &.{}) catch {};
            sin.close(self.io);
            self.child.stdin = null;
        }
        _ = self.child.wait(self.io) catch {};
        if (self.stderr_thread) |t| {
            t.join();
            self.stderr_thread = null;
        }
        self.job.deinit();
    }

    fn snapshotStderr(self: *WorkerSlot, alloc: std.mem.Allocator) ![]u8 {
        self.stderr_mu.lockUncancelable(self.io);
        defer self.stderr_mu.unlock(self.io);
        return self.stderr_ring.sliceCopy(alloc);
    }
};

const PoolContext = struct {
    gpa: std.mem.Allocator,
    results_alloc: std.mem.Allocator,
    io: std.Io,
    opts: SupervisorOptions,
    cases: []const manifest_loader.CaseSpec,
    results: []reports.SuiteCaseResult,
    next_index: std.atomic.Value(usize),
    respawns: std.atomic.Value(u32),
    results_mu: std.Io.Mutex = .init,
};

const WatchdogState = struct {
    active: std.atomic.Value(bool) = .init(true),
    timed_out: std.atomic.Value(bool) = .init(false),
    last_activity_ms: std.atomic.Value(u64) = .init(0),
    start_ms: u64 = 0,
    case_timeout_ms: u64 = 90_000,
    heartbeat_timeout_ms: u64 = 10_000,
    child_id: std.process.Child.Id,
    io: std.Io,
};

fn nowMs(io: std.Io) u64 {
    const ts = std.Io.Clock.awake.now(io);
    return @intCast(@max(@as(i96, 0), @divTrunc(ts.nanoseconds, std.time.ns_per_ms)));
}

fn watchdogThread(wd: *WatchdogState) void {
    while (wd.active.load(.acquire)) {
        wd.io.sleep(std.Io.Duration.fromMilliseconds(25), .awake) catch {};
        if (!wd.active.load(.acquire)) break;
        const now = nowMs(wd.io);
        const total_elapsed = now -| wd.start_ms;
        const hb_elapsed = now -| wd.last_activity_ms.load(.acquire);
        if (total_elapsed >= wd.case_timeout_ms or hb_elapsed >= wd.heartbeat_timeout_ms) {
            wd.timed_out.store(true, .release);
            os_limits.terminateWithStackTrace(wd.child_id, wd.io);
            break;
        }
    }
}

fn workerOwnerThread(ctx: *PoolContext) void {
    var slot = WorkerSlot{ .child = undefined, .io = ctx.io };
    slot.spawn(ctx.io, ctx.opts.worker_exe, ctx.opts.mem_limit_bytes) catch return;
    defer slot.shutdownClean();

    while (true) {
        const idx = ctx.next_index.fetchAdd(1, .acq_rel);
        if (idx >= ctx.cases.len) break;
        const case = ctx.cases[idx];

        if (!slot.alive) {
            slot.spawn(ctx.io, ctx.opts.worker_exe, ctx.opts.mem_limit_bytes) catch {
                recordResult(ctx, idx, .{
                    .id = case.id,
                    .app = case.app,
                    .board = case.board,
                    .verdict = .crash,
                    .failure_class = "worker_spawn_failed",
                    .detail = "failed to respawn worker process",
                });
                continue;
            };
        }

        const start_ms = nowMs(ctx.io);
        var req_aw: std.Io.Writer.Allocating = .init(ctx.gpa);
        defer req_aw.deinit();
        std.json.Stringify.value(WorkerRequest{
            .case_index = @intCast(idx),
            .case = case,
            .artifacts_dir = ctx.opts.artifacts_dir,
            .sd_fixture_dir = ctx.opts.sd_fixture_dir,
        }, .{}, &req_aw.writer) catch continue;

        const sin = slot.child.stdin orelse {
            slot.killAndReap();
            _ = ctx.respawns.fetchAdd(1, .acq_rel);
            continue;
        };
        var wbuf: [4096]u8 = undefined;
        var writer = sin.writerStreaming(ctx.io, &wbuf);
        ipc.writeFrameRaw(&writer.interface, .run_case, req_aw.written()) catch {
            slot.killAndReap();
            _ = ctx.respawns.fetchAdd(1, .acq_rel);
            recordResult(ctx, idx, .{
                .id = case.id,
                .app = case.app,
                .board = case.board,
                .verdict = .crash,
                .failure_class = "worker_write_error",
                .detail = "worker pipe closed before request completed",
                .duration_ms = nowMs(ctx.io) -| start_ms,
            });
            continue;
        };

        var wd = WatchdogState{
            .start_ms = start_ms,
            .last_activity_ms = .init(start_ms),
            .case_timeout_ms = ctx.opts.case_timeout_ms,
            .heartbeat_timeout_ms = ctx.opts.heartbeat_timeout_ms,
            .child_id = slot.child.id.?,
            .io = ctx.io,
        };
        const wd_thread = std.Thread.spawn(.{}, watchdogThread, .{&wd}) catch null;

        const sout = slot.child.stdout.?;
        var rbuf: [4096]u8 = undefined;
        var reader = sout.readerStreaming(ctx.io, &rbuf);

        var final_resp: ?ipc.WorkerResponse = null;
        var arena_state: std.heap.ArenaAllocator = .init(ctx.gpa);
        defer arena_state.deinit();

        while (true) {
            const frame_opt = ipc.readFrame(arena_state.allocator(), &reader.interface) catch null;
            const frame = frame_opt orelse break;
            wd.last_activity_ms.store(nowMs(ctx.io), .release);

            if (frame.kind == .progress) {
                continue;
            } else if (frame.kind == .case_result) {
                final_resp = ipc.decodeResponseJson(arena_state.allocator(), frame.payload) catch null;
                break;
            }
        }

        wd.active.store(false, .release);
        if (wd_thread) |t| t.join();

        const elapsed_ms = nowMs(ctx.io) -| start_ms;
        if (final_resp) |resp| {
            recordResultOwned(ctx, idx, .{
                .id = case.id,
                .app = case.app,
                .board = case.board,
                .verdict = resp.verdict,
                .failure_class = resp.failure_class,
                .detail = resp.detail,
                .duration_ms = if (resp.duration_ms > 0) resp.duration_ms else elapsed_ms,
                .virtual_ns = resp.virtual_ns,
                .retired_instructions = resp.retired_instructions,
                .fault_scenarios_run = resp.fault_scenarios_run,
                .fault_scenarios_passed = resp.fault_scenarios_passed,
                .bundle_path = resp.bundle_path,
            });
        } else {
            slot.killAndReap();
            _ = ctx.respawns.fetchAdd(1, .acq_rel);
            const stderr_tail = slot.snapshotStderr(arena_state.allocator()) catch "";
            const is_timeout = wd.timed_out.load(.acquire) and !stderrShowsCrash(stderr_tail);
            const detail = if (stderr_tail.len > 0)
                stderr_tail
            else if (is_timeout)
                "worker exceeded watchdog timeout (SIGABRT -> SIGKILL)"
            else
                "worker process crashed or exited unexpectedly";

            recordResultOwned(ctx, idx, .{
                .id = case.id,
                .app = case.app,
                .board = case.board,
                .verdict = if (is_timeout) .timeout else .crash,
                .failure_class = if (is_timeout) "worker_timeout" else "worker_crash",
                .detail = detail,
                .duration_ms = elapsed_ms,
            });
        }
    }
}

fn recordResult(ctx: *PoolContext, idx: usize, res: reports.SuiteCaseResult) void {
    ctx.results_mu.lockUncancelable(ctx.io);
    defer ctx.results_mu.unlock(ctx.io);
    ctx.results[idx] = res;
}

fn recordResultOwned(ctx: *PoolContext, idx: usize, res: reports.SuiteCaseResult) void {
    ctx.results_mu.lockUncancelable(ctx.io);
    defer ctx.results_mu.unlock(ctx.io);
    var copy = res;
    if (res.failure_class.len > 0) copy.failure_class = ctx.results_alloc.dupe(u8, res.failure_class) catch "";
    if (res.detail.len > 0) copy.detail = ctx.results_alloc.dupe(u8, res.detail) catch "";
    if (res.bundle_path.len > 0) copy.bundle_path = ctx.results_alloc.dupe(u8, res.bundle_path) catch "";
    ctx.results[idx] = copy;
}

/// Execute all cases across the persistent `N`-worker OS pool and return a `SuiteSummary`.
pub fn runPool(
    gpa: std.mem.Allocator,
    results_alloc: std.mem.Allocator,
    io: std.Io,
    cases: []const manifest_loader.CaseSpec,
    opts: SupervisorOptions,
) !reports.SuiteSummary {
    const start_ms = nowMs(io);
    const results = try results_alloc.alloc(reports.SuiteCaseResult, cases.len);
    for (cases, 0..) |c, i| {
        results[i] = .{ .id = c.id, .app = c.app, .board = c.board, .verdict = .crash, .detail = "not executed" };
    }

    if (cases.len == 0) {
        return .{ .cases = results };
    }

    const cpu_count = std.Thread.getCpuCount() catch 2;
    const requested = if (opts.workers == 0) cpu_count else opts.workers;
    const num_workers = @max(@as(usize, 1), @min(requested, cases.len));

    var ctx = PoolContext{
        .gpa = gpa,
        .results_alloc = results_alloc,
        .io = io,
        .opts = opts,
        .cases = cases,
        .results = results,
        .next_index = .init(0),
        .respawns = .init(0),
    };

    const threads = try gpa.alloc(std.Thread, num_workers);
    defer gpa.free(threads);

    for (0..num_workers) |i| {
        threads[i] = try std.Thread.spawn(.{}, workerOwnerThread, .{&ctx});
    }
    for (threads) |t| t.join();

    var summary = reports.SuiteSummary{
        .total = cases.len,
        .wall_ms = nowMs(io) -| start_ms,
        .worker_respawns = ctx.respawns.load(.acquire),
        .cases = results,
    };
    for (results) |r| {
        switch (r.verdict) {
            .pass => summary.passed += 1,
            .fail => summary.failed += 1,
            .skip => summary.skipped += 1,
            .timeout => summary.timeouts += 1,
            .crash => summary.crashes += 1,
            .flake => summary.flakes += 1,
        }
    }
    return summary;
}

fn stderrShowsCrash(stderr_tail: []const u8) bool {
    return std.mem.indexOf(u8, stderr_tail, "panic:") != null or
        std.mem.indexOf(u8, stderr_tail, "Segmentation fault") != null or
        std.mem.indexOf(u8, stderr_tail, "Illegal instruction") != null or
        std.mem.indexOf(u8, stderr_tail, "Bus error") != null;
}
