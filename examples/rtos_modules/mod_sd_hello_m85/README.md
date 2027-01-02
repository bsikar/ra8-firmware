# mod_sd_hello_m85

The SD hello-world module proof of concept. CPU0:

1. brings up the micro-SD card on SDHI1, mounts its FAT volume with fw_fs
   and reads `mod_hello_m33.fwapp` (`src/card.zig`);
2. admits it through `ra8_appimg_verify` with a software Ed25519 backend and
   the pinned test public key from `libs/os/fw_app/tools/test_key.zig`'s seed
   (`src/verify.zig`), checks the gate refuses an unsigned (all-zero
   signature) copy, then flips the file's last payload byte in
   RAM, checks the gate refuses that tampered copy, and restores it;
3. reads and admits `mod_fault_m33.fwapp` from the same card the same way;
4. memory-loads the hello module through the `fw_rtos` Module Manager, starts
   it unprivileged, waits for its start thread to run ten times, then stops
   and unloads it (`src/module.zig`), and does all of that a second time from
   the same image. After each unload the manager's module-memory
   byte pool must be back to the free bytes it had before the load, or the run
   fails `leak`;
5. memory-loads the fault module with a memory-fault callback registered.
   Its start thread stores outside its MPU regions, the port's MemManage
   handler kills it and calls the callback, and the manager ticks ten more
   times;
6. reports the kill from the fault info the port saved (the address the
   module stored to, its PC, CFSR), stops and unloads the killed module with
   the pool coming back whole, and loads and runs the hello module once more:
   the firmware goes on to the next app. This is the isolation
   demo: the fault module's store goes to 0x2210_0040, resident-image SRAM it
   was never given.

The app sets `rtos_mod_manager` in the build table: it links
`fw_rtos` in M85 module-manager mode without packing a built-in module, so the only copy that can run is
the one read off the card.

The card needs `mod_hello_m33.fwapp` and `mod_fault_m33.fwapp` in its
root. `zig build mod-hello-m33` installs both under `zig-out/arm/`.

Console, on a pass:

```
mod_sd_hello_m85: unsigned image refused PASS
mod_sd_hello_m85: tampered image refused PASS
mod_sd_hello_m85: run 1 exited, unload returned N bytes, module pool F of F free
mod_sd_hello_m85: run 2 exited, unload returned N bytes, module pool F of F free
mod_sd_hello_m85: unloaded and reloaded the same image PASS
mod_sd_hello_m85: signed module loaded, ran, exited PASS
mod_sd_hello_m85: fault module stored to 0x22100040 from pc 0x........, MPU killed it (CFSR 0x00000082)
mod_sd_hello_m85: next app loaded and ran after the kill PASS
mod_sd_hello_m85: faulting module killed, firmware ran on PASS
```

N is what the loaded module held in the pool and F the pool's free bytes;
each unload must return all of N. Otherwise `mod_sd_hello_m85: FAIL <step>`
naming pins, card, mount, open, size, read, header, signature, unsigned, tamper,
fault_signature, manager, notify, pool, load, start, run, stop, unload, leak
or fault.

In the emulator: `--sd-dir DIR` with both files in DIR. An empty DIR prints
`FAIL open`.
