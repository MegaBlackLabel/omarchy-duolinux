# Duo Lite Omarchy — 初回プロビジョニング / リセット / デバッグモード

2026-12-08 時点の実機確認と、`duolite-omarchy-provisioning.md`（設計相談メモ）を
Duo Lite に載せるための検証・計画。実装前のレビュー用。

## 1. 実機の現状（エビデンス）

| 項目 | 実機の状態 |
| --- | --- |
| Omarchy | 4.6.0-1。`omarchy-provision-owner` / `-user` / `-first-run` / `-hardware` / `-next-boot` は `/usr/share/omarchy/bin` に存在 |
| provision unit | `omarchy-provision-owner.service` と `-hardware.service` は `/usr/share/omarchy/install/provisioning/` に unit 定義があるが、**インストールされていない** |
| 状態ディレクトリ | `/var/lib/omarchy/provisioning` は存在しない（pending なし） |
| ログイン | `getty@tty1` に `--autologin alarm` の drop-in（**ライブで追加**。イメージ自体には autologin は無い） |
| イメージの初期ユーザー | `alarm` を作成、`wheel,video,audio,input`、`chage -d 0 alarm`（初回パスワード変更強制）、root は `passwd -l` |
| sudo | ライブ: `/etc/sudoers.d/zz-alarm-nopasswd` に `alarm ALL=(ALL) NOPASSWD: ALL`。イメージは `%wheel ALL=(ALL:ALL) ALL`（パスワード必要）のみ |
| greetd | インストール済みだが **disabled**。`/etc/greetd/config.toml` は `agreety --cmd /bin/sh`（Quickshell greeter ではない） |
| ファイルシステム | root は **ext4** `/dev/mmcblk0p2`（SD）。btrfs / Snapper なし |
| LUKS | **なし**。パスワードが唯一の認証境界 |
| 入力 | ハードウェアキーボードなし。下画面の duodeck（Wayland の layer / virtual-keyboard）だけ |
| upstream 初期化 | `omarchy-system-factory-reset` は **Quattro インストーラの btrfs `@factory` スナップショット**前提。この端末（ext4 / カスタム ALARM + duolinux）では **使えない** |
| upstream 初回 UI | `omarchy-provision-owner` は **tty1 の kmscon**（コンソール TUI）で入力を取る。`StandardInput=tty`、`Conflicts=getty@tty1`。キーボード必須 |
| ユーザー設定 | `overlay/alarm/.config/...` とシステム側 unit が `/home/alarm` を前提。ユーザー名を変えるとパス・unit の書き換えが要る |

## 2. 実現性判定

| 要素 | 判定 | 理由 / 流用できる部分 |
| --- | --- | --- |
| 遅延プロビジョニング（初回にユーザー作成） | **可能（要自作 UI）** | 状態フラグ + root helper + 専用セッションで実装。upstream の `setup-form.sh` / `useradd` 検証 / `omarchy-provision-user` は流用可 |
| upstream `omarchy-provision-owner` をそのまま | **不可** | kmscon はハードウェアキーボード前提。Duo の入力は duodeck（Wayland）。LUKS rekey も無い |
| upstream factory reset | **不可** | btrfs `@factory` スナップショットが無い。ext4 なのでユーザー削除方式にする |
| ファクトリーリセット（ユーザー削除方式） | **可能** | 2段階（フラグ → 次回起動の早い段階で削除） |
| デバッグモード（パスワード無し） | **可能** | 現在の `zz-alarm-nopasswd` + autologin alarm + SSH が実例。起動エントリ / フラグで明示的にゲートする |
| ユーザー名の選択 | **可能だがコスト大** | `alarm` を owner として使うなら小。新規ユーザーなら overlay / unit / autologin の書き換え（`/home/alarm` 参照）が要る |

**結論**: §2 の「初回ログインでユーザー名・パスワードを入力して作成」と
「初期化で初回状態へ戻す」は実装可能。ただし upstream の ISO 向け部品は
**入力手段・状態・FS が合わない**ため、Duo 用に薄い実装を作る。最大の設計判断は
「owner を新規ユーザーにするか、既存 `alarm` を owner にするか」。

## 3. 設計案

### 3.1 状態モデル（root 所有）

```
/var/lib/duo/provisioning/pending        # 初回セットアップ待ち
/var/lib/duo/provisioning/owner          # "name uid"（完了時）
/var/lib/duo/provisioning/wipe-pending   # リセット要求（次回起動で処理）
/var/lib/duo/debug                       # デバッグモード要求（任意。cmdline でも可）
```

ユーザーのホーム内に置かない（ホーム内だと自分で「初回状態」に戻せてしまう）。

### 3.2 初回ブート（setup セッション）

1. `pending` があるとき、`getty@tty1` の autologin を通常ユーザーではなく
   **setup セッション**へ向ける（`duo-provision.service` が `Conflicts=getty@tty1` で
   先に tty1 を取り、Hyprland + duodeck + 入力 UI を起動する）。
   - upstream の kmscon TUI は使わず、**ターミナルエミュレータ（foot 等）の中で
     `setup-form.sh` の TUI を動かす**のが最小の再利用。入力を duodeck から
     その端末へ渡す。QML フォームは後回しでよい。
   - どうしても TUI が厳しければ、Quickshell/GTK のフォームを新規に作る。
2. 入力（ユーザー名 / パスワード / ホスト名 / TZ / Wi-Fi）は **root helper** に渡す。
   非特権の greeter 相当から直接 `useradd` しない。helper は
   - `useradd -m -G wheel,video,audio,input`
   - `chpasswd`（yescrypt）
   - `/etc/skel` 展開 + `omarchy-provision-user --first-install`（新ユーザーとして）
   - Duo の overlay（Hyprland / duodeck / 音声 / pin など）を新ホームへレンダリング
   - `getty@tty1` の autologin を owner に変更
   - `owner` を書き、`pending` を消して再起動
3. 完了後の通常ブートは owner で autologin。**起動直後にパターンロック**を
   かける（`docs/pattern-lock.md`）。パターン未設定なら初回ロックが設定モード。

### 3.3 owner の選択肢

| 案 | 内容 | 長所 | 短所 |
| --- | --- | --- | --- |
| A | `alarm` を owner として使い、**パスワードと表示名だけ**聞く | 実装が最小。overlay そのまま | MD の「ユーザー名を決める」を満たさない |
| B | 新規 owner を作り、overlay をレンダリング | MD を満たす | `/home/alarm` 参照（unit / hypr / scripts）の書き換え、user unit の移行 |
| C | `alarm` を `usermod -l/-d` で改名 | uid 1000 を維持 | B と同じ参照書き換え + グループ名など |

推奨は **B**（owner は新規、`alarm` は setup 用のServiceアカウントとして残す）。
レンダリング対象は `overlay/alarm/.config` と、システム側で `/home/alarm` を
書いている unit（`duo-pin-dsi1.service`、duodeck 系など）。参照一覧を先に洗い出す。

### 3.4 初期化（2段階）

1. `duo-factory-reset`（sudo + 確認）: `wipe-pending` と `pending` を書いて再起動。
2. 次回起動の早い段階（getty より前）: `duo-provision-reset.service` が
   - owner を `userdel -r`
   - getty autologin を setup に戻す
   - `/etc/machine-id` 再生成、SSH ホスト鍵削除、NetworkManager の
     `/etc/NetworkManager/system-connections` 削除、ホスト名リセット
   - `pending` を残す（setup UI へ）
   - デバッグ用 NOPASSWD drop-in も消す

ext4 なので**削除であって完全消去ではない**。必要なら `fstrim`、より強く消すなら
再書き込み。

### 3.5 デバッグモード（パスワード無し）

現状の「パスワード無し」は
`/etc/sudoers.d/zz-alarm-nopasswd`（`alarm ALL=(ALL) NOPASSWD: ALL`）+
`autologin alarm` + SSH（Tailscale / authorized key）による。**イメージには入っていない**
（ライブのみ）。

案:
- 起動エントリを分ける: `duo-debug`（extlinux / BLS の cmdline に `duo.debug=1`）。
  `duo-debug-mode.service`（root、early）が `duo.debug=1` のときだけ
  - デバッグ用 NOPASSWD drop-in（`alarm` または指定ユーザー）
  - デバッグ SSH 鍵の authorized_keys / sshd 設定
  - 必要なら root の一時 autologin
  を有効化。通常起動では何もしない/削除する。
- もしくは root 所有の `/var/lib/duo/debug` フラグ + `duo-debug on|off`。
- 書き込み先が SD の boot パーティション（extlinux/BLS）なので、**オーナー承認**が
  必要（AGENTS の方針）。デバッグは本番イメージで既定オフ。

## 4. フェーズと検証

| Phase | 内容 | 検証 |
| --- | --- | --- |
| 0 | 設計判断（owner A/B/C、autologin の有無、debug の形式） | この doc の決定欄を埋める |
| 1 | 状態フラグ + リセット service（UI なし） | 一時ユーザーで reset を実行し、次回起動で消えること |
| 2 | デバッグモード（boot entry / フラグ + service） | debug 起動で NOPASSWD/SSH、通常起動で無効を確認 |
| 3 | setup セッション（Hyprland + duodeck + 端末 TUI）と root helper | 予備 SD で初回作成 → owner autologin → デスクトップ |
| 4 | パターンロック（`docs/pattern-lock.md`）と overlay レンダリング | DP-1 で解除、失敗ロック、起動/idle/サスペンド、新規 owner で duodeck / pin / 音声 |
| 5 | イメージ再ビルドに折り込み、docs 更新 | Stage B を焼いて初回起動から確認 |

実機での書き込み（SD boot / eMMC）は AGENTS の安全ルールに従い、バックアップと
明示許可のあと。まず予備 SD か loop イメージで回す。

## 5. クリティカルファイル

- `image-build/scripts/build-alarm-duolite.sh`（`alarm` 作成、`chage -d 0`、wheel sudo、BLS）
- `image-build/overlay/`（システム unit、sshd、firstboot）
- `overlay/alarm/`（ユーザー設定。owner 変更時にレンダリング）
- `/etc/systemd/system/getty@tty1.service.d/autologin.conf`（autologin 切替）
- `/usr/share/omarchy/bin/omarchy-provision-{owner,user,first-run}`
- `/usr/share/omarchy/install/provisioning/setup-form.sh`（TUI。端末内で再利用）
- `omarchy-system-factory-reset`（**使わない**。btrfs 前提）
- `/etc/sudoers.d/zz-alarm-nopasswd`（現状のデバッグ。production では外す）

## 6. リスク

- **入力**: kmscon はハードウェアキーボード前提。duodeck の Wayland セッション内で
  端末 TUI を動かす構成が必須。
- **overlay のユーザー結合**: `/home/alarm` 参照の書き換え漏れで、duodeck / pin /
  音声 / 電源設定が動かない。
- **FS**: ext4 でスナップショット無し。リセットは削除で、完全消去ではない。
- **認証**: LUKS 無し。owner パスワードが唯一の境界。root は locked のままにする。
- **デバッグの残存**: NOPASSWD / SSH 鍵が production に残らないこと。起動ごとに
  フラグで決める。
- **boot 書き込み**: extlinux/BLS / OpenABL はオーナー承認。デバッグエントリ追加も同じ。
- **初回 UI の失敗**: setup セッションが上がらないと詰むので、シリアル / SSH の
  復旧経路（USB ガジェット sshd）を残す。

## 7. 決定（2026-12-08）

1. **owner は新規作成（B）**。`alarm` は setup / 復旧用に残す。
2. **通常ログイン = autologin + 起動時パターンロック（方式A）**。パスワード
   ログインは greeter + OSK が必要なので採用しない。
3. **パターン**: 3×3、最小4点、失敗5回で30秒（以降 60/120/300 秒）、初回必須。
   保存は `/var/lib/duo/pattern`（root、Argon2id）。DP-1 にパッド、DSI-1 は
   ロゴ/状態 + 既存パスワードフィールド（物理キーボード用）。詳細は
   `docs/pattern-lock.md`。
4. **セッションロック**: 起動時 + idle 300秒 + サスペンド。`omarchy-sleep-lock`
   の mask を解除。
5. **デバッグモード**: フラグ + `duo-debug on|off`。`alarm` の NOPASSWD + SSH 鍵。
   本番は既定オフ。デバッグ中は起動時ロックをスキップ。
6. **リセット範囲**: owner + machine-id + SSH ホスト鍵 + Wi-Fi 接続 + ホスト名。
7. **`alarm`**: 残す（setup / 復旧用）。
8. **初回UI**: setup セッション + 端末 TUI（upstream `setup-form.sh` を再利用）。
   パターンは owner 作成後の初回ロック（set モード）で設定。
9. **復旧**: `duo.nolock=1` の起動エントリ（承認後）、デバッグモードのロック
   スキップ、SSH からの `duo-pattern reset`、最終手段は factory reset。
10. **進め方**: パターンロック（Phase 4）を先に。ライブ検証は復旧経路を入れてから。
