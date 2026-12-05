# omarchy-duolite

[Omarchy](https://github.com/omacom/omarchy) (Hyprland) on the **Retroid Pocket Duo / Duo Lite**, booted from SD via OpenABL.

## 🙏 Acknowledgements / 謝辞

**This project is a fork of, and is built on, [duolinux](https://github.com/testyfishy/duolinux) by Arankesh Mahadevan ([@testyfishy](https://github.com/testyfishy)).**
The kernel, device tree, firmware integration, dual-panel support, touch, Wi-Fi, and so much more that make Linux on the Duo Lite possible at all are the result of their work. Without duolinux, this project would not exist. Thank you, from the bottom of our hearts.

**[Omarchy](https://github.com/omacom/omarchy) is created by David Heinemeier Hansson ([DHH](https://github.com/dhh)).**
Omarchy's beautiful, opinionated Hyprland desktop is what we're bringing to this tiny dual-screen handheld. Thank you for building and sharing it.

このプロジェクトは、Arankesh Mahadevan さん（[@testyfishy](https://github.com/testyfishy)）による [duolinux](https://github.com/testyfishy/duolinux) のフォークであり、その成果の上に成り立っています。Duo Lite で Linux が動くこと自体、カーネル・デバイスツリー・ファームウェア・2画面・タッチ・Wi-Fi などを実現した duolinux のおかげです。心から最大限の敬意と感謝を。

そして [Omarchy](https://github.com/omacom/omarchy) を生み出した David Heinemeier Hansson（DHH）さんにも、最大限の敬意と感謝を。この小さな2画面機で、あの美しい Hyprland 環境を動かしたい、というのがこのプロジェクトの出発点です。

## What this is

- Arch Linux ARM rootfs + duolinux kernel/DTB, SD boot via OpenABL
- Omarchy (Hyprland) on the top screen (DSI-1) and bottom screen (DP-1), with per-panel touch mapping
- Bottom-screen on-screen keyboard (see [omarchy-lowerdeck](https://github.com/MegaBlackLabel/omarchy-lowerdeck))

## Status

🚧 Work in progress. Build scripts and docs are coming.

> ⚠️ This repository does not redistribute vendor firmware blobs. Follow the instructions to obtain them yourself.
> ⚠️ Do not touch the internal eMMC (Android) unless you know exactly what you are doing and have backups.

## License

GPL-3.0, following duolinux. Omarchy is MIT-licensed by its authors.
