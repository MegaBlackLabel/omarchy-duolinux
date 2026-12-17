# パターンロック設計（Phase 4）

2026-12-08 確定。`docs/user-provisioning.md` の Phase 4。
autologin + 起動時パターンロック（方式A）。下画面（DP-1）に 3×3 パッドを描き、
ロックUI自身がタッチを受ける。duodeck はロック中不要。

## 1. UX

- 起動 → autologin（バックグラウンド）→ **即ロック**。DSI-1 にロゴ/状態、DP-1 に 3×3 パッド
- なぞって解除。失敗5回で30秒待ち、以降 60/120/300 秒に延長
- 初回（パターン未設定）は同じ画面で「新規パターンを2回描く」モード
- idle 300秒 / サスペンドでも同じパッド
- `duo.nolock=1`（起動エントリ）またはデバッグモード中はロックしない（復旧用）

## 2. 構成

```mermaid
flowchart LR
  start[duo-lock-at-start<br/>user service] -->|omarchy-system-lock| shell[Quickshell lock<br/>clone plugin]
  idle[shell idle /<br/>sleep-lock] --> shell
  shell -->|DP-1: PatternView<br/>DSI-1: LockView| pad[3x3 pad / password]
  pad -->|pattern via stdin| client[duo-pattern-client]
  client -->|unix socket| daemon[duo-patternd root]
  daemon -->|argon2id verify| state[(/var/lib/duo/pattern<br/>0600 root)]
  nolock[duo.nolock=1 / debug] -. skip .-> start
  nolock -. suppress .-> shell
```

## 3. ロックUI（Omarchy lock の clone）

- `~/.config/omarchy/plugins/duo.lock/` に `omarchy.lock` を clone。
  `manifest.json`: `id: "duo.lock"`, `clonedFrom: "omarchy.lock"`,
  `kinds: ["service"]`, `keepLoaded: true`。
  `PluginRegistry.qml` は widget 以外の clone で元を自動 disable する（`:584`）。
  clone が有効化されることを実機で確認する（Phase 4-1）。
- `Service.qml`:
  - `WlSessionLockSurface` の中身を画面で分岐。
    `lockSurface.screen.name === "DP-1"` → `PatternView`、
    それ以外 → 既存の `LockView`（壁紙/パスワード。物理キーボード用に残す）。
  - `PatternView` の `submitPattern(sequence)` を受け、
    `duo-pattern-client verify` に stdin で渡す。
    - `ok` → `root.finishUnlock()`
    - `fail` → 失敗表示、残り回数
    - `locked <s>` → カウントダウン表示、入力不可
  - パターン未設定（`status` が `no-pattern`）→ 「新規設定」モード（2回描いて一致で `set`）
  - `status` 応答の `prev_fails`（直前の解除までに連続で失敗した回数）が
    0 より大きいとき、赤字で「Wrong attempts before unlock: N」を表示する
  - 復旧モード（`/var/lib/duo/debug` 存在、または cmdline に `duo.nolock=1`）を
    Service が検出して両画面に RECOVERY バッジを表示し、status JSON に
    `recovery` と `lockReason`（manual/idle）を出す。ロックの抑制自体は
    `duo-lock-at-start` 側のみで、Service のバッジは表示専用
  - 上画面（DSI-1）の `LockView` に時計・日付・バッテリー残量・ロック理由を表示
  - 設定とパターン変更はロック画面からは行わず、解除後の duodeck 内 GPUI 設定
    （下画面の歯車ボタン）から行う（旧 QML プラグイン `duo.settings` は 2026-12-13 撤去）。
    設定画面は `duo-lock-config` CLI 経由で `lock.conf` / `shell.json` の idle を
    編集し、パターン変更は daemon の `change` op（現パターン必須）を呼ぶ
  - `duo.nolock=1` または `/var/lib/duo/debug` は表示専用に検出する（バッジと
    status の `recovery`）。ロックの抑制は `duo-lock-at-start` 側のみで、
    Service 自体は早期 return しない（手動ロックではバッジ付きで画面が出る）
- `PatternView.qml`（新規）:
  - 3×3 ドット、`MouseArea` の pressed/moved/released で軌跡。
    タッチは合成マウスで来る想定。必要なら `MultiPointTouchArea`。
  - 最小4点、重複はスキップ、線を描画、リリースで確定
  - 設定モードは最小6点（daemon の `SET_MIN_DOTS` と一致）。描画中に点数を表示する。
    検証側は4点未満をローカルで拒否し、旧4〜5点パターンは引き続き検証可能
  - `~/.config/duo/lock.conf` の `pattern_invisible=1` で描画線とスナップ線を隠す
    （ドットの色変化のみ残る肩越し対策）
  - 表示された時に `status` を取得する（従来は `no_pattern` 応答頼みだった）
  - 失敗でシェイク + 回数、ロック中は残り秒
  - 800×600 の DP-1 に収まるレイアウト

## 4. 認証デーモン（root）

- `duo-patternd`: root、`duo-pattern.service`（デーモンが
  `/run/duo-pattern.sock` を 0660 root:wheel で作る。socket activation は使わない）
  - 実装: Python 3 + ctypes で **libsodium**（導入済み 1.0.22）の
    `crypto_pwhash_str` / `crypto_pwhash_str_verify`（Argon2id）。
    追加パッケージ不要。実装は `tools/duo-pattern/`（uv + pytest）
  - 状態: `/var/lib/duo/pattern`（0600 root）:
    ```json
    {"v":1,"hash":"$argon2id$...","fails":0,"prev_fails":0,"locked_until":0}
    ```
    `prev_fails` は成功した検証の直前で確定する連続失敗数（成功で `fails` を
    そこへ移してリセット）。`status` 応答に含まれる。旧 state ファイルには
    無くても 0 として扱う
  - API（1接続1リクエスト、JSON line）:
    - `{"op":"verify","pattern":"1-2-3-6-9"}` →
      `{"ok":true}` / `{"ok":false,"remaining":n}` / `{"ok":false,"locked":s}`
    - `{"op":"set","pattern":...}` → パターン未設定時のみ許可（初回）。
      新規設定は最小6点（`SET_MIN_DOTS`）。既存パターンの検証には最小長を課さない
      既存ありは root CLI (`duo-pattern set`) のみ
    - `{"op":"change","current":...,"pattern":...}` → 現パターン検証後に新パターンを
      設定。検証失敗は通常のロックアウトカウンタに加算し、ロックアウト中は不可。
      新パターンの検証は現パターンより先に行い、不正な新パターンはカウンタに触れない
    - `{"op":"status"}` → `{"pattern":true|false,"locked":s,"prev_fails":n}`
  - レート制限は**デーモン側**で強制（ロックUIを再起動しても回避不可）。
    失敗5回で30秒、以降5回ごとに 60/120/300 秒。成功でリセット。`locked_until` 永続化
  - 切断/異常終了しても state は原子的に書く（temp + rename）
- `duo-pattern-client`: ユーザー用の薄いクライアント。stdin からパターンを受け、
  ソケットへ JSON を送って結果を1行で返す。QML の `Process` から実行
- `duo-pattern`: root CLI（`set` / `reset` / `status`）。SSH（デバッグ）から復旧に使う

## 5. 起動時 / idle / サスペンド

- `duo-lock-at-start.service`（systemd user、`WantedBy=graphical-session.target`）:
  1. `/proc/cmdline` に `duo.nolock=1` → 何もしない
  2. `/var/lib/duo/debug` あり → 何もしない
  3. それ以外 → `omarchy-system-lock`
  - デスクトップが一瞬見える可能性はある。気になるなら autostart の先頭に置く
- idle: `~/.config/omarchy/shell.json` を `"idle": {"lock": 300, "screensaver": 150}` に戻す（現行 overlay / ライブでは `"idle": {"lock": 0, "screensaver": 0}` + stay-awake 有効で idle ロックは無効。有効化は `lock.conf` の `idle_lock`（既定300、`tools/duo-pattern/` の `lock_config.py`）で行う）
- サスペンド: `duo-sleep-lock.service`（user、`~/.local/bin/duo-sleep-monitor`）が
  systemd-inhibit の delay ロックを持ち、`gdbus monitor` で logind の
  `PrepareForSleep` を監視する。`gdbus monitor` は引数を同行出力する
  （`...Manager.PrepareForSleep (true,)`）ため、同行マッチで発火させる
  - `(true)` → `omarchy-system-sleep-lock` を実行し、delay 窓内（15秒）に
    `secure` になるまで待つ（本命。2026-12-14の検証では発火後約1秒で
    `secure` になった回と、Quickshell が lock-requested を受け付けず
    復帰直後のバックストップ（約0.6秒）が効いた回があった。復帰時に
    デスクトップやロック画面が一瞬見えるのはそのため）。`secure` 確認後
    `duo-lock-wait-secure` がモニターを止めて delay inhibitor を解放し
    即サスペンドさせ、transient timer（30秒、単調時計）でモニターを再起動する
  - `(false)`（復帰）→ `duo-lock-after-resume` を実行。未 secure なら
    復帰後にリトライしてロックする（実効バックストップ）。既に secure なら即終了
  - 併せて system-sleep フック `/etc/systemd/system-sleep/duo-lock`
    （`image-build/overlay/etc/systemd/system-sleep/duo-lock`）の `post` が
    `duo-lock-post.service` を起動する（手動実行では効くが、復帰直後は
    ユーザーマネージャの状態に依存するため主経路にはしない）
  - 旧方式の `omarchy-sleep-lock.service`（dbus-monitor で PrepareForSleep を監視）は
    dbus-broker の eavesdrop 制限で信号が届かずロックされなかったため mask する
    （overlay で `/dev/null` への symlink）。ロックが `secure` を報告すれば
    「ロックされませんでした」通知は出ない
  - 回帰テスト: `scripts/test-duo-sleep-monitor.sh`
- `SUPER + CTRL + L` の bind を戻す（任意）

## 6. 復旧

- 起動エントリ `duo-nolock`（extlinux/BLS の cmdline に `duo.nolock=1`）
  - ロックしない。パターン忘れ・UI不具合時の非常口
  - boot パーティション書き込みはオーナー承認
- デバッグモード（`/var/lib/duo/debug`）: 起動時ロックをスキップ + NOPASSWD + SSH
- SSH（デバッグ）から `sudo duo-pattern reset` で `/var/lib/duo/pattern` を削除
  - ロック中でも次回起動（nolock またはパターン未設定の set モード）で復旧
- 最終手段: `duo-factory-reset`（owner 削除・パターン削除）

## 7. セキュリティ上の注意

- パターンは Argon2id（libsodium の対話パラメータ）で保存、root のみ読める。
  それでもパターン空間は約38万通り。SD を抜いてハッシュを取られると総当たり可能
- autologin のセッションは裏で起動済み。ロックは**カジュアル**な境界で、
  `duo.nolock` / 再起動 / SSH で回避できる。LUKS/FBE が無いのでデータ保護は別問題
- 試行制限はデーモン側。ロックUIの再起動・QML の差し替えでは回避できない
- ソケットは root:wheel 0660。wheel 以外のローカルユーザーは接続不可

## 8. テスト計画

- デーモン（TDD）: set/verify、誤り、5回→30秒、延長、成功リセット、状態の原子性、
  未設定時の set 許可、既存時の set 拒否。libsodium が要るのでホストで実行可
- クライアント: デーモンとの JSON 往復（pytest）
- QML: 実機で DP-1 タッチ、4点未満、失敗表示、ロック中カウントダウン、初回 set モード
- 統合: 起動→ロック、idle 300秒、サスペンド→復帰→ロック、`duo.nolock` 起動、
  デバッグモード、SSH reset
- clone の registry: 元ロックが disable され、clone が `resolveEnabledId("omarchy.lock")`
  になること（shell のログ/状態で確認）
- ライブ検証は**復旧経路（nolock エントリ / debug SSH）を先に**用意してから

## 9. 実装順（進捗）

1. **Phase 4-1 調査: 完了**。ライブで `duo.lock` を clone し、
   `listPlugins` で `duo.lock enabled=true / omarchy.lock enabled=false`、
   `lock status` が clone から応答（journal `duo.lock: status served`）を確認。
   注意: clone の壁紙 webp は Qt がデコードできず警告（パッドは単色背景にする）。
2. **Phase 4-2 デーモン: コア完了**。`tools/duo-pattern/`（store/server/client、
   libsodium Argon2id、5回→30/60/120/300 秒）。TDD 14 tests pass。
   `image-build/overlay` に `duo-patternd` / `duo-pattern-client` / `duo-pattern` /
   `duo-pattern.service` を追加
3. **Phase 4-3 UI: 完了**。`PatternView.qml`（set/verify/失敗/ロック）を
   `tools/pattern-view/` に固定し、`overlay/alarm/.local/share/duo-lock/` の
   clone に設置（`install-duo-lock.sh`）。ライブでは `duo.lock` clone が
   `omarchy.lock` の代わりに復帰時ロックを表示する（`docs/live-user-config.md`、
   `docs/image-build-todo.md`）。
4. **Phase 4-4 統合: 完了（idle ロック除く）**。起動時ロック
   `duo-lock-at-start.service` とサスペンド復帰ロック `duo-sleep-lock.service`
   （§5、2026-12-14 のライブ検証）
   を実装。nolock/debug 抑制はスクリプト側（`duo-lock-at-start`）に実装済み。
   idle ロックは現行 overlay では `"idle": {"lock": 0, "screensaver": 0}` +
   stay-awake 有効で無効化中（`docs/live-user-config.md`）。有効化は
   `lock.conf` の `idle_lock`（既定300）で行う。
5. **Phase 4-5 復旧: 部分完了**。SSH reset（`duo-pattern reset`）と
   `duo-factory-reset --settings` は実装済み。`duo.nolock=1` の起動エントリ
   （extlinux/BLS）は未追加で、イメージへの折り込みと boot 書き込みは
   オーナー承認待ち。ユーザー削除方式リセットは provisioning 実装後に追加
   （§11）。
6. **Phase 4-6 検証: 進行中**。ライブでサスペンド復帰ロックを確認（§5）。
   テストカードのブートテストでは pattern lock engage 後の入力 stall
   （約40秒、原因調査中）とロックアウト時のカウントダウン表示を記録
   （`docs/image-build-todo.md` 2026-12-11 audit follow-up）。予備SD
   イメージへの折り込みは新イメージの実機検証待ち（`docs/implementation-plan.md`）。
   2026-12-16 のフレッシュインストール検証では、ロックは engage する
   （`secure=true`、両画面にロック面を生成）ものの、パターン入力は1つ目の
   ドット以降反応せず解除できない状態を確認（wake IPC 後も再現、uinput 注入
   テストでも反応なし、patternd への接続も発生しない）。clone の
   `lockSurface` 未定義参照（Service.qml:528）はガード済み
   （`overlay/alarm/.local/share/duo-lock/Service.qml`）。その後デバイスを
   再起動してセッションを起動し直したところ、同じロックでパターン解除が
   成功した（status `lastEvent=unlocked`、その後の再ロックでも解除成功）。
   入力不具合は clone の
   ホットリロード／shell クラッシュ復旧直後の状態に依存していたとみられる
   （通常起動のセッションでは再現せず）。なおフレッシュインストールでは
   `omarchy-apply-system` をスキップしたため `/etc/pam.d/omarchy-lock-password`
   が無く、lock IPC が `missing-pam` でロックに入らなかった
   （`omarchy-apply-lock` の実行で作成され、IPC ロックが成立し、パターン
   解除も成功することを確認。stage2 スクリプトの 9a 節にも組み込み済み）。

## 10. 未確認・要調査

- `PluginRegistry` の clone が keepLoaded な service を置き換えるか:
  解決済み（ライブ確認）。Phase 4-1 の通り clone が `lock status` に応答し、
  journal に `duo.lock: status served` を確認済み（§9-1）。
- Quickshell の `WlSessionLockSurface` でタッチが `MouseArea` に届くか:
  解決済み（実機で動作）。`PatternView.qml` は `MouseArea` のままで動作し
  （`tools/pattern-view/PatternView.qml`）、テストカードでもタッチ入力の
  記録がある（`docs/image-build-todo.md`）。ただし 2026-12-16 の
  フレッシュインストール（Omarchy 4.6.1）ではロック
  自体はかかるもののパターン入力が1つ目のドット以降反応せず、タッチ経路側の
  不具合を確認（Phase 4-6 参照）。
- libsodium の Argon2id パラメータ（対話用でこの SoC 何秒か）と UI の体感:
  パラメータは opslimit=1 / memlimit=16 MiB（`tools/duo-pattern/src/duo_pattern/sodium.py`、
  libsodium の INTERACTIVE 既定より低め）。2026-12-16 に実機で実測:
  median 0.072s（3回、libsodium.so.26）。体感上の問題なし。解決済み。
- 起動時ロックのちらつき（autostart 順序でどこまで消せるか）:
  現行挙動として許容済み。遅いブートでは deck / ロック画面が一瞬見える場合が
  ある（`docs/image-build-todo.md` 2026-12-11 follow-up、§5）。完全には解消
  していない。


## 11. TODO

- [x] **画面OFF→suspend の遅延を設定可能にする**。`overlay/alarm/.local/bin/duo-power-button`
  が `~/.config/duo/lock.conf` の `suspend_after`（秒、既定300、0で無効）を読む。
- [x] 実機の `Service.qml` を `tools/pattern-view/Service.qml` に固定し、
  `tools/pattern-view/install-duo-lock.sh` で clone を設置/更新できるようにした。
- [x] **設定パネル + パターン変更 + 設定リセット（段階1）**。`duo.settings` プラグイン
  （`tools/duo-settings/`）でロック設定の編集と `change` op によるパターン変更を提供。
  `duo-factory-reset --settings`（`overlay/alarm/.local/bin/`）はパターン削除と
  `lock.conf` / shell idle の既定化だけを行う（ユーザーデータ保持）。ユーザー削除方式の
  リセット（`docs/user-provisioning.md` §3.4）は provisioning 実装後に追加する
