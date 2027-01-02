# rtos_fs_wear_level_demo

Formats and mounts a FAT volume on top of `ra8_wear_level` on the on-board ISSI
IS25LX512M NOR flash (U16), writes a file and reads it back, all from one
RTOS worker. Same stack as `rtos_fs_demo`, but this app is the proof of
the wear-levelling integration rather than of the file API.

**The wear-levelling NOR driver owns the xSPI bus bring-up, and the app must not
duplicate it.** The driver routes the pins and initialises the controller
exactly once. An app that also calls the board pin-init or `ra8_xspi_init` has
its second PFS route rejected, and the failure then surfaces far from its cause
as `NorPartition.format` failing with `Error.DriverError`.

The part hangs off xSPI controller **CS1**, not CS0. The earlier
"JTAG-confirmed dead chip" conclusion about this flash was wrong -- it was a
chip-select bug -- which is worth remembering the next time a peripheral
looks physically unresponsive.

It also installs the `ra8_fs_set_lock()` seam over an RTOS mutex. Like
its sibling it runs directly on native `fw_fs` + `ra8_wear_level`.
