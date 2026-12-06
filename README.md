# linux-phone-patches

Sources for [LinuxPhone](https://codeberg.org/LinuxPhone): postmarketOS on the
OnePlus 6T (`oneplus-fajita`) with the `sdm845-next` kernel. **Installation
steps and hardware status are on the [organization page](https://codeberg.org/LinuxPhone).**
The ready-to-build packages live in the `fajita` branch of
[LinuxPhone/pmaports](https://codeberg.org/LinuxPhone/pmaports/src/branch/fajita).

## Contents

| Path | What |
|---|---|
| `patches/kernel/0002` | Rust: work around a bindgen bug on `sched_statistics` (Rust binder for Waydroid) |
| `patches/kernel/0003`–`0004`, `0007` | QSEECOM TEE driver ([wrobelda](https://github.com/wrobelda/linux/tree/qcom-qseecom-tee)) + freezer and memory-pool fixes |
| `patches/kernel/0005`–`0006` | Goodix fingerprint SPI driver + fajita device tree |
| `patches/kernel/deepsleep-fix18/` | deep sleep, from [mojavemesa-lgtm](https://github.com/mojavemesa-lgtm/oneplus6t-pmos-fixes) |
| `patches/kernel/sa3103/` | rear-camera focus actuator (work in progress, not in the kernel package) |
| `packaging/` | aports: `libfprint` (goodixqsee), `fingerprint-spot`, `qseecom-supplicant`, `km-tools`, `initramfs-tee-unlock` |
| `dev/extract-fake-params.sh` | extracts the fingerprint anti-spoof model from the vendor partition |
| `dev/deploy-pmos.sh`, `pmos-install.sh`, `install-bridge.sh` | install the [Waydroid fork](https://github.com/julesjux/waydroid/tree/appsupport-bridge) on the phone |
| `dev/setup-artix.sh` | run that Waydroid fork from a checkout on a PC |
| `dev/mesure-veille.sh` | measure sleep power draw between two readings |

Firmware (`keymaster64.mbn`, `gfp9508.*`) is proprietary and never stored
here: it is copied from the phone's own partitions.

This project started from [alien-everywhere](https://github.com/alien-everywhere),
the reverse-engineering of Jolla's Android AppSupport.

## License

Patches keep the license of the code they modify (Linux kernel: GPL-2.0).
Everything else here is GPL-2.0 (see `LICENSE`).
