# Boards for MedTech Device OS

MedTech Device OS is built with the Yocto Project for 64-bit ARM, so it is not tied to one board.
This page lists boards that anyone can buy and what each would need.

It is a hobby and learning project. "Considered" means we read the public documentation. It does
not mean the image runs on that board.

Last checked: 2026-12-26.

## Where we stand

| Board | Status |
|---|---|
| QEMU arm64 (software emulator) | **Tested.** Every image build starts and is checked here |
| Raspberry Pi 4 | **First real board.** Chosen for its low price. GitHub can build an SD card image for it ([how](../maintainers/ci-cd.md#raspberry-pi-4-image)). It has not been run on a board yet |
| Boards in the next table | **Considered.** Nothing built or tried |

## Boards with an AI chip or GPU

| Board | What helps AI models | Yocto Scarthgap support |
|---|---|---|
| [Raspberry Pi 5 with AI HAT+](https://www.raspberrypi.com/products/ai-hat/) | Add-on AI chip, 13 or 26 TOPS | [Raspberry Pi layer](https://github.com/agherzan/meta-raspberrypi/tree/scarthgap), plus the [Hailo layer](https://github.com/hailo-ai/meta-hailo/tree/hailo8-scarthgap) for the AI chip |
| [BeagleY-AI](https://beagleboard.org/boards/beagley-ai) | Built-in AI chip, 4 TOPS. The board design is open source | [Texas Instruments layer](https://github.com/TexasInstruments/meta-ti/tree/scarthgap) has a setup for this board |
| [NVIDIA Jetson Orin Nano Super](https://www.nvidia.com/en-in/autonomous-machines/embedded-systems/jetson-orin/nano-super-developer-kit/) | Built-in GPU, 67 TOPS | [Tegra layer](https://github.com/OE4T/meta-tegra/tree/scarthgap) has a setup for this board |
| [Radxa ROCK 5B](https://docs.radxa.com/en/rock5/rock5b/getting-started/introduction) | Built-in AI chip, up to 6 TOPS | No ready setup found for this board |
| [Google Coral Dev Board](https://asus.com/networking-iot-servers/aiot-industrial-solutions/gpu-edge-ai-accelerators/coral-dev-board) | Built-in TPU, 4 TOPS | No ready setup found. Check that it is still sold |

TOPS means trillion operations per second. The numbers are the makers' own and measure different
things, so they are not an exact comparison.

## Do we need an AI chip?

Not today. The sepsis model is a 25 KB file and is expected to run easily on the Raspberry Pi 4's
processor. An AI chip would matter only for a much larger model, such as one that reads raw
waveforms. It would also need that chip's own tools to convert the model, and new checks that the
scores still match.

## What a new board needs

1. Its Yocto layer, pinned in its own lock file, and a build setting for the board. See
   `yocto/layers-raspberrypi.lock` and `yocto/conf/raspberrypi4.conf` for an example.
2. A check of anything written for QEMU. The first-login setup already uses the board's own
   serial port.
3. A license check of the board's start-up and driver files, because some are not open source.
4. The same tests that run in QEMU, repeated on the board.

The services themselves should not need changes.
