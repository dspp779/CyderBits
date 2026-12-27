# Cyder 使用指南

**Cyder** 是 Windows `.exe` 一鍵啟動器：裝一次，直接執行任何 `.exe`。目前所有遊戲共用預設 bottle `bottles/shared`；路徑結構已預留未來加入多個 bottle。若要包成獨立的 macOS 遊戲 `.app`，請改用 [CyderBits 打包器](cyderbits.md)。

Cyder 本身是應用層；實際執行 `.exe` 的 Wine 核心在 [cyder-wine-engine](https://github.com/dspp779/cyder-wine-engine)。見 [cyder-wine-engine-project.md](cyder-wine-engine-project.md)。

## 安裝 Cyder.app

需先有可用的 Wine engine（正式建置／打包在 [cyder-wine-engine](https://github.com/dspp779/cyder-wine-engine)；本 repo 的 `scripts/build-wine.sh` 是相容副本）：

```bash
bash scripts/build-wine.sh
bash scripts/sign-wine.sh
bash scripts/create-cyder-app.sh
open dist/Cyder.app
```

`create-cyder-app.sh` 會：

- 從 `dist/artifacts/engine-<CX26-winever>.tar.zst` 複製進 app（由 `pack-engine-artifact.sh` 預先建立；`create-cyder-app.sh` 缺檔時會自動打包）
- 首次啟動將 engine 實體解壓至無空白路徑 `~/.cyder/runtime/Engines/wine-x86_64/`（archive 內含 `wine-x86_64/` 目錄）
- 使用 `logo/cyder-logo.png` 產生 app 圖示
- 內含 Universal Swift launcher（arm64 + x86_64）、shell worker（`cyder_launcher.sh`）與 bootstrap helper（mono、tar、locale、hi-res）
- 在 `Info.plist` 宣告可開啟 `.exe`（`LSHandlerRank: Alternate`；不強制設為預設），並以 `AppIcon` 作為文件類型圖示（`CFBundleTypeIconFile` / `UTTypeIconFile`）

### 系統版本

> **支援政策：** Cyder 0.15.0 起需要 macOS 12 以上。Cyder 0.14 系列（engine Cyder013，最後一版 [0.14.1](releases/v0.14.1.md)）是最後支援 macOS 10.15 與 11 的版本。

| 層級 | 最低版本 | 說明 |
|------|----------|------|
| **Cyder.app（plist）** | **12.0** | `LSMinimumSystemVersion`；0.15.0 起 |
| **Swift 設定／遊戲庫 UI** | 12.0 | `CyderSwift` 本身以 11.0 編譯，但 App 需 12.0 才能開啟 |
| **Wine engine（Cyder014）** | **10.15**（主體） | `bin/wine`、`wineserver`、`ntdll.so` 與 bundled runtime `.dylib` 皆為 minos 10.15；`libMoltenVK-1.4.2.dylib` 為 12.0（2026-11-20 以 `otool -l` 檢查已安裝的 Cyder014） |
| **DXMT** | 15.0 | 另需 Metal GPU Family Mac 2（Apple Silicon）；見 [圖形 backend](cyder-graphics-backends.zh-TW.md)，檢查指令 `CyderSwift --metal-gpu-family` |
| **Apple Silicon** | 12.0 | 需要 Rosetta 2 |

Wine 主體仍以 10.15 為部署目標，但 App 自 0.15.0 起只在 macOS 12 以上執行；engine 的 10.15 下限不代表 0.15.0 可在 10.15／11 使用。

Engine 內嵌的 Homebrew runtime 庫（freetype／png／gnutls 鏈等）與 media stack（glib／gstreamer）皆以 `MACOSX_DEPLOYMENT_TARGET=10.15` **從原始碼**建置；不使用目前僅支援 macOS 14+ 的 brew bottles。`scripts/env-x86_64.sh` 的 `brew_x86_install_runtime` 會以 compiler wrapper 強制 `-mmacosx-version-min=10.15`；`bundle-wine-dylibs.sh` 會在打包後檢查 Mach-O `minos`，超過 10.15 即失敗。

### MoltenVK（Cyder014 起只有 1.4.2）

Cyder014 引擎內建（Cyder012／013 另含 `libMoltenVK-1.2.10.dylib`，0.15.0 起移除）：

| 檔案 | 角色 |
|------|------|
| `libMoltenVK.dylib` | wait-poll **shim**（修 DXVK 長跑 Mach Ports；marker `cyder-moltenvk-timeline-wait-poll`） |
| `libMoltenVK.real.dylib` | symlink → `libMoltenVK-1.4.2.dylib` |
| `libMoltenVK-1.4.2.dylib` | 上游 1.4.2 + capability／present；**minos 12.0** |

偏好設定不再提供 MoltenVK 版本選項；舊設定檔的 `moltenvkVariant` 會被忽略，下次儲存時移除。若共用 runtime 的 `.real` 仍指向舊的 1.2.10，下一次啟動（或 ensure）會在共用 runtime 鎖內改回 1.4.2。Cyder.app 不另外建置 shim。

`.real` 與 GPTK 連結由同一 engine 的所有環境共用，而且遊戲會在執行中才載入它們（延後建立 Vulkan device、啟動器再開遊戲本體），在執行中切換會讓同一個遊戲混用兩個版本。因此需要修正連結時，helper 在獨占的共用 runtime 範圍內先以 `CyderSwift --runtime-users ENGINE moltenvk|gptk` 檢查：只要有任何該 engine 的 Wine client（`wineserver` 除外）在執行就拒絕（exit 75，輸出 `CYDER-RUNTIME-IN-USE component=… pid=… prefix=… name=…`），連結不變。所有準備中的啟動都持有共用範圍直到 Wine 程序產生，所以檢查與切換之間不會有新的 Wine 程序出現。Wine 子程序（services.exe 等）會覆寫自己的參數區，讀不到 `WINEPREFIX`；helper 以其與 `wineserver` 之間的 Unix socket 對應回所屬環境。App 會列出仍在執行的環境並提供「停止這些環境」；讀不到完整程序列表時同樣拒絕。連結已正確時不檢查、不需共用範圍。

### Catalina 首次安裝（僅 0.14 系列）

> 0.15.0 起 App 需要 macOS 12，本節只描述 0.14 系列在 macOS 10.15 上的行為。

macOS 10.15 不會載入 `CyderSwift`。首次開啟 Cyder 或在環境尚未完成時開啟 EXE，wrapper 會啟動 Terminal 執行 `cyder_launcher.sh --bootstrap-only`。Terminal 顯示目前安裝階段；同一時間只允許一個 bootstrap。成功後會重新開啟 Cyder 進入 bash 選檔流程，失敗時則保留 Terminal 並指出 `~/Library/Application Support/Cyder/Logs/bootstrap-error.log`。已完成初始化後，EXE 仍由 bash 直接呼叫 Wine，不會經過 Swift。

### Rosetta 2（Apple Silicon）

Apple Silicon 需要 Rosetta 2 才能執行 x86_64 Wine engine。Cyder 依啟動路徑分兩種處理：

| 路徑 | Rosetta 檢查／安裝 |
|------|-------------------|
| **Cyder.app 環境準備**（單獨開啟 App、偏好設定、`ensureEnvironment`） | Swift 在 engine 解壓之前偵測；缺 Rosetta 時顯示知情同意對話框，同意後以 `softwareupdate --install-rosetta --agree-to-license` 安裝並顯示進度，成功後才繼續準備引擎。取消或失敗回報 `CYD-ROS-001`（不再誤報為引擎解壓錯誤）。 |
| **直接開啟 `.exe`**（Finder document event、環境已就緒） | 不在此路徑預先檢查；bash 以 `arch -x86_64 wine` 呼叫，Rosetta 由 macOS 處理。若尚未安裝，可能出現系統提示而非 Cyder 對話框。 |
| **CLI**（`cyder_launcher.sh`，非 GUI） | 可互動式執行 `softwareupdate --install-rosetta`（不帶 `--agree-to-license`）；或先透過 App 完成安裝。GUI 模式（`CYDER_GUI=1`）下 bash 僅檢查、不安裝。 |

## 開啟 .exe

單獨開啟 `Cyder.app`、確認設定後，會以載入階段文字依序顯示：**正在儲存設定…** → **正在準備遊戲執行元件…** → **正在準備遊戲環境…** → **正在套用新設定…**。之後從 Finder 開啟 `.exe` 會直接啟動，不顯示設定或準備視窗。

| 方式 | 操作 |
|------|------|
| **雙擊 Cyder** | 無參數時跳出檔案選擇器，選 `.exe` 後啟動 |
| **拖放** | 將 `.exe` 拖到 Cyder.app 圖示上 |
| **打開方式** | Finder 對 `.exe` 右鍵 → **打開方式** → Cyder；若要設為預設請按 **全部更改…** |

把**一個** `.exe` 拖到**遊戲庫視窗**上，則只會把它加入遊戲庫，不會啟動；環境尚未準備好、遊戲庫正在讀取、開著「遊戲選項」或處於唯讀瀏覽時不接受拖放。

首次執行某 `.exe` 時會自動 bootstrap 共用 prefix（見下節），之後再開其他 `.exe` 不會重複安裝。

建議將整個遊戲資料夾放在 `~/Games`。macOS 11+ 的 Finder 與遊戲庫啟動會以每次啟動專屬的結果檔取得 Wine wait status；若 Wine 在顯示視窗前以 `53` 結束（與截短的 Windows `0xC0000135` 一致），且 EXE 位於 Documents、Desktop、Downloads、iCloud／CloudStorage 或 `/Volumes`，就會顯示專用提示，不需解析 `last-launch.log`。「打開 Games 資料夾」會在需要時建立 `~/Games` 並以 Finder 開啟；Cyder 不會自動搬移大型遊戲或改寫 launcher 路徑。Info.plist 的用途說明不會在 App 啟動時主動要求所有資料夾權限；只有使用者實際啟動位於該位置的遊戲、系統需要授權時，macOS 才會按需顯示提示。

Cyder **不會**自動將自己設為 `.exe` 預設程式；`Info.plist` 僅向系統宣告可開啟 Windows 執行檔（`LSHandlerRank: Alternate`），是否設為預設由使用者在 Finder 自行決定。設為預設後，Finder 中的 `.exe` 會使用 Cyder 的 `AppIcon` 作為文件類型圖示（仍為文件外觀，非 `.app` 獨立 squircle）。從 Finder **雙擊 `.exe`**（已設為預設）或拖放到 Cyder 時會直接啟動該檔（`Cyder.app` 內建 Swift 啟動器接收 open-document 事件）。

開發／除錯時可用 `scripts/cyder-exe-association.swift handlers` 查詢 Launch Services 狀態；若先前誤將 `public.executable` 設為 Cyder，可用 `cleanup` 還原（見 `docs/scripts.md`）。

### CLI（開發 / 除錯）

```bash
bash scripts/cyder_launcher.sh --engine-src install/wine-x86_64 /path/to/game.exe

# 只印出路徑，不裝引擎、不啟動
bash scripts/cyder_launcher.sh /path/to/game.exe --dry-run

# 只跑 bootstrap（wineboot、tar、高解析度；不含 Mono/Gecko）
bash scripts/cyder_launcher.sh --bootstrap-only --engine-src install/wine-x86_64
```

### 當次動態命令列參數

Cyder.app 不保留任何公開命令列選項。最符合 macOS 文件型 app 的方式，是把 EXE 交給
LaunchServices，並把 `--args` 後的每一個值原樣轉送給 Windows 程式：

```sh
/usr/bin/open -n -a '/Applications/Cyder.app' '/path/to/game.exe' --args \
  server.example.com 8484 LoginMode account-id one-time-token
```

若 `.exe` 的預設開啟程式已設為 Cyder，可省略 app：

```sh
/usr/bin/open -n '/path/to/game.exe' --args arg1 'arg 2'
```

`-n` 是動態參數契約的一部分：LaunchServices 只會把 argv 交給新建立的 app instance；
省略 `-n` 可能只把 EXE 的 open event 送到既有 Cyder，而遺失這次參數。

macOS 11+ 的 Cyder native launcher 在隔離的 support root 內維持單一可派送 primary。
sentinel 以檔案鎖確認所有權，Unix socket 負責傳輸；socket 不回應不代表可以奪取活 primary。
`open -n` 建立的額外 instance 以固定 request ID 轉送 EXE、動態參數或「顯示 Cyder」要求，
primary 在記憶體中的 request registry 接受後才 ACK；同 ID 重送不重新派送。無法確認時提供唯讀遊戲庫
及診斷入口，不以自動重試冒險重複啟動。

啟動要求不寫入磁碟：Cyder 結束或當機時尚未派送的要求直接消失，不會在下次開啟時重播，
需要時由使用者重新啟動遊戲。唯一跨越 Cyder 的狀態是原生 executor ticket
（`execution-owners/`），它記錄每次啟動的遊戲名稱與原生程序身分，供重新開啟 Cyder 後辨識
仍在執行的遊戲；遊戲結束並交付後即刪除。0.14.0-rc.1 留下的 `request-journal`／`request-outbox`
會在 primary 啟動時移除，不會被重播。

同一個 Windows 環境（或共用 runtime）的準備工作一次只進行一個：準備期間會修改 `user.reg`、
DLL、登錄匯入或共用的 MoltenVK／GPTK 連結，並行會互相破壞。只在「準備中」持有，遊戲交棒後即釋放，
執行中的遊戲不會阻擋其他啟動。另一個 helper 正在準備同一環境時，新的 helper 最多等待 25 秒
（短於 App 的 30 秒啟動觀察），不再立即失敗。

helper 中途結束（當機、被強制結束）時，該次操作仍可能留下程序。helper 在開始前成為新的
process group leader 並記錄 group，Bash 及其直接啟動的 Wine client 都在這個 group；
`wineserver` 與 Wine services 會自行脫離。只要該 group 已無程序，下一次操作或 Cyder 重新開啟時
就自動釋放（ticket `resolution: abandoned`），不需重開機。仍有殘留程序時，啟動失敗的提示會提供
「結束殘留程序」，只對該操作自己的 group 送出 SIGTERM／SIGKILL，helper 仍存活時一律拒絕。
無法讀取的 ticket 會連同原始內容移到 `execution-owners/quarantine/`，不再讓 Cyder 卡在唯讀模式。

一次啟動的 LaunchGroup 提供顯示及有界交棒觀察；選單存續由受管理環境、未決要求與 Cyder 視窗決定。
根程序使用可信 executor receipt 的 boot／PID／出生時間與 prefix 身分；同 prefix 不推定遊戲歸屬，
無 launch 證據的程序可獨立呈現。視窗操作另核對有效 token 及能力，不以同名或數字 PID 代替身分。

原生 monitor 每個 prefix 世代最多一個背景 `wineserver -w`；返回只觸發重新校準，
不能單憑 exit 0、無視窗或根程序退出認定環境排空。原生 supervisor 不再每 launch 各建 waiter；
CLI 相容路徑的觀察機制保留。NGS 類型的無視窗程序仍活時保留環境入口，不持續顯示啟動中。

「退出 Cyder」只停止自身 UI／觀察，不停止遊戲；「停止 Windows 環境」是另一個需確認範圍的操作。
重開會核對當前 OS／prefix 身分並接回可信環境，歷史 queued／uncertain 要求不會自動重播。
選單只讀快照；磁碟、程序及視窗觀察在背景進行，逾時不釋放仍卡住的實體工作槽。

實作、驗證限制及隔離測試包見 [lifecycle 交付摘要](superpowers/reports/2026-09-23-cyder-lifecycle-delivery.md)。
[早期 Session 設計](cyder-session-process-monitoring.zh-TW.md) 保留作歷史研究，不是目前的執行契約。

也可不經 LaunchServices，直接使用 `EXE [ARG ...]` 呼叫 app executable：

```sh
'/Applications/Cyder.app/Contents/MacOS/Cyder' '/path/to/game.exe' arg1 'arg 2'
```

每個遊戲 argv 都會保持原有邊界與順序，且只對這次啟動生效。只要這次啟動提供任何
動態 argv，它就會取代該遊戲 profile 保存的靜態參數；一般 Finder 雙擊且沒有 argv 時
仍使用保存的參數。Cyder 的 MSYNC、ESYNC、power mode、locale 等執行選項不使用 argv，
必須以環境變數提供，例如：

```sh
/usr/bin/open -n -a '/Applications/Cyder.app' \
  --env CYDER_MSYNC=1 --env LANG=zh_TW.UTF-8 --env LC_ALL=zh_TW.UTF-8 \
  '/path/to/game.exe' --args arg1 'arg 2'
```

內附 shell launcher 仍有維護與 bootstrap 專用選項；那是 Cyder 內部介面，不是
Cyder.app 的公開 argv 契約：

```sh
bash scripts/cyder_launcher.sh --launch-exe '/path/to/game.exe' -- arg1 'arg 2'
```

為了方便核對一次性 OTP、帳號與參數順序，Cyder 的 debug launch summary 預設完整記錄
動態參數；argv 在程序執行期間也可能由系統 process inspection 看見。若要建立可公開的
支援紀錄，可在啟動 Cyder 前設定 `CYDER_REDACT_DYNAMIC_ARGS=1`，此時 summary 只記錄
動態參數數量。Wine／遊戲自己的 debug log 不受這個開關控制。

（`python3 scripts/cyder_launcher.py` 仍可用，會轉呼叫上述 shell 腳本。）

## Shared bottle 與 bootstrap

Cyder 目前使用一個預設 Wine bottle，所有 `.exe` 共用同一套 Windows 環境：

```text
~/.cyder/runtime/
  Engines/wine-x86_64/       # 無空白實體路徑的共用 Wine runtime

~/Library/Application Support/Cyder/
  bottles/shared/            # 預設 WINEPREFIX
    drive_c/windows/syswow64/tar.exe   # GnuWin bsdtar（大 zip 解壓）
    # wine-mono / wine-gecko：需要時由 Wine 提示安裝，不在 bootstrap 預裝
    system.reg / user.reg
    .cyder-bootstrap-v1      # bootstrap 完成 marker
  Addons/
    libarchive-2.4.12/       # tar 安裝來源（LGPL）
```

首次啟動（或 marker 不存在）時，`cyder_launcher.sh` 會依序：

1. 從 app 內 `engine-<version>.tar.zst` 解壓引擎至 `Engines/`（若尚未安裝或版本不同）
2. 對 `bottles/shared` 執行 wineboot：空 bottle 用 `-i`，既有 bottle 用 `-u`（engine 升級時保留 shared，只清 `.cyder-bootstrap-v1` 以觸發再 provision；需要乾淨環境時用偏好設定「修復 Windows 遊戲環境」→「完全重設」）
3. 安裝 **syswow64/tar.exe**（含 libarchive DLL）。Wine Mono／Gecko 不在初始化安裝；當程式第一次載入 `mscoree`（.NET）或 `mshtml`（內嵌網頁）時，Wine 會跳出元件安裝提示。
4. 寫入 **Mac 顯示 baseline** registry（預設 RetinaMode 關閉、LogPixels=96）與其他 Golden baseline 設定
5. 套用進階設定，並為遊戲畫面主程式 `bluecg.exe` 寫入專屬的 `ddraw=n,b` DLL override
6. 寫入 `.cyder-bootstrap-v1`；之後啟動跳過上述步驟

> 說明：0.6.x 暫時不維護 `templates/pristine`／`templates/golden`；shared 與 per-game profile 都對目前 engine 直接 provision。正式可版本化的 template bottles 留到 1.0.0。

執行時環境：

- `WINEPREFIX` = `~/Library/Application Support/Cyder/bottles/shared`
- `cwd` = `.exe` 所在目錄
- `LANG` / `LC_ALL` = macOS `AppleLocale` → fallback `zh_TW.UTF-8`
- `WINEMSYNC=1`（僅在 MSync 開啟時）
- `WINEESYNC=1`（僅在 ESync 開啟時；與 MSync 互斥）

遊戲檔**不會**被複製或移動，仍留在原路徑。

## 進階設定（Phase 1）

Cyder 的 `設定…`（`⌘,`）、Dock 右鍵或執行檔選擇器的「進階設定…」可調整：

- 同步機制：關閉（預設）、MSync 或 ESync（三者互斥）
- Retina Mode（預設關閉；相容性較佳，需要時再開）
- DPI（預設 96／100%；非整數縮放可能讓部分老遊戲出現鋸齒或模糊）
- 字體平滑（預設 ClearType RGB，可選關閉或灰階；與 Retina Mode 獨立）
- Windows 字體方案：宋體 Songti TC（預設）或細明體 MingLiU
- 每遊戲能源模式：標準不套用 `taskpolicy`；省電使用 `taskpolicy -c background`。省電模式會降低 CPU 使用率，但可能造成畫面卡頓。Apple 晶片通常會優先使用節能核心；BlueCG 測試中 Wine CPU 能耗約為標準模式的 1/10，可能大幅延長續航。M1 Pro／Max 僅有 2 個節能核心，可能極度卡頓，不建議使用。

選擇細明體前，必須先在 macOS「字體簿」或 Wine prefix 中安裝合法取得的 MingLiU 字型。Cyder 只設定字體替代規則，不會散布或自動安裝該字型。

設定儲存在 `~/Library/Application Support/Cyder/settings.json`。全域顯示與字體設定會在控制項變更時，以原生 `sed` 直接更新未執行中的 Wine prefix；遊戲庫的個別設定則在遊戲設定頁按「套用」後保存，並在之後開啟該 EXE 時載入。

新建立的 prefix 會先以 Retina Mode 關閉／96 DPI 作為 bootstrap baseline，之後每次啟動仍會先套用 `settings.json` 的全域顯示設定；因此即使遊戲沒有個別 profile，偏好設定開啟高解析度也會在第一次啟動時生效。偏好設定與遊戲庫開啟時可用 `⌘W` 關閉目前視窗、`⌘Q` 結束 Cyder（若仍有 Wine session，結束流程與選單「結束 Cyder」相同）。

遊戲庫以 EXE 的 canonical path 計算穩定 ID，個別選項存放於 `perProfile`；這不代表一定建立獨立 bottle。遊戲設定頁直接開放同步機制（關閉／MSync／ESync）、Retina、DPI、字體、能源模式、環境變數與命令列參數。環境變數寫 `KEY=value`，可以空白或換行分隔多組（換行視同空白），值含空白請用引號。命令列參數直接接在 EXE 後，以空白分隔，亦可換行書寫（換行視同空白）；含空白的單一參數可用引號保留。提供「以目前選項測試」以套用目前草稿後開啟遊戲，或按「套用」保存供之後從遊戲庫、Finder／直接 EXE 開啟時使用。選項視窗上方顯示遊戲圖示與設定所在的 Windows 環境（獨立設定時可「移除獨立設定…」），右側切換「一般、顯示」分頁；「顯示」分頁另有「WineD3D 繪圖方式」（OpenGL 或 GDI，見[每遊戲 DirectDraw](per-game-directdraw.zh-TW.md)）；開啟「自訂字體」後才會出現「字體」分頁。每個 EXE 的能源模式使用 `powerMode=standard|energySaving`；啟動契約環境變數為 `CYDER_POWER_MODE=normal|background`。

### Winetricks（SharedPrefix）

偏好設定 → 進階 → Winetricks 元件 → **選擇元件…** 會顯示 Cyder 原生元件選擇器，將選取的元件安裝到目前 shared prefix，目標固定為：

```text
WINEPREFIX=~/Library/Application Support/Cyder/bottles/shared
WINE=~/.cyder/runtime/Engines/wine-x86_64/bin/wine
```

Winetricks 會直接修改 shared prefix，因此安裝前必須先關閉所有遊戲；元件與 DLL override 可能影響所有使用 SharedPrefix 的遊戲。Cyder.app 會隨附固定版本的 Winetricks script 與 LGPL license，下載檔案則放在 `~/Library/Application Support/Cyder/downloads/winetricks/`。Cyder 會以 `--unattended` CLI 模式執行，使用者不需要操作 Winetricks TUI，也不需要另外安裝 `zenity` 或 `kdialog`。

目前原生選擇器提供 `wmp9`、`quartz`、`devenum`、`vb6run` 等需要 Wine 專用處理的常見元件。.NET Framework／Wine Mono **不**列入內建選擇器，也不在 bootstrap 預裝：程式第一次載入 `mscoree` 時，Wine 會跳出元件安裝提示；亦可對 shared prefix 手動執行 `bash scripts/install-wine-mono.sh`（app 內附同名腳本於 `Contents/Resources/ogom-scripts/`）。Visual C++ Redistributable 與 .NET Desktop Runtime 6–9 亦不列入——請從 Microsoft 下載符合遊戲架構與版本的官方 Windows installer，再直接用 Cyder 開啟（`.exe` 或 `.msi`），讓它安裝到目前 prefix。底層 verb（含 `dotnet*`）仍保留給進階診斷，但不屬於一般支援流程。Steam 也不再列在內建選擇器中，請由使用者自行安裝。若需要其他 Winetricks verb，仍可在開發環境直接呼叫 `cyder-winetricks.sh install VERB`，但這是進階手動操作。

這是 SharedPrefix 的進階手動工具，不會自動替每個遊戲建立隔離 bottle；需要隔離元件時，應使用遊戲 Profile／CyderBits。

當共用 prefix 沒有執行中的 wineserver，啟動 EXE 前會以快速路徑直接修改 `user.reg`，不會為了套用設定先啟動 Wine。若 prefix 已在執行，EXE 啟動流程會略過 registry 套用並直接開啟遊戲；顯示、字體與同步設定會在偏好設定按下「套用設定」後保存，等所有 Wine 程序結束、prefix 下次啟動時完整生效。圖形後端、HUD、幀率、診斷與其他啟動選項則會立即寫入 `settings.json`，供下一個 Windows process 使用。`wine reg` 不會用於一般 EXE 啟動，只保留給偏好設定的強制套用流程。

Wine 的 macOS RetinaMode、DPI 與字體 registry 是整個 Wine session／bottle 的狀態，不能透過 `AppDefaults` 真正隔離到單一 EXE。Cyder 允許同一共用 prefix 同時開啟多個遊戲，不再以 session guard 阻擋；但執行中無法切換這些 registry 設定，因此同時執行的遊戲會沿用目前 wineserver 已載入的值。MSync、ESync、能源模式、環境變數與命令列參數仍會依各次啟動傳入，但最終相容性仍受 Wine 共用 wineserver 限制。

個別遊戲可能需要不同的同步設定；例如皮卡丘打排球目前應關閉 MSync／ESync，並使用無空白的 Wine runtime。請參考 [依遊戲問題文件](games/pikachu-volleyball/README.md)。

單獨開啟 `Cyder.app`（或從 Dock／Cmd-Tab 重開且無文件／URI）時會直接顯示偏好設定；遊戲庫改由選單或 Dock 選單開啟。沒有執行中的 Wine session 時，控制項一經變更就立即寫入 `settings.json`；未執行中的 prefix 會同步呼叫並等待原生 `sed` 修改 `user.reg`，不啟動 Wine 或 Rosetta。若有執行中的 Wine session，只有同步機制、Retina／DPI 與字體欄位會暫存為草稿；頁面標題右側的狀態會醒目提示並顯示「套用設定」，其他欄位仍會立即保存。

偏好設定以左側側欄切換「一般、顯示、字體、圖形、進階、URI 協定、除錯」七頁，每頁的設定分成數個群組。「圖形」頁直接列出所有圖形轉譯選項與說明；目前無法使用的選項會停用，並在下方寫出原因。「全部恢復預設值」在「除錯」頁的工具群組，會先詢問再執行。

執行中的 Wine session 會讓「套用設定」按鈕只處理已修改的同步、顯示與字體草稿；它不會自動關閉遊戲。按下後仍須等所有 Wine 程序結束，再重新啟動 prefix，這些 session-level 設定才會完整生效。強制關閉可能造成尚未儲存的遊戲進度遺失，因此請使用一般頁的「關閉所有 Wine 程序」前先確認遊戲狀態。

### Windows Installer（`.msi`）

Finder 或 CLI 可直接用 Cyder 開啟 `.msi`：經 `msiexec /i` 安裝到 shared prefix。若該 prefix 已有執行中的 Wine session，安裝會被拒絕（避免與遊戲搶同一 wineserver）；請先關閉遊戲再開 installer。

同樣可用 Cyder 開啟：

- **`.bat` / `.cmd`：** 以 `cmd /c` 執行，工作目錄為腳本所在目錄（相對路徑會依此解析）。
- **`.lnk`：** 以 `start /wait /unix` 交給 Wine 解析捷徑（含工作目錄／參數）。
- **`.reg`：** 以 `regedit /s` 安靜匯入 shared prefix；若 prefix 忙碌則拒絕（與 MSI 相同）。

### macOS 應用程式捷徑

遊戲庫磁貼右鍵可選「加入 macOS 應用程式」（已存在則為「更新」）：在 `~/Applications/Cyder/` 建立精簡 `.app`，啟動時轉交 `Cyder.app` 開啟對應 EXE。捷徑不含 Wine；若遊戲沒有可用圖示則沿用 Cyder 圖示。CLI：`bash scripts/cyder-create-mac-launcher.sh --exe … --cyder-app … --output …`。

捷徑會**固定寫入當下的 EXE 絕對路徑**。若之後「完全重設」Windows 遊戲環境、刪除 bottle 內安裝，或搬移 `Cyder.app`，舊捷徑會失效；捷徑會跳出提示（含 `open` 失敗），請在遊戲庫重新安裝遊戲後再「更新 macOS 應用程式」。

直接由 Finder 打開 `.exe` 時，Cyder **不會**安裝、升級或重建環境。若 engine 不存在、版本不同或預設 bottle 尚未完成 bootstrap，只顯示提示，要求使用者先單獨開啟 `Cyder.app` 完成設定與環境建置。

直接啟動 EXE 時不再顯示 loading 或執行額外的初始化流程；若 EXE 已在 argv，外層 wrapper 直接呼叫 `cyder_launcher.sh --launch-exe`。Finder 以 document event 傳入 EXE 時，Swift 只負責接收事件並轉交同一支 bash launcher；Wine 環境與最終 `/usr/bin/arch -x86_64 wine` 呼叫都由 bash 負責。此路徑不在 Cyder 內預先檢查 Rosetta（見上節「Rosetta 2」），由 `arch -x86_64` 交給 macOS 處理。

正式啟動路徑不設定 `WINEDLLOVERRIDES`。DLL 相容性設定存放在 prefix Registry；目前僅為 `bluecg.exe` 設定 `HKCU\Software\Wine\AppDefaults\bluecg.exe\DllOverrides` 的 `ddraw=native,builtin`，不影響 BlueLauncher 或其他 EXE。

Finder document event 啟動時，Swift relay 會在呼叫 bash 前監聽 CrossOver Wine 的 `WineAppWillActivateNotification`，以及 `NSWorkspace` 的應用程式啟動／結束。收到與目標 prefix 相同的啟動通知後，會關掉「正在啟動程式…」、把該 PID 接到同一筆 launch，並在 macOS 14 以上先讓出焦點再 cooperative activate；macOS 11–13 使用舊版 activation API。Wine PID 由 bash 透過 `CYDER_WINE_PID_FILE` 回報後立刻用 kqueue 監看，不輪詢視窗清單。原始 Wine client 在 activation 前以 `status=0` 結束時，會等待 launcher handoff 或 lifecycle 完成，不視為 spawn failure；沒有視窗的工具正常結束也不顯示錯誤。Cyder 持續監控同一 prefix 時，後續啟動通知也會轉送到對應 Wine application。

命令列直接呼叫 `cyder_launcher.sh` 時仍以前景模式執行，方便腳本等待遊戲結束；Finder document event relay 會設定 `CYDER_WINE_DETACH=1`，由 bash 使用分離模式啟動。

EXE／URI 啟動時 Cyder 不出現在 Dock（`LSUIElement` + accessory）；選單列會立刻出現醒酒瓶，並顯示「正在啟動程式…」。開啟遊戲庫或偏好設定時會暫時升成 Dock 應用，方便從 Dock 或 Cmd-Tab 切回。CX26 的 Wine Mac driver 會嘗試從 EXE 資源讀取應用程式圖示；若遊戲沒有可用的 Windows 圖示，Dock 可能顯示 Wine 的預設圖示。

若要比較 Wine 的 ShellExecute 啟動路徑，可暫時設定
`CYDER_WINE_START_MODE=start`；此時會執行 `wine start /wait /unix <exe>`。預設仍是直接執行
`wine <exe>`，因為 `start.exe` 的 Windows 顯示狀態不保證 macOS application 會切到 frontmost。

## BlueCG 注意事項

BlueCG（魔力寶貝）可透過 Cyder 直接開 `BlueLauncher.exe`；遊戲目錄（如 `BlueCrossgateNew/`）維持原位，Wine 環境來自 `bottles/shared`。

- 大客戶端 zip（`BlueCG_client.zip`）需要 prefix 內的 `syswow64/tar.exe`；bootstrap 會自動安裝。
- **共用 prefix 風險**：不同遊戲的 registry、已安裝元件可能互相影響。若某遊戲在 Cyder 下異常，可改用 [CyderBits](cyderbits.md) 建立**獨立 bottle** 的 game `.app`。
- 開發測試路徑 `bash scripts/run-bluecg.sh`（獨立 `WINEPREFIX`）**不受 Cyder 影響**，仍建議用於建置驗證。

詳見 [bluecg.md](bluecg.md)。

## 疑難排解

| 現象 | 建議 |
|------|------|
| 中文輸入變 `??` | 確認系統語言為繁中；Cyder 會讀 `AppleLocale` |
| 畫面糊 / 視窗太小 | 可在偏好設定開啟高解析度（Retina）；或對 `bottles/shared` 執行 `bash scripts/enable-mac-retina-hires.sh --on` |
| 大 zip 解壓失敗 / 找不到 tar | 確認 `bottles/shared/drive_c/windows/syswow64/tar.exe` 存在；刪除 `.cyder-bootstrap-v1` 後重開 Cyder 觸發 reinstall，或執行 `--bootstrap-only` |
| 找不到 Wine | 重新開啟 Cyder.app 以安裝共用引擎到 `Engines/` |
| Wine Mono／.NET 安裝提示 | 初始化不預裝 Mono。需要 .NET（`mscoree`）的程式會跳出 Wine 元件安裝對話框，可依提示下載安裝；或對 `bottles/shared` 手動執行 `bash scripts/install-wine-mono.sh`。完整 .NET Framework／Desktop Runtime 請用官方 Windows installer 經 Cyder 開啟 |
| Gecko 安裝提示 | 未預裝時，需要內嵌網頁（`mshtml`）的程式會觸發 Wine 安裝提示。可依提示安裝，或手動 `bash scripts/install-wine-gecko.sh`。若不需要內嵌網頁，可對 `bottles/shared` 執行 `bash scripts/configure-mshtml.sh --disable` |
| 多遊戲衝突 / registry 混亂 | 改用 [CyderBits](cyderbits.md) 為該遊戲建立獨立 bottle 的 game `.app` |
| Dock 圖示 | Cyder 啟動 Wine 程序後即結束；Dock 上顯示的是 Wine / 遊戲視窗 |

## 錯誤記錄與診斷

Cyder 每次啟動都會建立小型 session 記錄，保存目前階段、shell worker 輸出與結束原因；Wine stdout／stderr 預設不保存：

```text
  ~/Library/Application Support/Cyder/
  settings.json             # 設定狀態、revision、updatedAt、lastModified
  Logs/
    operations/
      settings-apply.log    # 設定套用的單一 rolling 記錄（上限 512 KiB）
      ...                   # wineboot、環境套用等其它操作記錄
    sessions/
      <session>.log         # Cyder App session
      last-wine-launch.log  # 最近一次遊戲執行診斷（安靜模式即時保留最後 16 MiB；除錯模式完整保留）
    session-state.json      # 目前／上次 session 是否正常完成
    last-error.json         # 最近一次結構化錯誤
    last-launch.log         # 指向 sessions/last-wine-launch.log 的連結
    bootstrap-error.log     # bootstrap 詳細錯誤（若有）
    engine-install.log      # engine 解壓與安裝記錄
```

除使用者主動取消外，非預期失敗會顯示 `CYD-*` 錯誤代碼、失敗階段、exit status 或 signal，並提供「複製診斷資訊」及「開啟相關記錄」。偏好設定 →「除錯」只匯出上次遊戲的 Wine launch log；其他初始化或啟動錯誤可直接複製錯誤對話框中的診斷資訊。清理除錯記錄會在關閉遊戲後移除 launch/debug log，以及 `operations`、`sessions` 內的舊紀錄。若 native process 來不及顯示對話框便 crash，Cyder 會在下次啟動時偵測未完成的 session 並提示查看上次記錄。

設定套用會追加到單一 rolling settings-apply.log；遊戲執行只保留最新的 last-wine-launch.log。安靜模式會在寫入過程中把該檔限制在最後 16 MiB；偏好設定「除錯」開啟 Wine 診斷時則完整保留。

## 相關文件

- [cyder-graphics-backends.zh-TW.md](cyder-graphics-backends.zh-TW.md) — 圖形後端選項
- [cyder-graphics-runtime-pipeline.zh-TW.md](cyder-graphics-runtime-pipeline.zh-TW.md) — 引擎／圖形安裝與啟動載入
- [cyderbits.md](cyderbits.md) — 打包 `.exe` 為 game `.app`（CyderBits）
- [bluecg.md](bluecg.md) — BlueCG 開發與驗證
- [scripts.md](scripts.md) — 腳本參考
- [superpowers/specs/2026-07-05-cyder-cyderbits-split-design.md](superpowers/specs/2026-07-05-cyder-cyderbits-split-design.md) — 產品分流設計
- [superpowers/specs/2026-07-06-wine-engine-slim-design.md](superpowers/specs/2026-07-06-wine-engine-slim-design.md) — **未來：** Wine Engine 瘦身（縮小 app 體積）
