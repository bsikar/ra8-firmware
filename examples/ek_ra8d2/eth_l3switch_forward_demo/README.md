# eth_l3switch_forward_demo

Exercises the RA8D2 ESWM Message Forwarding engine (`ra8_eth_mfwd`) together
with GWCA DMA rings and RMAC internal MAC loopback (`MLBC.LBME`) to transmit
and verify real Ethernet II + IPv4 frames end-to-end. MFWD per-port forwarding
masks (`FWPBFC0..2`) and port-to-GWCA queue routing (`FWPBFCSDC0`) are
programmed via `ra8_hal`, an IPv4 frame with valid IPv4 header checksum and
IEEE 802.3 CRC-32 is transmitted over GWCA TX, looped through RMAC + MFWD back
into GWCA RX queue 0, and verified byte-for-byte.
