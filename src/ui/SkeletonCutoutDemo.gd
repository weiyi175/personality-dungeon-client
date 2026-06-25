# res://src/ui/SkeletonCutoutDemo.gd
# Skeleton2D cutout 範例 V3 —— 簡化骨架 + 背向(走離鏡頭)走路循環。
#
# 這版配合新美術規劃把骨架精簡化:
#   手臂 Arm_L / Arm_R   = 單節(未來素材已含 上臂+前臂+道具)
#   腿   Thigh_* / Calf_* = 兩節(已無獨立 Foot 腳掌)
#   裙子 Skirt           = 掛在髖部的布料,蓋住大腿根
# 視角從「面向鏡頭往前走」改成「背向鏡頭往後走」(配合背面素材)。
#
# 目前階段:**優先用色塊定案肢體骨架**。確認走路節奏後再重新貼美術
# (貼圖路徑會在 _build_rig_textured() 重建,本版先全程走色塊)。
#
# 步態相位 p  in  [0,1)(單腳一個 stride):
#   0.00 Initial Contact   0.12 Loading Response(膝吸震 ~14°)
#   0.30 Mid Stance        0.50 Terminal Stance(髖最大後伸)
#   0.62 Toe Off → Swing   0.74 Mid Swing(膝最大彎 ~60° 抬腳)
#   0.90 Terminal Swing(膝伸直準備著地)
extends Node2D

# ── 動作模式 ─────────────────────────────────────────────────────────────────
enum AnimMode { WALK = 0, IDLE = 1, SWORD = 2 }
@export var anim_mode: AnimMode = AnimMode.WALK   # 鍵盤 1/2/3 切換

# ── 步頻 / 比例 ──────────────────────────────────────────────────────────────
@export var stride_hz: float = 1.0           # 每秒幾個 stride(↑↓ 可調)
@export var rig_scale: float = 2.3
@export var show_joints: bool = false        # 除錯:在每個 bone 原點畫關節點
@export var use_textures: bool = false       # true 才用 PNG 貼圖,預設走色塊角色
@export var lean_deg: float = 11.0            # 上半身往左/前傾角度

# ── 步態關節幅度(度)────────────────────────────────────────────────────────
@export_group("Gait amplitudes")
@export var hip_mid_deg: float = 6.0          # 髖中位(正=前屈)
@export var hip_amp_deg: float = 24.0         # 髖前後擺幅(側面總 ROM~2×;←→ 可調)
@export var knee_load_deg: float = 14.0       # 承重期膝彎(第一峰)
@export var knee_swing_deg: float = 60.0      # 擺動期膝彎(第二峰)
@export var arm_amp_deg: float = 18.0         # 手臂擺幅(對側)
@export var bob_px: float = 8.0               # 重心上下起伏(縮放前像素)
@export var pelvis_deg: float = 2.5           # 骨盆/軀幹擺動

# ── 配色(色塊骨架)──────────────────────────────────────────────────────────
const C_SKIN   := Color(0.93, 0.78, 0.62)
const C_HAIR   := Color(0.38, 0.26, 0.16)   # 背面後腦杓(看不到臉)
const C_TUNIC  := Color(0.30, 0.55, 0.42)
const C_SLEEVE := Color(0.26, 0.46, 0.36)
const C_SKIRT  := Color(0.42, 0.32, 0.46)   # 裙子布料
const C_PANTS  := Color(0.33, 0.31, 0.41)
const C_PANTS_BK := Color(0.27, 0.25, 0.34) # 後側腿(略暗,做前後分層)
const C_WOOD   := Color(0.45, 0.30, 0.18)   # 火把/握把木柄
const C_BLADE  := Color(0.70, 0.85, 0.95)   # 劍刃
const C_FLAME  := Color(1.0, 0.55, 0.15)     # 火焰外焰
const C_FLAME_HOT := Color(1.0, 0.92, 0.55)  # 火焰內焰
const C_BG     := Color(0.10, 0.11, 0.16)
const C_GROUND := Color(0.16, 0.15, 0.20)

# ── 尺寸(縮放前像素)──────────────────────────────────────────────────────
const TORSO   := 54.0
const ARM_LEN := 64.0      # 單節手臂全長
const LEG_UP  := 36.0
const LEG_LO  := 34.0
const LEG_X   := 6.0       # 兩腿左右分開(半距;側面 3/4 只需小幅分開)
const SH_X    := 10.0      # 兩肩左右分開(半距;側面 3/4)
const HIP_Y   := 2.0       # 腿接點相對髖原點
const SKIRT_H := 26.0      # 裙長
const SKIRT_TOP := 18.0    # 裙腰寬(半)
const SKIRT_BOT := 26.0    # 裙襬寬(半)

# ── 美術載入(正面 3/4 真素材)──────────────────────────────────────────────
# 偵測到 Torso.png 即用貼圖,否則退回色塊。每零件置中於自畫布,用 alpha 內容框
# (get_used_rect)量近端關節對到 bone 原點;組裝關節(肩/髖/頸)在此手調。
const PARTS_DIR := "res://assets/hero/parts/"
const TX_SCALE   := 0.50    # 整體骨架縮放
const TX_HIP_W   := 26.0    # 半髖寬(兩腿分開)
const TX_HIP_Y   := -8.0    # 腿接點相對髖原點
const TX_SH_W    := 52.0    # 半肩寬(左臂/劍)
const TX_SH_Y    := -150.0  # 肩相對髖原點 y(左臂/劍)
const TX_SHR_X   := 56.0    # 右臂(火把)肘接點 x
const TX_SHR_Y   := -60.0   # 右臂(火把)肘接點 y(較低,火焰落在胸口避開臉)
const TX_NECK_Y  := -172.0  # 頸接點 y
const TX_OVERLAP := 0.92    # 子節段重疊比例(遮接縫)
const TX_LIFT    := 24.0    # 擺動期抬腳(bone-local)
const TX_SWAY    := 13.0    # 橫向重心(螢幕像素)
const TX_BOB     := 14.0    # 上下起伏(螢幕像素)

# ── 美術組裝定案參數(2026-06-11 凍結;見 assets/hero/hero_rig_layout.md)────────
# 所有手調定案後的肢體數值集中在此,改這裡即可微調。每部位:
#   *_SIZE = 大小(target_h)、*_PIV = 轉動中心(pivot 比例 0~1)、*_OFF = 位置(tex_offset)
# 道具:Hand_L=火把(Arm_L)、Hand_R=劍(Arm_R)。
const RIG_TORSO_SIZE   := TORSO                 # 軀幹大小
const RIG_TORSO_OFF    := Vector2(-150, -200)   # 軀幹位置
const RIG_HEAD_SIZE    := 60.0                  # 頭
const RIG_HEAD_OFF     := Vector2(-180, -190)
const RIG_SKIRT_SIZE   := SKIRT_H * 1.8         # 裙/腰帶
const RIG_SKIRT_OFF    := Vector2(-650, -450)
const RIG_THIGH_L_SIZE := 55.0                  # 左大腿
const RIG_THIGH_L_OFF  := Vector2(-180, -50)
const RIG_CALF_L_SIZE  := 70.0                  # 左小腿(靴)
const RIG_CALF_L_OFF   := Vector2(-160, -75)
const RIG_THIGH_R_SIZE := 55.0                  # 右大腿
const RIG_THIGH_R_OFF  := Vector2(-100, -50)
const RIG_CALF_R_SIZE  := 72.0                  # 右小腿(靴)
const RIG_CALF_R_OFF   := Vector2(-110, -45)
const RIG_KNEE_Y       := 40.0                  # 膝接點:Calf 掛在大腿下方多遠
const RIG_ARM_L_SIZE   := 100.0                 # 左臂(火把)
const RIG_ARM_L_PIV    := Vector2(0.40, 0.06)
const RIG_ARM_L_OFF    := Vector2(-280, -200)
const RIG_ARM_R_SIZE   := 120.0                 # 右臂(劍)
const RIG_ARM_R_PIV    := Vector2(0.92, 0.88)
const RIG_ARM_R_OFF    := Vector2(-55, 70)

# ── 骨架引用 ─────────────────────────────────────────────────────────────────
var _skeleton: Skeleton2D
var _pelvis: Bone2D
var _torso: Bone2D
var _head: Bone2D
var _skirt: Bone2D
var _thigh_r: Bone2D ; var _calf_r: Bone2D   # R = 右
var _thigh_l: Bone2D ; var _calf_l: Bone2D   # L = 左
var _arm_r: Bone2D                            # 右臂(未來持火把)
var _arm_l: Bone2D                            # 左臂(未來持劍)
var _info: Label

# ── 狀態 ─────────────────────────────────────────────────────────────────────
var _phase: float = 0.0
var _breath_phase: float = 0.0   # idle 呼吸用,獨立計時
var _base_pos: Vector2
var _ground_y: float = 0.0
var _sway: float = 9.0     # 橫向重心(螢幕像素)
var _bob: float = 18.0     # 上下起伏(螢幕像素)
var _textured: bool = false
var _leg_len_px: float = 100.0
# 站姿/抬腳(依色塊或貼圖於 _ready 設定)
var _legx: float = LEG_X
var _hipy: float = HIP_Y
var _lift: float = 6.0


const BG_PATH := "res://assets/art/background.png"

func _ready() -> void:
	var vp := get_viewport_rect().size

	if ResourceLoader.exists(BG_PATH):
		var bg := Sprite2D.new()
		bg.texture = load(BG_PATH)
		bg.centered = true
		bg.position = vp * 0.5
		var tex_sz := bg.texture.get_size()
		var sc := maxf(vp.x / tex_sz.x, vp.y / tex_sz.y)
		bg.scale = Vector2(sc, sc)
		bg.z_index = -100
		bg.z_as_relative = false
		add_child(bg)

	_textured = use_textures and ResourceLoader.exists(PARTS_DIR + "Torso.png")

	if _textured:
		rig_scale = TX_SCALE
		_base_pos = Vector2(vp.x * 0.5, vp.y * 0.52)
		_legx = TX_HIP_W ; _hipy = TX_HIP_Y
		_lift = TX_LIFT ; _sway = TX_SWAY ; _bob = TX_BOB
	else:
		_base_pos = Vector2(vp.x * 0.5, vp.y * 0.60)
		_legx = LEG_X ; _hipy = HIP_Y
		_lift = 6.0 ; _sway = 4.0 * rig_scale ; _bob = bob_px * rig_scale

	_skeleton = Skeleton2D.new()
	_skeleton.position = _base_pos
	_skeleton.scale = Vector2(rig_scale, rig_scale)
	add_child(_skeleton)

	if _textured:
		_build_rig_textured()
		_ground_y = _base_pos.y + _leg_len_px * rig_scale * 0.98
	else:
		_build_rig()
		_ground_y = _base_pos.y + (LEG_UP + LEG_LO + 4.0) * rig_scale

	_info = Label.new()
	_info.position = Vector2(16, 12)
	_info.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
	add_child(_info)
	queue_redraw()


# ── 步態曲線 ─────────────────────────────────────────────────────────────────
# 環形高斯脈衝,用來疊出膝部「雙峰」彎曲。
func _bump(p: float, center: float, amp: float, width: float) -> float:
	var d := fposmod(p - center + 0.5, 1.0) - 0.5
	return amp * exp(-(d * d) / (2.0 * width * width))

# 髖前屈(度,正=前)。著地最大前屈、Terminal Stance 最大後伸。
func _hip(p: float) -> float:
	return hip_mid_deg + hip_amp_deg * cos(TAU * p)

# 膝彎曲(度,恆>=0)。承重期小峰 + 擺動期大峰。
func _knee(p: float) -> float:
	return _bump(p, 0.13, knee_load_deg, 0.07) + _bump(p, 0.74, knee_swing_deg, 0.12)

# 手臂前擺(度,正=前)。對側:同側腿後伸時手臂前擺。
func _arm(p: float) -> float:
	return -arm_amp_deg * cos(TAU * p)


func _process(delta: float) -> void:
	var dt := minf(delta, 1.0 / 30.0)
	_handle_input(dt)
	match anim_mode:
		AnimMode.WALK:
			_phase = fposmod(_phase + dt * stride_hz, 1.0)
			var pf := _phase
			var pb := fposmod(_phase + 0.5, 1.0)
			_apply_walk(pf, pb)
			var bob_h := -cos(2.0 * TAU * pf)
			_skeleton.position.y = _base_pos.y - bob_h * _bob
			_torso.rotation = deg_to_rad(-lean_deg) + deg_to_rad(pelvis_deg) * sin(TAU * pf)
			_head.rotation = deg_to_rad(lean_deg * 0.35) + deg_to_rad(-pelvis_deg * 0.6) * sin(TAU * pf)
			_skirt.rotation = deg_to_rad(-pelvis_deg * 0.8) * sin(TAU * pf)
			_info.text = "Walk · stride %.2f Hz (↑↓)  swing %.0f° (←→)  [1/2/3 切換]" % [stride_hz, hip_amp_deg]
		AnimMode.IDLE:
			_apply_idle(dt)
		AnimMode.SWORD:
			_phase = fposmod(_phase + dt * stride_hz, 1.0)
			_apply_sword_swing(_phase)


# 側面走路(朝左):矢狀面全幅跨步,如步態參考圖。
# 朝左 → 前進為 -x:髖前屈讓腿往 -x、膝往後折、對側手臂大幅前後擺。
func _apply_walk(pf: float, pb: float) -> void:
	_skeleton.position.x = _base_pos.x

	# 腿:全幅前後跨
	_thigh_r.rotation = deg_to_rad(_hip(pf))
	_thigh_l.rotation = deg_to_rad(_hip(pb))
	# 膝彎:小腿相對大腿往後折
	_calf_r.rotation = -deg_to_rad(_knee(pf))
	_calf_l.rotation = -deg_to_rad(_knee(pb))

	# 手臂:矢狀面全幅對側擺動
	_arm_r.rotation = deg_to_rad(_arm(pf))
	_arm_l.rotation = deg_to_rad(_arm(pb))


# 站立呼吸:全身極緩上下起伏,四肢靜止自然垂。
func _apply_idle(dt: float) -> void:
	_breath_phase = fposmod(_breath_phase + dt * 0.22, 1.0)  # ~4.5 秒一呼吸
	var b := sin(TAU * _breath_phase)                         # -1~+1
	_skeleton.position.x = _base_pos.x
	_skeleton.position.y = _base_pos.y + b * 3.5             # 上下 ±3.5 px
	# 腿微彎靜止
	_thigh_r.rotation = deg_to_rad(hip_mid_deg * 0.25)
	_thigh_l.rotation = deg_to_rad(hip_mid_deg * 0.25)
	_calf_r.rotation  = -deg_to_rad(6.0)
	_calf_l.rotation  = -deg_to_rad(6.0)
	# 手臂自然下垂,吸氣時微微抬
	_arm_r.rotation = deg_to_rad(10.0 - b * 2.0)
	_arm_l.rotation = deg_to_rad(-6.0 + b * 1.5)
	# 軀幹隨呼吸微幅起伏
	_torso.rotation = deg_to_rad(-lean_deg * 0.25) + b * deg_to_rad(1.2)
	_head.rotation  = deg_to_rad(lean_deg * 0.10)  - b * deg_to_rad(0.6)
	_skirt.rotation = 0.0
	_info.text = "Idle · 呼吸  [1/2/3 切換]"


# 揮劍:兩腳開立(L後R前),Arm_R 舉至頭頂後快速揮下至腰。
# p  in  [0,1):  0.0-0.35 舉起 → 0.35-0.62 揮下(快) → 0.62-1.0 收回
func _apply_sword_swing(p: float) -> void:
	_skeleton.position.x = _base_pos.x
	_skeleton.position.y = _base_pos.y
	# ── 固定站姿:L 後 / R 前 ──
	_thigh_l.rotation = deg_to_rad(23.0)   # 左腿後撐
	_thigh_r.rotation = deg_to_rad(-20.0)    # 右腿前踏
	_calf_l.rotation  = -deg_to_rad(14.0)
	_calf_r.rotation  = -deg_to_rad(22.0)   # 右膝微彎吸震
	# ── Arm_R(劍)揮擊弧線 ──
	var sword_deg: float
	if p < 0.35:                             # 舉起(ease-in)
		var t := p / 0.35
		sword_deg = lerpf(5.0, -66.0, t * t)
	elif p < 0.62:                           # 揮下(快速 linear)
		var t := (p - 0.35) / 0.27
		sword_deg = lerpf(-66.0, 90.0, t)
	else:                                    # 收回(ease-out)
		var t := (p - 0.62) / 0.38
		sword_deg = lerpf(90.0, 5.0, t * (2.0 - t))
	_arm_r.rotation = deg_to_rad(sword_deg)
	# ── Arm_L(火把)輕微對側平衡 ──
	_arm_l.rotation = deg_to_rad(-sword_deg * 0.25)
	# ── 軀幹扭腰隨揮 ──
	_torso.rotation = deg_to_rad(-lean_deg + sword_deg * 0.12)
	_head.rotation  = deg_to_rad(lean_deg * 0.35)
	_skirt.rotation = deg_to_rad(sword_deg * 0.08)
	_info.text = "揮劍 · p=%.2f  [1/2/3 切換]" % p


func _handle_input(dt: float) -> void:
	if Input.is_key_pressed(KEY_UP):
		stride_hz = minf(stride_hz + 0.6 * dt, 2.4)
	if Input.is_key_pressed(KEY_DOWN):
		stride_hz = maxf(stride_hz - 0.6 * dt, 0.2)
	if Input.is_key_pressed(KEY_RIGHT):
		hip_amp_deg = minf(hip_amp_deg + 14.0 * dt, 36.0)
	if Input.is_key_pressed(KEY_LEFT):
		hip_amp_deg = maxf(hip_amp_deg - 14.0 * dt, 6.0)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: anim_mode = AnimMode.WALK
			KEY_2: anim_mode = AnimMode.IDLE
			KEY_3: anim_mode = AnimMode.SWORD


# ── 建構骨架(色塊)───────────────────────────────────────────────────────────
# 側面 7:30:遠側肢體在後、近側在前。z 用絕對值(見 _skin)。
# z 層(後→前):遠腿0 / 遠臂1 / 軀幹3 / 近腿4 / 裙5 / 近臂6 / 頭7
# 頭/身/裙若 PNG 存在自動切換貼圖;四肢維持色塊。
func _build_rig() -> void:
	var shoulder_y := -TORSO + 12.0
	_pelvis = _bone("Hip", _skeleton, Vector2.ZERO)

	# 軀幹(先建,當手臂/頭的 parent,跟著骨盆擺動)
	_torso = _bone("Torso", _pelvis, Vector2.ZERO)
	if ResourceLoader.exists(PARTS_DIR + "Torso.png"):
		_mk_part_fit(_torso, "Torso", "bottom", 3, RIG_TORSO_SIZE,
				Vector2(-1, -1), RIG_TORSO_OFF)
	else:
		_skin(_torso, _capsule(TORSO, 30, C_TUNIC, true), 3)

	# 左腿(遠側,在後)
	_thigh_l = _bone("Thigh_L", _pelvis, Vector2(-LEG_X, HIP_Y))
	if ResourceLoader.exists(PARTS_DIR + "Thigh_L.png"):
		_mk_part_fit(_thigh_l, "Thigh_L", "top", 0,
				RIG_THIGH_L_SIZE, Vector2(-1, -1), RIG_THIGH_L_OFF)
		_calf_l = _bone("Calf_L", _thigh_l, Vector2(0, RIG_KNEE_Y))
		_mk_part_fit(_calf_l, "Calf_L", "top", 0,
				RIG_CALF_L_SIZE, Vector2(-1, -1), RIG_CALF_L_OFF)
	else:
		_skin(_thigh_l, _capsule(LEG_UP, 16, C_PANTS_BK), 0)
		_calf_l = _bone("Calf_L", _thigh_l, Vector2(0, LEG_UP))
		_skin(_calf_l, _capsule(LEG_LO, 14, C_PANTS_BK), 0)

	# 左臂(遠側,在後,持火把):Hand_L 素材已含 手臂+火把
	_arm_l = _bone("Arm_L", _torso, Vector2(-SH_X, shoulder_y))
	if ResourceLoader.exists(PARTS_DIR + "Hand_L.png"):
		_mk_part_fit(_arm_l, "Hand_L", "top", 1,
				RIG_ARM_L_SIZE, RIG_ARM_L_PIV, RIG_ARM_L_OFF)
	else:
		_skin(_arm_l, _arm_shape(C_SLEEVE.darkened(0.12)), 1)
		var sword := _bone("Sword", _arm_l, Vector2(0, ARM_LEN))
		_skin(sword, _blade_shape(), 1)

	# 右腿(近側,在前)
	_thigh_r = _bone("Thigh_R", _pelvis, Vector2(LEG_X, HIP_Y))
	if ResourceLoader.exists(PARTS_DIR + "Thigh_R.png"):
		_mk_part_fit(_thigh_r, "Thigh_R", "top", 4,
				RIG_THIGH_R_SIZE, Vector2(-1, -1), RIG_THIGH_R_OFF)
		_calf_r = _bone("Calf_R", _thigh_r, Vector2(0, RIG_KNEE_Y))
		_mk_part_fit(_calf_r, "Calf_R", "top", 4,
				RIG_CALF_R_SIZE, Vector2(-1, -1), RIG_CALF_R_OFF)
	else:
		_skin(_thigh_r, _capsule(LEG_UP, 17, C_PANTS), 4)
		_calf_r = _bone("Calf_R", _thigh_r, Vector2(0, LEG_UP))
		_skin(_calf_r, _capsule(LEG_LO, 15, C_PANTS), 4)

	# 裙子(蓋住兩腿大腿根:z 在兩腿之上)
	_skirt = _bone("Skirt", _pelvis, Vector2(0, HIP_Y - 6.0))
	if ResourceLoader.exists(PARTS_DIR + "skirt.png"):
		_mk_part_fit(_skirt, "skirt", "top", 5, RIG_SKIRT_SIZE,
				Vector2(-1, -1), RIG_SKIRT_OFF)
	else:
		_skin(_skirt, _trapezoid(SKIRT_TOP, SKIRT_BOT, SKIRT_H, C_SKIRT), 5)

	# 右臂(近側,在前,持劍):Hand_R 素材已含 前臂+劍
	_arm_r = _bone("Arm_R", _torso, Vector2(SH_X, shoulder_y))
	if ResourceLoader.exists(PARTS_DIR + "Hand_R.png"):
		_mk_part_fit(_arm_r, "Hand_R", "top", 6,
				RIG_ARM_R_SIZE, RIG_ARM_R_PIV, RIG_ARM_R_OFF)
	else:
		_skin(_arm_r, _arm_shape(C_SLEEVE), 6)
		var torch := _bone("Torch", _arm_r, Vector2(0, ARM_LEN))
		_skin(torch, _torch_shape(), 6)

	# 頭(左前 3/4:髮偏後、臉偏前朝左)
	_head = _bone("Head", _torso, Vector2(0, -TORSO))
	if ResourceLoader.exists(PARTS_DIR + "Head.png"):
		_mk_part_fit(_head, "Head", "bottom", 7, RIG_HEAD_SIZE,
				Vector2(-1, -1), RIG_HEAD_OFF)
	else:
		_skin(_head, _head_blob(), 7)


func _skin(bone: Bone2D, shape: Node2D, z: int) -> Node2D:
	shape.z_index = z
	shape.z_as_relative = false   # 用絕對 z,跨 parent 也能正確前後排序
	bone.add_child(shape)
	return shape


# ── 建構骨架(正面 3/4 真素材)─────────────────────────────────────────────────
# z 層(後→前):遠腿0 / 遠臂(劍)1 / 軀幹3 / 近腿4 / 裙5 / 近臂(火把)6 / 頭7
func _build_rig_textured() -> void:
	_pelvis = _bone("Hip", _skeleton, Vector2.ZERO)

	# 軀幹(先建,當手臂/頭 parent)
	_torso = _bone("Torso", _pelvis, Vector2.ZERO)
	_mk_part(_torso, "Torso", "bottom", 3)

	# 左腿(遠側,在後)
	_thigh_l = _bone("Thigh_L", _pelvis, Vector2(-_legx, _hipy))
	var tl := _mk_part(_thigh_l, "Thigh_L", "top", 0)
	_calf_l = _bone("Calf_L", _thigh_l, Vector2(0, tl * TX_OVERLAP))
	_mk_part(_calf_l, "Calf_L", "top", 0)

	# 左臂(遠側,在後,持劍):肩在素材頂部護肩 ~ (0.35, 0.06)
	_arm_l = _bone("Arm_L", _torso, Vector2(-TX_SH_W, TX_SH_Y))
	_mk_part(_arm_l, "Hand_L", "top", 1, Vector2(0.35, 0.06))

	# 右腿(近側,在前)
	_thigh_r = _bone("Thigh_R", _pelvis, Vector2(_legx, _hipy))
	var tr := _mk_part(_thigh_r, "Thigh_R", "top", 4)
	_calf_r = _bone("Calf_R", _thigh_r, Vector2(0, tr * TX_OVERLAP))
	var cr := _mk_part(_calf_r, "Calf_R", "top", 4)

	# 裙子(蓋兩腿大腿根)
	_skirt = _bone("Skirt", _pelvis, Vector2(0, _hipy - 4.0))
	_mk_part(_skirt, "skirt", "top", 5)

	# 右臂(近側,在前,持火把):此為前臂,肘關節在右下 ~ (0.92, 0.72)
	_arm_r = _bone("Arm_R", _torso, Vector2(TX_SHR_X, TX_SHR_Y))
	_mk_part(_arm_r, "Hand_R", "top", 6, Vector2(0.92, 0.72))

	# 頭(正面臉)
	_head = _bone("Head", _torso, Vector2(0, TX_NECK_Y))
	_mk_part(_head, "Head", "bottom", 7)

	_leg_len_px = tr + cr

	if show_joints:
		_dbg(_arm_l, Color(1, 0.2, 0.2))   # 肩(劍臂)紅
		_dbg(_arm_r, Color(0.2, 1, 0.2))   # 肩(火把臂)綠
		_dbg(_thigh_l, Color(1, 1, 0.2))   # 髖 黃
		_dbg(_thigh_r, Color(1, 0.6, 0.1)) # 髖 橘
		_dbg(_head, Color(0.4, 0.7, 1))    # 頸 藍
		_dbg(_skirt, Color(1, 0.3, 1))     # 裙腰 紫
		_dbg(_pelvis, Color(1, 1, 1))      # 髖原點 白


# 在 bone 原點畫一個固定螢幕尺寸的關節點(除錯用)。
func _dbg(b: Bone2D, col: Color) -> void:
	var c := _circle(5.0 / rig_scale, col)
	c.z_index = 90
	c.z_as_relative = false
	b.add_child(c)


# 建立一個零件 Sprite2D 掛到 bone:把近端關節對到 bone 原點。
# anchor = top/center/bottom(直立零件用 bbox 中線);pivot 給斜姿手臂用 bbox 分數
# (x,y  in  [0,1])精準指定真正肩/肘關節點。回傳零件 alpha 框「長度」(縮放後)。
func _mk_part(bone: Bone2D, key: String, anchor: String, z: int,
		pivot: Vector2 = Vector2(-1, -1)) -> float:
	var tex: Texture2D = load(PARTS_DIR + key + ".png")
	var norm := 360.0 / float(tex.get_width())   # 正規化到 360 寬畫布尺度
	var r := tex.get_image().get_used_rect()
	var cx := r.position.x + r.size.x * 0.5
	var prox: Vector2
	if pivot.x >= 0.0:
		prox = Vector2(r.position.x + r.size.x * pivot.x, r.position.y + r.size.y * pivot.y)
	else:
		match anchor:
			"bottom": prox = Vector2(cx, r.position.y + r.size.y)
			"center": prox = Vector2(cx, r.position.y + r.size.y * 0.5)
			_:        prox = Vector2(cx, r.position.y)   # "top"
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.offset = -prox
	s.scale = Vector2(norm, norm)
	s.z_index = z
	s.z_as_relative = false
	bone.add_child(s)
	return float(r.size.y) * norm


# 固定高度版 _mk_part:縮放 PNG 使 alpha 框高度 = target_h (rig local 單位)。
# 關節點同 _mk_part (anchor / pivot)。offset 乘以 fit_scale 保証 prox → (0,0)。
# Image.load_from_file 從磁碟直接讀取,避免 headless 模式 GPU decompression 問題。
func _mk_part_fit(bone: Bone2D, key: String, anchor: String, z: int,
		target_h: float, pivot: Vector2 = Vector2(-1, -1),
		tex_offset: Vector2 = Vector2.ZERO) -> void:   # ← 素材位移:負X=左 正X=右 負Y=上 正Y=下
	var res_path := PARTS_DIR + key + ".png"
	var tex: Texture2D = load(res_path)
	var img := Image.load_from_file(ProjectSettings.globalize_path(res_path))
	var r: Rect2i
	if img != null:
		r = img.get_used_rect()
	else:
		r = Rect2i(0, 0, tex.get_width(), tex.get_height())
	var fit_scale := target_h / float(r.size.y)
	var cx := r.position.x + r.size.x * 0.5
	var prox: Vector2
	if pivot.x >= 0.0:
		prox = Vector2(r.position.x + r.size.x * pivot.x, r.position.y + r.size.y * pivot.y)
	else:
		match anchor:
			"bottom": prox = Vector2(cx, r.position.y + r.size.y)
			"center": prox = Vector2(cx, r.position.y + r.size.y * 0.5)
			_:        prox = Vector2(cx, r.position.y)   # "top"
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.offset = -prox * fit_scale + tex_offset   # ← tex_offset 在這裡生效
	s.scale = Vector2(fit_scale, fit_scale)
	s.z_index = z
	s.z_as_relative = false
	bone.add_child(s)


func _draw() -> void:
	pass  # 背景改用 background.png,地面線已移除


# ── 色塊工具 ─────────────────────────────────────────────────────────────────
func _bone(n: String, parent, pos: Vector2) -> Bone2D:
	var b := Bone2D.new()
	b.name = n
	b.position = pos
	b.set_autocalculate_length_and_angle(false)
	if parent != null:
		parent.add_child(b)
		b.set_rest(b.transform)
	return b


# 膠囊:從 (0,0) 沿 +y 延伸 length,兩端半圓收尾。up=true 改成沿 -y。
func _capsule(length: float, width: float, color: Color,
		up: bool = false, off: Vector2 = Vector2.ZERO, rot: float = 0.0) -> Polygon2D:
	var r := width * 0.5
	var pts := PackedVector2Array()
	var seg := 8
	pts.append(Vector2(r, 0)) ; pts.append(Vector2(r, length))
	for i in range(1, seg + 1):
		var a := PI * float(i) / seg
		pts.append(Vector2(cos(a) * r, length + sin(a) * r))
	pts.append(Vector2(-r, 0))
	for i in range(1, seg + 1):
		var a := PI + PI * float(i) / seg
		pts.append(Vector2(cos(a) * r, sin(a) * r))
	if up:
		for i in pts.size():
			pts[i] = Vector2(pts[i].x, -pts[i].y)
	var p := Polygon2D.new()
	p.polygon = pts ; p.color = color ; p.position = off ; p.rotation = rot
	return p


func _circle(radius: float, color: Color, off: Vector2 = Vector2.ZERO) -> Polygon2D:
	var pts := PackedVector2Array()
	for i in 16:
		var a := TAU * float(i) / 16.0
		pts.append(Vector2(cos(a), sin(a)) * radius)
	var p := Polygon2D.new()
	p.polygon = pts ; p.color = color ; p.position = off
	return p


# 梯形裙:從 (0,0) 沿 +y 延伸 h,腰寬 top*2、襬寬 bot*2。
func _trapezoid(top: float, bot: float, h: float, color: Color) -> Polygon2D:
	var p := Polygon2D.new()
	p.polygon = PackedVector2Array([
		Vector2(-top, 0), Vector2(top, 0), Vector2(bot, h), Vector2(-bot, h)])
	p.color = color
	return p


# 單節手臂:袖子段 + 末端手(小圓),整體從肩沿 +y 下垂。
func _arm_shape(sleeve: Color) -> Node2D:
	var n := Node2D.new()
	n.add_child(_capsule(ARM_LEN, 13, sleeve))
	n.add_child(_circle(7, C_SKIN, Vector2(0, ARM_LEN)))   # 手
	return n


# 火把:木柄往手上方 + 火焰(內外焰),掛在手位。
func _torch_shape() -> Node2D:
	var n := Node2D.new()
	n.add_child(_capsule(20, 6, C_WOOD, true))   # 柄往 -y(上)
	var flame := Polygon2D.new()
	flame.polygon = PackedVector2Array([
		Vector2(0, -40), Vector2(7, -28), Vector2(9, -20),
		Vector2(5, -14), Vector2(-5, -14), Vector2(-9, -20), Vector2(-7, -28)])
	flame.color = C_FLAME
	var core := Polygon2D.new()
	core.polygon = PackedVector2Array([
		Vector2(0, -34), Vector2(4, -26), Vector2(3, -18), Vector2(-3, -18), Vector2(-4, -26)])
	core.color = C_FLAME_HOT
	flame.add_child(core)
	n.add_child(flame)
	return n


# 劍:握把 + 刀刃往手下方(-y 反向 = +y 下垂)。
func _blade_shape() -> Node2D:
	var n := Node2D.new()
	n.add_child(_capsule(6, 6, C_WOOD))            # 握把
	var blade := _capsule(34, 9, C_BLADE)
	blade.position = Vector2(0, 6)
	n.add_child(blade)
	return n


# 左前 3/4 頭部:髮團偏後(+x/右),臉偏前(-x/左,朝行進方向)。
func _head_blob() -> Node2D:
	var n := Node2D.new()
	n.add_child(_circle(17, C_HAIR, Vector2(3, -13)))            # 頭/髮主體(偏後)
	n.add_child(_circle(11, C_SKIN, Vector2(-8, -11)))           # 臉(偏前朝左)
	n.add_child(_circle(4, C_HAIR.darkened(0.1), Vector2(-9, -16)))  # 瀏海一束
	return n
