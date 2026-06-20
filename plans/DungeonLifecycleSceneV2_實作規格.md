# DungeonLifecycleSceneV2 — 沉浸式地下城 UI 實作規格

> 目標：把目前「三欄儀表板」的 GameScreen 改造成 mockup 的沉浸式場景
> （中央走路角色 + 事件分級呈現 + agent 點選動畫），**不破壞正在收案的 P7-H 裝置**。
>
> 本文件只是規格（spec），尚未寫程式碼。落地前請先過 §10 的「待你拍板的決策」。

---

## 0. 範圍與約束

### 0.1 目標
- 新建 `DungeonLifecycleSceneV2`，重用既有 `DungeonLifecycleController` 與所有 panel。
- 中央放會走路的角色動畫；事件依輕重分兩種呈現。
- ABCD 只顯示事件動作（無 trait/stat tag）；agent 選中的選項有「被點選」動畫。

### 0.2 非目標
- 不改後端、不改 RL 管線、不改 DV 定義（proximity / mean_personality 位移）。
- 不改 `DungeonLifecycleController` 的**任何信號簽章與資料寫入**（`record_rl_step` / `PlayerTestSessionClient` 路徑原封不動）。
- 不做新的事件內容系統；沿用既有 `/event/choose` 與 `/rl_sessions/{id}/apply-event`。

### 0.3 鐵律（Invariants）
1. V2 是**純呈現層**：只訂閱 controller 既有的 9 個信號 + WillInputPanel 信號，不反向呼叫會改資料的方法。
2. 現役 `DungeonLifecycleScene.tscn` **保持可用**，在 V2 驗證通過前不動入口。
3. 資料等價：同一份遺言 → V2 與現役 scene 產生的 `p7h_player_test_sessions.json` 必須在欄位與數值上等價（只有 UI 不同）。

---

## 1. 為什麼幾乎不用發明新規則：事件分級已天然存在

`DungeonLifecycleController` 本來就有兩條獨立事件 channel，剛好對應你要的兩級呈現：

| 後端 channel | 觸發頻率 | 性質 | 對應信號 | → mockup 呈現 |
|---|---|---|---|---|
| **人格事件** `apply_event` | 每 `_will_cadence`（6–14）回合，由遺言魯莽度決定 | 只造成人格微擾（proximity 位移），無成敗 | `apply_event_logged(round, prox_before, prox_after)` | **側邊飄字**（角色繼續走） |
| **分身決策** `passive_event` | 每 `PASSIVE_EVENT_EVERY = 20` 回合 | 有成功/失敗結算、累積 `_passive_failure_count`、可導致崩壞 | `passive_event_logged(result)` | **中央彈窗 + ABCD + agent 點選動畫**（暫停） |

> 來源：[DungeonLifecycleController.gd:292-323](../src/core/DungeonLifecycleController.gd#L292-L323)

崩壞條件同時是兩個 HUD 元素：`proximity ≥ 0.8` **且** `失敗 ≥ failure_threshold(3)` → 接近度條與「失敗 X/3」都是真實的死亡進度，不是裝飾。

---

## 2. 場景樹（節點結構）

```
DungeonLifecycleSceneV2 (Control, anchors_preset=15)
│   script: src/ui/DungeonLifecycleSceneV2.gd
│
├── DungeonLifecycleController (Node)        # 同一支腳本；step_interval 可於 Inspector 調慢
│
├── WillScreen (Control)                     # 重用既有 WillInputPanel.gd（不改）
│   └── WillInputPanel
│
├── GameScreen (Control)                     # ★ 沉浸式新佈局（取代舊的三欄）
│   ├── Background (TextureRect)             # 地下城背景圖（你的 mockup 那張的去字版）
│   ├── CharacterLayer (Control)
│   │   └── HeroSprite (AnimatedSprite2D)    # 動畫狀態：walk / idle_pause / collapse
│   ├── HUD (Control)
│   │   ├── StatusBar (PanelContainer, 左上) # 失敗 X/3、回合、LV、職業、$
│   │   ├── ProximityHeader (中上)           # 接近度大條（重用 ProximityMeter 或新橫條）
│   │   └── RadarChart (右上, 重用 RadarChart.gd)
│   ├── TaskScroll (PanelContainer, 下中)     # 任務卷軸：當前事件/旁白描述
│   ├── SideToastLayer (Control, 右側)        # apply_event 飄字（輕量）
│   └── ChoiceModal (Control, 中央覆蓋, 預設隱藏) # passive_event 彈窗 ABCD + 5s + 點選動畫
│
└── CollapseScreen (Control)                 # 重用既有 CollapseScreen.gd（不改）
```

> `WillScreen` / `CollapseScreen` 與現役 scene 完全相同（含 `_wire_signals` 對接方式），降低風險。
> 只有 `GameScreen` 的內容是新的。

---

## 3. 資料來源契約（每個 UI 元素 ← 哪個信號/欄位）

| UI 元素 | 來源信號 | 欄位 | 備註 |
|---|---|---|---|
| 接近度條 | `snapshot_updated(snapshot)` | `snapshot.bifurcation_proximity` | 0–1；`ProximityMeter.update_proximity()` 既有 |
| 回合 | `snapshot_updated` | `snapshot.round` | |
| 失敗 X/3 | （讀 controller 狀態）| `_passive_failure_count` / `failure_threshold` | 與現役 scene 同步做法 |
| 雷達圖 | `snapshot_updated` | `snapshot.mean_personality` + 遺言 SBERT 基準 | drift 疊加邏輯沿用現役（[DungeonLifecycleScene.gd:200-219](../src/ui/DungeonLifecycleScene.gd#L200-L219)）|
| 側邊飄字 | `apply_event_logged(round, prox_before, prox_after)` | 三參數 | 顯示「⚡ 人格波動 接近度 X%→Y%」 |
| 中央彈窗 ABCD | `passive_event_logged(result)` | `result.{event_type, description, options[], chosen_action, outcome}` | 結構見 §5；ACTION_LABELS 沿用 [EventChoicePanel.gd:15-26](../src/ui/EventChoicePanel.gd#L15-L26) |
| 任務卷軸文字 | `passive_event_logged` / `apply_event_logged` / idle | `result.description` 等 | 無事件時顯示旁白 |
| 角色動畫狀態 | `state_changed`、彈窗開關、`collapse_triggered` | — | 見 §4 |
| 週期 X/3 | `cycle_started(cycle, max)` | | |
| 崩壞畫面 | `collapse_triggered(stats)` | `stats.*` | 交給既有 CollapseScreen |

`passive_event_logged` 的 `result` 形狀（取自 `/event/choose` 回應，已由 [EventChoicePanel.gd:63-101](../src/ui/EventChoicePanel.gd#L63-L101) 驗證）：
```gdscript
{
  "event_type": "Threat",
  "description": "前方傳來低吼……",
  "options": [
    {"name": "attack",  "lean_prob": 0.55, "chosen": true},
    {"name": "observe", "lean_prob": 0.30, "chosen": false},
    {"name": "retreat", "lean_prob": 0.15, "chosen": false}
  ],
  "chosen_action": "attack",
  "outcome": {"success": true, "result_kind": "...", "success_prob": 0.62}
}
```
> 注意：`options` 數量由事件決定（通常 3 項）。mockup 是 A/B/C/D 四格 → **D 在只有 3 選項時隱藏或留空**（見 §10 決策 5）。

---

## 4. 中央走路角色

### 4.1 動畫狀態機
| 狀態 | 進入條件 | 動畫 |
|---|---|---|
| `walk` | `state==RUNNING` 且無彈窗 | 走路循環（mockup 的原地行走）|
| `idle_pause` | 中央彈窗開啟期間 | 停步/警戒待機 |
| `collapse` | `collapse_triggered` | 倒下/崩壞，播完再切 CollapseScreen |

### 4.2 切換邏輯
- 進 `RUNNING` → `walk`。
- `ChoiceModal` 顯示 → `idle_pause`；關閉 → 回 `walk`。
- `collapse_triggered` → 播 `collapse`，動畫結束（或固定 ~1s）後讓 `_on_state_changed(COLLAPSED)` 顯示 CollapseScreen。
- 美術資產需求見 §10 決策 5。

---

## 5. 中央彈窗（passive_event）+ 5s + agent 點選動畫

### 5.1 時序
```
passive_event_logged(result)
  → 角色切 idle_pause、Background 微暗（overlay 0.4 alpha）
  → ChoiceModal 淡入：
       任務描述（result.description）
       A/B/C/D = result.options 的 ACTION_LABELS 中文（只有動作，無 trait）
       右上角 5s 倒數環（純呈現）
  → 停頓約 0.6s（讓玩家讀題）
  → 對 result.chosen_action 對應的按鈕播「被點選」動畫：
       scale 1.0→1.08→1.0（tween 0.15s）+ 邊框閃光 + 短促音效
  → 顯示結算：「你的分身選擇了『X』→ 成功/失敗」
       （沿用 EventChoicePanel 的成功綠/失敗紅配色）
  → dwell（預設 5s，見決策 4）後 ChoiceModal 淡出
  → 角色回 walk
```

### 5.2 暫停語意（重要，見決策 1）
- **預設方案（純覆蓋，零 controller 改動）**：ChoiceModal 是覆蓋層，只暫停**角色視覺走路**；底層 controller 繼續以 `step_interval` 步進。因 passive 每 20 回合一次、彈窗 dwell ~5s，在預設節奏下不會與下一事件重疊。
- 「5s 倒數」是**呈現用倒數**，不是後端決策時限（後端沒有 per-decision timer）。

### 5.3 重用什麼
- 選項中文標籤、成敗配色、chosen 高亮：直接搬 [EventChoicePanel.gd](../src/ui/EventChoicePanel.gd) 的 `ACTION_LABELS` 與 `_on_choice_resolved` 的渲染，**但改由 `passive_event_logged` 餵資料**（不再用面板自帶的「面對事件」按鈕，因為 agent 是自動決策、玩家是觀看者）。

---

## 6. 側邊飄字（apply_event）

- 監聽 `apply_event_logged(round, prox_before, prox_after)`。
- 右側滑入小卡：「⚡ 人格波動 · 回合 {round} · 接近度 {prox_before%}→{prox_after%}」，~2.5s 後淡出。
- 角色**不停步**，維持流動感。
- 視覺風格可沿用 [EventNotificationPanel.gd](../src/ui/EventNotificationPanel.gd) 的橘框 StyleBox（但驅動信號不同：該面板原本聽 `EventSequencePlayer` autoload，DLC 流程不走那條，故 V2 要自接 `apply_event_logged`）。

---

## 7. 左上狀態列

| 欄位 | 是否有真資料 | 來源 |
|---|---|---|
| 失敗 X/3 | ✅ 真 | `_passive_failure_count` / `failure_threshold` |
| 回合 | ✅ 真 | `snapshot.round` |
| 接近度 | ✅ 真 | `snapshot.bifurcation_proximity`（也是中上大條）|
| LV / 職業 | ❌ 後端無此資料 → **衍生** | 見下方 |
| ~~金幣 $~~ | **不顯示**（已決議：本就不該存在）| — |

衍生規則（已定案）：
- `LV` = 週期數 `cycle+1`（或 `floor(round / 25)`）。
- `職業` = 遺言 SBERT 向量主導維度 → 中文職業（如 impulsiveness 主導→「狂戰士」、stability_seeking 主導→「守衛」、curiosity 主導→「探者」）。
- ~~`$` = 存活回合~~ → **移除**。

---

## 8. 任務卷軸（下中）

- 有 passive 事件進行中：顯示 `result.description`（題目）。
- 有 apply 事件：顯示一句人格波動旁白。
- 無事件（走路中）：輪播氛圍旁白（「地下城深處傳來水滴聲……」）。
- 純呈現，不影響資料。

---

## 9. 節奏算術（確認不重疊）

以預設 `step_interval=0.75s` 為例：
- apply 事件每 6–14 回合 → 每 **4.5–10.5s** 一次 → 側邊飄字（~2.5s）。
- passive 事件每 20 回合 → 每 **15s** 一次 → 中央彈窗（dwell ~5s）。
- 兩者錯開，無視覺打架。

若採決策 2 放慢（如 `step_interval=1.5s`）：passive 每 30s、apply 每 9–21s，更從容；**且不影響任何記錄欄位**（`step_rt_ms` 量的是 HTTP 往返，不含 `step_interval` 等待 — 見 [DungeonLifecycleController.gd:278-304](../src/core/DungeonLifecycleController.gd#L278-L304)）。

---

## 10. 決策（已定案 2026-06-10）

1. **彈窗暫停語意** → **(a) 純覆蓋、不動 controller**。只暫停角色視覺走路；底層 controller 續跑。零風險。
2. **`step_interval`** → **維持 0.75s**（demo 階段不放慢）。
3. **LV / 職業 / $** → **金幣 `$` 不顯示**（本就不該存在）；**LV / 職業 從現有資料衍生**（§7）。
4. **彈窗 dwell** → **5s**（暫定）。
5. **角色美術** → 從零建美術庫；需求清單見 [assets/art/美術需求清單.md](../assets/art/美術需求清單.md)，由用戶逐一補素材，缺檔時程式以佔位色塊頂著。**D 格在只有 3 選項時隱藏**。

---

## 11. 落地步驟（規格通過後）

1. 建 `DungeonLifecycleSceneV2.tscn` + `.gd`，骨架複製現役 scene 的 `_wire_signals` / 三畫面切換，GameScreen 換成 §2 佈局。
2. 接 Background + HeroSprite（walk 循環）+ 既有 RadarChart/ProximityMeter + StatusBar。
3. 接 `apply_event_logged` → SideToastLayer。
4. 接 `passive_event_logged` → ChoiceModal（含 §5 點選動畫）。
5. 接 TaskScroll 旁白。
6. 引擎內煙測：跑一條 exp、一條 ctrl，比對產出的 `p7h_player_test_sessions.json` 與現役 scene 等價（§0.3 鐵律 3）。
7. 等價確認後，再決定是否把預設入口切到 V2。

---

## 12. 回歸檢查清單

- [ ] 現役 `DungeonLifecycleScene.tscn` 仍可正常跑完一個週期。
- [ ] V2 跑完一條 session，後端 `p7h_player_test_sessions.json` 欄位與現役等價（步數、proximity 序列、event 標記）。
- [ ] 若採決策 1(b)：`paused=false` 時 controller 行為與改動前一致。
- [ ] ABCD 不出現任何 trait/stat 字樣（只有動作中文）。
- [ ] 崩壞動畫播完才切 CollapseScreen，且 `end_session` 仍正常上傳。
