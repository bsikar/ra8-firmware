//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `rtc_calendar` forwarding to `direct/rtc_calendar.zig`.

const impl = @import("direct/rtc_calendar.zig");
const c = @import("internal/rtc_calendar.zig");

export fn ra8_rtc_set(dt: ?*const c.Datetime) u16 {
    return impl.ra8_rtc_set(dt);
}

export fn ra8_rtc_get(out: ?*c.Datetime) u16 {
    return impl.ra8_rtc_get(out);
}

export fn ra8_rtc_set_alarm(alarm: ?*const c.Datetime) u16 {
    return impl.ra8_rtc_set_alarm(alarm);
}
