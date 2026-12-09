# 引擎、圖形轉譯層與 Runtime 載入

> 對象：開發／發布。說明 **Wine engine**、**DXVK／DXMT payload**、
> **MoltenVK** 與獨立 **`cxcompatdb.so` prepend runtime** 如何分開安裝、再在啟動時接起來。
> 使用者選項見 [圖形後端](cyder-graphics-backends.zh-TW.md)；編譯細節見
> [DXVK 編譯備忘](build-dxvk.zh-TW.md)；engine 專案邊界見
> [Wine engine 專案](cyder-wine-engine-project.md)。

三件事不要混在一起：

| 層 | 是什麼 | 打進哪 | 本機落點 |
|----|--------|--------|----------|
| **Engine** | Wine + MoltenVK + media；**不含** DXVK／DXMT PE | `Resources/engine-*.tar.xz` | `~/.cyder/runtime/Engines/wine-x86_64/` |
| **Graphics payload** | DXVK 1.10.3、DXMT v0.80 的 PE（+ DXMT `winemetal.so`） | `Resources/graphics/*.tar.zst` | `~/.cyder/runtime/graphics/` |
| **Runtime 載入** | 原始 CrossOver ntdll hook 載入 `cxcompatdb.so`，由 plugin 執行 CompatDB **builtin + prepend**；bottle 內 `d3d*` 維持 Wine 內建 | engine 內 `lib/wine/x86_64-unix/cxcompatdb.so` | 程序環境變數 + engine `lib/{dxvk,dxmt}` symlink |

GPTK／D3DMetal 不隨 app 出貨，不在這三層裡。

---

## 1. 總覽

```mermaid
flowchart TB
  subgraph build["開發機（cyder-wine-engine + ogom）"]
    WINE["build-wine.sh<br/>Wine + MoltenVK"]
    DX1["build-dxvk.sh<br/>lib/dxvk 1.10.3"]
    DXMT["fetch-dxmt.sh<br/>lib/dxmt v0.80"]
    WINE --> INSTALL["install/wine-cx26-x86_64/"]
    DX1 --> INSTALL
    DXMT --> INSTALL
    INSTALL --> PACKG["pack-graphics-payloads.sh"]
    PACKG --> GART["dist/artifacts/graphics/<br/>dxvk / dxmt *.tar.zst"]
    INSTALL --> PACKE["pack-engine-artifact.sh<br/>排除 lib/dxvk|dxmt（另排除舊 dxvk2）"]
    PACKE --> EART["engine-*-CyderNNN.tar.zst<br/>含 MoltenVK，無圖形 PE"]
  end

  subgraph pin["ogom pin"]
    IMP["import-engine-release.sh --apply"]
    EART --> IMP
    IMP --> CFG["config/cyder-engine-*.txt/json"]
  end

  subgraph app["create-cyder-app.sh"]
    CFG --> BUNDLE["Cyder.app/Contents/Resources/"]
    GART --> BUNDLE
    EART --> BUNDLE
  end

  subgraph user["使用者本機"]
    BUNDLE --> OPEN{"開啟方式"}
    OPEN -->|"開 Cyder.app"| ENS["ensure-engine-only<br/>版本不同才 ensure-graphics-only"]
    OPEN -->|"Finder 開 .exe"| SKIP["跳過 graphics 升級<br/>只用現有 current-*"]
    ENS --> ENG["~/.cyder/runtime/Engines/wine-x86_64/"]
    ENS --> GFX["~/.cyder/runtime/graphics/<br/>current-dxvk / dxmt"]
    SKIP --> ENG
    SKIP --> GFX
    ENG --> LINK["engine/lib/dxvk → current-dxvk<br/>lib/dxmt → current-dxmt"]
    GFX --> LINK
    LINK --> LAUNCH["cyder_run_wine_exe<br/>CYDER_GRAPHICS_BACKENDS_ROOT=engine"]
    LAUNCH --> HOOK["原始 CrossOver ntdll loader hook"]
    HOOK --> CDB["engine cxcompatdb.so<br/>prepend lib/&lt;backend&gt;"]
  end
```

重點：**圖形 PE 先從 install 樹打成獨立 archive，再從 engine tar 剔除。**
Runtime 用 symlink 把兩份貨接成 CompatDB 認得的 `ENGINE/lib/<token>` 布局。
MoltenVK 必須留在 engine，因為 DXVK 家族的可用性檢查讀的是
`lib/wine/x86_64-unix/libMoltenVK.dylib`（或 `lib64/libMoltenVK.dylib`）。

---

## MoltenVK minOS 與啟動契約（2026-10-20）

引擎 commit `8cb157d` 將 1.4.2、1.2.10 兩個 versioned real 的預設 deployment
target 設為 12.0；Wine host 與未版本化 wait-poll shim 仍維持 10.15。
封裝上限允許 real 為 12.0，不能解讀為所有引擎中的同名檔案都有相同 minOS。

0.15.0（Cyder014）起只出貨 1.4.2 real，也移除了版本選項；`cyder_ensure_moltenvk_real`
只負責把 `.real` 指回 1.4.2。`.real` symlink 並非相容性保證：`cyder_run_wine_exe`
在後端確定後、啟動 Wine 前呼叫 `cyder_validate_moltenvk_for_backend`。
DXVK 路徑用 `otool -arch x86_64 -l` 讀取 shim 及所選 real 的實際 minOS
（含舊 `LC_VERSION_MIN_MACOSX`），逐一比較主機完整版本。
超出主機版本、缺少 real 或無法讀取 x86_64 minOS 時，明確回報檔案與原因並停止。
不會自動改用另一個圖形後端。舊單 dylib／`lib64` 引擎也檢查實際檔案。

此 gate 僅套用 DXVK；WineD3D、D3DMetal、DXMT 與引擎安裝／連結修正不受
這項 Vulkan 相容性檢查阻擋，各後端原有條件仍適用。

| 系統／產物 | 程式驗證的結果 | 實機仍需確認 |
|---|---|---|
| macOS 10.15／11 + real minOS 12.0 | 拒絕 DXVK（0.15.0 本身已要求 macOS 12+） | — |
| 舊 real／單 dylib minOS 10.15 | 通過 minOS gate | driver、依賴庫、Vulkan 與遊戲載入 |
| macOS 12+ + 1.4.2 real minOS 12.0 | 通過 gate | Intel／Apple Silicon 各 GPU 的遊戲畫面與穩定性 |
| WineD3D／D3DMetal／DXMT | 跳過此 Vulkan gate | 各自原有系統與硬體要求 |

`tests/test-cyder-moltenvk-variant.sh` 使用真正編譯的 Mach-O fixture 與模擬
主機版本，並驗證不相容 DXVK 不會啟動 Wine；不是在 macOS 11／12／13 實機跑遊戲。
本次本機 Wine install 的未版本化 MoltenVK 宣告 minOS 10.15，沒有用這項
檢查推論新雙 real 套件已正式出貨。

[Issue #7](https://github.com/dspp779/CyderBits/issues/7) 的 macOS 13 Intel
GPU 黑畫面，以及回報改用 1.2.10 後仍有的間歇閃爍，屬於另行追蹤的 rendering
驗收。0.15.0 已移除 1.2.10；舊款 Intel 內顯以 1.4.2 跑新楓之谷經典版的實測仍待完成（NVIDIA GTX 780M 已通過），若未通過需恢復 1.2.10。必須記錄引擎／real 雜湊、GPU、系統與相同場景 A/B；minOS 通過不代表
畫面正確，也不宣告修復此 issue。

## 2. 開發機：編譯與打包

Install 樹同時有 Wine 與圖形 PE，只為了本機測試與打包來源。出貨拆成兩個 artifact。

```mermaid
flowchart LR
  subgraph installTree["install/wine-cx26-x86_64"]
    BIN["bin/wine"]
    MVK["lib/wine/.../libMoltenVK.dylib"]
    L1["lib/dxvk/"]
    LM["lib/dxmt/"]
  end

  PACKG["pack-graphics-payloads.sh<br/>stamp Wine builtin PE"]
  PACKE["pack-engine-artifact.sh<br/>先呼叫 pack-graphics"]

  L1 --> PACKG
  LM --> PACKG
  BIN --> PACKE
  MVK --> PACKE
  PACKG --> GOUT["graphics/dxvk-1.10.3.tar.zst<br/>graphics/dxmt-0.80.tar.zst"]
  PACKE --> EOUT["engine tar.xz<br/>rsync --exclude lib/dxvk|dxmt"]
```

| 腳本 | 做什麼 |
|------|--------|
| `scripts/build-wine.sh` | 在 **cyder-wine-engine** 建 Wine，並編譯獨立 `cxcompatdb.so`；不修改 CrossOver 原始 ntdll |
| `scripts/build-dxvk.sh` | 1.10.3 → `lib/dxvk`；寫 `version`；stamp `"Wine builtin DLL"` |
| `scripts/fetch-dxmt.sh` | 上游 v0.80 → `lib/dxmt` |
| `scripts/pack-graphics-payloads.sh` | 從上述兩棵樹打 zstd + `*-version.txt` + `*-artifact-sha256.txt` |
| `scripts/pack-engine-artifact.sh` | **先** pack graphics，確認 `cxcompatdb.so` 存在且相容，再 stage engine 並排除兩棵圖形樹 |
| `scripts/import-engine-release.sh --apply` | 驗證 manifest／NTDLL SHA，寫入 `config/cyder-engine-*` |
| `scripts/create-cyder-app.sh` | 複製 pin 住的 engine tar **與** DXVK／DXMT graphics sidecar；缺一則失敗（`CYDER_ALLOW_MISSING_GRAPHICS=1` 除外） |

Engine 升級會更新 Wine 與 engine 內的
`cxcompatdb.so`；圖形 payload 版本仍由 `lib/*/version` 與 sidecar 獨立演進。

---

## 3. App 內貨源與本機 runtime 布局

```text
Cyder.app/Contents/Resources/
  engine-<label>.tar.xz              # 或 engine-archive.txt 指向的檔名
  engine-version.txt
  graphics/
    dxvk-1.10.3.tar.zst
    dxvk-version.txt                 # 1.10.3
    dxvk-artifact-sha256.txt
    dxmt-0.80.tar.zst
    dxmt-version.txt
    dxmt-artifact-sha256.txt

~/.cyder/runtime/
  Engines/wine-x86_64/               # 解壓後的 Wine + MoltenVK
    bin/wine
    lib/wine/x86_64-unix/libMoltenVK.dylib
    lib/wine/x86_64-unix/cxcompatdb.so # CompatDB policy plugin
    lib/dxvk  → 相對路徑 ../../../graphics/current-dxvk
    lib/dxmt  → ../../../graphics/current-dxmt
  graphics/
    dxvk/1.10.3/                     # 解壓內容（含 x86_64-windows/d3d11.dll）
    dxmt/0.80/
    current-dxvk  → dxvk/1.10.3
    current-dxmt  → dxmt/0.80

~/Library/Application Support/Cyder/bottles/shared/
  drive_c/windows/system32/winemetal.dll  # DXMT x86_64-windows PE
  drive_c/windows/syswow64/winemetal.dll  # DXMT i386-windows PE
```

`cyder-ensure-graphics.sh`：比對 sidecar version 與
`graphics/<name>/<ver>/.cyder-graphics-version`；不同才解壓。然後原子更新
`current-*`，把 engine `lib/<name>` 換成**相對** symlink，並以該次 DXMT
payload 的 `x86_64-windows/winemetal.dll`／`i386-windows/winemetal.dll`
覆蓋目前要啟動的 prefix（shared 或 per-game）的 `system32`／`syswow64`
對應檔案。`winemetal.so` 只留在
engine `lib/dxmt/x86_64-unix/`，不複製進 prefix。
在受管 `CYDER_ENGINES` 外若已是實體目錄，會拒絕 `rm -rf`。

---

## 4. 安裝時序（誰先誰後）

```mermaid
sequenceDiagram
  autonumber
  actor User
  participant App as Cyder.app
  participant L as cyder_launcher.sh
  participant E as ensure_shared_engine
  participant G as ensure_graphics
  participant M as migrate_graphics_prefix

  alt 開啟 Cyder.app（設定／遊戲庫）
    User->>App: 開 app
    App->>L: --ensure-engine-only
    L->>E: 比對 version + artifact SHA
    E-->>App: Engines/wine-x86_64
    App->>L: --ensure-graphics-only
    L->>G: 解壓 payload、更新 current-*、symlink、覆蓋 winemetal.dll
    L->>M: bottle 未在跑才還原舊拷入的 d3d*；保留 winemetal.dll
    Note over App,M: CYD-GFX-001 不擋進設定
  else Finder 開 .exe
    User->>App: 雙擊 exe
    Note over App: 不做 graphics 解壓／升級
    alt engine 或 bottle 未就緒
      App-->>User: 請先開 Cyder.app
    else 已就緒
      App->>L: --launch-exe（略過 ensure-graphics）
    end
  end
```

| 步驟 | 腳本／入口 | 條件 |
|------|------------|------|
| 1. 裝／升級 engine | `cyder_ensure_shared_engine` | version 不同，或同版但 SHA 不同 |
| 2. 裝／升級 graphics | `cyder_ensure_graphics` | Swift 先比對 bundled version 與 runtime `current-*` marker；只有版本不同才呼叫 shell |
| 3. 接線 | `lib/dxvk`、`lib/dxmt` → `current-*` | 只有在執行 ensure-graphics 時更新 |
| 4. DXMT PE gate | `cyder_ensure_dxmt_winemetal_prefix` | 將同版 64/32 位元 `winemetal.dll` 覆蓋 shared 或 per-game prefix；不複製 `winemetal.so` |
| 5. 遷移舊 bottle | `cyder_migrate_graphics_prefix` | 偵測舊 Cyder 拷入的 DXVK／DXMT PE；prefix 使用中則延後，且不刪 `winemetal.dll` |
| 6. Bootstrap bottle | `cyder_bootstrap_shared_prefix` | 開 Cyder 且 marker 未齊；**不再**把 DXVK 拷進 system32 |

`cyder_prepare_graphics_prefix` 在有 graphics 貨源時會先跑 ensure，再開 Cyder
時若 bundled version 與 runtime marker 相同，Swift 端會直接跳過
`--ensure-graphics-only`。`--launch-exe`
在選定 shared 或 per-game prefix 後也會執行同一個 preparation，確保舊 profile
不會因缺少 `winemetal.dll` 而直接失敗。若是首次建立 prefix，bootstrap 完成後會
再跑一次 ensure，補上建立前不存在、因此無法先安裝的 `winemetal.dll`。

Engine 大版本升級會保留 shared bottle；bootstrap marker 記錄 `engine=`，與目前引擎不同時**原地** `wineboot -u`（不清掉 marker、不整瓶重建）。圖形 payload 換版**不會**重做 bottle。需要乾淨 prefix 時用偏好設定「重建 Windows 遊戲環境」。

Health check 只驗證 Wine engine、prefix registry／kernel32 與最小 `cmd` probe，
不把可選的 DXVK／DXMT 缺失當成 Windows 環境損壞。圖形後端是否可用由
ensure-graphics 與啟動前 capability gate 個別檢查；DXMT 額外要求兩個 PE 架構的
`winemetal.dll`、`d3d11.dll`、`dxgi.dll` 及 Unix 端 `winemetal.so`。

---

## 5. 啟動時如何載入轉譯層

Bottle 的 `system32`／`syswow64` 維持 Wine 內建 `d3d*`／`dxgi`；唯一的 DXMT
例外是 `winemetal.dll`，它由 ensure-graphics 安裝同版 PE 作為 Wine loader
可見的對應模組。真正換成 DXVK／DXMT
是 **process-local**：Cyder 傳入環境變數，原始 CrossOver ntdll 的 loader hook 載入
`cxcompatdb.so`，再由 plugin 呼叫既有 loader primitive 完成 prepend。

```mermaid
sequenceDiagram
  autonumber
  participant S as settings.json
  participant Sh as cyder_apply_graphics_preference
  participant W as wine / ntdll
  participant C as cxcompatdb.so
  participant FS as ENGINE/lib/&lt;token&gt;

  S->>Sh: graphicsBackend=dxvk
  Sh->>Sh: 有 lib/dxvk/.../d3d11.dll？
  alt payload 在
    Sh->>W: CYDER_GRAPHICS_BACKEND=dxvk
    Sh->>W: DXVK_FRAME_RATE / DXVK_HUD 或 DXMT_CONFIG 限幀
  else 缺失
    Sh->>W: 不設 backend（等同 default）
  end
  W->>W: CYDER_GRAPHICS_BACKENDS_ROOT=engine 根
  W->>C: 讀 CYDER_GRAPHICS_BACKEND
  C->>C: validate backend path / PE / dependency
  C->>FS: root/lib/dxvk + MoltenVK
  alt 模組存在且已 stamp builtin
    C->>C: load-order "b" + prepend_dll_path
    C-->>W: 載入 DXVK PE（位址 ≠ Wine 內建）
  else 不可用
    C-->>W: 回退 wined3d
  end
```

| 變數 | 角色 |
|------|------|
| `CYDER_GRAPHICS_BACKEND` | `dxvk`／`dxmt`／`wined3d`／`d3dmetal`；一般 `default` 交給 CompatDB，兩個 MapleStory executable 的 `default` 由 launcher 依 macOS 版本解析 |
| `CYDER_GRAPHICS_BACKENDS_ROOT` | 設成 **engine 根**（`bin/wine` 的上一層），讓 `lib/%s` 與 MoltenVK 同一棵樹 |
| `CYDER_GRAPHICS_BACKEND_PATH` | 可選；直接指定 backend 目錄。`cxcompatdb.so` 會 canonicalize，檢查目前 PE machine、builtin signature、必要 DLL 與 host dependency，失敗回退 WineD3D |
| `CX_GRAPHICS_BACKEND` | 與上者同步，供既有 CrossOver 相容環境辨識；Cyder plugin 的主控制變數是 `CYDER_GRAPHICS_BACKEND` |
| `DXVK_FRAME_RATE`／`DXVK_HUD` | 僅手動 DXVK（60／120／144） |
| `DXMT_CONFIG` | 僅手動 DXMT；合併 `d3d11.preferredMaxFrameRate` |
| `CYDER_ACTIVE_GRAPHICS_BACKEND_PATH` | plugin 成功後寫入實際 canonical path，供診斷 log／子流程觀察 |

MapleStory 平台策略只在 `cyder_prepare_game_launch_settings` 知道實際 EXE 後
執行：macOS 15+ 優先 DXMT，舊版 macOS 使用 DXVK；payload capability gate
失敗時回退到另一個可用 backend，再由 `cxcompatdb.so` 做最後的模組驗證。

### `cxcompatdb.so` 的責任

- CrossOver 原始 ntdll 的既有 hook 載入它；Cyder 不 patch ntdll，也不改變 ntdll 的 loader mechanism。
- 直接使用 `CYDER_GRAPHICS_BACKEND_PATH` 時，檢查 canonical directory、owner／寫入權限、非 symlink、PE machine、`MZ`／`PE` header 與 `Wine builtin DLL` signature。
- 每個 backend 至少必須提供同一 machine 的 `d3d11.dll` 與 `dxgi.dll`；DXVK 另需 engine 的 MoltenVK，DXMT 需 `winemetal.so`，D3DMetal 需 GPTK `libd3dshared.dylib`。
- 對可用 DLL 設定 load-order `"b"`，再將 backend 目錄交給既有 `prepend_dll_path`；stamp 發生在 build／pack，不是啟動時。
- 成功 log 記錄 backend、PE machine 與實際 canonical path；拒絕時記錄輸入 path 與 WineD3D fallback。
- 它目前處理 current-process append arguments、DLL overrides 與 graphics backend；`set_env`、`unset_env`、executable replacement、WineD3D renderer records 會記錄 unsupported 並忽略，不應當成可用規則發布。

舊版已發布、未內含 `cxcompatdb.so` 的 engine 必須重新打包升級；不能藉由更新
app 端環境變數讓舊 engine 自動取得此 plugin。現行 pin 見
`config/cyder-engine-version.txt`。

---

## 6. 兩條啟動路徑對照

```mermaid
flowchart TD
  A[使用者動作] --> B{開 Cyder.app<br/>還是 Finder .exe？}
  B -->|Cyder.app| C[ensure-engine]
  C --> D[ensure-graphics + migrate]
  D --> E[設定／遊戲庫]
  E --> F[之後再啟動遊戲]
  F --> G[套用 settings → wine]
  B -->|Finder .exe| H{engine + bottle<br/>已就緒？}
  H -->|否| I[提示先開 Cyder.app]
  H -->|是| J[不升級 graphics]
  J --> K{current-* 與 symlink<br/>是否已存在？}
  K -->|否| L[該後端不可用 → default／WineD3D]
  K -->|是| G
```

Swift：`prepareEnvironmentAndShowSettings` 走完整 ensure；
`runPhasedLaunch`（Finder）只檢查 `environmentState`，**不**呼叫
`--ensure-graphics-only`。缺 payload 時軟提示，仍嘗試啟動。

---

## 7. 責任邊界

| 專案 | 擁有 |
|------|------|
| **cyder-wine-engine** | Wine／MoltenVK 建置、獨立 `cxcompatdb.so`、engine pack（排除圖形樹）、minOS；保留原始 CrossOver ntdll |
| **ogom（Cyder）** | DXVK／DXMT 編譯與 pack、ensure-graphics、設定 UI、CompatDB YAML、app 打包 |

本機 `install/wine-cx26_x86_64` 常是 ogom → engine 的 symlink；**pack／rebuild 仍應在 engine repo** 跑，以免 `.env` 與 minOS 旗標錯位。

---

## 8. 常見斷點

| 症狀 | 先查 |
|------|------|
| DXVK 沒有效果，像 default | Engine 是否含 `lib/wine/x86_64-unix/cxcompatdb.so`（`strings cxcompatdb.so \| grep CYDER_GRAPHICS_BACKEND_PATH`）；`CYDER_GRAPHICS_BACKEND` 是否真的是 `dxvk` |
| 選項灰掉 | 是否開過 Cyder.app 做 ensure；對應 backend DLL 與 MoltenVK／DXMT 依賴是否可讀 |
| prepend 仍落到 WineD3D | 檢查 `cxcompatdb` log 的 rejected path、PE machine／signature、MoltenVK／DXMT dependency；再確認 `WINEDEBUG=+loaddll` |
| Finder 一直用舊 DXVK | 預期：Finder 不升級；開一次 Cyder.app |
| `create-cyder-app` 失敗 | `dist/artifacts/graphics/` 是否 DXVK／DXMT 兩組 version／sha／tar 齊 |
| 圖形更新回 `process_inventory_unknown`（`CYD-GFX-001`／`CYD-REPAIR-001`），沒有 Wine 程序也一樣 | 看 deferred JSON 的 `evidence`（或直接跑 `CyderSwift --graphics-runtime-state`）：每行是一個無法確認的程序，只含 PID、kernel 短名稱與 errno。`path_errno=2`（ENOENT）是執行中被刪掉安裝資料夾（`brew upgrade`、App 自動更新）；`path_errno=3`（ESRCH）是執行檔所在卷宗已不存在（強制退出的 DMG、拔除的外接碟、斷線的網路或 FUSE 卷宗），此時 kernel 也拿不到簽章。這類程序只在 `/private/tmp/.wine-UID/server-*` 全部沒有活著的 wineserver（沒有 lock holder、socket 連不上）時排除，記錄為 `cleared … no_live_wineserver`；當機留下的 server 資料夾視為空。仍為 unknown 時，`evidence` 會多一行 `namespace …` 說明原因；整份程序清單讀不到（`inventory_unavailable`）時一律不排除 |
| 圖形更新曾中斷（強制結束、當機、斷電） | 不需手動處理。`.dxmt-update-in-progress`／`.dxmt-update-uncertain` 只在 `.dxmt-update.lock` 沒人持有時視為過期：沒有要改的東西就直接清掉；要改時在 lock 與 idle 證明下先把只剩 `.old-*` 的 `winemetal.dll` 放回、刪掉 `.new-*`、staging 與暫存連結，再重新比對 manifest。receipt 損毀或無法讀取時依序改讀 `.cyder-graphics-version`／`version`（前一筆可用就不讀後面的），都讀不到就重裝；只有讀得到且較新的版本會保留 |
| 修復／完全重設時圖形仍無法就地更新 | 修復與完全重設會設 `CYDER_GRAPHICS_REBUILD=1`（只在該函式內，一般啟動不會）。updater 先照常更新；若因本機安裝狀態而延後（`installed_version_newer`、`installed_verification_unknown`、`current_link_*`、`unexpected_graphics_link_type`、`linked_install_directory`、`prefix_file_type_unknown`、`verification_or_io_unknown`），就在 lock 與 idle 證明下把 `current-dxmt`、`dxmt/`、標記改名移到 `graphics/.dxmt-retired-*`（只留最新一組），引擎的 `lib/dxmt` 與 bottle 中不是一般檔案或無法讀取的 `winemetal.dll` 改名為旁邊的 `.retired-*`，再從 App 內貨源重裝；重裝失敗就把移走的東西放回。每組移走的東西在改名前先寫入 `.moves.json`，所以修復中途被中斷後，下一次失敗的修復也會把上一次移走的安裝放回。放回時一組只會整組放回或完全不動（`current-dxmt` 不會在它指向的安裝回來之前先回來），且和移走時一樣需要全域範圍、已驗證的貨源、真正的 `graphics` 資料夾、lock 與 idle 證明。結果只有在真的放回東西時才寫 `rolled_back`；有改名失敗或這次自己的東西放不回去時寫 `restore_incomplete`。發行者驗證或 manifest 沒通過時（即使原因同樣是 `verification_or_io_unknown`），什麼都不移動。`graphics` 資料夾不存在時會建立。Windows 程式執行中、無法確認程序、全域範圍、發行者驗證、貨源內容、引擎或 bottle 的資料夾是連結時不重建。`graphics` 本身是連結時也不動（DXVK 共用）。簽章 App 建立 bottle 時只在背景解壓 DXVK；DXMT 只經由 updater（有 lock 與 idle 證明）安裝。注意：修復會把較新版本的 DXMT 換回 App 內附的版本 |

驗證契約（不需開遊戲）：

```bash
bash tests/test-cyder-pack-graphics-payloads.sh
bash tests/test-cyder-ensure-graphics.sh
bash tests/test-cyder-graphics-prepend.sh

# engine 端 plugin／Wine runtime 測試
(cd ../cyder-wine-engine && bash tests/run.sh)
```

## 9. 搬移後的媒體 runtime

`cyder_apply_media_launch_environment` 在一般遊戲／啟動器啟動前，依實際
`engine_root` 設定程序環境，讓 launcher 建立的遊戲子程序一併繼承：

| 變數 | 引擎內位置 |
|------|------------|
| `GST_PLUGIN_PATH_1_0`、`GST_PLUGIN_SYSTEM_PATH_1_0` | `lib/wine/gstreamer-1.0` |
| `GST_PLUGIN_SCANNER` | `libexec/gstreamer-1.0/gst-plugin-scanner` |
| `GST_REGISTRY_1_0` | Cyder support 下 `Caches/gstreamer/registry-x86_64-<identity>.bin` |

GStreamer 的編譯預設仍可能指向建置機的 media install；打包時修正 dylib
依賴不會同步修正這些外掛探索路徑。此設定與 DXMT／DXVK／D3DMetal 的選擇無關，
不修改系統全域環境、bottle 設定或遊戲二進位檔。

只有引擎包含媒體 library、外掛目錄及可執行 scanner 時才啟用。缺少這些元件的
舊／minimal 引擎仍可啟動。明確指定的外部外掛／scanner 設定（包含空值與
unversioned aliases）會保留，不混用 bundled scanner；獨立指定 registry 也會保留。
快取 identity 依引擎路徑、版本與架構區隔；重複呼叫會清除之前由 Cyder 管理的值，
不清除呼叫者修改的值。快取目錄不可寫入時，保留外掛設定並使用 GStreamer 預設快取。
啟用啟動紀錄時可查看 `Media runtime`、bundled plugins／scanner 與 private registry。

相關問題：[繁中賽馬娘登入背景空白 #11](https://github.com/dspp779/CyderBits/issues/11)。
2026-10-29–30 的本機對照使用 Cyder012、M4／macOS 27.2、遊戲 2.18.6-10300：
DXMT 0.80 與 GPTK 4.0b3 在未指定媒體路徑時均為登入白底，指定路徑後均恢復背景影片；
GPTK 另已進入培育並顯示速度訓練動畫。這不代表原回報者的 M3 Pro／macOS 27.0
環境或完整比賽、所有首頁內容皆已驗證，也不應將登入白底推論為主要 3D 渲染失敗。
上游 DXMT v0.73 的登入影片修復不能取代此處的媒體外掛探索設定。

### 登入白底的受控診斷（2026-10-30）

同一份遊戲、bottle、引擎與 DXMT 0.80，兩組均使用各自新建的 private registry：
未設定媒體外掛路徑時，登入標題保留 logo／UI，但影片區域全白；使用本節 helper
啟動後，背景持續播放，兩次擷取可見不同影格。遊戲程序的紀錄由找不到 H.264
parser／decoder factory、`Failed to create winegstreamer transform`，變為建立
`h264parse` 與 `vtdec_hw`，實際影片 transform 協商出 1920×1088、I420、24 fps。
前一個 1920×1080 transform 是 Wine 的支援能力探測，不能當成影片尺寸。

另外以同一份 bundled GStreamer library 和全新 registry 做四組離線 factory 探測：

| 外掛路徑 | bundled scanner | `h264parse`／`vtdec_hw`／`videoconvert` | scanner 警告 |
|----------|-----------------|-------------------------------------------|--------------|
| 預設 | 預設 | 均找不到 | 無 |
| 指定 | 預設 | 均找到 | external plugin loader failed，退回程序內掃描 |
| 預設 | 指定 | 均找不到 | 無 |
| 指定 | 指定 | 均找到 | 無 |

因此此機重現的主因是外掛搜尋路徑；scanner 設定則避免掃描器回退。
兩組都使用新 registry，排除了只靠清除舊快取恢復的解釋。尚不能將此結論直接套用到
Issue #11 原回報機器，或其他不同媒體格式／遊戲版本。

精簡實機流程：在資料下載完成後，以相同登入畫面比較預設 DXMT 與媒體路徑修正；
記錄 Cyder／引擎／DXMT／遊戲版本和畫面是否持續播放。必要時只在該次啟動加入
`GST_DEBUG=2,WINE:4`，從遊戲程序的紀錄確認 factory、caps 與 transform 錯誤。
診斷原檔可能混有啟動器資訊，回報時只擷取上述媒體行及不含帳號的畫面；先依 PID
區分程序，另一個程序的 H.264 **encoder** 探測失敗不能視為登入影片 decoder 失敗。
若 factory 已找到但仍白底，再保持媒體環境相同、換 WineD3D 或可用的 D3DMetal
進行呈現路徑對照，並確認實際載入的後端；不要預設切換後端能解決。

不需遊戲的回歸測試：

```bash
bash tests/test-cyder-media-environment.sh
```

測試涵蓋搬移、中文與空白路徑、引擎切換、自訂設定，以及 launcher 子程序環境繼承。
發行前仍應對最終搬移後的引擎補做實際影片解碼／轉換測試；factory 存在或檔案齊全
本身不等於所有媒體格式均可播放。現有 full-video 未啟用 libav，`avdec_h264` 缺少
不能單獨判定 H.264 播放失敗；應同時確認可用的 `vtdec` 路徑。

## 相關文件

- [圖形後端（使用者選項）](cyder-graphics-backends.zh-TW.md)
- [DXVK 編譯備忘](build-dxvk.zh-TW.md)
- [Wine engine 專案邊界](cyder-wine-engine-project.md)
- [CompatDB 維護](cyder-compatdb.zh-TW.md)
- [腳本參考](scripts.md)
