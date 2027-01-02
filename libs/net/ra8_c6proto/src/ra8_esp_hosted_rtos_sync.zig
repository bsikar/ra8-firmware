//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed `fw_rtos` mutex and counting-semaphore vtable slots for esp-hosted.

const abi = @import("esp_hosted_types.zig");
const rtos_ops = @import("esp_hosted_rtos_ops.zig");

const sync_tag: [:0]const u8 = "ESPH_SYNC";
const sem_initial: rtos_ops.Word = 1;
const max_mutexes: usize = abi.ra8_esp_hosted_max_mutexes;
const max_sems: usize = abi.ra8_esp_hosted_max_semaphores;

const SyncState = struct {
    mutexes: [max_mutexes]rtos_ops.RtosMutex = @splat(.{}),
    mutex_used: [max_mutexes]bool = @splat(false),
    sems: [max_sems]rtos_ops.RtosSemaphore = @splat(.{}),
    sem_used: [max_sems]bool = @splat(false),
    ready: bool = false,
};

var sync_state: SyncState = .{};

fn findMutexIdx(handle: ?*anyopaque) ?usize {
    return abi.rtosSlotIndexOpt(handle, &sync_state.mutexes, @sizeOf(rtos_ops.RtosMutex), &sync_state.mutex_used);
}

fn findSemIdx(handle: ?*anyopaque) ?usize {
    return abi.rtosSlotIndexOpt(handle, &sync_state.sems, @sizeOf(rtos_ops.RtosSemaphore), &sync_state.sem_used);
}

fn hCreateMutex() ?*anyopaque {
    if (!sync_state.ready) return null;
    const idx = abi.rtosSlotTakeOpt(&sync_state.mutex_used) orelse {
        abi.ra8_log_emit_error(sync_tag, "mutex table exhausted");
        return null;
    };
    if (rtos_ops.mutexCreate(&sync_state.mutexes[idx], true) != rtos_ops.status_ok) {
        sync_state.mutex_used[idx] = false;
        return null;
    }
    return &sync_state.mutexes[idx];
}

fn lockMutexImpl(handle: ?*anyopaque, timeout_ms: i32) abi.OsiError!void {
    const idx = findMutexIdx(handle) orelse return error.InvalidArg;
    const ticks: rtos_ops.Word = @intCast(abi.rtosMsToTicks(timeout_ms));
    rtos_ops.checkStatus(rtos_ops.mutexLock(&sync_state.mutexes[idx], ticks)) catch return error.Timeout;
}

fn hLockMutex(handle: ?*anyopaque, timeout_ms: i32) i32 {
    return abi.osiResult(lockMutexImpl(handle, timeout_ms));
}

fn unlockMutexImpl(handle: ?*anyopaque) abi.OsiError!void {
    const idx = findMutexIdx(handle) orelse return error.InvalidArg;
    rtos_ops.checkStatus(rtos_ops.mutexUnlock(&sync_state.mutexes[idx])) catch return error.Failed;
}

fn hUnlockMutex(handle: ?*anyopaque) i32 {
    return abi.osiResult(unlockMutexImpl(handle));
}

fn destroyMutexImpl(handle: ?*anyopaque) abi.OsiError!void {
    const idx = findMutexIdx(handle) orelse return error.InvalidArg;
    var failed = false;
    rtos_ops.checkStatus(rtos_ops.mutexDelete(&sync_state.mutexes[idx])) catch {
        failed = true;
    };
    sync_state.mutex_used[idx] = false;
    if (failed) return error.Failed;
}

fn hDestroyMutex(handle: ?*anyopaque) i32 {
    return abi.osiResult(destroyMutexImpl(handle));
}

fn hCreateSemaphore(max_count: i32) ?*anyopaque {
    if (!sync_state.ready or max_count <= 0) return null;
    const idx = abi.rtosSlotTakeOpt(&sync_state.sem_used) orelse {
        abi.ra8_log_emit_error(sync_tag, "semaphore table exhausted");
        return null;
    };
    if (rtos_ops.semaphoreCreate(&sync_state.sems[idx], sem_initial) != rtos_ops.status_ok) {
        sync_state.sem_used[idx] = false;
        return null;
    }
    return &sync_state.sems[idx];
}

fn getSemaphoreImpl(handle: ?*anyopaque, timeout_ms: i32) abi.OsiError!void {
    const idx = findSemIdx(handle) orelse return error.InvalidArg;
    const ticks: rtos_ops.Word = @intCast(abi.rtosMsToTicks(timeout_ms));
    rtos_ops.checkStatus(rtos_ops.semaphoreAcquire(&sync_state.sems[idx], ticks)) catch return error.Timeout;
}

fn hGetSemaphore(handle: ?*anyopaque, timeout_ms: i32) i32 {
    return abi.osiResult(getSemaphoreImpl(handle, timeout_ms));
}

fn postSemaphoreImpl(handle: ?*anyopaque) abi.OsiError!void {
    const idx = findSemIdx(handle) orelse return error.InvalidArg;
    rtos_ops.checkStatus(rtos_ops.semaphoreRelease(&sync_state.sems[idx])) catch return error.Failed;
}

fn hPostSemaphore(handle: ?*anyopaque) i32 {
    return abi.osiResult(postSemaphoreImpl(handle));
}

fn destroySemaphoreImpl(handle: ?*anyopaque) abi.OsiError!void {
    const idx = findSemIdx(handle) orelse return error.InvalidArg;
    var failed = false;
    rtos_ops.checkStatus(rtos_ops.semaphoreDelete(&sync_state.sems[idx])) catch {
        failed = true;
    };
    sync_state.sem_used[idx] = false;
    if (failed) return error.Failed;
}

fn hDestroySemaphore(handle: ?*anyopaque) i32 {
    return abi.osiResult(destroySemaphoreImpl(handle));
}

pub fn rtosSyncInit() abi.Ra8Err {
    if (sync_state.ready) {
        abi.ra8_log_emit_error(sync_tag, "sync tables already initialised");
        return abi.invalid_state;
    }
    sync_state = .{ .ready = true };
    return abi.ok;
}

pub fn rtosSyncDeinit() abi.Ra8Err {
    if (!sync_state.ready) {
        abi.ra8_log_emit_error(sync_tag, "sync tables not initialised");
        return abi.not_initialized;
    }
    var worst: abi.Ra8Err = abi.ok;
    for (0..max_sems) |i| {
        if (sync_state.sem_used[i]) {
            destroySemaphoreImpl(&sync_state.sems[i]) catch {
                worst = abi.rtos_error;
            };
        }
    }
    for (0..max_mutexes) |i| {
        if (sync_state.mutex_used[i]) {
            destroyMutexImpl(&sync_state.mutexes[i]) catch {
                worst = abi.rtos_error;
            };
        }
    }
    sync_state = .{};
    return worst;
}

pub fn rtosBindSync(out_opt: ?*abi.HostedOsiFuncs) abi.Ra8Err {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(sync_tag, "vtable is NULL");
        return abi.null_ptr;
    };
    out._h_create_mutex = hCreateMutex;
    out._h_lock_mutex = hLockMutex;
    out._h_unlock_mutex = hUnlockMutex;
    out._h_destroy_mutex = hDestroyMutex;
    out._h_create_semaphore = hCreateSemaphore;
    out._h_get_semaphore = hGetSemaphore;
    out._h_post_semaphore = hPostSemaphore;
    out._h_post_semaphore_from_isr = hPostSemaphore;
    out._h_destroy_semaphore = hDestroySemaphore;
    return abi.ok;
}
