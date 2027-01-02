# sdhi_fat32_demo

End-to-end native 4-bit SDHI (`ra8_sdcard`, SDHI1) + FAT32 (`fw_fs`) demo for
EK-RA8D2. Brings up the microSD card over 4-bit SDHI, probes or formats a FAT32
volume directly over the SDHI block adapter, creates `/DATA`, writes a 1536-byte
(3-sector) payload with IEEE 802.3 CRC-32, reads it back, verifies byte-for-byte
integrity and `stat` size, unlinks the test file, and cleanly unmounts.
