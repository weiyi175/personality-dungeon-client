# Software Design Document — 遺言輸入與伺服器連線

## 遺言流程總覽

```
玩家輸入文字（最多20字）
    ↓ 按「分析遺言中的人格」
WillInputPanel  →  will_submitted(text)
    ↓
DungeonLifecycleScene._on_will_submitted()
    ↓
DungeonLifecycleController.submit_will(text)
    ↓
PersonalityInferClient.infer(text)
    ↓ POST /personality/infer_sbert
後端 SBERT + MLP 推論
    ↓ {"vector": {trait: float × 9}}
PersonalityInferClient  →  infer_completed(vector: Array[float])
    ↓
DungeonLifecycleController._on_infer_completed()
  ├─ 正規化縮放 → _will_personality（Space-A，proximity ≈ 44%）
  ├─ 計算魯莽度 R → _will_intensity、_will_cadence
  ├─ 狀態回到 WRITING_WILL
  ├─ emit infer_preview_ready(_will_personality)   → WillInputPanel.show_analysis()
  └─ emit will_dynamics_ready(R, intensity, cadence) → WillInputPanel.show_dynamics()

玩家確認雷達預覽後按「確認，開始新的一生」
    ↓ will_confirmed()
DungeonLifecycleController.confirm_will()
    ↓ POST /rl_sessions/initialize
    ↓ payload: {n_players, n_rounds, burn_in, seed,
                fixed_personality_vector: _will_personality,
                space_a_events_enabled: true}
後端建立 RL session
    ↓ {session_id, snapshot}
DungeonLifecycleController._on_session_initialized()
    → 狀態 → RUNNING，自動步進開始
```

---

## 伺服器連線設定

| 項目 | 值 |
|---|---|
| 伺服器位址 | `http://172.31.143.82:8000`（WSL2 IP） |
| 設定檔 | `src/core/AppConfig.gd`，`const API_BASE_URL` |
| 載入方式 | Project → Autoload，名稱 `AppConfig` |
| 修改方式 | 直接改 `AppConfig.gd:10` 的 IP/port |

所有 HTTP client（`PersonalityInferClient`、`RLSessionAPIClient`、`EventChoiceClient` 等）的 `api_base_url` 預設都讀取 `AppConfig.API_BASE_URL`，不需個別修改。

---

## 涉及的端點

### 1. `POST /personality/infer_sbert`
遺言文字 → 9D 人格向量

**Request**
```json
{ "text": "我勇敢面對未知" }
```
限制：`text` 最多 20 字（後端硬性限制）。

**Response**
```json
{
  "vector": {
    "impulsiveness": 0.62,
    "assertiveness": 0.06,
    "optimism": -0.03,
    "risk_aversion": -0.92,
    "suspicion": 0.04,
    "endurance": -0.05,
    "randomness": 0.43,
    "stability_seeking": -0.51,
    "curiosity": 0.71
  }
}
```

**Godot 端處理**（`PersonalityInferClient._on_completed`）：
依 `FEATURE_NAMES` 順序（impulsiveness → curiosity）轉為 `Array[float]` 回傳。

---

### 2. `POST /rl_sessions/initialize`
建立 RL session，注入遺言人格

**Request**
```json
{
  "n_players": 4,
  "n_rounds": 200,
  "burn_in": 50,
  "seed": 12345,
  "fixed_personality_vector": [0.772, 0.724, ...],
  "space_a_events_enabled": true
}
```

`fixed_personality_vector` 是**已縮放**的 Space-A 向量（非原始 SBERT），見下方縮放說明。

**Response**：`{session_id: str, snapshot: {..., bifurcation_proximity: float}}`

---

## 人格向量縮放（sub-critical seeding）

SBERT 原始輸出以 0 為中心，而 Space-A 基準吸引子（`BASELINE_ATTRACTOR`）約在 [0.77, 0.72, ...]，直接使用會讓初始 proximity 飽和至 100%。

**縮放公式**（`DungeonLifecycleController._apply_sub_critical`）：
```
offset = SBERT - BASELINE
P₀ = BASELINE + (offset / |offset|) × ε_c_app × WILL_HEADROOM
```

- `ε_c_app = 0.11`（bifurcation 臨界半徑）
- `WILL_HEADROOM = 0.5` → 初始 proximity ≈ 44%
- 效果：保留遺言的「方向性」，但將距離固定在安全範圍內

---

## 魯莽度 → 事件強度/節奏

遺言的命運差異不來自起始 proximity（所有遺言都 ≈ 44%），而來自**事件參數**：

```
R = sigmoid(3 × (impulsiveness + randomness + curiosity
                 − risk_aversion − stability_seeking − endurance) / 6)

intensity_scale = 0.6 + 1.2 × R      ← 事件推力（×0.6 ~ ×1.8）
cadence = round(14 − 8 × R)          ← 每 N 回合一次事件（6 ~ 14 回合）
```

| 遺言類型 | R | 強度 | 節奏 | 崩壞時間（估） |
|---|---|---|---|---|
| 謹慎保守 | 0.11 | ×0.74 | 每13回合 | ~39回合 |
| 熱情樂觀 | 0.32 | ×0.99 | 每11回合 | ~22回合 |
| 勇敢冒險 | 0.51 | ×1.21 | 每10回合 | ~20回合 |
| 衝動混亂 | 0.69 | ×1.43 | 每8回合  | ~16回合 |

---

## 涉及的 Godot 檔案

| 檔案 | 職責 |
|---|---|
| `src/core/AppConfig.gd` | 伺服器 IP/port（Autoload） |
| `src/core/PersonalityInferClient.gd` | POST /personality/infer_sbert 封裝 |
| `src/core/RLSessionAPIClient.gd` | POST /rl_sessions/* 封裝（含 apply-event） |
| `src/core/DungeonLifecycleController.gd` | 狀態機、縮放、魯莽度計算、信號協調 |
| `src/ui/WillInputPanel.gd` | 遺言輸入 UI、20字限制、雷達/魯莽度預覽 |
| `src/ui/DungeonLifecycleScene.gd` | 信號串接、畫面切換 |
