# 0.16.0 規劃

> 更新：2026-12-27
> 狀態：**草稿。** 已納入：A 的 D0、D6、E2（[#15](https://github.com/dspp779/CyderBits/issues/15)）（2026-12-17），F 介面改進（已合併到 `main`），以及 G1（[#62](https://github.com/dspp779/CyderBits/issues/62)，2026-12-27）。進度見下方清單。其餘是候選項目，列入不代表會做或會出貨；要做哪些由維護者決定，每項仍需通過驗收才進 release note。上一版的規劃與紀錄見 [0.15.0 規劃](plan-0.15.0.md)（含 0.15.1）。

固定前提：

- 需要 macOS 12 以上（0.14 系列是最後支援 macOS 10.15／11 的版本）。
- 引擎目前是 `CX26.3.0-W11-Cyder014`；DXVK 1.10.3、MoltenVK 1.4.2、DXMT 0.80。
- DXVK 2 在通過遊戲實測前不出貨。

## 0.16.0 進度

已納入的項目，完成一項勾一項；細節與驗收見各區表格。

- [ ] A／D0：以 0.15 正式 engine 重做新楓之谷首次命中基準（DXMT、DXVK、D3DMetal；WZ 最佳化開／關；每格 3 次冷啟動）。六格各 3 次已量完，但用的是關閉新功能的測試 engine；正式 engine 只在 DXMT 對照 1 次（365 ms，相符），是否算完成待維護者決定
- [x] A／D6：「進地圖後先打一隻怪」寫進[玩家指南](../games/maplestory/macos-player-guide.md)與設定頁 MapleStory 區的說明（Cyder 沒有逐遊戲的提示畫面）
- [ ] A：依 D0 結果決定 D1–D5 做哪些。D0 顯示讀取仍是主要部分，D1、D2 已實作並實測（尚未合併）；是否出貨、D2 是否預設開啟待維護者決定
- [ ] E2／[#15](https://github.com/dspp779/CyderBits/issues/15)：取得回報環境（macOS／晶片、Cyder 與 engine 版本、客戶端版本、最後正常日期、模式、Retina／DPI、場景）
- [x] E2：同遊戲檔、同場景做 `gl → no3d → gl` A/B/A，單開與三開；記錄各程序 CPU 與幀時間中位數、P95／P99、長幀（[2026-12-18 報告](../games/bluecg/renderer-gl-vs-gdi-2026-12-18.zh-TW.md)）：實際順序為 no3d → gl → no3d
- [x] E2：確認實際載入的 `ddraw.dll` 與 renderer；檢查畫質、縮放、Alt+Enter、最小化／還原（[2026-12-18 報告](../games/bluecg/renderer-gl-vs-gdi-2026-12-18.zh-TW.md)）：renderer 由每個遊戲程序的 log 證實；放大只測到約 1.1×
- [ ] E2：依結果決定是否以 CompatDB `wined3d_renderer: gdi` 套用，並回覆 #15
- [x] F5、F6：已合併並在測試版確認（[#44](https://github.com/dspp779/CyderBits/pull/44)、[#45](https://github.com/dspp779/CyderBits/pull/45)）
- [x] F7：已合併（[#51](https://github.com/dspp779/CyderBits/pull/51)），有自動測試；2026-12-21 已在測試版畫面上確認
- [x] F1–F4：完成（2026-12-27 維護者決定）。不逐版測 macOS 12–15 與 Intel Mac，**這些環境沒有測過**；改以讀程式碼確認按鈕不依賴系統預設樣式（[#37](https://github.com/dspp779/CyderBits/pull/37) 的問題），`test-cyder-button-bezel` 通過（20 個按鈕）
- [ ] G1／[#62](https://github.com/dspp779/CyderBits/issues/62)：`gamaniagames://` 改由「加入 macOS 應用程式」產生的 App 宣告，Cyder.app 不再固定宣告
- [ ] 發布：release note 只寫已驗收的項目

## 範圍（候選）

### A. 新楓之谷卡頓（[#22](https://github.com/dspp779/CyderBits/issues/22)、[#25](https://github.com/dspp779/CyderBits/issues/25)）

2026-12-17：A 先推進 D0（量測基準）與 D6（玩家提示）；D1–D5 仍為候選，依 D0 的結果再決定。

2026-12-28：D0 結果與 D1、D2 的實測（第一次命中時，超過 33.4 ms 的空窗合計，每格 3 次以上的中位數；M4、同角色同地圖）：

| 後端 | 最佳化關閉 | 0.15 的做法 | D1＋D2 |
|---|---:|---:|---:|
| DXMT | 612 ms | 364 ms | 134 ms |
| DXVK | 722 ms | 421 ms | 259 ms |
| D3DMetal | 654 ms | 416 ms | 152 ms |
| DXMT，進圖後閒置約 140 秒 | 未測 | 526 ms | 186 ms |

只開 D1（DXMT）為 275 ms。D1＋D2 欄是 6–8 次的中位數（12-28 夜間補測後，由 110／234／151 修正而來；只看補測那一批是 158／309／153）。剩下的部分是主執行緒上的 CPU 工作，其中可能有一半是首次轉譯（推論）。各次數值、做法與限制見[現況文件](../games/maplestory/stutter-status-and-direction.md)。

**已知限制**：第一次觸發「攻擊無效」（環繞光環）仍會停約半秒（DXMT 實測三次：481、537、約 434 ms；三次都是 D1＋D2 全開），之後不再停。時間花在遊戲主程式自己的運算，不是讀檔，D1、D2 都無法改善。Windows 是否也停頓尚未實測。

依據：[新楓之谷卡頓：現況與方向](../games/maplestory/stutter-status-and-direction.md)（英文，含量測方法、證據與完整理由）。下表只摘要；D0 決定 D1–D3 是否值得做。

| 項目 | 內容 | 目前狀態 | 驗收 |
|---|---|---|---|
| D0 | 以 0.15 正式 engine 重做首次命中基準：先 DXMT，再 DXVK、D3DMetal；WZ 讀取最佳化開／關；每格至少 3 次冷啟動、交替執行 | **已納入（2026-12-17 維護者決定推進 A）**；不需改程式，工具已有 | 各後端的最長 Present 空窗與低於約 30 fps 的總時間各有中位數；判斷 0.15.0 對預設後端（DXMT）是否有幫助、剩下多少 |
| D1 | engine WZ cache 後續（#25）：read-ahead 模式下 256 KiB 補讀視窗、命中時省去兩次 `lseek`、在全域 mutex 外補讀 | **已實作、未合併**（2026-12-28）：命中時不再呼叫 `lseek`，跟著既有的 WZ 最佳化設定；256 KiB 視窗與 mutex 外補讀未做，D2 之後已無必要 | engine patch 與測試；遊戲 A/B 中位數 |
| D2 | 學習式命中路徑預讀（只改 App）：記錄首次命中讀取的範圍，遊戲視窗出現後以低優先權讀取並定期重新觸碰 | **已實作、未合併**（2026-12-28）：改在 engine 內做，設定「預先讀取第一次打怪的資料」，預設關閉；未讀的部分鎖在記憶體，上限 128 MB。遊戲更新後第一次需重新學習；8 GB Mac 未測 | 預設關閉的設定；開／關中位數；登入、持續遊玩、結束正常 |
| D3 | DXMT 首次使用的 CPU 成本：完成 DXMT resource lab（見 [D 區](#d-dxmt-資源建立與繪圖卡頓候選)），以其計時量測真實首次命中 | 候選；**D0 確認 DXMT 的停頓不是讀取才做** | 見 D 區驗收條件 |
| D4 | 舊款 Intel Mac 走圖卡頓：先量測。走一段固定路線（例如弓箭手村），開 DXVK HUD `compiler,pipelines,frametimes`，WZ 最佳化開／關 | 候選；不需改程式；從未量測 | 可重現的路線與幀時間，並說明原因（pipeline 編譯、紋理上傳或磁碟）；之後的修改另列項目 |
| D5 | 技能特效的讀取範圍：對兩、三個技能做同樣的 `cache_fill` 擷取 | 候選；不需改程式 | 判斷 D1／D2 是否也涵蓋技能 |
| D6 | 玩家提示：「進地圖後先打一隻怪」寫進玩家指南與遊戲提示 | **已納入（2026-12-17）**；幾分鐘 | 文件更新；目前唯一對 CPU 部分有量測根據的做法 |

不計畫做：啟動時整檔預讀、更多 Skill／Effect 範圍預熱、`FAST_HIT`、行程內預熱（已證實預熱到錯的資料）；以切換後端當作修正（三種後端都會停頓）；Rosetta 下遊戲本身多出的約 170 ms（只有 ARM64 Wine + FEX 這類長期研究能改變）。

目標以量測呈現，不承諾百分比：任何新修改（D1、D2、D3）都放在設定或開關後面，並附開／關中位數。

### B. 0.15 留下的項目

| 項目 | 內容 | 目前狀態 | 驗收 |
|---|---|---|---|
| B1 | [#7](https://github.com/dspp779/CyderBits/issues/7)：Iris Plus 640（macOS 13）以 0.15.1 確認黑畫面與閃爍都已解決 | 2026-12-09 已請回報者測試；0.15.1 只在 HD Graphics 630 上驗證（手動設定同一變數） | 回報者確認，或附上 `last-launch.log` 再處理；確認後關閉 #7 |
| B2 | [#23](https://github.com/dspp779/CyderBits/issues/23)：macOS 26 的 `wineboot` Segmentation fault（0.15.0 規劃的 B3） | 推測已由 Cyder014 修正，未驗證；2026-12-09 已請回報者測試 0.15.1 | macOS 26 上建立 Windows 環境成功（回報者或自有機器） |
| B3 | Intel Mac 上強制結束一款真實遊戲（0.15.0 規劃的 B2） | Apple Silicon 已測；Intel 未測 | wineserver 不當掉、下一次啟動正常 |
| B4 | [#34](https://github.com/dspp779/CyderBits/issues/34)：舊版更新後的圖形更新與「修復」 | 0.15.1 已修（[#35](https://github.com/dspp779/CyderBits/pull/35)），只在 Apple Silicon 以人為破壞的環境測過；App 內「修復」按鈕、Intel Mac 未實測。#35 不宣稱修好回報者的情況：仍無法清除時，紀錄會寫出阻擋的程序。2026-12-17：0.16.0 沒有相關修改；[已請回報者以 0.15.1 重測](https://github.com/dspp779/CyderBits/issues/34#issuecomment-7800193990) | 回報者確認，或在 Intel Mac 走一次 App 內「修復」 |
| B5 | 啟動偵測不計入在其他桌面空間或已縮小的視窗（[launch-detection.md](../launch-detection.md)） | 已列為已知限制 | 決定是否處理；處理則需這兩種情況的測試 |
| B6 | 發行模式完整測試中 `test-cyder-window-native` 在桌面使用中時因視窗未取得焦點而失敗 | 0.15.0、0.15.1 都遇到；`main` 上同樣失敗 | 測試在非閒置的 Mac 上也穩定，或明確標示需閒置環境 |

### C. 程式控制第三階段

依據：[程式控制設計](../superpowers/specs/2026-11-20-program-control-design.md)「Phase 3 measurements and decision」。第一、二階段已在 0.15.0 完成；第三階段只有下表 C1 一項，沒有其他待辦。開始前需維護者決定是否預設開啟，並先量測開啟追蹤時的幀時間。

| 項目 | 內容 | 目前狀態 | 驗收 |
|---|---|---|---|
| C1 | 以 Wine 的 `+process` 追蹤取得程式名稱與啟動器／子程序的分組：同名程式可分別結束，Steam 內啟動的遊戲有自己的一列 | 未實作。2026-11-20 量測：輸出量大（Steam 約 124 行／秒）且無法只留程式啟動，Cyder 需即時讀取 | 預設開啟前需維護者決定，並先量測開啟時的幀時間 |

### D. DXMT 資源建立與繪圖卡頓（候選）

> 自 [0.15.0 規劃](plan-0.15.0.md) 移入，內容為 2026-10-03 的紀錄；是 A 區 D3 的基礎。第一階段已實作並完成建置與 CPU 測試，GPU 與遊戲驗收未執行。
>
> 2026-12-17：10-03 阻擋 GPU 驗收的原因（本機無法執行 x86_64 程式）已不存在：今天以 Developer ID 測試版在本機啟動 Steam（x86_64 Wine）成功。下一步是 resource lab 第一階段的 GPU 驗收（見下方驗收條件）。工作順序與待辦見下方「預計工作與順序」；分析與工具在 engine repo：`docs/maplestory-dxmt-resource-cpu-submit-study.zh-TW.md`、`tools/dxmt-resource-lab/`、`tools/dxmt-resource-study/`。

目標是降低首次使用圖形資源時的 CPU 配置、資料上傳與提交等待成本，並修正已重現的初始化資料遺失。引擎與 renderer 修改在 sibling `cyder-wine-engine` 完成；Cyder 應用層負責驗收後的 engine／graphics payload 匯入與版本整合。

依據：[完整程式分析與測量](../../../cyder-wine-engine/docs/maplestory-dxmt-resource-cpu-submit-study.zh-TW.md)、[重現工具與原始證據](../../../cyder-wine-engine/tools/dxmt-resource-study/README.md)、[GameToMac／PSO archive 研究](../games/gametomac-maplestory-pipeline-study.zh-TW.md)。分析基準為 DXMT v0.80 與本機獨立 PSO archive 實驗版本，不能推論其他 DXMT 版本或 D3DMetal 有相同缺陷。

#### 預計工作與順序

| 順序 | 預計改進 | 具體修改與目前證據 | 對新楓之谷的預期／限制 |
|---:|---|---|---|
| 1 | **修正初始化命令區耗盡後資料遺失** | 將 `do…while(0)` 內配置失敗後直接退出的流程，改成完整預留命令空間、flush 後確實重試；避免提交尚未填好的 command，並處理永久配置失敗。GPU 測試在 16,384 個子資源中三次重現零起算 slice 9294 初始資料變全零；8,192 個控制組正確。 | 優先處理的正確性問題；尚未證明遊戲會觸發此容量邊界，或它是首次命中卡頓根因。 |
| 2 | **補齊低干擾分段計時** | 記錄 newBuffer／newTexture 次數、bytes 與耗時、pool hit/miss、padded upload、initializer 鎖與 flush、PSO 排隊／等待、Map／chunk／Present 等待；用 frame／chunk／event ID 對齊。補上現有 `commit_interval` 未涵蓋的 initializer 成本，修正統計最小值從零起算與 event_stall 欄位誤用。 | 先分清楚配置、遊戲 CPU、編譯與同步各占多少時間，作為後續改造依據。 |
| 3 | **合併帶 padding 的紋理上傳** | 同時處理 `CreateTexture` 初始化與 `UpdateSubresource`：將逐列 Wine／Metal bridge call 改成批次 stride copy，統一通知修改範圍。保留 managed 同步、來源資料生命期、BC／mip／array／3D pitch／部分 box 語意。 | 若命中特效或傷害字大量上傳帶 padding 的紋理，可能降低 CPU burst；來源為 tight layout 時收益有限。 |
| 4 | **改善 buffer 回收與零填充配置** | 審核所有 coherent sequence 契約後，評估將 ring allocator 的 `<` 回收邊界改為 `<=`；zero buffer 改為有上限的尺寸分桶或幾何成長，消除擴張路徑的雙重 flush，保留舊 allocation 至 GPU 完成。 | 可能減少 burst 邊界的額外 Metal 配置與提交。現有程式已有 pooling，重點是回收邊界與真正 pool miss，並非全面重寫 allocator。 |
| 5 | **避免 archive 寫入占住編譯 worker** | 前輪實驗 cache 的 save 雖在 ready/notify 後，仍占 compilation worker；評估獨立、有界、低優先權寫入佇列，滿載時放棄此次持久化，確保生命期與 shutdown join。依量測評估 compiler 執行緒數與優先權。 | 適用於啟用 archive 的 cold pipeline burst；不會減少遊戲解壓、紋理配置或必要 GPU 同步成本。 |
| 6 | **依量測縮小初始化等待範圍** | 若 trace 顯示整個 chunk 等待全部 upload 是主因，再研究按 allocation／subresource 記錄初始化 event，在最早使用資源前等待，保留跨 queue 相依性與 untracked resource hazard 追蹤。 | 有機會避免無關繪圖一起被擋住；屬較大改造，先量測再決定是否納入。不能直接移除 wait 或以增加 queue 深度代替修正。 |

#### 目前效能證據

- 同版 DLL、相同內容的 64 張 257×512 RGBA8 紋理，暖機後 tight row pitch 1028 的建立時間約 **1.3–1.6 ms**，padded row pitch 1280 約 **2.5–2.8 ms**；全部逐列 GPU 讀回正確。這是輸入 layout 比較，**不是優化前後的加速結果**，不可外推為遊戲 FPS 增幅。
- 抽出原始 ring allocator、以 fake allocator 模擬 20 批已完成工作：現行邊界配置 **2 個 block**，包含相等邊界後為 **1 個**。這證實配置差異，尚未驗證所有 GPU 生命期情境。
- 既有遊戲紀錄的首次命中 Present 空窗約 **655–749 ms**；目前沒有新的遊戲內 A/B。執行緒名稱含 `AGXBuffer init…` 不足以證明 allocator 是根因。

#### 2026-10-03 執行進度

實作入口：[DXMT resource lab 第一階段](../../../cyder-wine-engine/tools/dxmt-resource-lab/README.md)。

| 項目 | 目前狀態 |
|---|---|
| 初始化命令空間與失敗回報 | 已實作完整空間預留、上傳配置先於命令串接、E_OUTOFMEMORY 回報；待 GPU 確認不再遺失資料。 |
| 初始化與提交計時 | 已實作預設停用的聚合數據及各 64 筆 upload／chunk 事件記錄；統計 startup／min／average／event_stall 測試通過。一般資源配置、PSO 與完整遊戲 trace 尚待擴充。 |
| 零填充 buffer | 已處理擴張路徑雙 flush 與舊資源生命期；尺寸分桶／幾何成長及 ring 回收邊界尚未實作。 |
| 獨立測試版 | 69 個 PE source files 編譯並連結成功；從固定來源重新套 patch 與建置來源逐檔相同，Metal bridge 與其他 payload 未更換。 |
| GPU／遊戲驗收 | 尚未執行。本機 macOS 27.0.1 目前缺少可用 Rosetta，x86_64 程式回報 Bad CPU type；等待使用者對安裝與 Apple 授權的確認。 |
| 後續優化 | 批次 pitched upload、buffer 回收、獨立 archive 寫入佇列待前階段 GPU 驗收後繼續；細化同步等待仍需量測支持。 |

獨立 overlay 標籤：`v0.80-cyder-resource-lab-5bec39a47b2ff778`。建置與 CPU 測試通過不代表 GPU 正確性已通過，不能宣告新楓之谷卡頓已改善；未變更正式 runtime 或 engine pin。

#### 納入版本前的驗收條件

- [ ] 初始化修正後，8,192 與 16,384 個子資源全部逐像素讀回正確；新增 heap-full、不同配置失敗點與永久失敗測試，不能把既知失敗重現算成 graphics pass。
- [ ] 上傳修改涵蓋 tight／padded、BC、mip／array、3D 與部分更新，並確認 API 返回前已取走來源資料；i386 無法安全存取映射位址時保留回退。
- [ ] 回收與 zero buffer 修改通過 GPU 延遲完成、連續尺寸增長與高配置壓力測試，沒有過早重用、資料污染或無界記憶體增長。
- [ ] 每個優化使用獨立 patch／實驗開關；分別保留停用與啟用時的耗時、記憶體及畫面正確性結果。
- [ ] 同一角色、地圖、技能做多次真命中測試，區分 cold process 與 PSO archive 冷／暖狀態，比較最長 Present gap、p95/p99 frame time 和分段耗時；確認登入、持續遊玩與退出正常。
- [ ] 驗收通過後，依引擎打包與 Cyder release 流程整合；記錄實際 engine／graphics 版本及雜湊，再更新正式 release note。

這些項目列入下一版的改進工作清單；是否正式出貨取決於各項驗收。尚未確認可消除新楓之谷首次命中卡頓，不預先承諾效能百分比。現有 PSO archive 仍是獨立、預設停用的實驗，不能因列入規劃就直接改成產品預設。

### E. 其他未排定的候選

| 項目 | 內容 | 目前狀態 |
|---|---|---|
| E1 | [#12](https://github.com/dspp779/CyderBits/issues/12)：防毒軟體隔離或刪除 Windows DLL，使用者停留在舊版；含 [CitrusGate#3](https://github.com/dspp779/CitrusGate/issues/3) 進入新楓之谷約兩分鐘後的 NGS 錯誤 | 直接原因未驗證 |
| E2 | [#15](https://github.com/dspp779/CyderBits/issues/15)：BlueCG 以 WineD3D no3d 改善卡頓的 CPU 與幀時間驗證 | **已納入 0.16.0（2026-12-17）**；步驟見 issue 的「實測工作」與上方進度清單。回報的 CPU 160% → 50% 尚未在 Cyder 受控重測 |
| E3 | [#10](https://github.com/dspp779/CyderBits/issues/10)：Cities: Skylines II 實際建造、長時間遊玩、Paradox Mods、設定保存未測 | 0.15.0 已支援到新建城市與存讀檔。2026-12-17 決定：下次 CS2 免費遊玩期間補完剩餘測試（需有授權的帳號） |
| E4 | `last-launch.log` 的 `cmd=` 行會記錄遊戲的啟動參數，回報時可能一併附上；改為遮蔽參數 | 未實作 |

### F. 介面改進（已納入）

2026-12-17 維護者決定納入 0.16.0。程式已合併到 `main`；設計依據為 [共用介面規格](../ui-design-spec.md)。

| 項目 | 內容 | 目前狀態 | 驗收 |
|---|---|---|---|
| F1 | 遊戲庫重新設計（[#40](https://github.com/dspp779/CyderBits/pull/40)）：64 pt 圖示，名稱依字詞換行；選取的遊戲格加上與圖示同色的光暈；底部選取列顯示所選遊戲的狀態與「遊戲選項…」「結束…」「啟動遊戲」；標題列的環境狀態合為一個膠囊；把一個 `.exe` 拖進視窗即可加入遊戲 | 已合併。2026-12-17 測試版（macOS 27，Apple Silicon）：選取光暈約 150–170 ms 長出，重新整理時不重播 | macOS 12–15 各看一次遊戲庫 |
| F2 | 偏好設定重新設計（[#41](https://github.com/dspp779/CyderBits/pull/41)）：側欄七個分頁、分組的設定列；圖形轉譯改為列出所有說明的選項清單，不可用的後端會說明原因 | 已合併 | 同上，含各分頁 |
| F3 | 遊戲選項重新設計（[#42](https://github.com/dspp779/CyderBits/pull/42)）：標題列顯示遊戲與所用的 Windows 環境；一般／顯示分頁；長說明收進 ⓘ | 已合併。2026-12-17：ⓘ 說明在測試版顯示正常 | 同上 |
| F4 | 三個視窗共用的字級、色彩與動態（[#43](https://github.com/dspp779/CyderBits/pull/43)，規格見上）：狀態文字在淺色、深色都達 4.5:1 對比；「沒有回應」加上 ▲，不只靠顏色；滑過淡入、選取光暈、啟動彈跳；開啟「減少動態效果」時不播放 | 已合併。2026-12-17：開啟「減少動態效果」時，滑過、選取、光暈都一次到位 | 同上 |
| F5 | 修正：淺色模式下滑過遊戲格看不出變化（[#44](https://github.com/dspp779/CyderBits/pull/44)） | 已合併；淺色、深色模式都已在測試版確認（淡入約 100 ms） | — |
| F6 | 修正：Winetricks 元件選擇視窗在說明與勾選項目之間有大片空白（[#45](https://github.com/dspp779/CyderBits/pull/45)；自 7 月加入此視窗起就有） | 已合併；測試版確認空白消失 | — |
| F7 | 啟動遊戲時只讓底部選取列的圖示彈跳：「正在啟動程式…」視窗在按下後一個畫格內就蓋住遊戲格，遊戲格的彈跳看不到（[#51](https://github.com/dspp779/CyderBits/pull/51)） | 底部圖示的彈跳已在 Developer ID 測試版以 Steam 錄影確認（約 4%、180 ms） | — |

未測：macOS 12–15 的外觀（目前只在 macOS 27 看過）、Intel Mac。2026-12-27 維護者決定不再逐版測試，F 視為完成；表中 F1–F4 的「各看一次」不再是完成條件。release note 只寫已在上述環境確認的部分。

按鈕樣式（2026-12-27，只讀程式碼）：0.15.1 前遊戲庫按鈕在 macOS 13 變成白色方塊，是因為 `NSButton()` 沒有指定 `bezelStyle`（[#37](https://github.com/dspp779/CyderBits/pull/37)）。三個視窗現在的 `NSButton()` 都有指定樣式。0.16.0 新加的藍底「啟動遊戲」「加入遊戲」（`bezelColor`）沒有在舊版 macOS 上看過。

同時也發現（不屬於介面改進）：在 Cyder 按「結束…」不會關閉 Steam，因為 Steam 的關閉按鈕只把它縮到系統匣；Cyder 隨後顯示「沒有回應」，需改用「強制結束」。是否處理待決定。

### G. 網頁啟動（已納入）

2026-12-27 維護者決定納入 0.16.0。作法、實測結果與完整驗收條件見 [#62](https://github.com/dspp779/CyderBits/issues/62)。

| 項目 | 內容 | 目前狀態 | 驗收 |
|---|---|---|---|
| G1 | 只有在 Cyder 裡安裝了 gamania Games Manager（GGM），macOS 才有 `gamaniagames://` 的處理程式：移除 Cyder.app 的固定宣告，改由「加入 macOS 應用程式」產生的 `.app` 宣告。Cyder 本身不處理任何網址，設定的「URI 協定」頁也移除（2026-12-29 維護者決定） | 已實作。2026-12-29 以 GGM 1.5.0.2 在 M4、macOS 27.2.1 驗收通過（測試版 App，見下） | 沒有 GGM 時 macOS 不會啟動 Cyder；安裝並同意後可從網頁啟動 GGM；移除 GGM 後不再接管；從 0.15.1 更新的環境仍可使用 |

G1 驗收結果（2026-12-29，M4、macOS 27.2.1、Developer ID 簽署但未公證的 0.16.0-dev）：

| 項目 | 結果 |
|---|---|
| 沒有 GGM | Cyder.app 不宣告 `gamaniagames://`，處理程式只有 CitrusGate（只確認登記，未開啟連結） |
| 安裝 GGM 並按「啟用」 | 建立 `gamania Games Manager.app` 並成為預設處理程式 |
| Cyder 關閉／開啟時收到連結 | 約 3 秒啟動 `GGMWebStart.exe`，網址完全相同 |
| 從 Beanfun 網頁登入 | 新楓之谷到達角色畫面，約 60 FPS（一次） |
| 從 0.15.1 更新 | 仍有 0.15.1 登記宣告時，0.16.0 詢問一次；啟用後由新的 App 處理。0.15.1 的狀態是重建的，沒有實際就地更新 |
| 移除 GGM | 產生的 App 在解除安裝結束後 7 秒內刪除，連結回到 CitrusGate，遊戲資料夾沒有變動 |

未測：macOS 12–15、Intel、「加入 macOS 應用程式」建立這個 App 的路徑、Cyder.app 搬移後自動重建、公證版。

驗收時發現、尚未修正：

- 圖形設為 DXVK 時，GGM 視窗沒有任何文字：DXVK 1.10.3 的 D3D9 shader 編譯失敗（`s0_2d_shadowSmplr`）。設為「預設」即正常。
- [#71](https://github.com/dspp779/CyderBits/issues/71)：由 GGM 啟動的新楓之谷用的是 WineD3D，不是 DXMT，WZ 讀取最佳化也沒有開啟（圖形由載入的模組確認，WZ 由程式碼判斷）：兩者都只看 Cyder 直接啟動的 EXE，不看它再啟動的程式。
- 那一次結束遊戲後，`maplestory.exe` 與 BlackCipher 超過兩分鐘沒有結束，以 `wineserver -k` 收尾；原因未查。
- GGM 視窗有版面錯位，全形標點與視窗按鈕顯示為方框。

[#50](https://github.com/dspp779/CyderBits/issues/50) 的「註冊無效」說明隨「URI 協定」頁一起移除；真正的 GGM 註冊能正確偵測。
