# examples/ek_ra8d2/

Apps that need nothing beyond a stock **EK-RA8D2 v1** (Renesas
968-K7EKA8D2S01001BE): 3 user LEDs and 2 switches, a 7.0-inch 1024x600 parallel
TFT, an OV5640 camera, 64 MB Octo-SPI flash and 64 MB SDRAM, J7 Ethernet, the
J10 J-Link OB on SCI8 VCOM, J11 Full-Speed and J12 High-Speed USB Type-C, and
the MIPI-DSI / Pmod / Arduino headers with no shields fitted.

Apps live in a flat per-app directory layout under `examples/ek_ra8d2/<app>/`,
each with its own `app.zon` build manifest and `verify.zon` EIL/HIL verification
contract (see [`tools/ra8_verify/README.md`](../../tools/ra8_verify/README.md)).
Shared USB VID/PID allocations are documented in [`USB_IDS.md`](USB_IDS.md).

`just apps::build <appname>` from the repo root builds any of them, and
`just apps::example::list` lists all available examples.
