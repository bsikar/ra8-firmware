# usb_cdc_echo

Bare-metal USB CDC ACM echo on the board's on-board USB-FS receptacle (J11),
built directly on the first-party `ra8_usb_cdc` class layer and `ra8_usb`
controller driver (HUM Ch 36 "USBFS") -- no `fw_rtos` and no `ra8_usb_core` class layer.

Because the native `ra8_usb` / `ra8_usb_cdc` layers do not embed a chapter-9
responder, `src/main.zig` runs a small polled chapter-9 loop (pure SETUP router,
CDC-ACM descriptor tables, and 7-byte line-coding codec in
`src/`, host-tested) answering standard
`GET_DESCRIPTOR` / `SET_ADDRESS` / `SET_CONFIGURATION` requests and forwarding
CDC class requests to `ra8_usb_cdc_handle_setup`. Once configured, bulk-OUT
packets on PIPE2 are drained with `ra8_usb_cdc_recv` and echoed back on PIPE1
with `ra8_usb_cdc_send`, toggling LED1 per byte echoed.

For the `fw_rtos` + `ra8_usb_core` CDC ACM counterpart, see
`rtos_usb_cdc_demo`.

It is manual because the bulk-echo verdict is at the other end of the cable:
a PC has to open the enumerated serial port, type into it, and see the bytes
come back. J10 carries the J-Link OB, J11 is the device under test.
