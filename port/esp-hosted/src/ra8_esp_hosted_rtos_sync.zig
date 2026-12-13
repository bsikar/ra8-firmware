//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed ThreadX mutex and semaphore tables for the esp-hosted OS-abstraction vtable.

const std = @import("std");
const c = @import("c");

const sync_tag: [*:0]const u8 = "ESPH_SYNC";
const sem_initial: c.ULONG = 1;
const max_mutexes: usize = c.k_ra8_esp_hosted_max_mutexes;
const max_sems: usize = c.k_ra8_esp_hosted_max_semaphores;

const SyncState = struct {
    mutexes: [max_mutexes]c.TX_MUTEX = @splat(std.mem.zeroes(c.TX_MUTEX)),
    mutex_used: [max_mutexes]bool = @splat(false),
    sems: [max_sems]c.TX_SEMAPHORE = @splat(std.mem.zeroes(c.TX_SEMAPHORE)),
    sem_used: [max_sems]bool = @splat(false),
    ready: bool = false,
};

var sync_state: SyncState = .{};

fn findMutexIdx(handle: ?*anyopaque) u32 {
    return c.priv_ra8_esp_hosted_rtos_slot_index(
        handle,
        &sync_state.mutexes,
        @sizeOf(c.TX_MUTEX),
        @intCast(max_mutexes),
        &sync_state.mutex_used,
    );
}

fn findSemIdx(handle: ?*anyopaque) u32 {
    return c.priv_ra8_esp_hosted_rtos_slot_index(
        handle,
        &sync_state.sems,
        @sizeOf(c.TX_SEMAPHORE),
        @intCast(max_sems),
        &sync_state.sem_used,
    );
}

fn hCreateMutex() callconv(.c) ?*anyopaque {
    if (!sync_state.ready) return null;
    const idx = c.priv_ra8_esp_hosted_rtos_slot_take(&sync_state.mutex_used, @intCast(max_mutexes));
    if (idx == @as(u32, @intCast(max_mutexes))) {
        c.ra8_log_emit_error(sync_tag, "mutex table exhausted");
        return null;
    }
    if (c.tx_mutex_create(&sync_state.mutexes[idx], @as(?[*]c.CHAR, null), @as(c.UINT, c.TX_INHERIT)) != c.TX_SUCCESS) {
        sync_state.mutex_used[idx] = false;
        return null;
    }
    return &sync_state.mutexes[idx];
}

fn hLockMutex(handle: ?*anyopaque, timeout_ms: c_int) callconv(.c) c_int {
    const idx = findMutexIdx(handle);
    if (idx == @as(u32, @intCast(max_mutexes))) return @intCast(c.RET_INVALID);
    const ticks: c.ULONG = @intCast(c.priv_ra8_esp_hosted_rtos_ms_to_ticks(timeout_ms));
    return if (c.tx_mutex_get(&sync_state.mutexes[idx], ticks) == c.TX_SUCCESS)
        @intCast(c.RET_OK)
    else
        @intCast(c.RET_FAIL_TIMEOUT);
}

fn hUnlockMutex(handle: ?*anyopaque) callconv(.c) c_int {
    const idx = findMutexIdx(handle);
    if (idx == @as(u32, @intCast(max_mutexes))) return @intCast(c.RET_INVALID);
    return if (c.tx_mutex_put(&sync_state.mutexes[idx]) == c.TX_SUCCESS)
        @intCast(c.RET_OK)
    else
        @intCast(c.RET_FAIL);
}

fn hDestroyMutex(handle: ?*anyopaque) callconv(.c) c_int {
    const idx = findMutexIdx(handle);
    if (idx == @as(u32, @intCast(max_mutexes))) return @intCast(c.RET_INVALID);
    const rc: c_int = if (c.tx_mutex_delete(&sync_state.mutexes[idx]) == c.TX_SUCCESS)
        @intCast(c.RET_OK)
    else
        @intCast(c.RET_FAIL);
    sync_state.mutex_used[idx] = false;
    return rc;
}

fn hCreateSemaphore(max_count: c_int) callconv(.c) ?*anyopaque {
    if (!sync_state.ready or max_count <= 0) return null;
    const idx = c.priv_ra8_esp_hosted_rtos_slot_take(&sync_state.sem_used, @intCast(max_sems));
    if (idx == @as(u32, @intCast(max_sems))) {
        c.ra8_log_emit_error(sync_tag, "semaphore table exhausted");
        return null;
    }
    if (c.tx_semaphore_create(&sync_state.sems[idx], @as(?[*]c.CHAR, null), sem_initial) != c.TX_SUCCESS) {
        sync_state.sem_used[idx] = false;
        return null;
    }
    return &sync_state.sems[idx];
}

fn hGetSemaphore(handle: ?*anyopaque, timeout_ms: c_int) callconv(.c) c_int {
    const idx = findSemIdx(handle);
    if (idx == @as(u32, @intCast(max_sems))) return @intCast(c.RET_INVALID);
    const ticks: c.ULONG = @intCast(c.priv_ra8_esp_hosted_rtos_ms_to_ticks(timeout_ms));
    return if (c.tx_semaphore_get(&sync_state.sems[idx], ticks) == c.TX_SUCCESS)
        @intCast(c.RET_OK)
    else
        @intCast(c.RET_FAIL_TIMEOUT);
}

fn hPostSemaphore(handle: ?*anyopaque) callconv(.c) c_int {
    const idx = findSemIdx(handle);
    if (idx == @as(u32, @intCast(max_sems))) return @intCast(c.RET_INVALID);
    return if (c.tx_semaphore_put(&sync_state.sems[idx]) == c.TX_SUCCESS)
        @intCast(c.RET_OK)
    else
        @intCast(c.RET_FAIL);
}

fn hDestroySemaphore(handle: ?*anyopaque) callconv(.c) c_int {
    const idx = findSemIdx(handle);
    if (idx == @as(u32, @intCast(max_sems))) return @intCast(c.RET_INVALID);
    const rc: c_int = if (c.tx_semaphore_delete(&sync_state.sems[idx]) == c.TX_SUCCESS)
        @intCast(c.RET_OK)
    else
        @intCast(c.RET_FAIL);
    sync_state.sem_used[idx] = false;
    return rc;
}

pub export fn priv_ra8_esp_hosted_rtos_sync_init() callconv(.c) c.ra8_err_t {
    if (sync_state.ready) {
        c.ra8_log_emit_error(sync_tag, "sync tables already initialised");
        return c.k_ra8_err_invalid_state;
    }
    sync_state = .{ .ready = true };
    return c.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_rtos_sync_deinit() callconv(.c) c.ra8_err_t {
    if (!sync_state.ready) {
        c.ra8_log_emit_error(sync_tag, "sync tables not initialised");
        return c.k_ra8_err_not_initialized;
    }
    var worst: c.ra8_err_t = c.k_ra8_ok;
    for (0..max_sems) |i| {
        if (sync_state.sem_used[i] and hDestroySemaphore(&sync_state.sems[i]) != @as(c_int, @intCast(c.RET_OK))) {
            worst = c.k_ra8_err_rtos_error;
        }
    }
    for (0..max_mutexes) |i| {
        if (sync_state.mutex_used[i] and hDestroyMutex(&sync_state.mutexes[i]) != @as(c_int, @intCast(c.RET_OK))) {
            worst = c.k_ra8_err_rtos_error;
        }
    }
    sync_state = .{};
    return worst;
}

pub export fn priv_ra8_esp_hosted_rtos_bind_sync(out_opt: ?*c.hosted_osi_funcs_t) callconv(.c) c.ra8_err_t {
    const out = out_opt orelse {
        c.ra8_log_emit_error(sync_tag, "vtable is NULL");
        return c.k_ra8_err_null_ptr;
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
    return c.k_ra8_ok;
}
