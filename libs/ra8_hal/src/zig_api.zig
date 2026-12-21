//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig public/test surface for `ra8_hal`. Links against the `ra8_hal`
//! archive and reuses the ABI-verified `extern struct` layouts in `internal/`.

pub const bkup = @import("zig_api/bkup.zig");
pub const ble = @import("zig_api/ble.zig");
pub const bscan = @import("zig_api/bscan.zig");
pub const cac = @import("zig_api/cac.zig");
pub const cnecc = @import("zig_api/cnecc.zig");
pub const dotf = @import("zig_api/dotf.zig");
pub const drw = @import("zig_api/drw.zig");
pub const dtc = @import("zig_api/dtc.zig");
pub const epaper = @import("zig_api/epaper.zig");
pub const eth = @import("zig_api/eth.zig");
pub const eth_gwca = @import("zig_api/eth_gwca.zig");
pub const etha = @import("zig_api/etha.zig");
pub const flash = @import("zig_api/flash.zig");
pub const lvd = @import("zig_api/lvd.zig");
pub const sys = @import("zig_api/sys.zig");
pub const usb = @import("zig_api/usb.zig");
pub const i3c = @import("zig_api/i3c.zig");
pub const ipc = @import("zig_api/ipc.zig");
pub const lpm = @import("zig_api/lpm.zig");
pub const mipi = @import("zig_api/mipi.zig");
pub const rsip = @import("zig_api/rsip.zig");

test {
    _ = i3c;
    _ = ipc;
    _ = lpm;
    _ = mipi;
    _ = rsip;
    _ = usb;
}
