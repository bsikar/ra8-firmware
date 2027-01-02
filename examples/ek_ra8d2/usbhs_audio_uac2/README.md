# usbhs_audio_uac2

USBHS Audio Class 2.0 (UAC2) device example for EK-RA8D2. Brings up the USBHS
device controller and isochronous audio endpoints via `ra8_usb_paud` at
High-Speed (`speed_hs`), installs a binary UAC2 (`bcdADC = 0x0200`)
configuration descriptor tree (IAD + AudioControl 2.0 with Clock Source, Input
Terminal, Feature Unit, Output Terminal + AudioStreaming Alt 0/1 with HS
Isochronous OUT endpoint), configures and reads back 48 kHz / 16-bit stereo
format and Q8.8 Feature Unit volume, exercises UAC2 class-specific SETUP
dispatch (`CUR` sample rate and `SET_CUR` volume), synthesizes a 1 ms 48 kHz
stereo PCM sine/triangle test frame with CRC-32 verification, and cleanly
closes USBHS audio.
