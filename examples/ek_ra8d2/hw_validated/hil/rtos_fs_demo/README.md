# rtos_fs_demo

FAT file operations under `fw_rtos` against the on-board Octo-SPI NOR flash, via
`ra8_wear_level` wear-levelling. No SD card is involved.

It was an SD-card demo once, but the board's microSD hangs off Pmod2 / SCI0
Simple-SPI and needs a module plugged in, whereas the OSPI flash is soldered
down and always present -- so this runs unattended on the bench with no card
and no jumpers. The worker thread lays down a wear-levelled partition, formats and
mounts a FAT volume on top of it, then creates two files, lists the root, reads
one back and **verifies the bytes match**, deletes the other and confirms it is
gone.

The read-back compare is what makes it a test rather than a smoke check: a
backend that writes into a void and returns success passes everything up to
that point.

This is the file-operations counterpart to `rtos_fs_wear_level_demo`, which
proves the wear-levelling integration itself. It also exercises the `ra8_fs_set_lock()`
seam bound to an RTOS mutex. Both demos ran on the vendored FileX
until `fw_fs` retired it -- `fw_fs` covers the whole surface they used.
