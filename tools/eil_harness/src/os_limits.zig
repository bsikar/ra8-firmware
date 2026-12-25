//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cross-platform OS worker containment for `ra8_eil`:
//! - Linux/POSIX: `setrlimit(RLIMIT_AS)` per-worker memory ceiling (default 1 GiB)
//!   plus two-stage `SIGABRT` -> 250ms grace -> `SIGKILL` escalation preserving
//!   Zig panic stack traces on hangs.
//! - Windows: Job Object with `JOB_OBJECT_LIMIT_PROCESS_MEMORY` and
//!   `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`.

const std = @import("std");
const builtin = @import("builtin");

pub const default_worker_mem_limit_bytes: u64 = 1024 * 1024 * 1024; // 1 GiB

/// Apply the per-worker virtual memory ceiling inside a freshly spawned worker process.
pub fn applyWorkerMemoryLimit(limit_bytes: u64) void {
    if (limit_bytes == 0) return;
    if (builtin.os.tag == .linux) {
        const c = struct {
            const RLimit = extern struct {
                cur: u64,
                max: u64,
            };
            const RLIMIT_AS: c_int = 9;
            extern "c" fn getrlimit(resource: c_int, rlim: *RLimit) c_int;
            extern "c" fn setrlimit(resource: c_int, rlim: *const RLimit) c_int;
        };
        var cur: c.RLimit = .{ .cur = limit_bytes, .max = limit_bytes };
        if (c.getrlimit(c.RLIMIT_AS, &cur) == 0) {
            const bounded = @min(limit_bytes, cur.max);
            const next: c.RLimit = .{ .cur = bounded, .max = cur.max };
            _ = c.setrlimit(c.RLIMIT_AS, &next);
        }
    }
}

/// Optional Windows Job Object handle attached to each spawned worker child.
pub const JobGuard = struct {
    handle: ?*anyopaque = null,

    pub fn attach(child_handle: anytype, limit_bytes: u64) JobGuard {
        if (builtin.os.tag != .windows) return .{};
        const win = struct {
            const HANDLE = *anyopaque;
            const BOOL = i32;
            const DWORD = u32;
            const SIZE_T = usize;
            const JOB_OBJECT_LIMIT_PROCESS_MEMORY: DWORD = 0x00000100;
            const JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE: DWORD = 0x00002000;
            const JobObjectExtendedLimitInformation: c_int = 9;

            const BasicLimit = extern struct {
                PerProcessUserTimeLimit: i64 = 0,
                PerJobUserTimeLimit: i64 = 0,
                LimitFlags: DWORD = 0,
                MinimumWorkingSetSize: SIZE_T = 0,
                MaximumWorkingSetSize: SIZE_T = 0,
                ActiveProcessLimit: DWORD = 0,
                Affinity: usize = 0,
                PriorityClass: DWORD = 0,
                SchedulingClass: DWORD = 0,
            };
            const IoCounters = extern struct {
                ReadOperationCount: u64 = 0,
                WriteOperationCount: u64 = 0,
                OtherOperationCount: u64 = 0,
                ReadTransferCount: u64 = 0,
                WriteTransferCount: u64 = 0,
                OtherTransferCount: u64 = 0,
            };
            const ExtendedLimit = extern struct {
                BasicLimitInformation: BasicLimit = .{},
                IoInfo: IoCounters = .{},
                ProcessMemoryLimit: SIZE_T = 0,
                JobMemoryLimit: SIZE_T = 0,
                PeakProcessMemoryUsed: SIZE_T = 0,
                PeakJobMemoryUsed: SIZE_T = 0,
            };

            extern "kernel32" fn CreateJobObjectW(lpJobAttributes: ?*anyopaque, lpName: ?[*:0]const u16) callconv(.winapi) ?HANDLE;
            extern "kernel32" fn SetInformationJobObject(hJob: HANDLE, infoClass: c_int, lpInfo: *const anyopaque, cbInfo: DWORD) callconv(.winapi) BOOL;
            extern "kernel32" fn AssignProcessToJobObject(hJob: HANDLE, hProcess: HANDLE) callconv(.winapi) BOOL;
            extern "kernel32" fn CloseHandle(hObject: HANDLE) callconv(.winapi) BOOL;
        };

        const job = win.CreateJobObjectW(null, null) orelse return .{};
        var info: win.ExtendedLimit = .{};
        info.BasicLimitInformation.LimitFlags = win.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE |
            (if (limit_bytes > 0) win.JOB_OBJECT_LIMIT_PROCESS_MEMORY else 0);
        if (limit_bytes > 0) info.ProcessMemoryLimit = @intCast(limit_bytes);
        _ = win.SetInformationJobObject(job, win.JobObjectExtendedLimitInformation, &info, @sizeOf(win.ExtendedLimit));
        _ = win.AssignProcessToJobObject(job, @ptrCast(child_handle));
        return .{ .handle = job };
    }

    pub fn deinit(self: *JobGuard) void {
        if (builtin.os.tag == .windows) {
            if (self.handle) |h| {
                const win = struct {
                    extern "kernel32" fn CloseHandle(hObject: *anyopaque) callconv(.winapi) i32;
                };
                _ = win.CloseHandle(h);
                self.handle = null;
            }
        }
    }
};

/// Two-stage POSIX escalation: send `SIGABRT` to elicit a stack trace in worker
/// stderr, wait 250 ms, then force `SIGKILL`.
pub fn terminateWithStackTrace(pid_or_handle: anytype, io: std.Io) void {
    if (builtin.os.tag == .linux or builtin.os.tag == .macos) {
        const c = struct {
            const SIGABRT: c_int = 6;
            const SIGKILL: c_int = 9;
            extern "c" fn kill(pid: i32, sig: c_int) c_int;
        };
        const pid: i32 = @intCast(pid_or_handle);
        if (pid > 0) {
            _ = c.kill(pid, c.SIGABRT);
            io.sleep(std.Io.Duration.fromMilliseconds(250), .awake) catch {};
            _ = c.kill(pid, c.SIGKILL);
        }
    } else if (builtin.os.tag == .windows) {
        const win = struct {
            extern "kernel32" fn TerminateProcess(hProcess: *anyopaque, uExitCode: u32) callconv(.winapi) i32;
        };
        _ = win.TerminateProcess(@ptrCast(pid_or_handle), 137);
    }
}

/// Bounded ring buffer capturing the last `N` bytes of a worker's stderr so
/// panic traces survive OOM/SIGABRT/SIGKILL without unbounded memory growth.
pub const StderrRing = struct {
    buf: [16 * 1024]u8 = undefined,
    len: usize = 0,
    start: usize = 0,

    pub fn append(self: *StderrRing, data: []const u8) void {
        for (data) |b| {
            if (self.len < self.buf.len) {
                self.buf[(self.start + self.len) % self.buf.len] = b;
                self.len += 1;
            } else {
                self.buf[self.start] = b;
                self.start = (self.start + 1) % self.buf.len;
            }
        }
    }

    pub fn sliceCopy(self: *const StderrRing, alloc: std.mem.Allocator) ![]u8 {
        const out = try alloc.alloc(u8, self.len);
        for (0..self.len) |i| {
            out[i] = self.buf[(self.start + i) % self.buf.len];
        }
        return out;
    }

    pub fn clear(self: *StderrRing) void {
        self.len = 0;
        self.start = 0;
    }
};
