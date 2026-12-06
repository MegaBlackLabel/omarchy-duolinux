# omarchy-duolite

[Omarchy](https://github.com/omacom/omarchy) (Hyprland) on the **Retroid Pocket Duo / Duo Lite**, booted from SD via OpenABL.

## 🙏 Acknowledgements / 謝辞

**This project is a fork of, and is built on, [duolinux](https://github.com/testyfishy/duolinux) by Arankesh Mahadevan ([@testyfishy](https://github.com/testyfishy)).**
The kernel, device tree, firmware integration, dual-panel support, touch, Wi-Fi, and so much more that make Linux on the Duo Lite possible at all are the result of their work. Without duolinux, this project would not exist. Thank you, from the bottom of our hearts.

**[Omarchy](https://github.com/omacom/omarchy) is created by David Heinemeier Hansson ([DHH](https://github.com/dhh)).**
Omarchy's beautiful, opinionated Hyprland desktop is what we're bringing to this tiny dual-screen handheld. Thank you for building and sharing it.

このプロジェクトは、Arankesh Mahadevan さん（[@testyfishy](https://github.com/testyfishy)）による [duolinux](https://github.com/testyfishy/duolinux) のフォークであり、その成果の上に成り立っています。Duo Lite で Linux が動くこと自体、カーネル・デバイスツリー・ファームウェア・2画面・タッチ・Wi-Fi などを実現した duolinux のおかげです。心から最大限の敬意と感謝を。

そして [Omarchy](https://github.com/omacom/omarchy) を生み出した David Heinemeier Hansson（DHH）さんにも、最大限の敬意と感謝を。この小さな2画面機で、あの美しい Hyprland 環境を動かしたい、というのがこのプロジェクトの出発点です。

## Features / 機能

- **Dual-screen Omarchy:** Hyprland on the top screen (DSI-1) and the bottom screen (DP-1), with per-panel touch mapping.
- **Android stays untouched:** Android on the internal eMMC is left as it is. Linux boots from the SD card via OpenABL.
- **Arch Linux ARM rootfs:** duolinux kernel and DTB underneath a normal Arch userland.
- **Bottom-screen keyboard:** [omarchy-lowerdeck](https://github.com/MegaBlackLabel/omarchy-lowerdeck) on the live install (fcitx5 + Mozc, trackpad mode). Fold it into the next SD image (see `docs/image-build-todo.md`).
- **Quiet fan:** a drop-in DTB with a gentler curve — cooling-levels `0 40 60 85 110 140 191`, trips 50/55/62/70/80/85 °C, fan off at idle below 50 °C instead of stock 45 °C at pwm 102 (~8900 rpm). Passive 95 °C and critical 115 °C are unchanged. The stock DTB is kept as `.dtb.stock`; restore it from the SD card's FAT partition to revert.

- **2画面の Omarchy:** 上画面（DSI-1）と下画面（DP-1）で Hyprland を動かし、パネルごとにタッチをマッピング。
- **Android はそのまま:** 内蔵 eMMC の Android には触れず、Linux は SD カードから OpenABL 経由で起動。
- **Arch Linux ARM rootfs:** ベースは Arch Linux ARM、カーネルと DTB は duolinux のもの。
- **下画面キーボード:** ライブでは [omarchy-lowerdeck](https://github.com/MegaBlackLabel/omarchy-lowerdeck)（fcitx5 + Mozc、トラックパッドモード）。次の SD イメージへの取り込みは `docs/image-build-todo.md`。
- **静音ファン:** より緩やかなカーブにした差し替え用 DTB — cooling-levels `0 40 60 85 110 140 191`、trips 50/55/62/70/80/85 °C、アイドル時 50 °C 未満でファン停止（純正は 45 °C・pwm 102・約 8900 rpm）。passive 95 °C と critical 115 °C は変更なし。純正 DTB は `.dtb.stock` として保持し、SD カードの FAT パーティションから復元可能。

## Status

🚧 Work in progress. Start with `AGENTS.md` and the checkbox plan in `docs/implementation-plan.md`. See `docs/image-build-todo.md` for items to fold into the next SD image, `docs/quiet-boot.md` for the Plymouth quiet-boot change, `docs/live-user-config.md` / `overlay/alarm/` for the live user-side config, and `image-build/` for the Stage B image scripts.

> ⚠️ This repository does not redistribute vendor firmware blobs. Follow the instructions to obtain them yourself.
> ⚠️ Do not touch the internal eMMC (Android) unless you know exactly what you are doing and have backups.

## License

GPL-3.0, following duolinux. Omarchy is MIT-licensed by its authors.
