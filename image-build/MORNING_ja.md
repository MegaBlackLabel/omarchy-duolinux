# Duo Lite 朝のチェックリスト（SDブート試験）

作成: 2026-12-04 深夜（日本時間）／作業はうちのPC（box）の中だけ。Duo Lite・ZX01・mbl-k12・SDカードには何もしていません。

## 0. 先に知っておくこと
- **SDに書き込むと、いまSDに入っているバックアップフォルダは全部消えます。**
  - eMMC全体を含む完全バックアップ（`DuoLiteBackup_2f1fabaa_20261203-200052`、93ファイル・ハッシュ照合済み）は **mbl-k12 の `D:\develop\omarchy\duolite`** にあります。完全バックアップがあるのはここと、このSDの2か所だけ。
  - ZX01 にあるのは **OpenABL書き込み直前の純正ABL（abl_a/abl_b）のバックアップだけ**です。Duo Lite の内蔵ストレージにも同じABLバックアップがあります。
  - 心配なら、別のSDカード（16GB以上）を使うのがいちばん安全です。
- Android はいつでも起動できます。電源オフから **Vol+ を押しながら電源ON** でAndroidが起動します。
- 書き込みにはZX01の sudo（れいなさんのパスワード）が必要です。**書き込み先デバイス名は必ずれいなさん自身が目で確認**してください。間違えるとZX01のディスクが消えます。
- イメージをZX01（またはmbl-k12）へ置く作業も、れいなさんのOKをもらってからうちがやります。

## 1. 2段階でやります
| 段階 | 中身 | 目的 | ログイン |
|---|---|---|---|
| **A（先にこっち）** | duolinux v0.1.0 公式イメージ（無改変） | OpenABL＋カーネル＋上下画面＋Wi-Fiがこの個体で動くか確認 | 公式イメージのデフォルトユーザー `duo`（root も同名）。KDE Plasmaが自動起動。初期・現行パスワードはリポジトリに書かない |
| B | Arch Linux ARM 最小構成＋duolinuxカーネル（うち製） | Omarchy用の土台。画面は文字コンソールだけ | ユーザー `alarm`（初回ログインで**パスワード変更を強制**、rootはロック）。初期・現行パスワードはリポジトリに書かない |

ファイル（box の `/workspace/duolite-sd/`）:
- A: `downloads/duolinux-v0.1.0-duol-sd.img.xz`（2.6GB）＋ `downloads/duolinux-v0.1.0-duol-sd.img.bmap`
- B: `work/alarm-duolite-sd.img.xz` ＋ `work/alarm-duolite-sd.img.bmap`
- sha256 は `downloads/stageA.sha256` と `work/SHA256SUMS`
  - A `.img.xz`: `d0690bee752e700c66b02e61bca0ce63e0948fa7c9a146de680dd8c682cb628f`（公式と一致）
  - B `.img.xz`: `e18ba6d7657bf679a17f63c87792950d92622b8cb5da619570b69b44cfd670ad`
- 段階AのSDには `abl/` フォルダ（flash_abl.sh など）が入っていますが、**OpenABLはもう書き込み済みなので実行しないでね**。段階Bのイメージからは外してあります。

## 2. 書き込み（ZX01＋USBカードリーダー）
1. Duo Lite の電源を切ってSDを抜き、カードリーダーでZX01に挿す。
2. デバイス名を確認（**ここだけは必ずれいなさんが見る**）:
   ```
   lsblk -o NAME,SIZE,MODEL,TRAN,RM,LABEL,MOUNTPOINTS
   ```
   → `TRAN=usb` で **約230G**（今のSD）の行が対象。例: `/dev/sdb`。ZX01本体のディスク（nvme など）ではないことを確認。
3. 自動マウントされていたら外す: `sudo umount /dev/sdX?*`
4. 書き込み（推奨: bmaptool。速くて書き込み後にハッシュも確認）:
   ```
   sudo bmaptool copy --bmap duolinux-v0.1.0-duol-sd.img.bmap duolinux-v0.1.0-duol-sd.img.xz /dev/sdX
   ```
   bmaptool がない場合は dd:
   ```
   xz -dc duolinux-v0.1.0-duol-sd.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
   ```
5. 確認: `sync && sudo sgdisk -p /dev/sdX` → `ROCKNIX`（512MiB）と`STORAGE`の2つが見えればOK。
6. 取り外し: `sudo eject /dev/sdX` してからSDを抜く。

### Windows（mbl-k12）で書く場合
- balenaEtcher か Rufus で `.img.xz` をそのまま選んで、カードリーダーのドライブ（約230GB）に書く。
- 書き込み後に「フォーマットしますか？」と出ても **キャンセル**。

## 3. OpenABLでSDから起動
1. SDを Duo Lite に挿し、電源オフの状態から **Vol− を押しながら電源ON** → OpenABLメニュー。
2. 操作: **Vol+ / Vol− で上下、電源ボタンで決定**。
3. `Boot mode` = **Linux**、`Boot source` = **SD card**（`Auto`でも内蔵に無ければSDを探します）。
4. `Start` を選ぶ。
   - 段階Bは、起動項目の一覧が5秒間表示されます（通常版と verbose 版）。何もしなければ通常版で起動。
5. 何も映らない／すぐメニューに戻る場合:
   - メニューの `Log` を写真に撮る。
   - 段階Aのみ: `Device model` に `sm6125-retroid-pocket-duo-lite` を選んで、もう一度 `Start`。
6. Androidへ戻るとき: 電源長押しで切ってから **Vol+ を押しながら電源ON**。または、メニューで `Boot mode = Android` にして `Start`。

## 4. 確認してほしいこと（写真でOK）
- [ ] 上の画面に起動ログやデスクトップが出るか、向きは正しいか
- [ ] 下の画面が点くか（Aではタスクバーが出るはず）
- [ ] タッチ（上と下それぞれ）
- [ ] Wi-Fi（Aは設定画面から、Bは `nmtui`）
- [ ] 音（Aのみ）
- [ ] Bのみ: `alarm` でログインできて、パスワード変更を求められるか
- [ ] 段階Bでは約30秒後に、SDの `ROCKNIX` 区画に `duo-diag/latest.txt` が書かれます。SDをPCに挿して、このファイルを送ってくれれば一番早いです。

USB-C でZX01につなぐと、Duo Lite側は `10.55.0.1` のUSBネットワークになります。ZX01側は `10.55.0.2/24` の設定が必要で、これはZX01の設定変更なので、やるときは確認します。SSHは、Aでは `ssh duo@10.55.0.1`、Bでは `ssh alarm@10.55.0.1`（BのSSHはUSB経由だけ）。

## 5. うまくいかなかったとき
- Linuxが起動しなくても、**Android は Vol+ を押しながら電源ON で起動**します（ABLは触りません）。
- OpenABL自体を純正に戻すとき: fastboot（メニュー表示中はUSBで使える）で、バックアップの abl_a/abl_b を書き戻します。うちが手順を出すので、勝手にはやらないでね。
- 最終手段は EDL＋mbl-k12 の完全バックアップです。
- SDを元のexFATに戻したいときは、Windowsでフォーマットし直して、mbl-k12 の `D:\develop\omarchy\duolite` からバックアップをコピーし直せばOK。
