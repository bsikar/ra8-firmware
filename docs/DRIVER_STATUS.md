gen_driver_status.py: wrote docs/DRIVER_STATUS.md (5218 bytes)
it by hand. -->

# Driver status

Every driver in `libs/ra8_hal`, and what the tree says about it. Regenerate with:

```sh
python3 scripts/gen/gen_driver_status.py
```

The `artefact-freshness` gate fails when the committed copy drifts from a fresh
run, so this page cannot rot the way its hand-maintained predecessor did -- that
one ended up naming 33 deleted source files and a library that no longer existed.

**It carries only what is derivable.** Status beyond tree-derivable facts -- FSP
parity, whether a driver has run on real silicon, when it was last audited -- is
written down nowhere the generator can read, so it is not guessed at here. That
belongs in the [issue tracker](https://github.com/bsikar/ra8-firmware/issues).

A driver is a source FAMILY: `ra8_ceu.c`, with the
headers `ra8_ceu.h`, `ra8_ceu_api.h` and `ra8_ceu_types.h`, are one row. The
family root is the shortest header name no other is a prefix of, matched at an
underscore boundary so `ra8_etha` stays separate from `ra8_eth`. A source whose
name predates the `ra8_` file convention (`adc.c`, `gpio.c`) is matched by its
prefixed name too; one that matches no header family gets a row of its own.

Where each column comes from:

- **Src** / **Hdr** -- files in the family under `libs/ra8_hal/src` and
  `libs/ra8_hal/inc`. The HUM-derived `*_regs.h` layouts and module-private
  `*_internal.h` headers are not drivers and are excluded.
- **API** -- distinct `<driver>_*` functions those headers declare, comments
  stripped first.
- **Tests** -- files under `tests/` naming at least one of the driver's symbols.
  Matched by content rather than filename, so a driver exercised from a
  differently-named suite is not reported as untested.
- **Apps** -- app directories under `examples/` (and `apps/`, when present)
  naming one of its symbols.

A driver with no sources is a contract declared but not implemented here. One
with no tests and no apps is exactly the gap this page exists to make visible.

81 drivers: 72 named by a host test, 59 named by an app, 8 by neither, 65 declared but not implemented here.

| Driver | Src | Hdr | API | Tests | Apps |
|---|---:|---:|---:|---:|---:|
| `ra8_acmphs` | 0 | 1 | 12 | 3 | 1 |
| `ra8_adc` | 1 | 1 | 20 | 5 | 2 |
| `ra8_agt` | 0 | 1 | 11 | 2 | 3 |
| `ra8_bkup` | 0 | 1 | 23 | 2 | 1 |
| `ra8_ble` | 0 | 1 | 14 | 3 | 3 |
| `ra8_bscan` | 0 | 1 | 6 | 1 | 1 |
| `ra8_cac` | 0 | 1 | 9 | 1 | 1 |
| `ra8_cache` | 0 | 1 | 11 | 3 | 9 |
| `ra8_canfd` | 0 | 1 | 18 | 11 | 4 |
| `ra8_ceu` | 1 | 3 | 27 | 4 | 0 |
| `ra8_cgc` | 2 | 1 | 12 | 20 | 58 |
| `ra8_cnecc` | 0 | 1 | 25 | 4 | 0 |
| `ra8_crc` | 0 | 1 | 8 | 3 | 1 |
| `ra8_dac_b` | 0 | 1 | 12 | 3 | 2 |
| `ra8_dlm` | 1 | 1 | 10 | 1 | 0 |
| `ra8_dma` | 0 | 1 | 7 | 7 | 1 |
| `ra8_dmac` | 0 | 1 | 12 | 5 | 3 |
| `ra8_doc` | 0 | 1 | 5 | 3 | 1 |
| `ra8_dotf` | 0 | 1 | 22 | 3 | 1 |
| `ra8_drw` | 4 | 3 | 40 | 5 | 5 |
| `ra8_dtc` | 0 | 1 | 13 | 1 | 3 |
| `ra8_dual_core` | 0 | 2 | 1 | 1 | 0 |
| `ra8_elc` | 0 | 1 | 6 | 2 | 4 |
| `ra8_epaper` | 1 | 1 | 16 | 5 | 1 |
| `ra8_eth` | 1 | 5 | 73 | 10 | 5 |
| `ra8_etha` | 0 | 4 | 35 | 8 | 2 |
| `ra8_ether_phy` | 0 | 1 | 6 | 2 | 0 |
| `ra8_ethosu_kernel` | 0 | 1 | 1 | 0 | 1 |
| `ra8_ethosu_shim` | 0 | 1 | 0 | 0 | 0 |
| `ra8_flash` | 1 | 4 | 43 | 6 | 5 |
| `ra8_fpu_probe` | 0 | 1 | 0 | 0 | 0 |
| `ra8_fuelgauge` | 0 | 1 | 3 | 1 | 2 |
| `ra8_glcdc` | 1 | 1 | 21 | 3 | 2 |
| `ra8_gpt` | 0 | 2 | 30 | 13 | 10 |
| `ra8_hw_err` | 0 | 1 | 0 | 0 | 0 |
| `ra8_hw_intrinsics` | 0 | 1 | 0 | 0 | 0 |
| `ra8_i2c` | 0 | 2 | 16 | 9 | 4 |
| `ra8_i3c` | 0 | 3 | 50 | 15 | 7 |
| `ra8_icu` | 0 | 1 | 7 | 7 | 3 |
| `ra8_ipc` | 0 | 4 | 43 | 7 | 3 |
| `ra8_isr` | 0 | 1 | 9 | 14 | 192 |
| `ra8_iwdt` | 0 | 1 | 7 | 3 | 2 |
| `ra8_layer3_switch` | 0 | 1 | 5 | 1 | 1 |
| `ra8_lpm` | 0 | 3 | 32 | 11 | 11 |
| `ra8_lvd` | 0 | 3 | 27 | 2 | 1 |
| `ra8_mipi_csi` | 0 | 4 | 46 | 2 | 0 |
| `ra8_mipi_dsi` | 0 | 3 | 40 | 5 | 0 |
| `ra8_mipi_phy` | 2 | 4 | 40 | 4 | 0 |
| `ra8_mpc` | 0 | 1 | 7 | 1 | 2 |
| `ra8_mstp` | 0 | 1 | 5 | 162 | 7 |
| `ra8_npu` | 2 | 5 | 26 | 3 | 4 |
| `ra8_ofs` | 0 | 1 | 0 | 0 | 0 |
| `ra8_pcntr` | 0 | 1 | 2 | 1 | 2 |
| `ra8_pdg` | 0 | 1 | 23 | 2 | 1 |
| `ra8_pdm` | 0 | 1 | 9 | 2 | 0 |
| `ra8_poeg` | 0 | 1 | 9 | 2 | 1 |
| `ra8_port_utils` | 0 | 1 | 0 | 0 | 0 |
| `ra8_pwr` | 0 | 1 | 9 | 1 | 0 |
| `ra8_register_protection` | 0 | 1 | 0 | 0 | 0 |
| `ra8_reset` | 0 | 1 | 9 | 3 | 4 |
| `ra8_rmac` | 1 | 2 | 36 | 9 | 0 |
| `ra8_rsip` | 6 | 8 | 71 | 12 | 5 |
| `ra8_rtc` | 0 | 1 | 13 | 2 | 6 |
| `ra8_sau` | 0 | 1 | 8 | 3 | 2 |
| `ra8_sci` | 0 | 3 | 42 | 15 | 28 |
| `ra8_sdcard` | 0 | 1 | 6 | 3 | 5 |
| `ra8_sdhi` | 1 | 1 | 16 | 5 | 0 |
| `ra8_sdramc` | 0 | 1 | 8 | 3 | 19 |
| `ra8_smbus` | 0 | 1 | 11 | 2 | 1 |
| `ra8_spi` | 0 | 2 | 20 | 10 | 2 |
| `ra8_sram` | 0 | 1 | 20 | 5 | 2 |
| `ra8_ssie` | 0 | 1 | 24 | 5 | 1 |
| `ra8_target_model` | 0 | 1 | 0 | 0 | 0 |
| `ra8_touch` | 0 | 1 | 7 | 6 | 9 |
| `ra8_tsn` | 0 | 1 | 9 | 2 | 1 |
| `ra8_ulpt` | 0 | 1 | 10 | 5 | 1 |
| `ra8_usb` | 12 | 16 | 149 | 47 | 32 |
| `ra8_vin` | 1 | 3 | 37 | 3 | 0 |
| `ra8_vreg` | 0 | 1 | 17 | 1 | 0 |
| `ra8_wdt` | 0 | 1 | 22 | 9 | 6 |
| `ra8_xspi` | 0 | 1 | 22 | 11 | 5 |
