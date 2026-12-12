# ra8_io_mram_demo

Drives the `ra8_io` fabric over a fenced 16 KiB scratch window at the top of
the RA8D2's 1 MiB on-chip Code MRAM (`0x020F_C000..0x020F_FFFF`, HUM Ch 59.1
p 3543), programmed through `ra8_flash_write_block` over the Secure `MRCPC1`
gate (HUM Ch 59.4.2 Figure 59.4 p 3548). Same block-device vtable as the other
`ra8_io` demos; only the backend differs (`ra8_io_blockdev_mram` instead of
RAM/SD/OSPI).

It runs two distinct erase -> verify-`0xFF` -> program -> read-back cycles on
logical block 0 -- proving true rewritable non-volatile Code-MRAM operation --
and reports through a `ra8_io` UART stream sink with `ra8_log` routed into the
same stream, so any failing step is visible.

## Safety fences

- **Rewritable Code MRAM, never Extra-MRAM OTP:** Extra MRAM
  (`0x02E0_7600..0x02E1_79F0`) is write-once option-setting / OTP memory with
  no erase operation. `ra8_io_blockdev_mram` rejects all Extra-MRAM and lower
  Code-MRAM addresses and accepts only windows in the upper 512 KiB of Code
  MRAM (`0x0208_0000..0x020F_FFFF`).
- **Image-end guard + HAL window:** Compile-time `static_assert` checks pin the
  16 KiB scratch window to `0x020F_C000..0x020F_FFFF`, a runtime guard verifies
  `g_ra8_ls_etext` and the `.data` load image end strictly below `0x020F_C000`,
  and `ra8_flash_set_window` enforces the same fence inside `ra8_hal`.
- **SRAM-resident programming:** `CMakeLists.txt` links `ra8_flash.c` into
  `.sram_text`, and `ra8_io_blockdev_mram` stages each 32-byte chunk on the
  SRAM stack with interrupts masked while `ra8_flash_write_block` commits.

## Why raw block, not FAT

The window is **erase-before-write**: every write to a 512-byte sector must be
preceded by a full block erase, which clears it to `0xFF`. FAT requires free
overwrite of individual sectors, so bridging this medium to FAT needs a Flash
Translation Layer -- see `ra8_ftl_demo`. So this demo drives the block-device
layer directly and skips FAT/VFS entirely; the FAT layer is already proven over
the RAM, SD, OSPI and SDRAM backends, where free overwrite is available.

## Validation status

Pending live bench validation on EK-RA8D2 hardware before promotion to
`hw_validated/hil`.
