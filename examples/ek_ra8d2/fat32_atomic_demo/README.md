# fat32_atomic_demo

Standalone EK-RA8D2 example exercising `fw_drv_comms` FAT32 `AtomicFileWriter`:
1. Atomic file create with IEEE CRC-32 readback verification.
2. Atomic file overwrite (`replaced_existing == true`) + readback verification.
3. Simulated mid-write power loss leaving a `~TMP*.TMP` orphan cluster chain,
   followed by remount + `cleanupOrphanTemps()` cluster reclamation.
4. Directory cluster-chain extension with >32 directory entries (`F00.TXT`..`F35.TXT`).

Verified under real-ELF EIL (`eil-ek-ra8d2`) and physical HIL (`RA8FW-2665`).
