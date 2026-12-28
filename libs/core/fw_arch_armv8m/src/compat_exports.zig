//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility exports for `fw_arch_armv8m` (instantiated
//! once from `src/root.zig`).
//!
//! Permanent ARMv8-M arch/ISR/linker symbols (`g_ra8_exception_last`,
//! `ra8_exception_report`, `ra8_exception_report_nmi`) remain in
//! `src/exception.zig`.
//!
//! W5C wiring note:
//! - Wire `fw_arch_armv8m` module imports into `fw_core`, `ra8_hal`, and
//!   `ra8_dfu` in `build/workspace/{custom_pkgs,ra8_pkgs}.zig` so callers invoke
//!   `fw_arch_armv8m.{scb,systick,exception}` directly and inject `fw_core.Logger`
//!   / fatal hooks, then delete this file.

pub fn Export(comptime scb: type, comptime systick: type, comptime exception: type) type {
    return struct {
        pub const CompatPersistFn = *const fn (decoded: *const volatile exception.Last) callconv(.c) void;

        var compat_persist_hook: ?CompatPersistFn = null;

        fn compatPersistThunk(decoded: *const volatile exception.Last) void {
            if (compat_persist_hook) |hook| hook(decoded);
        }

        pub export fn ra8_exception_set_persist_hook(hook: ?CompatPersistFn) callconv(.c) void {
            compat_persist_hook = hook;
            exception.setPersistHook(if (hook != null) &compatPersistThunk else null);
        }

        pub export fn ra8_exception_capture_diagnostics(out: ?*exception.Diagnostics) callconv(.c) void {
            exception.captureDiagnostics(out);
        }

        pub export fn ra8_scb_read_fault_status(out: ?*scb.FaultStatus) callconv(.c) i32 {
            return scb.readFaultStatusCode(out);
        }

        pub export fn ra8_scb_set_vtor(base: usize) callconv(.c) void {
            scb.setVtor(base);
        }

        pub export fn ra8_scb_get_vtor() callconv(.c) usize {
            return scb.getVtor();
        }

        pub export fn ra8_scb_trace_enabled() callconv(.c) bool {
            return scb.traceEnabled();
        }

        pub export fn ra8_scb_trace_enable() callconv(.c) void {
            scb.traceEnable();
        }

        pub export fn ra8_systick_reload_for(cpu_hz: u32, tick_hz: u32, out_reload: ?*u32) callconv(.c) i32 {
            return systick.reloadForCode(cpu_hz, tick_hz, out_reload);
        }

        pub export fn ra8_systick_configure(reload: u32, src: u8, tick_irq: bool) callconv(.c) i32 {
            return systick.configure(reload, src, tick_irq);
        }

        pub export fn ra8_systick_set_reload(reload: u32) callconv(.c) i32 {
            return systick.setReload(reload);
        }

        pub export fn ra8_systick_current_value() callconv(.c) u32 {
            return systick.currentValue();
        }

        pub export fn ra8_dwt_cyccnt_enable() callconv(.c) void {
            systick.dwtCyccntEnable();
        }

        pub export fn ra8_dwt_cyccnt_reset() callconv(.c) void {
            systick.dwtCyccntReset();
        }

        pub export fn ra8_dwt_cyccnt_read() callconv(.c) u32 {
            return systick.dwtCyccntRead();
        }
    };
}
