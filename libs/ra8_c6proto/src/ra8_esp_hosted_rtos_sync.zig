//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed ThreadX mutex and counting-semaphore vtable slots for esp-hosted.

const abi = @import("esp_hosted_types");
const tx = @import("esp_hosted_tx");

const sync_tag: [*:0]const u8 = "ESPH_SYNC";
const sem_initial: tx.ULONG = 1;
const max_mutexes: usize = abi.k_ra8_esp_hosted_max_mutexes;
const max_sems: usize = abi.k_ra8_esp_hosted_max_semaphores;

const SyncState = struct {
    mutexes: [max_mutexes]tx.TxMutex = @splat(.{}),
    mutex_used: [max_mutexes]bool = @splat(false),
    sems: [max_sems]tx.TxSemaphore = @splat(.{}),
    sem_used: [max_sems]bool = @splat(false),
    ready: bool = false,
};

var sync_state: SyncState = .{};

fn findMutexIdx(handle: ?*anyopaque) u32 {
    return abi.priv_ra8_esp_hosted_rtos_slot_index(
        handle,
        &sync_state.mutexes,
        @sizeOf(tx.TxMutex),
        @intCast(max_mutexes),
        &sync_state.mutex_used,
    );
}

fn findSemIdx(handle: ?*anyopaque) u32 {
    return abi.priv_ra8_esp_hosted_rtos_slot_index(
        handle,
        &sync_state.sems,
        @sizeOf(tx.TxSemaphore),
        @intCast(max_sems),
        &sync_state.sem_used,
    );
}

fn hCreateMutex() callconv(.c) ?*anyopaque {
    if (!sync_state.ready) return null;
    const idx = abi.priv_ra8_esp_hosted_rtos_slot_take(&sync_state.mutex_used, @intCast(max_mutexes));
    if (idx == @as(u32, @intCast(max_mutexes))) {
        abi.ra8_log_emit_error(sync_tag, "mutex table exhausted");
        return null;
    }
    if (tx.mutexCreate(&sync_state.mutexes[idx], null, tx.TX_INHERIT) != tx.TX_SUCCESS) {
        sync_state.mutex_used[idx] = false;
        return null;
    }
    return &sync_state.mutexes[idx];
}

fn hLockMutex(handle: ?*anyopaque, timeout_ms: c_int) callconv(.c) c_int {
    const idx = findMutexIdx(handle);
    if (idx == @as(u32, @intCast(max_mutexes))) return abi.RET_INVALID;
    const ticks: tx.ULONG = @intCast(abi.priv_ra8_esp_hosted_rtos_ms_to_ticks(timeout_ms));
    return if (tx.mutexGet(&sync_state.mutexes[idx], ticks) == tx.TX_SUCCESS)
        abi.RET_OK
    else
        abi.RET_FAIL_TIMEOUT;
}

fn hUnlockMutex(handle: ?*anyopaque) callconv(.c) c_int {
    const idx = findMutexIdx(handle);
    if (idx == @as(u32, @intCast(max_mutexes))) return abi.RET_INVALID;
    return if (tx.mutexPut(&sync_state.mutexes[idx]) == tx.TX_SUCCESS)
        abi.RET_OK
    else
        abi.RET_FAIL;
}

fn hDestroyMutex(handle: ?*anyopaque) callconv(.c) c_int {
    const idx = findMutexIdx(handle);
    if (idx == @as(u32, @intCast(max_mutexes))) return abi.RET_INVALID;
    const rc: c_int = if (tx.mutexDelete(&sync_state.mutexes[idx]) == tx.TX_SUCCESS)
        abi.RET_OK
    else
        abi.RET_FAIL;
    sync_state.mutex_used[idx] = false;
    return rc;
}

fn hCreateSemaphore(max_count: c_int) callconv(.c) ?*anyopaque {
    if (!sync_state.ready or max_count <= 0) return null;
    const idx = abi.priv_ra8_esp_hosted_rtos_slot_take(&sync_state.sem_used, @intCast(max_sems));
    if (idx == @as(u32, @intCast(max_sems))) {
        abi.ra8_log_emit_error(sync_tag, "semaphore table exhausted");
        return null;
    }
    if (tx.semaphoreCreate(&sync_state.sems[idx], null, sem_initial) != tx.TX_SUCCESS) {
        sync_state.sem_used[idx] = false;
        return null;
    }
    return &sync_state.sems[idx];
}

fn hGetSemaphore(handle: ?*anyopaque, timeout_ms: c_int) callconv(.c) c_int {
    const idx = findSemIdx(handle);
    if (idx == @as(u32, @intCast(max_sems))) return abi.RET_INVALID;
    const ticks: tx.ULONG = @intCast(abi.priv_ra8_esp_hosted_rtos_ms_to_ticks(timeout_ms));
    return if (tx.semaphoreGet(&sync_state.sems[idx], ticks) == tx.TX_SUCCESS)
        abi.RET_OK
    else
        abi.RET_FAIL_TIMEOUT;
}

fn hPostSemaphore(handle: ?*anyopaque) callconv(.c) c_int {
    const idx = findSemIdx(handle);
    if (idx == @as(u32, @intCast(max_sems))) return abi.RET_INVALID;
    return if (tx.semaphorePut(&sync_state.sems[idx]) == tx.TX_SUCCESS)
        abi.RET_OK
    else
        abi.RET_FAIL;
}

fn hDestroySemaphore(handle: ?*anyopaque) callconv(.c) c_int {
    const idx = findSemIdx(handle);
    if (idx == @as(u32, @intCast(max_sems))) return abi.RET_INVALID;
    const rc: c_int = if (tx.semaphoreDelete(&sync_state.sems[idx]) == tx.TX_SUCCESS)
        abi.RET_OK
    else
        abi.RET_FAIL;
    sync_state.sem_used[idx] = false;
    return rc;
}

pub export fn priv_ra8_esp_hosted_rtos_sync_init() callconv(.c) abi.ra8_err_t {
    if (sync_state.ready) {
        abi.ra8_log_emit_error(sync_tag, "sync tables already initialised");
        return abi.k_ra8_err_invalid_state;
    }
    sync_state = .{ .ready = true };
    return abi.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_rtos_sync_deinit() callconv(.c) abi.ra8_err_t {
    if (!sync_state.ready) {
        abi.ra8_log_emit_error(sync_tag, "sync tables not initialised");
        return abi.k_ra8_err_not_initialized;
    }
    var worst: abi.ra8_err_t = abi.k_ra8_ok;
    for (0..max_sems) |i| {
        if (sync_state.sem_used[i] and hDestroySemaphore(&sync_state.sems[i]) != abi.RET_OK) {
            worst = abi.k_ra8_err_rtos_error;
        }
    }
    for (0..max_mutexes) |i| {
        if (sync_state.mutex_used[i] and hDestroyMutex(&sync_state.mutexes[i]) != abi.RET_OK) {
            worst = abi.k_ra8_err_rtos_error;
        }
    }
    sync_state = .{};
    return worst;
}

pub export fn priv_ra8_esp_hosted_rtos_bind_sync(out_opt: ?*abi.HostedOsiFuncs) callconv(.c) abi.ra8_err_t {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(sync_tag, "vtable is NULL");
        return abi.k_ra8_err_null_ptr;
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
    return abi.k_ra8_ok;
}
