# elc_event_demo

Demonstrates hardware peripheral-to-peripheral event chaining on EK-RA8D2 using
the Event Link Controller (ELC), GPT0, and DMAC0. Links GPT0 overflow
(`0x0C1`) through ELC/ICU `DELSR0` into DMAC0 channel 0 (`DMTMD.DCTG = 01b`)
so each GPT0 overflow triggers a hardware block transfer from `src_buf` to
`dst_buf` with zero CPU intervention and zero software DMA triggers. Verifies
byte-for-byte integrity and ELC enable status on every cycle.
