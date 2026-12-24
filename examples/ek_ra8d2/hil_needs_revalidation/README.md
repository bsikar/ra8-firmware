# examples/ek_ra8d2/hil_needs_revalidation/

Apps that were in [`../hw_validated/hil/`](../hw_validated/hil/) and failed a
recorded full bench run. They sit here to preserve that negative evidence until
a later physical EK-RA8D2 run supersedes it. Each app's own README carries its
suspected blocker.

Neither this directory nor `hw_validated/hil/` is a live dashboard. Tier
placement records the outcome that caused the last move; only a dated run of
the current commit on silicon can support a current `hw_validated` claim.

**A blocker written down is a hypothesis, not a verdict.** One app here was
labelled "needs an Ethernet peer"; it got one, and failed anyway -- on a
firmware regression that had been sitting on `dev` for a month behind that
wrong label. Expect clearing a blocker to sometimes reveal a defect
rather than a pass.

They build like any other app and the target name does not change with the
tier. Re-validating one is a `git mv` back into `hw_validated/hil/`; its
`hil.conf` travels with it.

## Current Revalidation Queue (18 apps, 18/18 with `hil.conf`)

- **EIL-verified clean & ready for physical EK-RA8D2 bench revalidation (16):**
  `cpu1_pingpong_ipc` (unblocked by `RA8FW-1903` ABI fixes), `ereader_shelf`
  (unblocked by `RA8FW-1903`; Zig 0.17.0 `fb=6077495E` golden updated, integer
  `cbz`/`cbr`/`rtl` unchanged), `gpt_irq_demo`, `lpm_deep_standby_1_demo`,
  `lpm_deep_standby_2_demo`, `lpm_deep_standby_3_demo`,
  `lpm_software_standby_demo`, `lpm_ulpt_standby`, `lpm_wake_matrix_demo`,
  `mpu_partition_simple`, `pagecache` (microSD), `reset_cause_demo`,
  `rtos_fpu_context` (`hil.conf` added), `rtos_stkof` (`hil.conf` added),
  `touch_cal`, and `touch_demo`.
- **USBHS<->USBFS self-loop apps queued for bench + pinned-emulator revalidation (2):**
  `tz_nsc_cgc_usb` (`HIL_EMU_ARGS="--usbhs-loop"` added to `hil.conf`) and
  `usb_selftest_wlun` (requires J7<->J11 USB self-loop cable on `star`).

## The recurring blockers

- **The C6 sits on the Octo-SPI pins.** The companion radio is wired onto the
  PMOD1 pins that *are* the Octo-SPI flash bus, so in that bench configuration
  storage-backed apps cannot reach their storage. A carrier PCB gives
  the C6 dedicated pins; until then, unwire it and re-run.
- **Consumables and cabling.** An unseated microSD fails a whole family of
  reader apps at once and reads as a code defect until someone looks at the
  board.
- **The probe cannot see the outcome.** Sleep and standby states the debugger
  cannot reach while the core is halted, and edges that need a scope or a
  current probe rather than a console line.
- **A real regression.** Triage against the last green run before assuming it
  is one of the above.

## The coverage this tier gives up

For every app here, the recorded run that caused its move passed in
`ra8_emulator` and failed on the bench. Under the EIL == HIL rule, that
historical divergence is worth keeping visible; it is not a current-pass claim.

But the EIL run set and the parity gate discover apps only under
`hw_validated/hil/`, so moving an app here **drops it from the enforcing EIL
run set** -- no more per-`hil.conf` assertion in the emulator. The io-fabric
demos are still booted by the emulator gates that resolve apps by name and are
tier-agnostic, so their boot coverage survives; the assertion does not.
