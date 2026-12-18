<p align="center">
  <img src="Orbit/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" alt="Orbstone app 圖示" width="120" height="120">
</p>

<h1 align="center">Orbstone</h1>

<p align="center">
  <strong>macOS 原生環形啟動器：固定槽位羅盤、玻璃卡片，以及鍵盤與觸控板手勢。</strong>
</p>

<p align="center">
  <a href="https://github.com/lj3lj3/Orbstone/releases/latest"><img src="https://img.shields.io/github/v/release/lj3lj3/Orbstone?label=release&color=111111" alt="最新版本"></a>
  <img src="https://img.shields.io/badge/version-2.0%20(build%209)-111111" alt="版本 2.0 (build 9)">
  <img src="https://img.shields.io/badge/macOS-26.0%2B-111111?logo=apple&logoColor=white" alt="需要 macOS 26.0 或更高版本">
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%C2%B7%20AppKit-F05138?logo=swift&logoColor=white" alt="使用 SwiftUI 與 AppKit 建構">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-111111" alt="GPL-3.0 授權"></a>
</p>

<p align="center">
  <a href="#快速開始">快速開始</a> ·
  <a href="#運作方式">運作方式</a> ·
  <a href="#功能">功能</a> ·
  <a href="#設定">設定</a> ·
  <a href="#開發">開發</a> ·
  <a href="README.md">English</a>
</p>

Orbstone 是選單欄應用，合併了原本的 Orbit 切換器與 Charmstone 的固定槽位羅盤。
在游標周圍喚出環，按方向挑一張卡片，鬆手即切換。全部以 SwiftUI 與 AppKit 寫成，
沒有第三方依賴、沒有帳號、不聯網。

- **穩定的羅盤**：4–32 個槽位（四的倍數），分近環與遠環；每個槽位可綁定 App、資料夾或留空。
- **多種喚出方式**：`⌘⌥⌃⇧` 加方向鍵（或 I/J/K/L）、長按組合鍵、Rest-to-One 觸控板手勢。
- **玻璃卡片**：由圖示取色的漸層，飽和度、亮度、透明度與漸隱範圍都可調整；卡片材質與強調色也可設定。
- **會做事的中心**：取消、確認、退出應用、清理無視窗應用、AirDrop、廢紙簍與失敗提示。
- **只在本機**：無遙測、11 種語言；每個微調旋鈕下方都有說明。

## 快速開始

1. **環境需求**：macOS 26.0 或更高版本、Xcode 26 或更高版本。目前版本 `2.0 (build 9)`。
2. **建構與安裝**：

   ```bash
   xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Release \
     -derivedDataPath .build/xcode CODE_SIGNING_ALLOWED=NO build
   codesign --force --sign - .build/xcode/Build/Products/Release/Orbstone.app
   ditto .build/xcode/Build/Products/Release/Orbstone.app /Applications/Orbstone.app
   open -a /Applications/Orbstone.app
   ```

3. **授予權限**：在**系統設定 → 隱私權與安全性**開啟「輔助功能」與「輸入監控」，兩者分別供事件監聽與觸控板手勢使用；只有啟用視窗預覽才需要「螢幕錄製」。
4. **喚出**：按住 `⌘⌥⌃⇧` 後按方向鍵，放開修飾鍵即確認高亮卡片。

若首次啟動被 Gatekeeper 攔下，清除隔離標記：

```bash
xattr -dr com.apple.quarantine /Applications/Orbstone.app
open /Applications/Orbstone.app
```

> Bundle identifier 為 `app.orbstone.local`。若從 `app.orbit.local` 升級，macOS 會把 Orbstone 視為新應用程式並重新要求權限。偏好設定可用 `defaults export app.orbit.local - > /tmp/orbstone-prefs.plist` 與 `defaults import app.orbstone.local /tmp/orbstone-prefs.plist` 搬移。

## 運作方式

```mermaid
flowchart LR
  A["按住 ⌘⌥⌃⇧ + 方向鍵 / I J K L"] --> B["開啟近環"]
  B --> C{"游標或按鍵選取槽位"}
  C -->|"放開 / Enter"| D["啟動 App 或資料夾"]
  C -->|"中心球形區 / Esc"| E["取消並收環"]
  B -->|"移出卡片 / 連續方向鍵"| F["遠環"]
  F --> C
```

- **喚出**：第一個方向鍵與開環在同一步處理，因此第一個按鍵不會被丟掉。
- **選取**：把游標移入扇區、再按方向鍵、用 Tab / 1–9 / 字母快捷鍵，或切換近遠環。
- **確認**：放開觸發修飾鍵、按 Enter，或在確認態點中心；中心球形區本身會清掉高亮並走取消。
- **啟動**：採用 macOS 協作式激活，目標應用能可靠地到前台。

## 功能

### 羅盤與槽位

- 等分數可調（4、8、12 … 32），四個正方向槽位保持居中。
- 設定中以分頁編輯近環與遠環；每個槽位可放 App、資料夾或留空。
- 空卡保留位置、沿用相同玻璃樣式，且無法被游標、鍵盤或觸控板選中。

### 卡片與外觀

- 每張玻璃卡的漸層來自綁定 App 或資料夾的圖示；飽和度、亮度、內緣／中段透明度、漸隱位置與柔光都可調整。
- 卡片材質（純白、純黑、跟隨系統）透過 `NSAppearance` 控制整個召喚層；強調色可跟隨 macOS 或自訂。
- 中心星芯是七態控制：取消、確認、退出、清理、分享、廢紙簍、失敗。

### 中心星芯操作

| 動作 | 方式 |
|---|---|
| 取消 | 在取消態點中心、按 Esc，或把游標移到中心球形區後放開 |
| 確認 | 在確認態點中心、按 Enter，或有選中卡片時放開觸發鍵 |
| 退出應用 | 把該卡片拖進中心 |
| 清理無視窗應用 | 把 Orbit 卡片拖進中心（Finder 與 Orbit 受保護） |
| AirDrop | 把檔案拖進中心 |
| 廢紙簍 | 檔案在中心停留約 0.9 秒後放開 |

### 權限與隱私

只需要輔助功能、輸入監控，以及選用的螢幕錄製。設定視窗會直接連到正確的系統設定頁面。
沒有帳號、遙測或網路請求，詳見 [PRIVACY.md](PRIVACY.md)。

## 設定

設定有四個分頁：通用、快捷鍵、外觀與槽位。槽位頁放羅盤編輯器與全部微調旋鈕，
每個控制項下方都有說明。

| 群組 | 控制項 |
|---|---|
| 羅盤 | 等分數、近環／遠環分頁、逐槽 App／資料夾／清空 |
| 喚出 | 四個修飾鍵開關、方向鍵喚出、I/J/K/L 映射 |
| 觸控板手勢 | 開關、靜止手指數、靜止時長、徑向邊界餘量 |
| 玻璃漸層 | 飽和度係數／上限、亮度係數／上限、內緣混白、內緣／中段不透明度、漸變中點／終點、柔光強度／範圍 |
| 行為 | 游標扇區高亮、激活時置前所有視窗 |

快捷鍵頁包含字母／數字快捷鍵、開啟行為（從取消開始／快速切換）、直接顯示扇形，
以及跟隨實際設定的操作速查；語言可從 11 種內建語系選擇。

## 開發

```bash
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath .build/xcode \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test -only-testing:OrbitTests
```

- `Orbit/` — 應用原始碼、設定、資源與 asset catalog。
- `Orbit/Ring/` — 環的 view model、版面、卡片、中心、玻璃層與背景光。
- `Orbit/Services/` — 事件監聽、觸控板手勢、視窗伺服器、輔助功能與 Apple Events。
- `Orbit/Config/` 與 `Orbit/Settings/` — 儲存設定、固定幾何與時間常數、語系與設定視窗。
- `OrbitTests/`、`OrbitUITests/` — 互動與選擇邏輯測試。
- `scripts/`、`docs/`、`CHANGELOG.md`、`CONTRIBUTING.md` — 釋出工具、決策與貢獻說明。

本機使用 ad-hoc 或 Apple Development 簽名；Hardened Runtime 已啟用、未啟用沙盒，
以便向其他應用提出退出請求。

## 授權

GPL-3.0，詳見 [LICENSE](LICENSE)。Orbstone 名稱與 Logo 不在授權範圍內。

## 連結

- [釋出說明](CHANGELOG.md) · [貢獻指南](CONTRIBUTING.md) · [隱私政策](PRIVACY.md) · [English](README.md)
