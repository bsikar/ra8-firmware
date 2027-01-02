# crc_doc_fpb_ra4t1

Exercises RA4T1 hardware CRC (`0x4010_8000`) against standard `"123456789"` Known-Answer
Test vectors (IEEE 802.3 CRC-32 `0xCBF43926`, Castagnoli CRC-32C `0xE3069283`, and
CRC-16-CCITT `0x29B1`) and the 16-bit Data Operation Circuit (`DOC` @ `0x4010_9000`) in
compare-mismatch (with `DOC_INT` IRQ `0x1DB`), addition-overflow, and subtraction-borrow modes.

## Verification
- Mode: `jlink_memprobe` (`g_crc_doc_pass`, `min_advance = 3`, `failure_symbol = g_crc_doc_fail`).
