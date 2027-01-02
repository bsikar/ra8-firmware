# c6_fw_version

Proves the esp-hosted *protocol*, where `c6_spi_probe` and `c6_hosted_init` stop
at "bytes moved and their shape is sane". It sends a request the co-processor
must parse, decodes the response with the native Zig `ra8_c6proto` wire codec, and then
checks what is in it: the UID echoed back (which is what makes it a round trip
rather than a coincidence), the result code, the firmware version and the chip
id.

The request is not hand-encoded. Hand-encoding would only prove that this app
and the co-processor agree; the generated codec agreeing with the co-processor
is a far stronger statement.

## The version lock

The version expectation is not a number written down here -- it is the
`ra8_c6proto` host protocol's pinned version. Host and co-processor match
one pinned upstream commit and must agree exactly, so reflashing the C6 without
bumping the vendor pin, or bumping the pin without reflashing, turns this app
red on purpose instead of surfacing later as unexplained RPC timeouts.

The co-processor's IDF target string is printed but never asserted, through a
formatter that truncates and strips non-printable bytes: it is a string the far
side chose, and a protocol field that can reprogram a terminal is not evidence.

## The ESP_PRIV_IF INIT event carries a narrow tolerance

The C6's bootup INIT frame -- the one carrying its capabilities, chip id and
firmware version as TLVs -- is checksummed with `if_num` taken as zero and then
transmitted with a non-zero `if_num`. The shortfall is exactly `if_num << 4`.
Every other frame it sends carries `if_num = 0` and verifies, so this is not a
receive-path fault on the RA8 side.

This app counts `ifnum_defect` and accepts the frame only when every narrow
condition holds (`ESP_PRIV_IF`, `if_num != 0`, `calc - stated == (if_num << 4)`,
`ESP_PRIV_EVENT_INIT`, and bounded `event_len`), while still rejecting every
other checksum mismatch. When the bootup INIT frame was still pending on the
C6 (i.e. after a C6 power cycle), `c6_fwver_priv_consume()` decodes its
`ESP_PRIV_FIRMWARE_VERSION` TLV as an independent cross-check against the RPC
version query. The boot announcement also arrives on RPC `Event_ESPInit`, and
nothing in readiness depends on the one-shot INIT frame.

## Native Zig wire codec (`libs/net/ra8_c6proto/`)

The ESP-Hosted payload framing, TLV envelope, checksum, and protobuf wire codec
are implemented natively in Zig under `libs/net/ra8_c6proto/` with zero heap
allocation (fixed buffers and `fw_rtos` pools only; no vendored C host driver
or protobuf-c runtime).

The RA8-side host protocol codec is implemented in Zig under `libs/net/ra8_c6proto/`;
see [`docs/third_party/esp-hosted.md`](../../../docs/third_party/esp-hosted.md) for the
ESP32-C6 co-processor firmware pin.
