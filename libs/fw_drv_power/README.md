# `fw_drv_power`

Standalone pure-Zig power, thermal, USB-C PD IC driver, 25-rail power-tree
sequencer, real-time power budget, and diagnostics library for 2S LiPo handheld
systems. Designed with zero external runtime dependencies, zero dynamic
allocation, mock-bus host testability, and Cortex-M85 freestanding compatibility.

## Included Modules

- `bus.zig` -- Minimal vtable traits (`I2cBus`, `GpioPin`, `Clock`) and error sets.
- `mock.zig` -- Deterministic fixed-buffer mocks (`MockI2c`, `MockGpio`, `MockClock`) including TPS25751S 4CC `I2Cr`/`I2Cw` proxy simulation.
- `bq25798.zig` -- TI BQ25798 2S buck-boost charger driver (`0x6B`): 2S LiPo voltage/current safety clamps (`6.0-8.4 V`, `<= 2.0 A` charge, `<= 3.3 A` input), charge enable/HIZ suspend, ADC decode, watchdog/fault handling, JEITA/NTC temperature derating, and IINDPM/VINDPM brownout recovery.
- `max17261.zig` -- Analog Devices MAX17261 ModelGauge m5 fuel gauge driver (`0x36`): SoC %, remaining/full mAh, TTE/TTF, cell/pack voltage, current, temp, 15%/8% low-battery nag hysteresis policy, POR EZ init, and CRC-32 learned-parameter save/restore across deep sleep.
- `tps25751s.zig` -- TI TPS25751S USB-C PD controller driver (`0x20`/`0x21`): 5V/9V/12V/15V/20V contract decode, source/sink role, `desktop_amp_capable` (`>= 20 W` active sink PD contract with zero faults), overcurrent/OVP/wet-port faults, sink PDO negotiation state machine, and 4CC `I2Cr`/`I2Cw` `I2cProxy`.
- `tmp1075.zig` -- TI TMP1075 temperature sensor driver (`0x49`): exact signed 12-bit Celsius decode, programmable alert/hysteresis thresholds, and tiered thermal policy (`.normal`, `.warm_throttle`, `.hot_disable_desktop_amp`, `.critical_shutdown`).
- `ltc2954.zig` -- Analog Devices LTC2954 pushbutton power controller interface: power-key debounce, `INT#`/`KILL#` hold latch, soft-shutdown handshake with timeout fallback, and irreversible critical shutdown latch.
- `power_tree.zig` -- Rev 1.1 full 25-rail power-tree sequencer: boot sequence, parent/child rail guards, camera sub-rail + `IIC1_CAM` isolation, portable (`+/-8.5 V`) vs desktop (`+/-12.0 V`) amp rail ramp with capacitor discharge, and emergency `LTC2954` `KILL#` latch.
- `power_budget.zig` -- Real-time Rev 1.1 subsystem mW estimator, remaining E-Ink reading and audio playback runtime calculator from `MAX17261`, and `3.0 A` `J201` continuous battery discharge cap guard.
- `diagnostics.zig` -- Zero-heap charge curve telemetry recorder (`ChargeCurveRecorder`) and monotonic, storm-safe fault history ring (`FaultHistoryRing`).
- `brownout_thermal_fsm.zig` -- Coordinated `BQ25798` / `TPS25751S` / `TMP1075` brownout load-shedding, PD fallback, wet-port HIZ recovery, and die/enclosure thermal-derating FSM (`BrownoutThermalFsm`).
- `soc_aging_model.zig` -- Zero-heap fixed-point coulomb-counter SoC drift observer, relaxed OCV anchor, EFC & DC-IR battery aging model, and `'SAGM'` CRC-32 NVM snapshot (`SocAgingModel`).
- `sleep_wake.zig` -- Deep-sleep wake-source priority arbitrator with pocket lockout, ultra-low-SoC masking, and storm suppression (`WakeArbitrator`) plus Rev 1.1 25-rail standby leak-budget checker (`auditSleepLeakBudget`).
- `shipping_mode.zig` -- Two-step guarded safe shipping-mode FSM (`ShippingModeFsm`) validating VBUS/SoC/voltage/temp/flush/rail preconditions and programming `BQ25798` `REG11` BATFET ship mode (`SDRV_CTRL = 0b10`) + `LTC2954` `KILL#`.

## Quick Verification

```sh
zig build test
zig build freestanding-check
```
