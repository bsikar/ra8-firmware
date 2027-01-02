# dmac_elc_chain_demo

Hardware-triggered timer -> ELC -> DMAC transfer chain example for EK-RA8D2.
Links GPT0 counter overflow (`0x0C1`) through the Event Link Controller (ELC)
and ICU `DELSR0` into DMAC0 channel 0 (`DMTMD.DCTG = 01b`) to execute 4
sequential 32-word (128-byte) block transfers (512 bytes total) with zero CPU
data copies and zero software DMAC triggers. Verifies ELC enable status, GPT0
counter progression, byte-for-byte transfer integrity, and FNV-1a CRC over UART.
