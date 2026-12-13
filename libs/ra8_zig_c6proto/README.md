# `ra8_zig_c6proto`

First-party freestanding Zig 0.17.0 implementation of the ESP-Hosted MCU SPI
transport framing and fixed-schema RPC protobuf3 codec (RA8FW-1613), designed
to retire the third-party `esp-hosted` host C stack and `protobuf-c`.

## Properties

- **Freestanding & zero heap allocation:** All framing, TLV envelope,
  fragmentation reassembly, protobuf wire encoding/decoding, and fixed-schema
  RPC tables operate strictly on caller-owned buffers and fixed-capacity stack
  structures.
- **Wire-exact ESP-Hosted SPI framing:** Implements the 12-byte packed
  `esp_payload_header`, wrapping 16-bit checksum verification, RA8FW-276
  `ESP_PRIV_EVENT_INIT` boot-frame checksum tolerance, `MORE_FRAGMENT`
  reassembly, serial TLV envelopes (`RPCRsp` / `RPCEvt`), and host capability
  announcement TLVs.
- **Fixed-schema Protobuf3 codec:** Full varint, ZigZag, fixed32/64,
  length-delimited bytes/strings/submessages, bounded-depth unknown-field
  skipping, and exact two-pass zero-alloc submessage sizing covering
  `ctrl_cmd` (`Req_*`), `ctrl_resp` (`Resp_*`), and `ctrl_event` (`Event_*`)
  messages from `esp_hosted_rpc.proto`.

## Verification

```sh
zig build test
zig build check-freestanding
```
