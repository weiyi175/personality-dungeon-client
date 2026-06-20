# Personality Dungeon - 場景樹結構檢查報告

## 專案場景概覽

本專案包含 **2 個主要場景檔案**：
1. `src/ui/DebugUI.tscn` - 主除錯介面
2. `src/ui/RadarChart.tscn` - 雷達圖表元件

---

## 1. DebugUI.tscn 場景樹詳細結構

### 完整場景層次

```
DebugUi (Control)
│   - unique_id: 1928382406
│   - layout_mode: 3
│   - anchors_preset: 11 (右下)
│
└── HSeparator (HBoxContainer)
    │   - unique_id: 1348044512
    │   - layout_mode: 1
    │   - anchors_preset: 15 (全屏)
    │   - 寬度位移: offset_right = 654.0
    │
    ├── RadarChart (Control - 實例化)
    │   │   - unique_id: 1808586126
    │   │   - 來源: res://src/ui/RadarChart.tscn (uid://bdcw1p8oy2jsc)
    │   │   - layout_mode: 2
    │   │   - size_flags_horizontal: 3 (填充)
    │   │   - 子場景內容:
    │   │       └── RadarChart (Control)
    │   │           - custom_minimum_size: Vector2(300, 300)
    │   │           - 腳本: res://src/ui/RadarChart.gd
    │   │
    │   └── DebugPanel (PanelContainer)
    │       │   - unique_id: 1937546572
    │       │   - layout_mode: 2
    │       │   - custom_minimum_size: Vector2(350, 600)
    │       │   - 腳本: res://src/ui/DebugPanel.gd (uid://b4xe7ixbrrco4)
    │       │
    │       └── VBoxContainer
    │           │   - unique_id: 115166161
    │           │   - layout_mode: 2
    │           │   - theme_override_constants/separation: 10
    │           │
    │           ├── 性格增量模擬 (Label)
    │           │   - unique_id: 988292788
    │           │   - text: "--- 性格增量模擬 ---"
    │           │   - layout_mode: 2
    │           │
    │           ├── ScrollContainer
    │           │   │   - unique_id: 690702887
    │           │   │   - custom_minimum_size: Vector2(0, 200)
    │           │   │   - layout_mode: 2
    │           │   │   - 滾動模式: 水平=關閉, 垂直=開啟
    │           │   │
    │           │   └── GridContainer
    │           │       - unique_id: 1389120137
    │           │       - layout_mode: 2
    │           │       - columns: 2
    │           │       - [動態內容]
    │           │
    │           ├── HSeparator
    │           │   - unique_id: 139701617
    │           │   - layout_mode: 2
    │           │
    │           ├── BtnApply (Button)
    │           │   - unique_id: 1033367204
    │           │   - text: "確認變更 (Apply)"
    │           │   - custom_minimum_size: Vector2(0, 40)
    │           │   - layout_mode: 2
    │           │
    │           ├── StatusLabel (Label)
    │           │   - unique_id: 784322863
    │           │   - layout_mode: 2
    │           │   - [動態更新]
    │           │
    │           ├── 死亡遺言輸入 (Label)
    │           │   - unique_id: 1770604363
    │           │   - text: "--- 死亡遺言輸入 ---"
    │           │   - layout_mode: 2
    │           │
    │           └── QuoteInput (LineEdit)
    │               - unique_id: 149538244
    │               - layout_mode: 2
    │               - max_length: 20
```

---

## 2. RadarChart.tscn 場景樹詳細結構

```
RadarChart (Control)
    - unique_id: 1808586126
    - custom_minimum_size: Vector2(300, 300)
    - layout_mode: 3
    - anchors_preset: 15 (全屏填充)
    - 腳本: res://src/ui/RadarChart.gd (uid://bsb45pgykse16)
    - [繪製邏輯由腳本實現，無子節點]
```

---

## 3. 場景結構統計

| 指標 | 數值 |
|-----|------|
| 場景檔案總數 | 2 |
| 最大樹深度 | 5 層 |
| 節點總數 (DebugUI) | 14 |
| 節點總數 (RadarChart) | 1 |
| 控制UI節點數 | 10 |
| 動態內容節點 | 2 (GridContainer, StatusLabel) |

---

## 4. 功能分區

### 左側面板 (RadarChart)
- **用途**：視覺化展示角色性格屬性
- **大小**：固定 300x300
- **佈局**：填充模式 (size_flags_horizontal = 3)

### 右側面板 (DebugPanel)
- **用途**：性格調整和管理介面
- **大小**：固定 350x600
- **功能**：
  - 性格增量調整 (GridContainer)
  - 變更確認按鈕
  - 狀態顯示
  - 死亡遺言輸入

---

## 5. 佈局特點

- **主佈局**：水平分割 (HSeparator - HBoxContainer)
- **坐標系**：DebugUi 固定於右下角 (anchor_left=1.0, anchor_right=1.0)
- **響應式**：
  - RadarChart 自適應寬度
  - DebugPanel 固定寬度 350px
  - 總寬度用量：654px (offset_right = 654)

---

## 6. 關鍵節點對應

| 節點名稱 | 類型 | 關鍵用途 | 腳本 |
|---------|------|---------|------|
| DebugUi | Control | 根容器 | - |
| RadarChart | Control | 雷達圖展示 | RadarChart.gd |
| DebugPanel | PanelContainer | 控制面板 | DebugPanel.gd |
| GridContainer | GridContainer | 性格增量控制 | - |
| BtnApply | Button | 提交變更 | - |
| QuoteInput | LineEdit | 死亡遺言輸入 | - |

---

## 7. 資源依賴

### DebugUI.tscn 依賴
- `res://src/ui/RadarChart.tscn` (uid://bdcw1p8oy2jsc)
- `res://src/ui/DebugPanel.gd` (uid://b4xe7ixbrrco4)

### RadarChart.tscn 依賴
- `res://src/ui/RadarChart.gd` (uid://bsb45pgykse16)

---

## 8. 動態內容位置

根據腳本邏輯，以下節點會動態生成/更新內容：

1. **GridContainer** (性格增量模擬)
   - 位置：`HSeparator/DebugPanel/VBoxContainer/ScrollContainer/GridContainer`
   - 用途：動態生成性格屬性調整控制項 (2列佈局)

2. **StatusLabel** (狀態顯示)
   - 位置：`HSeparator/DebugPanel/VBoxContainer/StatusLabel`
   - 用途：顯示當前操作狀態

---

## 總結

該專案的場景樹結構設計清晰：
- ✅ 模組化設計 (RadarChart 獨立場景)
- ✅ 清晰的UI分區 (左側圖表、右側控制)
- ✅ 支援動態內容更新
- ✅ 使用 unique_id 便於編程存取
- ✅ 合理的佈局層次和命名
