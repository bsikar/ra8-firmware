# i2c_loopback_fpb_ra4t1

Exercises RA4T1 `I3C0` (`0x4011_F000`) in legacy I2C-compatible mode (`PRTS.PRTMD = 1`):
initializes Pmod 1 I2C pins (`P100`/`P101`), performs software reset (`RSTCTL`), checks
`BCST.BFREF` bus-free state, issues a controller START + unpopulated 7-bit address probe
(`0x50`) + NACK detection (`BST.NACKDF`) + STOP (`CNDCTL.SPCND`), and verifies clean
return to bus-free idle without bus hang.

## Verification
- Mode: `jlink_memprobe` (`g_i2c_loopback_pass`, `min_advance = 3`, `failure_symbol = g_i2c_loopback_fail`).
