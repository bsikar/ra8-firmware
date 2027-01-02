//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Cortex-M85 compile smoke test for `ra8_ext_ic` external
//! register maps and off-chip IC driver cores.

const ext_regs = @import("ra8_ext_regs");
const fg = @import("internal_fuelgauge");
const touch = @import("internal_touch");
const epaper = @import("internal_epaper");
const ble = @import("internal_ble");
const sdcard = @import("internal_sdcard");
const ether_phy = @import("internal_ether_phy");
const rmac_phy_drv = @import("internal_rmac_phy_drv");

export fn ra8_ext_ic_freestanding_smoke() u32 {
    const fg_addr: u32 = ext_regs.fuelgauge_max17048.addr_7b;
    const gt_addr: u32 = ext_regs.touch_gt911.addr_low;
    const vcell: u32 = fg.vcellMv(0xA000);
    const bpp: u32 = epaper.geom.bitsPerPixel(epaper.geom.pf_4bpp);
    const sd_addr: u32 = sdcard.cardAddress(sdcard.classify(true, 1024), 4);
    const phy_ok: u32 = @intFromBool(rmac_phy_drv.speedOk(0, 0x0800, 0x0800));
    const ble_ok: u32 = @intFromBool(ble.scanWindowOk(0x0010, 0x0010));
    const touch_ok: u32 = @intFromBool(touch.validAddr(gt_addr));
    const di_words: u32 = epaper.devinfo.word_count;
    const ep_pre: u32 = epaper.preamble_cmd;
    const ephy_ok: u32 = ether_phy.addr_max;
    return fg_addr +% gt_addr +% vcell +% bpp +% sd_addr +% phy_ok +% ble_ok +% touch_ok +% di_words +% ep_pre +% ephy_ok;
}
