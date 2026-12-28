//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the MIPI CSI receive-status and module-info accessors declared
//! in ra8_mipi_csi_api (RA8FW-636), replacing that part of ra8_mipi_csi.

const common = @import("hal_common.zig");
const info = @import("internal/mipi_csi_info.zig");

const tag = "MIPI_CSI";
const base_addr: usize = 0x40347000;

const Csi = common.BaseOps(tag, base_addr);

const csi = Csi{};

export fn ra8_mipi_csi_get_status(out_mask: ?*u32) u16 {
    return info.readReg(csi, info.off_rxst, out_mask);
}

/// Only RXSC.RACTDETC (bit 17) is W1C; hardware drops the other bits.
export fn ra8_mipi_csi_clear_status(mask: u32) u16 {
    csi.write32(info.off_rxsc, mask);
    return common.ok;
}

export fn ra8_mipi_csi_set_rx_irq_enable(mask: u32) u16 {
    csi.write32(info.off_rxie, mask);
    return common.ok;
}

export fn ra8_mipi_csi_get_module_irq_status(out_mask: ?*u32) u16 {
    return info.readReg(csi, info.off_mist, out_mask);
}

export fn ra8_mipi_csi_get_module_info(out: ?*info.ModuleInfo) u16 {
    return info.getModuleInfo(csi, out);
}
