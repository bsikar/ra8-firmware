//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_mipi_csi_init / deinit / reset / start_receive /
//! stop_receive, RA8FW-641. With this the last of
//! ra8_mipi_csi is in Zig and the C file is gone.

const common = @import("../hal_common.zig");
const lc = @import("../internal/mipi_csi_lifecycle.zig");

const tag = "MIPI_CSI";
const base_addr: usize = 0x40347000;
/// `Ra8Mstp` k_ra8_mstp_mipi_csi: (k_ra8_mstp_reg_c << 8) | 17.
const mstp_mipi_csi: u16 = (2 << 8) | 17;

const ra8_mipi_csi_detach_all_handlers = @import("mipi_csi_irq.zig").ra8_mipi_csi_detach_all_handlers;

const Csi = struct {
    pub const read32 = common.FixedMmio(base_addr).read32;
    pub const write32 = common.FixedMmio(base_addr).write32;
    /// RA8_CHECK_NULL_PTR's single log line.
    pub const err = common.Log(tag).err;
    /// Same two log lines RA8_RETURN_ON_ERROR emits.
    pub fn errVal(_: Csi, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
    pub const info = common.Log(tag).info;
    pub const infoVal = common.Log(tag).infoVal;
    pub fn mstpEnable(_: Csi) u16 {
        return common.ra8_mstp_enable(mstp_mipi_csi);
    }
    pub fn mstpDisable(_: Csi) u16 {
        return common.ra8_mstp_disable(mstp_mipi_csi);
    }
    pub fn detachAll(_: Csi) void {
        ra8_mipi_csi_detach_all_handlers();
    }
};

const csi = Csi{};

pub fn ra8_mipi_csi_init(cfg: ?*const lc.Config) u16 {
    return lc.init(csi, cfg);
}

pub fn ra8_mipi_csi_deinit() u16 {
    return lc.deinit(csi);
}

pub fn ra8_mipi_csi_reset() u16 {
    return lc.reset(csi);
}

pub fn ra8_mipi_csi_start_receive() u16 {
    return lc.startReceive(csi);
}

pub fn ra8_mipi_csi_stop_receive() u16 {
    return lc.stopReceive(csi);
}
