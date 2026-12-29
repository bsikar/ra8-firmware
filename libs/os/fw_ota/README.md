# fw_ota -- `fw_ota` vs `ra8_dfu`

Both update firmware; they operate at different stages and never layer on top
of each other (see [`libs/README.md`](../../README.md)):

| | `fw_ota` | `ra8_dfu` |
|---|---|---|
| Runs when | Inside the running application | At reset, before any application |
| A/B mechanism | Hardware code-MRAM boot-bank swap (XIP) | Software slot selection copied to SRAM (`k_ra8_dfu_run_base`) |
| Transport | Injected network interface (`fw_ota_download_to_inactive_bank()`) | USB-DFU (`dfu-util`) |
| World | NS (latches bank via `ra8_nsc_ota_commit` / `fw_secure_app`) | S |

Use `fw_ota` for in-field network updates and `ra8_dfu` for USB flashing or
recovery when the application image is unbootable.
