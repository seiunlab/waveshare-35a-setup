# Waveshare 3.5inch RPi LCD (A) — Auto Setup

[![Repository](https://img.shields.io/badge/GitHub-seiunlab%2Fwaveshare--35a--setup-blue?logo=github)](https://github.com/seiunlab/waveshare-35a-setup/tree/main)

[Waveshare 公式 Wiki (3.5inch RPi LCD (A))](https://www.waveshare.com/wiki/3.5inch_RPi_LCD_(A)) に記載されている **全 Raspberry Pi / 全 OS 向けの手順を1本のスクリプトに統合・自動化** したセットアップツールです。

Raspberry Pi OS **Trixie (Debian 13)** での `raspberrypi-ui-mods` 廃止（`rpd-x-core` への移行）および **Raspberry Pi Zero 2 W / Pi 3 での Xorg `fbdev` / `xserver-xorg-legacy` 権限問題** にも対応しています。

* リポジトリ: [seiunlab/waveshare-35a-setup (main)](https://github.com/seiunlab/waveshare-35a-setup/tree/main)
* スクリプト本体: [`setup-waveshare35a.sh`](https://github.com/seiunlab/waveshare-35a-setup/blob/main/setup-waveshare35a.sh)

---

## 動作確認済み環境（検証済みリスト）

実機にて表示・起動の動作検証が完了している構成の一覧です。

| Raspberry Pi 機種 | OS / エディション | アーキテクチャ | 検証バージョン | 検証日 | 結果 / 備考 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Raspberry Pi Zero 2 W** | Raspberry Pi OS Trixie (Lite) | 64-bit (`arm64`) | `v1.2.0` | 2026-12-18 | ✅ 動作確認済み（自動判定 `bookworm-lite`） |
| **Raspberry Pi 4** | Raspberry Pi OS Trixie (Lite) | 64-bit (`arm64`) | `v1.2.1` | 2026-12-20 | ✅ 動作確認済み（自動判定 `bookworm-lite`） |
| **Raspberry Pi 5** | Raspberry Pi OS Trixie (Lite) | 64-bit (`arm64`) | `v1.2.1` | 2026-12-20 | ✅ 動作確認済み（自動判定 `bookworm-lite`） |

> 他の機種・OS での動作報告も歓迎しています。

---

## クイックスタート（ワンライナー実行）

### 標準セットアップ（OS・機種・Desktop/Lite を自動判定）
```bash
curl -fsSL https://raw.githubusercontent.com/seiunlab/waveshare-35a-setup/main/setup-waveshare35a.sh | sudo bash
```

### オプション付き実行例
```bash
# 画面を180度回転 + 仮想キーボードをインストール
curl -fsSL https://raw.githubusercontent.com/seiunlab/waveshare-35a-setup/main/setup-waveshare35a.sh | sudo bash -s -- --rotate 180 --keyboard

# 既に apt upgrade が終わっている場合（高速実行）
curl -fsSL https://raw.githubusercontent.com/seiunlab/waveshare-35a-setup/main/setup-waveshare35a.sh | sudo bash -s -- --skip-upgrade

# Raspberry Pi OS Lite + Chromium ブラウザ同梱
curl -fsSL https://raw.githubusercontent.com/seiunlab/waveshare-35a-setup/main/setup-waveshare35a.sh | sudo bash -s -- --with-browser

# Bookworm / Trixie でカメラ併用設定を有効化
curl -fsSL https://raw.githubusercontent.com/seiunlab/waveshare-35a-setup/main/setup-waveshare35a.sh | sudo bash -s -- --camera

# 事前確認のみ（変更なし）
curl -fsSL https://raw.githubusercontent.com/seiunlab/waveshare-35a-setup/main/setup-waveshare35a.sh | bash -s -- --dry-run

# アンインストール（HDMI 出力へ復帰）
curl -fsSL https://raw.githubusercontent.com/seiunlab/waveshare-35a-setup/main/setup-waveshare35a.sh | sudo bash -s -- --uninstall
```

### リポジトリをクローンして実行する場合
```bash
git clone https://github.com/seiunlab/waveshare-35a-setup.git
cd waveshare-35a-setup
sudo bash setup-waveshare35a.sh
```

---

## 自動対応している Wiki セクション一覧

| OS / 環境 | 自動選択モード | 自動化される内容 |
| :--- | :--- | :--- |
| **Trixie / Bookworm (Desktop)**<br>全 Raspberry Pi 機種 | `bookworm-desktop` | `waveshare35a.dtbo` 配置、`config.txt` 編集（KMS/自動検出無効化・RAMに応じた `gpu_mem`・`480x320` 設定）、`xserver-xorg-video-fbdev` + `xserver-xorg-legacy` + `Xwrapper.config`、`99-fbdev.conf` & 起動時 SPI fb 自動同期サービス、CLI 自動ログイン (`B2`)・X11 切替 (`W1`)、タッチ補正 |
| **Trixie / Bookworm (Lite)**<br>全 Raspberry Pi 機種（Zero 2 W 等含む） | `bookworm-lite` | システム更新、最小 GUI 導入（Bookworm: `raspberrypi-ui-mods` / Trixie: `rpd-x-core`, `rpd-theme`, `rpd-preferences`、任意で Chromium）＋上記ドライバ・Xorg `fbdev`・タッチ・自動起動設定 |
| **Bullseye 64-bit** | `bullseye-64` | `waveshare35a.dtbo` 配置、`config.txt` 編集、タッチ補正、`rpi-fbcp` の自動ビルド＆インストール、`/etc/rc.local` への `fbcp &` 自動起動登録 |
| **Bullseye 32-bit / Buster** | `legacy-lcdshow` | `waveshare/LCD-show` クローンおよび `LCD35-show` の自動実行（Lite / 回転指定対応） |

---

## オプション一覧

| オプション | 説明 |
| :--- | :--- |
| `--mode <mode>` | 自動判定を上書き (`auto`, `bookworm-desktop`, `bookworm-lite`, `bullseye-64`, `legacy-lcdshow`) |
| `--rotate <0\|90\|180\|270>` | 画面回転角度を指定（`dtoverlay`、`99-fbdev.conf` 解像度、タッチキャリブレーションを同期設定） |
| `--camera` | Trixie/Bookworm でのカメラ併用設定（`vc4-kms-v3d` + `98-spi-screen.conf`）を追加 |
| `--keyboard` | 仮想キーボード (`matchbox-keyboard`) とトグルボタンを自動導入 |
| `--with-browser` | `bookworm-lite` 時に Chromium を同時インストール |
| `--user <name>` | `.bash_profile` / 自動ログインの対象ユーザーを指定（省略時は自動検出） |
| `--skip-upgrade` | `bookworm-lite` 時の `apt upgrade / full-upgrade` をスキップ |
| `--no-reboot` | 完了後の自動再起動を抑止 |
| `--fix-ads7846` | Bullseye 32-bit/Buster で `apt upgrade` 後に画面が映らなくなった際の `dtoverlay=ads7846` 削除修正 |
| `--uninstall` | 本スクリプトが追加した設定を撤去し、通常出力へ戻す |
| `--dry-run` | 変更を加えずに検出結果のみ表示 |

---

## 公式 Wiki 手順からの改良ポイント

1. **Zero 2 W / Pi 3 + Trixie での黒画面問題を解消**  
   KMS 無効化時に必要な `xserver-xorg-legacy` と `/etc/X11/Xwrapper.config` (`needs_root_rights=yes`)、明示的な `/etc/X11/xorg.conf.d/99-fbdev.conf` (`ShadowFB "on"` / 16bit)、競合ファイル (`20-noglamor.conf` / `99-fbturbo.conf`) の退避、および起動時に SPI 液晶の `/dev/fb*` 番号を自動同期する `waveshare35a-fb-sync.service` を自動構成します。
2. **Trixie (Debian 13) のパッケージ変更へ自動対応**  
   廃止された `raspberrypi-ui-mods` の有無を `apt-cache policy` で自動判定し、Trixie 環境では `rpd-x-core` / `rpd-theme` / `rpd-preferences` を導入します。
3. **SSH ログイン遅延・フリーズの回避**  
   `~/.bash_profile` を **ローカルの `/dev/tty1` かつ非 SSH 接続時のみ `startx` を起動** するようガードしています。
4. **`pi` 以外のユーザー名に対応**  
   `$SUDO_USER` から対象ユーザーを自動検出し、`.bash_profile`、`getty@tty1` 自動ログイン、`tty` / `video` グループ権限へ反映します。
5. **冪等性・自動バックアップ**  
   編集したファイルは `/var/backups/waveshare35a-setup/<日時>/` へ自動退避され、`--uninstall` で元に戻せます。

---

## 更新履歴

* **v1.2.1**: Trixie / Bookworm Lite + `startx` 環境で起動時に発生する PolicyKit 認証エージェント二重起動エラー（`GDBus.Error:org.freedesktop.PolicyKit1.Error.Failed`）を `~/.config/autostart/lxpolkit.desktop` のオーバーライドにより解消。
* **v1.2.0**: Raspberry Pi Zero 2 W / Pi 3 + Trixie での「白→黒のまま停止」問題を修正（`xserver-xorg-legacy` + `Xwrapper.config`、`99-fbdev.conf`、起動時 SPI fb 自動同期サービス、`gpu_mem`・`display_auto_detect=0` 対応、`lightdm` 無効化）。
* **v1.1.1**: `trap ... RETURN` と `set -u` の競合による `workdir: unbound variable` エラーを修正。
* **v1.1.0**: Raspberry Pi OS Trixie (Debian 13) の `rpd-x-core` メタパッケージに対応。
* **v1.0.0**: 初版リリース。
