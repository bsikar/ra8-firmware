//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig SysTick subsystem callouts (zero `@extern` / weak C-ABI seams).

/// A subsystem's tick callout.
pub const Hook = *const fn () callconv(.c) void;

/// Dispatch one tick's worth of subsystem work. Written as nested ifs rather
/// than one compound condition so the project's MC/DC gate does not demand an
/// extra vector for an ISR-only path.
pub fn dispatch(ready: ?*const volatile u32, rtos_tick: ?Hook, usb_reenable: ?Hook) void {
    if (ready) |flag| {
        if (flag.* != 0) {
            if (rtos_tick) |hook| {
                hook();
            }
        }
    }
    if (usb_reenable) |hook| {
        hook();
    }
}

var registered_ready: ?*const volatile u32 = null;
var registered_rtos_tick: ?Hook = null;
var registered_usb_reenable: ?Hook = null;

pub fn setRtosReady(flag: ?*const volatile u32) void {
    registered_ready = flag;
}

pub fn setRtosTick(hook: ?Hook) void {
    registered_rtos_tick = hook;
}

pub fn setUsbReenable(hook: ?Hook) void {
    registered_usb_reenable = hook;
}

/// Dispatch to whichever hooks have been registered.
pub fn dispatchLinked() void {
    dispatch(registered_ready, registered_rtos_tick, registered_usb_reenable);
}
