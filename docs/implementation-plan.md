# 実施計画（完了と残件）

最終更新: 2026-12-06 JST (Asia/Tokyo)。リポジトリ・ライブ確認・作業記録に基づく。推測で項目を足していない。
エージェント向けの前提は `AGENTS.md`。次の SD イメージに取り込む項目の詳細は `docs/image-build-todo.md`。

凡例: `- [x]` 完了 / `- [ ]` 未了。

## 起動 / OpenABL / SD イメージ

- [x] 開発者が OpenABL を書き込み、SD から Linux を起動できる（エージェントは ABL を触らない）
- [x] 起動操作を記録した: 電源オフから Vol− 押しながら電源 ON で OpenABL メニュー、Vol+ 押しながら電源 ON で Android
- [x] Android は内蔵 eMMC（`mmcblk1`）のまま。Linux は SD（`mmcblk0`、p1 `ROCKNIX` / p2 `STORAGE`）
- [x] duolinux v0.1.0 を参照に、box 上で Stage B（Arch Linux ARM + duolinux カーネル）イメージをビルドした。スクリプトと system overlay は `image-build/`。成果物（`.img` / `.xz` / `.bmap`）は git に入れず、box の `/workspace/duolite-sd/work/` に sha256 付きで残してある（`image-build/README.md`）
- [x] USB ガジェット経由の SSH（機器側 `10.55.0.1`、PC 側 `10.55.0.2/24`）。ライブ機は Tailscale（`100.73.141.10`）と LAN Wi-Fi（`192.168.1.231`）でも到達できる
- [x] 静音ファン DTB の作成・ドキュメント化。2026-12-06 11:26 JST 時点のライブ `/boot` DTB sha256 は静音版 `3180ef29f6ef2e66d60b77b75d774d6f91825e894484842e4d26503e1d8cb0a0`。純正は同ディレクトリの `.dtb.stock`（`c3c1635a15f6ee05985236d9d7af83028ca9edf556cffcfd1882e80b93667cc9`）。ソースは `scripts/quiet-fan/`
- [x] 次の SD イメージ再ビルドに、ライブの修正をすべて取り込む（下記「イメージ再ビルド」、2026-12-10 完了。実機起動テストは残）
- [x] `build-alarm-duolite.sh` の `guard_path` は `/workspace/duolite-sd/` 固定。このリポジトリからビルドするときはガードの見直しが必要 → 2026-12-10 に `~/duolite-sd/` も許可するよう更新済み
- [x] ライブへの stage2 再実行はしない（既に Omarchy 導入済みのため。2026-12-12 確認）。quiet boot テーマ適用の 9b は stage2 に実装済み（2026-12-10 追加）
- [x] 新イメージで stage2 を実行した（2026-12-16、v0.2.0 ベースのイメージをテストSDで起動。Omarchy 4.6.1 / Hyprland 0.57.2 導入完了、両画面表示と duodeck 起動を確認。stage2 への修正: kernel `*nf*` 許容、hyprutils 依存追加、makepkg ステージ名の衝突回避、libhyprgraphics-so6 と extra hyprgraphics の共存。`omarchy-apply-system` は snapper（btrfs 前提）が ext4 では使えないため実行不可で、既定のスキップ動作で完了）

## 静音起動（Quiet boot）

- [x] 通常エントリの cmdline に `quiet splash loglevel=3 rd.udev.log_level=3 systemd.show_status=false vt.global_cursor_default=0` を追加。verbose エントリは残した。`rdinit=/duo-init` の initrd は mkinitcpio に置き換えない
- [x] `/duo-init` を `quiet` 時に無言化。`duo-plymouth-hold` を入れ、stock の `plymouth-quit` / `plymouth-quit-wait` を mask（getty 待ちでデッドロックしないため）
- [x] `logo.nologo` を追加。カーネル Tux（ペンギン）はユーザー確認で消えた
- [x] Plymouth テーマ `omarchy-duo`: 非プライマリヘッドを退避し、ポートレート（DSI-1）優先、だめなら面積最大。ロゴはそのヘッドの幾何で中央寄せ
- [x] インストーラが欠落した `omarchy.script` を指して両画面のロゴが消えた不具合を修正（`omarchy-duo.script` と互換シンボリックリンク）
- [x] DRM ではヘッド退避だけでは下画面にロゴが残るため、スプラッシュ中は下画面バックライト（`serial0-0` / `panel-bottom` のみ）を消灯。上画面 PWM は書かない。ユーザー確認「直ったね」（2026-12-06）
- [x] 2026-12-08 `duo-plymouth-hold` を `Type=simple`（oneshot だと hold の終了まで multi-user/graphical が待ち、uwsm の graphical.target 60秒待ちがタイムアウトして Hyprland が起動しない）。TIMEOUT=180。quit は Hyprland のインスタンスディレクトリ出現時（Wayland ソケット待ちだと Plymouth が DRM を握ったまま Hyprland のバックエンド初期化が `CBackend::create() failed` で落ちる）。Plymouth quit 後、`wayland-1` に加えて **duodeck のレイヤが存在するまで**下画面バックライトを点けない（`wayland-1` だけだと Hyprland がまだ描画しておらず Plymouth の最終フレーム＝ロゴが下画面に出る）。強制復帰タイマーは hold 動作中スキップ。実測: hold `exiting: hyprland` 20:50:41、`wayland-1` 20:50:41、下画面点灯 20:50:41、Hyprland 正常起動

バックアップと切り戻しは `docs/quiet-boot.md`。テーマだけ戻すなら `/etc/plymouth/plymouthd.conf` の `Theme=omarchy`。

## 画面とフォーカス

- [x] 上下2画面の Hyprland 配置: DSI-1 は 1080×1920・回転（ライブ `transform` 1）・scale 1.6。DP-1 は物理 1280×960、論理 800×600、位置 `0,675`、scale 1.6
- [x] タッチ割り当て: `himax-touchscreen` → DSI-1、`generic-ft5x06-(a0)` → DP-1（`overlay/alarm/.config/hypr/input.lua`）
- [x] `cursor:hide_on_touch = false` と `hide_on_key_press = false`。2026-12-06 のライブ `hyprctl` で両方とも false を確認
- [x] メニューが下画面に出る問題: Omarchy のオーバーレイはフォーカス中の出力に乗る。`duo-pin-dsi1.service` が `socket2` の `focusedmon>>DP-1` を見て DSI-1 に戻す
- [x] 再フォーカスでカーソルが画面中央へ飛ぶ問題: `cursor:no_warps = true`（`duo-dsi1-menus.lua`）。uinput 仮想タッチで検証済み
- [x] パッドを実指で触ったときの no-warp 再確認（uinput 検証済み。2026-12-08 オーナー確認）
- [x] タッチと同時に出したメニューが DP-1 に乗るレース: duodeck の `run_on_main` を固定 150ms 待ちから「`hyprctl monitors -j` の focused が DSI-1 になるまで 10ms 刻みで待つ（最大300ms）」に変更（duodeck `run_on_main`）。`hl.dsp.focus({monitor="DP-1"})` 直後にデッキのメニューをタップしても、`omarchy-menu` レイヤは DSI-1 (0 0 1200 675) にだけ出るのを実機で確認（2026-12-07）。理論上は確認後にフォーカスが動く余地は残る

## duodeck（下画面キーボード / パッド）

- [x] ライブは wvkbd から omarchy-duodeck に切替済み。`origin/main` は `e92a7bf`。ライブバイナリ sha256 `3a741ebb9c3469c3f1e98ee340da1cc8b31f450fbdaf783eb73b673e69980bf3`（2026-12-06 23:12 JST、テーマ hot reload 追加後の作業ツリーを Duo 上で native ビルド。未コミット。前版 `01cb3487…` は `duodeck.bak-pre-theme`）
- [x] fcitx5 + Mozc。autostart は `duo-duodeck.sh`
- [x] パッド: 2本指タップで右クリック、タップドラッグ（2本目はすぐ押下せず、`tap-drag-hold-ms` デフォルト180ms 静止後にドラッグ開始）、3本スワイプでスクロール
- [x] 2回目のタップでパネルが閉じる問題: 最初は tap-drag hold を入れたが、本命は DP-1 上の dismiss レイヤー。duodeck の restack で修正。ユーザー確認「なおったよ」。検証はコンポジタ経由（uinput を DP-1 にライブマップ）
- [x] 実アプリ（ファイルマネージャ / ブラウザ）でのドラッグ＆ドロップの目視確認（2026-12-11 Thunar で Pad ビュー・キーボード側小パッド両方を実指で確認。ブラウザは未検証）
- [x] Hide キー / SIGUSR による表示切替（SIGUSR1=表示, SIGUSR2=非表示）。入力メソッド連動の自動表示は未実装（duodeck `docs/STATUS.md`）
- [x] 右上の Wi-Fi / Display パネルを開くと Deck が落ちる問題: restack 後の Configure 前にフレームを present して `layerSurface was not configured, but a buffer was attached` になっていた。restack 中は描画を止め、Configure 後に再描画（2026-12-06 23:40 JST、パネル開閉5回で NRestarts 0）
- [x] Deck UI: 起動時 Pad モード、ヒント `tap: click 2F: scr 3F: r-click`、Pad 押下グロー削除、Pad の ⌨ を ✕ の左、Keys の右上に Pad へ戻るトラックパッドアイコン（nf-md-trackpad）（2026-12-06 23:46 JST、uinput でモード遷移を検証）
- [x] Deck UI 2: Pad の ⌨ を ✕ の上・Mic/設定/✕ を両モード同座標、戻るボタンを歯車の設定（omarchy.menu setup）に変更、Tile で現在レイアウト表示＋切替（DSI-1 にフォーカスしてから toggle）、Proxy アイコン削除、キー文字 20/14px、Keys/Pad の丸ボタン同サイズ、ワークスペース 1–5 を枠付きボタン化、Tile はアイコン表示（Lucide 相当の Nerd Font 代替）、「あ」キーが fcitx5 状態で あ/en（2026-12-07 00:55 JST、core 108 tests＋uinput 検証）
- [x] パネルを開いたときの Deck blink: Omarchy の dismiss twin を DP-1 に出さない（`scripts/omarchy/keyboard-panel-no-deck-dismiss.sh`、`omarchy-restart-shell`）。2026-12-07 00:30 JST に適用、restack 0 を確認
- [x] Omarchy のテキストサイズ 16px（`overlay/alarm/.config/omarchy/shell.toml`、`omarchy-display-text-size 16`）
- [x] テーマのホットリロード（`ThemeWatcher`、1秒ポーリング、再起動不要）。2026-12-06 23:12 JST にライブへデプロイし、`omarchy-theme-set` の切替で同一 pid のまま再描画を確認（duodeck `docs/STATUS.md`）
- [x] 2026-12-08 確認: `~/.local/bin/duodeck.gz.part` はすでに存在しない（削除済み）

## オーディオ

- [x] 内蔵カードを `pro-audio` に固定。スピーカー `pro-output-0` は S16LE 2ch 48kHz、マイク `pro-input-2` は S16LE 1ch 48kHz
- [x] 永続化: `~/.config/wireplumber/wireplumber.conf.d/50-duo-lite-audio.conf`、`duo-alsa-route.service`（enabled）と `duo-alsa-route.sh`、ユーザー `~/.config/alsa/asound.state`（`/var/lib/alsa/asound.state` は上書きしない）
- [x] 2026-12-06 ライブ確認: プロファイル・デフォルト sink/source・フォーマットは上記どおり。overlay にも取り込み済み（`4c215ac`）

## サービス / 自己復旧

- [x] Wayland Protocol error のあとプロセスが生きたままスピンし、ログが約894MB まで肥大して Deck が消える問題: エラーで exit 1、`duodeck.service` は `Restart=always` / `RestartSec=1`、5秒ごとの `duodeck-watchdog`
- [x] `duodeck.service` と `duodeck-watchdog.timer` は enable しない。Hyprland autostart の `duo-duodeck.sh` が start する
- [x] `duo-pin-dsi1.service` は enabled
- [x] 2026-12-06 起動直後のチェック: 上記サービスは健全、NRestarts=0、duodeck の journal 肥大なし、`cursor:no_warps` は true。plymouth は `Theme=omarchy-duo`、cmdline に `logo.nologo`

## 省電力

- [x] 2026-12-08 完了（オーナー判断で見送り）。項目選定は行わない。候補は 明るさ、アイドル減光、スクリーンセーバー、ブラー / アニメーション、CPU cap、Wi-Fi powersave、バーモジュール、Bluetooth だった。サスペンドの消費は実測でノイズ床以下（`docs/live-user-config.md` の Suspend power）

## イメージ再ビルド

次のカードイメージに折り込む（フラッシュはレビューと明示許可のあと）。詳細は `docs/image-build-todo.md`。
2026-12-10 に再ビルド完了し、検証用SD（zx01 の `/dev/sdb`）に焼いてオフライン検証済み。v0.2.0 ベースのリビルド（2026-12-16、Omarchy側で実施）もテストSDで実機起動・stage2・post-stage2 のスクリプト適用まで完了（Hyprland 起動、両画面、duodeck 動作確認済み）。ライブSDへの焼き込みは未実施。

- [x] 静音ファン DTB をイメージに入れ、純正は `.dtb.stock` として残す（ライブには既に入っている）
- [x] omarchy-duodeck、fcitx5 + Mozc、wvkbd からの autostart 切替
- [x] カーソル `hide_on_touch` / `hide_on_key_press`、タッチパネル割り当て、`duo-dsi1-menus` / `no_warps`、ピンナーと watchdog
- [x] pro-audio 永続化ファイル
- [x] 必要パッケージ: `socat`、`xdg-terminal-exec`、`upower`（voxtype は任意）
- [x] sshd: Wi-Fi 待受、鍵認証、Tailscale（現行の image overlay は USB `10.55.0.1` のみ）
- [x] quiet boot 一式（cmdline、`logo.nologo`、`omarchy-duo`、下画面バックライト消灯、patched `/duo-init`、hold ユニット。テーマ適用は stage2 の 9b で）
- [x] ABL / eMMC はイメージビルドでも触らない
- [x] `README.md` の下画面キーボードの記述を、ライブは duodeck である旨に更新した（2026-12-06）
- [x] upstream duolinux の取り込み（2026-12-15 fetch、`fa6a331`、v0.1.0 から90コミット先行、v0.2.0 公開済み）。kernel は `image-build/scripts/detect-kver.sh` で ref イメージのバージョンを自動検出（新しい ref 画像を `$WORK` に落とせばスクリプト無編集で再ビルド可能）。Steam は `scripts/omarchy/install-duosteam.sh` を追加（DepotDownloader 3.4.0 linux-arm64 + Wine/Box64 + DXVK 2.7.1 + gbe_fork、upstream duosteam-run の env 既定値、post-stage2 手順）。カスタム Mesa/FEX/DXVK-ARM64EC ビルドと Qt duosteam アプリは Debian/KDE 前提の cross-build スタックのため未取り込み（詳細は `docs/image-build-todo.md`）
- [x] v0.2.0 ref イメージでの再ビルド（2026-12-16、Omarchy側で実施。kernel は `7.2.11-nf-va48-a73-p3`）
- [x] 実機での起動・stage2 確認（2026-12-16〜17、テストSD。v021 イメージでクリーンな状態から stage2 → 再起動 → デスクトップ自動起動まで確認。duodeck は同梱 `620b1dda` がそのまま起動するが、autostart スコープがスクリプトを実行しないことが1回あり、手動で `duo-duodeck.sh` を叩く必要があった）
- [x] duosteam でのゲーム起動確認（Hangover Wine 11.16 + FEX arm64ecfex をクロスビルドしてテストSDに導入済み。x86_64 PE のスモークテストはプロセス起動を確認。実際のゲーム起動は未確認。公式 ARM64 ベータ Steam クライアント（`steam_client_publicbeta_linuxarm64`）も試行したが、本体が `caspal`（ARMv8.1 LSE）命令で SIGILL し、ARMv8.0 の Kryo 260 では起動不可の結論（2026-12-17）。ゲーム実行は当面見送り（2026-12-18 決定）: 現行ビルドでは VA48 カーネル（`7.2.11-nf-va48-a73-p3`）で FEX 経由の x86_64 PE が wineboot 段階でハングする（非 VA48 の `7.2.11-nf` では 12-17 に動作確認済み）。再開時の手順候補: 旧カーネルイメージ＋i386 有効化ビルド＋wowbox64 同梱）。2026-12-21 再検証（7.3.8-nf-va48-a73 テストSD v023）: Hangover+FEX で PuTTY x86_64 PE の起動・画面表示・クリック応答を確認。VA48 hang は 7.2.11-p3 固有だった可能性（wineboot --init 自体は300秒未完走で winedevice/rpcss エラー残るがアプリ起動は可能）。Steam クライアント SIGILL（caspal）はカーネル非依存で残る。同日後続確認: wineboot 初期化を完走させた prefix では PuTTY が c000001d（illegal instruction、LSE系とみられる）で即時終了するようになった（直接 wine でも再現し launcher 環境には非依存）。FEX ビルド時のホスト機能検出が Kryo 260（ARMv8.0）に合っていない疑いがあり、カーネル 7.3.8 のリグレッションではない見込み。同日 FEX を `-DTUNE_ARCH=armv8-a -DTUNE_CPU=none -DENABLE_LTO=OFF`（bylaws llvm-mingw 20250920）でビルドし直し、旧 dll の LSE命令216個→新 dll 0個を確認。完全初期化 prefix でも PuTTY の起動・窓表示・クリック応答を確認。ビルドツリー `~/hangover-src/fex/build_ec_v8a`、修正版 tarball `~/hangover-build/hangover-install-v8a.tar.gz`（libarm64ecfex.dll sha256 `c504ebe1...`）。2026-12-22: Dwarf Fortress v53.18（x86_64）を duosteam-run 経由で起動確認（タイトル画面まで到達。窓枠のチラつきあり、wined3d_swapchain_resize_buffers エラー）。Steam クライアント（caspal SIGILL）経由ではなく Hangover+FEX 直接起動の形で、ゲーム起動自体は可能と実証
- [x] agent-usage ウィジェットの CPU スピン調査（原因: agents パネルの 900秒毎フルスイープ（約18秒CPU）と、到達できないプロバイダ向けの30秒リトライ（retryAdvised、フレッシュ環境では agy のみ該当）。常駐スピンではなくバースト型だった。対策: `scripts/omarchy/disable-agents-panel.sh` で `omarchy.agents` を `disabledPlugins` に入れてパネル自体を停止（post-stage2 手順に追加）。2026-12-17 適用・spawnゼロを確認）
- [ ] ライブSDへの焼き込み（テストSDで検証済みの v022 イメージ（Phase 1〜3 同梱）をライブカードへ。実施タイミングはオーナー判断）
- [ ] provisioning 実装（Phase 1 のリセット基盤と Phase 2 のデバッグモードは実装・デバイス検証済み。Phase 3（setup セッション配線＋root ヘルパー）も実装・デバイス検証済み（autostart の pending 分岐で Alacritty TUI を起動し、フォーム入力→owner 作成→再起動→owner 自動ログインまで一気通貫を確認。2026-12-18、`xdg-user-dirs` 依存をイメージのパッケージに追加）。Phase 5（イメージ折り込み確認）も完了（v022 に Phase 1〜3 を同梱して再ビルド・実機一気通貫を確認）。Phase 4 は pattern-lock として実装・検証済み。`duo.nolock` 起動エントリと idle ロック方針の決定を含む。設計は `docs/user-provisioning.md`）

## 引き継ぎ / ドキュメント

- [x] omarchy-duodeck `e92a7bf` を `origin/main` に push 済み（2026-12-06）
- [x] omarchy-duolinux にライブユーザー overlay を追加（`d9dee04`）し、タッチ割り当てと pro-audio を追記（`4c215ac`）
- [x] `docs/live-user-config.md` に、duodeck / watchdog は autostart が start すること、タッチ割り当て、オーディオファイルを記載
- [x] 他の AI が続きをできるように `AGENTS.md`、本計画、`image-build/` のスクリプトと資料をリポジトリへ入れる（2026-12-06）
- [x] 許可された zx01 の `~/develop/omarchy-duolinux` にリポジトリを置く（同じ作業）
- [x] 音声（voxtype）のエンドツーエンド試験: 2026-12-08 に実機で通した（null sink + remap source を `wpctl set-default` で既定ソースにして WAV を注入 → whisper tiny で文字起こし → wtype でフォーカス中の端末へ入力）。必要な設定は `audio.device=pipewire`（ALSA `default` は stream type 非対応で失敗）、`whisper.language=ja`、`osd.enabled=false`。詳細は `docs/live-user-config.md`

フラッシュ・実機の boot 変更・残骸ファイルの削除は、いずれも開発者の明示許可のあと。
