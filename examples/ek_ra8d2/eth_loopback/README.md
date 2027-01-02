# eth_loopback

Brings up EK-RA8D2 ESWM/COMA, opens GWCA descriptor rings and RMAC port 0 via
`ra8_hal`, enables RMAC internal MAC loopback (`MLBC.LBME`), and transmits a
burst of real Ethernet II frames with IEEE 802.3 CRC-32 checks through the
GWCA TX -> RMAC loopback -> MFWD -> GWCA RX DMA rings. Each received frame is
checked for exact length, byte-for-byte payload equality, and CRC-32 integrity
before reporting pass on the console.
