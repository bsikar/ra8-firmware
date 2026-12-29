# ra8_c6proto

First-party freestanding ESP-Hosted MCU SPI transport framing and fixed-schema
Protobuf3 RPC codec (`RA8FW-1613`). See [`libs/README.md`](../../README.md) for
build/test conventions and [`libs/net/fw_c6link/README.md`](../fw_c6link/README.md)
for the upper link boundary.

## Properties

- **Zero heap:** All framing, TLV envelopes, fragment reassembly, and protobuf
  encoding/decoding operate on caller-owned buffers and fixed stack structs.
- **ESP-Hosted SPI framing:** 12-byte packed `esp_payload_header`, wrapping
  16-bit checksum (including `RA8FW-276` `ESP_PRIV_EVENT_INIT` boot-frame
  tolerance), `MORE_FRAGMENT` reassembly, and serial TLV envelopes.
- **Fixed-schema Protobuf3:** Varint, ZigZag, fixed32/64, length-delimited
  fields, bounded unknown-field skipping, and two-pass zero-alloc submessage
  sizing for `esp_hosted_rpc.proto` (`Req_*`, `Resp_*`, `Event_*`).
