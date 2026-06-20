# Hero Rig Layout — 凍結記錄 (2026-06-11)

本檔記錄 `src/ui/SkeletonCutoutDemo.gd` 的 `_build_rig()` 在**目前手調定案**狀態下,
所有肢體素材的組裝參數與相對位置。對應備份:`SkeletonCutoutDemo.gd.locked-2026-06-11`。

- 單位:**rig local**(骨架內部單位)。螢幕像素 = rig 單位 × `rig_scale`(2.3)。
- 座標:X 正 = 右、Y 正 = 下(Godot 慣例)。
- 道具:**Hand_L.png = 火把(Arm_L)**、**Hand_R.png = 劍(Arm_R)**(與程式註解一致)。

---

## 1. 骨架階層 + 靜止位置(rest pose,未走路)

`shoulder_y = -TORSO + 12 = -42`、`HIP_Y = 2`、`LEG_X = 6`、`SH_X = 10`、膝接點 = `+40`

| Bone | 父節點 | 相對父節點 pos | 骨架原點座標 (skeleton-local) |
|------|--------|----------------|-------------------------------|
| Hip (pelvis) | Skeleton | (0, 0) | **(0, 0)** |
| Torso | Hip | (0, 0) | (0, 0) |
| Head | Torso | (0, -54) | (0, -54) |
| Skirt | Hip | (0, -4) | (0, -4) |
| Thigh_L | Hip | (-6, 2) | (-6, 2) |
| Calf_L | Thigh_L | (0, 40) | (-6, 42) |
| Thigh_R | Hip | (6, 2) | (6, 2) |
| Calf_R | Thigh_R | (0, 40) | (6, 42) |
| Arm_L (火把) | Torso | (-10, -42) | (-10, -42) |
| Arm_R (劍) | Torso | (10, -42) | (10, -42) |

## 2. 以「火把臂 Arm_L」為原點(0,0)的相對座標

(= 各骨架原點 − (-10, -42);你要求的 Torch-centered 記錄)

| 部位 | 相對火把 (rig 單位) | 相對火把 (螢幕 px ≈ ×2.3) |
|------|--------------------|---------------------------|
| **Arm_L 火把(原點)** | **(0, 0)** | (0, 0) |
| Arm_R 劍 | (20, 0) | (46, 0) |
| Head 頭 | (10, -12) | (23, -28) |
| Torso 身 / Hip | (10, 42) | (23, 97) |
| Skirt 裙 | (10, 38) | (23, 87) |
| Thigh_L 左大腿 | (4, 44) | (9, 101) |
| Calf_L 左小腿 | (4, 84) | (9, 193) |
| Thigh_R 右大腿 | (16, 44) | (37, 101) |
| Calf_R 右小腿 | (16, 84) | (37, 193) |

---

## 3. 各部位完整組裝參數(可完全重建)

`_mk_part_fit(bone, key, anchor, z, target_h, pivot, tex_offset)`

| 部位 | PNG | anchor / pivot | target_h(大小) | tex_offset(位置) | z |
|------|-----|----------------|-----------------|-------------------|---|
| Torso | Torso.png | bottom | 54 (TORSO) | (-150, -200) | 3 |
| Head | Head.png | bottom | 60 | (-180, -190) | 7 |
| Skirt | skirt.png | top | 46.8 (SKIRT_H×1.8) | (-650, -450) | 5 |
| Thigh_L | Thigh_L.png | top | 55 | (-180, -50) | 0 |
| Calf_L | Calf_L.png | top | 70 | (-160, -75) | 0 |
| Thigh_R | Thigh_R.png | top | 55 | (-100, -50) | 4 |
| Calf_R | Calf_R.png | top | 72 | (-110, -45) | 4 |
| Arm_L 火把 | Hand_L.png | pivot (0.40, 0.06) | 100 | (-280, -200) | 1 |
| Arm_R 劍 | Hand_R.png | pivot (0.92, 0.88) | 120 | (-55, 70) | 6 |

膝接點(Calf 骨頭掛在大腿下方):Calf_L / Calf_R 皆 `Vector2(0, 40)`。

## 4. z 疊層(後 → 前)

`遠腿(L)0 < 火把臂1 < 軀幹3 < 近腿(R)4 < 裙5 < 劍臂6 < 頭7`

---

### 還原方式
若日後組裝跑掉,把 `src/ui/SkeletonCutoutDemo.gd.locked-2026-06-11` 複製回
`src/ui/SkeletonCutoutDemo.gd` 即可回到本記錄的定案狀態。

---

## 5. 動作模式記錄 (2026-06-11 定案)

鍵盤切換:`1` = Walk、`2` = Idle、`3` = Sword  
還原點:`SkeletonCutoutDemo.gd.locked-2026-06-11`(含三個動作)

---

### Mode 1 — Walk（走路）

| 參數 | 定案值 | 說明 |
|------|--------|------|
| `stride_hz` | 1.0 | 每秒步頻(↑/↓ 可調) |
| `rig_scale` | 2.3 | 骨架像素倍率 |
| `lean_deg` | 11.0 | 上身前傾角 |
| `hip_mid_deg` | 6.0 | 髖中位偏角(正=前屈) |
| `hip_amp_deg` | 24.0 | 髖前後擺幅(←/→ 可調) |
| `knee_load_deg` | 14.0 | 承重期膝彎第一峰 |
| `knee_swing_deg` | 60.0 | 擺動期膝彎第二峰 |
| `arm_amp_deg` | 18.0 | 對側手臂擺幅 |
| `bob_px` | 8.0 | 重心上下起伏(縮放前 px) |
| `pelvis_deg` | 2.5 | 骨盆左右擺動 |

**曲線公式:**
- 髖:`hip_mid_deg + hip_amp_deg * cos(TAU * p)`
- 膝:雙峰高斯脈衝 — 承重峰(p=0.13, w=0.07) + 擺動峰(p=0.74, w=0.12)
- 臂:`-arm_amp_deg * cos(TAU * p)`(對側)
- 重心:`-cos(2·TAU·p) × bob`(每 stride 兩次起伏)
- 軀幹:`-lean_deg + pelvis_deg·sin(TAU·p)`
- 頭:`lean_deg·0.35 - pelvis_deg·0.6·sin(TAU·p)`
- 裙:`-pelvis_deg·0.8·sin(TAU·p)`

---

### Mode 2 — Idle（站立呼吸）

| 部位 | 值 | 說明 |
|------|----|------|
| 呼吸週期 | 0.22 Hz ≈ 4.5 秒 | `_breath_phase += dt * 0.22` |
| 重心 Y | `_base_pos.y + sin(TAU·b)·3.5` | 上下 ±3.5 px |
| `thigh_r / thigh_l` | `+hip_mid_deg·0.25 ≈ +1.5°` | 雙腿微彎靜止 |
| `calf_r / calf_l` | `-6.0°` | 膝微彎 |
| `arm_r` | `10° - b·2°` | 吸氣時微上抬 |
| `arm_l` | `-6° + b·1.5°` | 自然下垂 |
| `torso` | `-lean_deg·0.25 + b·1.2°` | 隨呼吸微幅起伏 |
| `head` | `lean_deg·0.10 - b·0.6°` | 頭微跟隨 |
| `skirt` | `0°` | 靜止 |

---

### Mode 3 — Sword（揮劍）

**站姿(固定):**

| 部位 | 值 | 說明 |
|------|----|------|
| `thigh_l` | `+23°` | 左腿後撐 |
| `thigh_r` | `-20°` | 右腿前踏 |
| `calf_l` | `-14°` | 左膝微彎 |
| `calf_r` | `-22°` | 右膝吸震 |

**揮劍弧(Arm_R,速度由 `stride_hz` 控制):**

| 相位 p | 區間 | sword_deg | 緩動 |
|--------|------|-----------|------|
| 0 → 0.35 | 舉起 | 5° → -66° | ease-in (t²) |
| 0.35 → 0.62 | 揮下 | -66° → +90° | linear(快) |
| 0.62 → 1.0 | 收回 | +90° → 5° | ease-out (t·(2-t)) |

**隨動:**
- `arm_l` = `-sword_deg · 0.25`(火把對側平衡)
- `torso` = `-lean_deg + sword_deg · 0.12`(扭腰)
- `head` = `lean_deg · 0.35`(固定)
- `skirt` = `sword_deg · 0.08`(裙擺隨動)
