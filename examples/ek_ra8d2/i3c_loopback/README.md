# i3c_loopback

Native I3C controller bring-up and protocol self-test on EK-RA8D2 channel 0
(P400 SCL0 / P401 SDA0). Initializes I3C in native I3C SDR mode (`mode = 0`)
rather than legacy I2C compatibility mode, and exercises `RSTDAA`, broadcast
`DISEC` CCC, `ENTDAA` dynamic address assignment, `SETDASA`, `SETMWL` CCC,
IBI enable, and native I3C SDR private write via `ra8_hal`.
