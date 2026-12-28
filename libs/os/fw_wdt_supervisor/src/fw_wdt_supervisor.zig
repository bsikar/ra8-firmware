//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public pure-Zig module root for `fw_wdt_supervisor` (no C-ABI exports).

const impl = @import("wdt_supervisor.zig");

pub const Error = impl.Error;
pub const NowFn = impl.NowFn;
pub const RefreshFn = impl.RefreshFn;
pub const Cfg = impl.Cfg;
pub const RtosCall = impl.RtosCall;
pub const RtosHooks = impl.RtosHooks;

pub const max_threads = impl.max_threads;
pub const min_stack_bytes = impl.min_stack_bytes;
pub const max_priority = impl.max_priority;
pub const handle_invalid = impl.handle_invalid;

pub const init = impl.init;
pub const deinit = impl.deinit;
pub const registerThread = impl.registerThread;
pub const checkin = impl.checkin;
pub const start = impl.start;
pub const tick = impl.tick;
pub const setNowHook = impl.setNowHook;
pub const setRefreshHook = impl.setRefreshHook;
pub const setRtosHooks = impl.setRtosHooks;
pub const getRtosHooks = impl.getRtosHooks;
pub const forceRtosFailure = impl.forceRtosFailure;
pub const mutexWaitOptionForThread = impl.mutexWaitOptionForThread;
