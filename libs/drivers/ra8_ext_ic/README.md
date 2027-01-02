# ra8_ext_ic

Off-chip board IC drivers and external device register maps built on `ra8_hal`
bus APIs (`i2c`, `spi`, `sdhi`, `ceu`, `gpio`, `icu`) and `fw_if` bus seams:

- `regs`: MAX17048 (`fuelgauge_max17048`) and GT911 (`touch_gt911`) register maps
- `fuelgauge`: MAX17048 fuel gauge driver (`ra8_fuelgauge_*`)
- `touch`: GT911 capacitive touch controller driver (`ra8_touch_*`)
- `epaper`: IT8951 I80-over-SPI e-paper controller driver (`ra8_epaper_*`)
- `camera_ov5640`: OV5640 + CEU open bring-up seam (`fw_camera_ov5640_open`)
- `ble`: External BLE HCI H4 transport shim (`ra8_ble_*`)
- `sdcard`: SD/SDHC/SDXC card protocol state machine over SDHI (`ra8_sdcard_*`)
- `ether_phy`: Clause-22 external Ethernet PHY driver (`ra8_ether_phy_*`)
- `rmac_phy_drv`: Callback-driven RMAC external Ethernet PHY driver (`ra8_rmac_phy_*`)
