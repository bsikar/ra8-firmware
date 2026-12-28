//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `icu` (kept external symbols only; pure-Zig implementation in `direct/icu.zig`).

const impl = @import("direct/icu.zig");
const icu = @import("internal/icu.zig");

export fn ra8_icu_init() u16 {
    return impl.ra8_icu_init();
}

export fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const icu.Cfg) u16 {
    return impl.ra8_icu_configure_irq_pin(irq_num, cfg);
}

export fn ra8_icu_read_irqcr(irq_num: u8, out_val: ?*u8) u16 {
    return impl.ra8_icu_read_irqcr(irq_num, out_val);
}
