# eth_tsn_tas_demo

Programs the RA8D2 Ethernet Agent (ETHA) time-sensitive-networking shapers that
no other example referenced (a recon gap): the time-aware shaper (TAS,
802.1Qbv scheduled traffic) and the credit-based shaper (CBS, 802.1Qav).

## `ra8_tsn` is the temperature sensor, not TSN networking

The recon named `ra8_tsn` as the time-sensitive-networking driver, but
`libs/ra8_hal/src/tsn_abi.zig` is the on-die **temperature sensor** (demonstrated by
`adc_diag_tsn_demo`). The real TSN networking surface on this part is the ETHA
shaper block, which is what this example drives.

A TAS entry on this part carries a **single gate-state bit** for the queue whose
TAS RAM block holds it (HUM Table 32.6 p 1691) -- not an interleaved per-class
gate vector. The app programs a short gate list on the PTP/control descriptor
queue, one window open and one shut, then reads every entry back out of TAS RAM
and compares.

TAS times its gate-control list against the gPTP counter and ETHA0 drops APB
writes while its COMA agent clock is stopped (`COMA.RCEC.RCE` /
`COMA.RCEC.ACE0`, HUM Ch 31.3.1.3 p 1593). The app therefore releases
`k_ra8_mstp_eswm`, runs `ra8_eth_coma_bringup()`, starts gPTP timer unit 0,
and initializes ETHA port 0. Each cycle then walks ETHA port 0 cleanly through
`DISABLE -> RESET -> DISABLE -> CONFIG` (HUM Ch 32.4.1.1 / Ch 32.4.2.5),
programs and reads back the TAS gate list and CBS parameters, transitions from
`CONFIG` to `OPERATION` (confirming `EAMS.OPS`), and verifies that the
operational cycle-time monitor `EATASCTM` latched the 250000 ns cycle time.

## What the verdict proves, and what it does not

It requires four hardware assertions:

1. **gPTP time base.** The 78-bit gPTP counter is sampled either side of a
   SysTick-timed window and must have advanced by that interval to within
   10 %. If the time base is not running, the app fails.
2. **TAS RAM read-back.** Every TAS entry programmed is read back through
   `EATASGR` / `EATASGRR` and must match the gate state and gate time that were
   written.
3. **CBS operational mirror.** `ra8_etha_get_cbs_state` must report the
   configured class-2 enable, increment, and upper-limit values copied into
   `EACOEM` / `EACOIVM2` / `EACOULM2`.
4. **Operational TAS cycle monitor.** After entering `OPERATION` mode,
   `EATASCTM` (`ra8_etha_get_status`) must report the active 250000 ns cycle
   time.

No frame is transmitted onto the wire, so **shaped egress timing is not
measured** by this standalone demo (that requires a multi-node bench rig).

The shaper values (window duration, cycle time, CBS increment and upper limit)
are illustrative round numbers; the point is exercising the programming and
operational-activation path, not a specific traffic profile. HUM references:
Ch 31 "Ethernet Common Agent (COMA)" (`RRC`, `RCEC`, `CABPIRM`) and Ch 32
"Ethernet Agent (ETHA)" (`EAMC`/`EAMS`, `EATASC`/`EATASGL`/`EATASGR`/`EATASCTM`,
`EACAEC`/`EACC`/`EACAIVC`/`EACAULC`). The example adds no raw MMIO of its own.

## Status

Awaiting confirmation on physical EK-RA8D2 silicon before promotion out of
not yet bench-validated.
