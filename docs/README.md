# 文件索引

> 專案根目錄：[README.md](../README.md)（English · **CyderBits**）· [README.zh-TW.md](../README.zh-TW.md)（繁中）

**CyderBits**（本 repo）目前主要是應用層：Cyder 啟動器、遊戲庫與打包器。實際執行 Windows `.exe` 的 Wine 核心在 [cyder-wine-engine](https://github.com/dspp779/cyder-wine-engine)。**Cyder** — 一鍵啟動 `.exe`；**CyderBits.app** — 包裝 `.exe` 為 game `.app`。

## 發布資訊

| 文件 | 說明 |
|------|------|
| [CHANGELOG.md](../CHANGELOG.md) | 各版本變更摘要（Keep a Changelog 格式） |
| [release-notes-guide.md](release-notes-guide.md) | 發佈說明的撰寫格式與參考 |
| [release-pipeline.zh-TW.md](release-pipeline.zh-TW.md) | **測試／正式通道**、引擎 pin、`release-cyder.sh`、檢查清單 |
| [release-signing.zh-TW.md](release-signing.zh-TW.md) | Developer ID 匯入、notary profile、手做公證步驟 |
| [component-integrity.zh-TW.md](component-integrity.zh-TW.md) | 逐檔元件清單、唯讀完整性診斷、信任邊界與離線測試 |
| [dxmt-digest-update.zh-TW.md](dxmt-digest-update.zh-TW.md) | DXMT 0.80 同版 digest／簽章政策更新、閒置切換、離線回歸與測試包 |

| 版本 | 文件 | 重點 |
|------|------|------|
| 0.16.0（規劃中） | [範圍候選](releases/next.md) | 草稿，範圍未定：新楓之谷卡頓量測（D0–D6）、0.15 留下的實機確認、程式控制第三階段、DXMT resource lab |
| 0.15.1 | [繁中](releases/v0.15.1.md) · [English](releases/v0.15.1.en.md) · [範圍與驗收](releases/plan-0.15.0.md) | Cyder014（未變更）；Intel 內顯黑畫面修正（關閉 MoltenVK MTLHeap）、舊版更新後的圖形更新／修復（#34）、macOS 12–15 遊戲庫按鈕 |
| 0.15.0 | [繁中](releases/v0.15.0.md) · [English](releases/v0.15.0.en.md) · [範圍與驗收](releases/plan-0.15.0.md) | Cyder014、**需要 macOS 12+**；Cities: Skylines II、新楓之谷 WZ 預讀、DXMT GPU 檢查、啟動偵測修正、程式控制（結束／強制結束、結束結果） |
| 0.14.1 | [繁中](releases/v0.14.1.md) · [English](releases/v0.14.1.en.md) | Cyder013 相容性修正重包、啟動更快更清楚；保留 macOS 10.15／11 支援 |
| 0.14.0 | [繁中](releases/v0.14.0.md) · [English](releases/v0.14.0.en.md) | 正式版：Cyder013、退出與停止環境分離、每遊戲 cnc-ddraw、DXVK 黑色貼圖修正；**最後支援 macOS 10.15／11** |
| 0.13.2 | [繁中](releases/v0.13.2.md) | 正式版：引擎升級原地更新環境、DXVK 的 MoltenVK 偏好設定 |
| 0.13.1 | [繁中](releases/v0.13.1.md) | 正式版：Cyder012、雙版本 MoltenVK、Apple Silicon Rosetta 安裝 |
| 0.13.0 | [繁中](releases/v0.13.0.md) | 正式版：首次開機加速、不預裝 Mono/Gecko、偏好設定預設入口、.msi／.bat／.lnk／.reg／mac 捷徑、Retina 預設關、無聲失敗提示 |
| 0.12.0 | [繁中](releases/v0.12.0.md) | 正式版：LaunchGroup 選單列、winemenubuilder 遊戲庫圖示、語系選單、捷徑名稱、UI 開啟時顯示 Dock |
| 0.11.1 | [繁中](releases/v0.11.1.md) | 正式版：gamaniagames://、URI 協定清單、open -n file URL、URI 冷啟動不開偏好設定 |
| 0.10.1 | [繁中](releases/v0.10.1.md) | 測試版：強制結束液面動畫、MapleStory WZ adaptive cache、release tooling、manifest／遊戲庫測試與文件更新；process monitor 排定 0.11.0 |
| 0.10.0 | [繁中](releases/v0.10.0.md) | Cyder010、DXVK／DXMT 圖形後端、單一選單列 instance、設定與啟動診斷收斂（已發布） |
| 0.9.5 | [繁中](releases/v0.9.5.md) | Cyder009（QDO optnone）、高解析度預設開啟、啟動檢查文案 |
| 0.9.4 | [繁中](releases/v0.9.4.md) | 雙字體取代選項收斂、顯示相關預設值修正 |
| 0.9.3 | [繁中](releases/v0.9.3.md) | Cyder008（A6、free_async_queue、MoltenVK shim）、macOS 11 UI、Bash 單一路徑與啟動錯誤提示 |
| 0.9.2 | [繁中](releases/v0.9.2.md) | 同版引擎升級也會套用 MoltenVK wait-poll shim；其餘同 0.9.1 |
| 0.9.1 | [繁中](releases/v0.9.1.md) | MoltenVK wait-poll shim overlay（DXVK Ports 洩漏）；引擎仍 Cyder007 |
| 0.9.0 | [繁中](releases/v0.9.0.md) · [English](releases/v0.9.0.en.md) | CX26.3 Cyder007（wineserver／DXVK／minOS 10.15）、診斷 preamble、test／release 發佈通道 |
| 0.8.3 | [繁中](releases/v0.8.3.md) · [English](releases/v0.8.3.en.md) | CX26.3 Cyder006：x86_64 stack walk／unwind 相容性修正 |
| 0.8.0 | [繁中](releases/v0.8.0.md) · [English](releases/v0.8.0.en.md) | 圖形後端偏好（WineD3D/DXVK/D3DMetal）、共用 DXVK、GPTK 本機安裝 |
| 0.7.0 | [繁中](releases/v0.7.0.md) · [English](releases/v0.7.0.en.md) | CrossOver bottle 隔離、cabextract、新 App 圖示、MapleStory OEM flavor |
| 0.6.0 | [繁中](releases/v0.6.0.md) · [English](releases/v0.6.0.en.md) | CX26.3 Cyder004、10.15 runtime dylib、Winetricks、直接 provision、legacy UI、動態 argv、簽署路徑 |
| 0.5.0 | [繁中](releases/v0.5.0.md) · [English](releases/v0.5.0.en.md) | 省電模式、遊戲庫、每遊戲設定與新 App 圖示 |
| 0.4.0 | [release note](releases/v0.4.0.md) | 初始化可靠性、Shared/Golden template 與設定相容性 |
| 0.3.0 | [release note](releases/v0.3.0.md) | 錯誤診斷、session log、啟動可靠性與 Universal App |

## 使用指南

| 文件 | 對象 | 內容 |
|------|------|------|
| [project-development-dashboard.zh-TW.md](project-development-dashboard.zh-TW.md) | 開發 / 維護 | **專案開發狀態 dashboard**：待開發、已知錯誤、程序管理、MapleStory OEM、每遊戲設定與優先級 |
| [cyder.md](cyder.md) | 一般使用者 | Cyder 啟動器：開 `.exe`、SharedPrefix、bootstrap |
| [cyder-gamaniagames-url-handler.zh-TW.md](cyder-gamaniagames-url-handler.zh-TW.md) | 開發 / 設計 | gamania Games Manager 的 `gamaniagames://` 偵測、使用者同意、macOS URL handler 與 GGMWebStart.exe 啟動流程 |
| [cyder-session-process-monitoring.zh-TW.md](cyder-session-process-monitoring.zh-TW.md) | 開發 / 設計 | 選單列 session、Steam helper、同 prefix 多程式與 process monitor 設計 |
| [superpowers/specs/2026-11-20-program-control-design.md](superpowers/specs/2026-11-20-program-control-design.md) | 開發 / 設計 | 玩家角度的程式控制：狀態文字、結束與強制結束皆需確認、Steam 相依警告、遊戲庫按鈕；不需修改 engine |
| [cyder-graphics-backends.zh-TW.md](cyder-graphics-backends.zh-TW.md) | 一般使用者 | 圖形後端（WineD3D/DXVK/D3DMetal）、GPTK 安裝、DXVK 限幀 vs VSync |
| [cyder-compatdb.zh-TW.md](cyder-compatdb.zh-TW.md) | 開發 / 發布 | CompatDB 架構、Engine 重包判斷、YAML 規則新增與本機測試 |
| [cyder-wine-engine-project.md](cyder-wine-engine-project.md) | 開發 / 發布 | 應用層 vs Wine 核心邊界；[cyder-wine-engine](https://github.com/dspp779/cyder-wine-engine) manifest 契約與 Cyder 匯入流程 |
| [upstream-prs/README.zh-TW.md](upstream-prs/README.zh-TW.md) | 開發 / upstream | 各 Wine patch 的 PR dossier、重現方式、嚴重性、完整修正／workaround 判定與提交順序 |
| [cyderbits.md](cyderbits.md) | 一般使用者 | CyderBits 打包器：建立 game `.app`、選項與疑難排解 |
| [development-testing.md](development-testing.md) | 開發 / 驗證 | **開發與測試指南**：`tests/run.sh`、測試版建置、何時需要 Developer ID／公證、實機點選與遊戲驗證 |
| [launch-detection.md](launch-detection.md) | 開發 / 驗證 | Cyder 如何判斷啟動的程式已開始執行：視窗層級、啟動器先結束、Wine 背景程式清單，以及何時顯示 `CYD-WIN-002`（英文） |
| [build-records/](build-records/) | 開發 / 發行 | 各版建置紀錄：commit、引擎、zip 雜湊、公證與驗證結果 |
| [bluecg.md](bluecg.md) | 開發 / 驗證 | BlueCG 自建 Wine、執行、高解析度與已知問題 |
| [games/bluecg/testing.md](games/bluecg/testing.md) | 開發 / 驗證 | BlueCG 測試步驟：透過 Cyder.app（cnc-ddraw、多開）與直接用引擎的兩條路徑 |
| [wine-configure-options.md](wine-configure-options.md) | 開發 / 建置 | Wine `configure` 旗標說明與老遊戲取捨 |
| [build-dxvk.zh-TW.md](build-dxvk.zh-TW.md) | 開發 / 建置 | DXVK 1.x 工具鏈；2.x 暫停發布與待開發備忘 |
| [cyder-graphics-runtime-pipeline.zh-TW.md](cyder-graphics-runtime-pipeline.zh-TW.md) | 開發 / 發布 | 引擎安裝、圖形 payload、CompatDB prepend 的步驟關係與圖 |
| [maplestory-classic-cx26-frame-walk-debug.md](maplestory-classic-cx26-frame-walk-debug.md) | 開發 / 除錯 | 新楓之谷經典版登入卡住：Wine 11.1–11.14 對照、CX26 NTDLL 修補、增量編譯與完整驗收 |
| [games/maplestory/grap-core64-residual-process-analysis.md](games/maplestory/grap-core64-residual-process-analysis.md) | 開發 / 除錯 | 經典版離場 grap-core QDO livelock、Cyder009 optnone bandage |
| [games/maplestory/maplestory-classic-ngs-x-grap-architecture.md](games/maplestory/maplestory-classic-ngs-x-grap-architecture.md) | 開發 / 研究 | NGS-X／GRAP 元件架構與 IPC |
| [bluecg-winemac-resize-black-screen.md](bluecg-winemac-resize-black-screen.md) | 開發 / 追蹤 | BlueCG 視窗縮放黑屏的背景、A6 正式解法矩陣與歷史調查 |
| [bluecg-winemac-runtime-comparison.md](bluecg-winemac-runtime-comparison.md) | 開發 / 比較 | baseline、A2、A4、A6 的功能／畫質／風險矩陣 |
| [bluecg-winemac-experiments.md](bluecg-winemac-experiments.md) | 開發 / 歷史 | A1–A6-R5 的逐步實驗與失敗邊界 |
| [bluecg-winemac-a6-engine.md](bluecg-winemac-a6-engine.md) | 開發 / 發布 | A6 最終 patch、Cyder003 驗收 artifact（現行 Cyder008 已正式納入） |
| [bluecg-winemac-a2-engine.md](bluecg-winemac-a2-engine.md) | 開發 / 歷史 | A2 guard-only artifact；非 Retina 對照 |
| [scripts.md](scripts.md) | 開發者 | `scripts/` 腳本一覽與依賴關係 |

## 依遊戲整理的問題文件

| 遊戲／主題 | 內容 |
|------|------|
| [games/compatibility-matrix.md](games/compatibility-matrix.md) | 📋 **遊戲相容性矩陣**：所有已測試單機與線上遊戲狀態、參數與 workaround 總表 |
| [games/](games/README.md) | 依遊戲與問題類型的總入口 |
| [games/bluecg/](games/bluecg/README.md) | BlueCG 縮放根因、單／三開 HALFTONE／GPU 成本、cnc-ddraw 色深／色彩／無邊框與官方 ☰ 選單；含實驗／產品狀態及未完成項目 |
| [games/bluecg/audio/midi-underrun.md](games/bluecg/audio/midi-underrun.md) | `dmsynth underrun` 的觀察、判定與診斷計畫 |
| [games/age-of-empires-rosetta-wine-stutter-research.zh-TW.md](games/age-of-empires-rosetta-wine-stutter-research.zh-TW.md) | 世紀帝國 II／IV 的 Rosetta、Wine 例外處理與 CrossOver 卡頓研究 |
| [games/pikachu-volleyball/](games/pikachu-volleyball/README.md) | 皮卡丘排球的 MSync／ESync 與 runtime 路徑空白問題 |

## 已實作 workaround

- [workarounds/](workarounds/README.md) — 字體預設、RetinaMode、BlueCG A6 與遊戲相容性 workaround 的索引

## 設計與計畫（superpowers）

歷史決策與細部規格，實作時以程式碼為準；若與腳本行為不一致，請更新對應文件。

| 文件 | 主題 |
|------|------|
| [superpowers/specs/2026-07-03-bluecg-wine-build-design.md](superpowers/specs/2026-07-03-bluecg-wine-build-design.md) | BlueCG 自建 Wine 總設計 |
| [superpowers/plans/2026-07-03-bluecg-wine-build.md](superpowers/plans/2026-07-03-bluecg-wine-build.md) | 實作計畫與任務 |
| [superpowers/specs/2026-07-04-bluecg-wine-build-plan-revision-design.md](superpowers/specs/2026-07-04-bluecg-wine-build-plan-revision-design.md) | 計畫修訂 |
| [superpowers/specs/2026-07-04-mac-retina-hires-design.md](superpowers/specs/2026-07-04-mac-retina-hires-design.md) | Mac Retina 高解析度 registry |
| [superpowers/specs/2026-07-04-portable-app-packaging-design.md](superpowers/specs/2026-07-04-portable-app-packaging-design.md) | 可攜 Wine / app 打包 |
| [superpowers/specs/2026-07-04-cyder-mvp-design.md](superpowers/specs/2026-07-04-cyder-mvp-design.md) | Cyder MVP 決策摘要 |
| [superpowers/specs/2026-07-05-cyder-cyderbits-split-design.md](superpowers/specs/2026-07-05-cyder-cyderbits-split-design.md) | Cyder / CyderBits 產品分流 |
| [superpowers/plans/2026-07-05-cyder-launcher-phase1.md](superpowers/plans/2026-07-05-cyder-launcher-phase1.md) | Cyder 執行器 Phase 1（已完成） |
| [superpowers/specs/2026-07-06-wine-engine-slim-design.md](superpowers/specs/2026-07-06-wine-engine-slim-design.md) | **Wine Engine 瘦身** — CrossOver configure、runtime install 與 symbols 設計 |
| [superpowers/plans/2026-07-06-wine-engine-slim-phase1.md](superpowers/plans/2026-07-06-wine-engine-slim-phase1.md) | Engine 瘦身 Phase 1：configure profiles 與 runtime artifact |
| [superpowers/specs/2026-07-06-cyderbits-bash-design.md](superpowers/specs/2026-07-06-cyderbits-bash-design.md) | **CyderBits Bash 化** — 打包器 / game app 去 Python |
| [superpowers/plans/2026-07-06-cyderbits-bash-phase1.md](superpowers/plans/2026-07-06-cyderbits-bash-phase1.md) | CyderBits Bash 化 Phase 1 實作計畫 |
| [superpowers/plans/2026-07-15-cyder-initialization-multigame-power.md](superpowers/plans/2026-07-15-cyder-initialization-multigame-power.md) | Cyder 初始化可靠性、每遊戲 Profile／Bottle、Sync 隔離與省電模式任務切分 |
| [superpowers/specs/2026-08-11-cyder-dxvk2-graphics-backend-design.md](superpowers/specs/2026-08-11-cyder-dxvk2-graphics-backend-design.md) | **DXVK 2（待開發）** 歷史設計與 capability 研究 |
| [superpowers/plans/2026-08-11-cyder-dxvk2-graphics-backend.md](superpowers/plans/2026-08-11-cyder-dxvk2-graphics-backend.md) | **DXVK 2（待開發）** 歷史實作計畫，暫不進目前 release |
| [superpowers/plans/2026-07-27-cyder-compatdb-runtime.md](superpowers/plans/2026-07-27-cyder-compatdb-runtime.md) | CompatDB runtime 開發計劃、工作分配與 closure review |

## 未來開發路線

以下為已文件化、尚未全部實作的優先方向；細節以各 spec / plan 為準。

| 路線 | Phase | 目標 | 狀態 | 文件 |
|------|-------|------|------|------|
| **Wine Engine 瘦身** | 1 | CrossOver configure profiles、`install-lib`、split/strip debug symbols | 待實作 | [design](superpowers/specs/2026-07-06-wine-engine-slim-design.md) · [plan](superpowers/plans/2026-07-06-wine-engine-slim-phase1.md) |
| **Wine Engine 瘦身** | 2 | 依量測決定能力精簡與 classic／modern flavors | 待調查 | 同上 spec §6 |
| **Wine Engine 瘦身** | 3 | 壓縮 artifact 與 symbols 分離／按需交付 | 可選 | 同上 spec §6 |
| **CyderBits Bash 化** | 1 | 打包器 + game launcher 改 shell；icon 保留 `extract-exe-icon.py` | 待實作 | [design](superpowers/specs/2026-07-06-cyderbits-bash-design.md) · [plan](superpowers/plans/2026-07-06-cyderbits-bash-phase1.md) |
| **CyderBits 重構** | 2 | Bottle 進 game `.app`、APFS CoW template | 待實作 | [split design](superpowers/specs/2026-07-05-cyder-cyderbits-split-design.md) §Phase 2 |
| **Cyder 生態** | 3 | 容器管理 UI、多引擎切換、加入最愛 | 構想 | 同上 §Phase 3 |

**CyderBits 背景：** `Cyder.app` 已純 shell；`CyderBits.app` 仍 `python3 cyder_create_game_app.py`，產出的 game `.app` 亦內嵌 Python 讀 `meta.json`。Bash 化後對齊 Cyder 模式，僅 PE icon 抽取保留小型 `extract-exe-icon.py`（`winemenubuilder -t` / `sips` 直接讀 exe 不可行）。

**Engine 瘦身背景：** 原始無瘦身 CX26 install tree 解壓約 1.1 GB（未 strip 前 tar.xz 約 162 MB）。經由 PE DWARF debug symbols 剝除 (`scripts/strip-wine-install.sh`) 與 release 處理後，最新版引擎 (Cyder004) 打包壓縮檔 (`.tar.xz`) 已降至約 **55 MB**，解壓後的 runtime 降至約 **423.3 MB**，打包後的 `.app` 僅約 **61 MB**。Sikarugir 加上 Frameworks 後超過 1 GB，因此不再作尺寸／allowlist 基準。瘦身策略採 CrossOver configure profiles、`llvm-strip` 偵錯符號剝除及 media stack 精簡；**須保留 `mscoree.dll`**（BlueLauncher .NET）。詳細實測數據見 [cyder-runtime-size-study.md](cyder-runtime-size-study.md)。

## 其他

- [../patches/README.md](../patches/README.md) — 選用 Wine 原始碼 patch

- [GameToMac 與新楓之谷 pipeline 卡頓研究](games/gametomac-maplestory-pipeline-study.zh-TW.md) — 本機安裝結果、原始碼機制與 DXMT archive 實驗。
