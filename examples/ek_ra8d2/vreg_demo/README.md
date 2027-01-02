# vreg_demo

Exercises the `ra8_hal` internal voltage regulator driver (`vreg.zig`) on
EK-RA8D2 without raw MMIO bypasses:

- Validates argument rejection on `ra8_vreg_init`, `ra8_vreg_get_status`,
  `ra8_vreg_set_lv_profile`, and `ra8_vreg_enter_standby`.
- Initializes VREG with safe `lv_profile = 0` (`SYSC.LVOCR`) and verifies status readback.
- Verifies RA8D2 contract for unsupported legacy DCDC registers (`err_not_supported`).
- Verifies event handler attach/dispatch, standby/stop state lifecycle, reset, and deinit.

Expected UART output: `vreg: init=ok status=ok contract=ok PASS`.
