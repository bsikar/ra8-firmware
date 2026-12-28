//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pin-to-ICU IRQ routing lookup for the esp-hosted EK-RA8D2 Pmod1 harness.

const abi = @import("esp_hosted_types");

pub export fn ra8_esp_hosted_pin_irq_num(pin: abi.PortPin) callconv(.c) u8 {
    return abi.pinIrqNum(pin);
}
