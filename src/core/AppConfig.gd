# res://src/core/AppConfig.gd
# 全域連線設定。在 Project → Autoload 以 "AppConfig" 名稱載入。
#
# 所有 HTTP client 的 api_base_url 預設值都回退到 AppConfig.API_BASE_URL；
# 改這一個值即可切換環境（本機 / 遠端 tunnel）。
#
# 【P2-1】API_BASE_URL 改成執行期從 config.cfg 讀，**切 tunnel 不必重新 build/匯出**。
# quick tunnel 的 URL 每次重啟會變 → 只要改設定檔，不動程式碼。
#
# 解析順序（第一個讀到非空值者勝）：
#   1. res://config.cfg      —— 僅編輯器內（開發時覆寫；匯出版不含，見 has_feature("editor")）
#   2. <執行檔同層>/config.cfg —— 匯出版友人直接改這個（不必重 build）
#   3. user://config.cfg      —— 備援可寫位置（路徑見啟動時印出的 user_data_dir）
#   4. 下方 DEFAULT 常數       —— 本機 127.0.0.1:8001
#
# config.cfg 格式：
#   [backend]
#   api_base_url="https://xxxx.trycloudflare.com"
extends Node

# 本機預設後端位址（WSL2 mirrored 網路下 Windows 與 WSL 共用 localhost）。
# Port 8001：8000 已被 Godot AI MCP server 佔用。
const DEFAULT_API_BASE_URL: String = "http://127.0.0.1:8001"
const CONFIG_FILENAME: String = "config.cfg"

# 執行期解析後的後端位址。被所有 client 讀（取代舊的 const）。
var API_BASE_URL: String = DEFAULT_API_BASE_URL
# 來源標記，方便除錯（啟動時印出，確認讀到的是哪一個檔）。
var config_source: String = "default(localhost)"


func _init() -> void:
	_resolve_api_base_url()


func _resolve_api_base_url() -> void:
	# Web 匯出版：遊戲頁面由後端透過同一條 tunnel 一起 serve（見後端 /play 靜態掛載）。
	# 直接用 window.location.origin 當後端位址 → 與 API 同源（免 CORS），且 tunnel 換網址時
	# 自動跟著對，友人不必改任何設定。
	if OS.has_feature("web"):
		var origin: Variant = JavaScriptBridge.eval("window.location.origin", true)
		if origin is String and not String(origin).strip_edges().is_empty():
			API_BASE_URL = String(origin).strip_edges()
			config_source = "web:window.location.origin"
			return

	var candidates: Array[String] = []
	# res:// 只在編輯器內當開發覆寫；匯出版 res:// 是唯讀打包檔，不該夾帶會變動的 tunnel URL。
	if OS.has_feature("editor"):
		candidates.append("res://%s" % CONFIG_FILENAME)
	candidates.append(OS.get_executable_path().get_base_dir().path_join(CONFIG_FILENAME))
	candidates.append("user://%s" % CONFIG_FILENAME)

	for path in candidates:
		var cfg := ConfigFile.new()
		if cfg.load(path) != OK:
			continue
		var url := String(cfg.get_value("backend", "api_base_url", "")).strip_edges()
		if url.is_empty():
			continue
		API_BASE_URL = url
		config_source = path
		return

	# 都讀不到 → 維持本機預設。
	API_BASE_URL = DEFAULT_API_BASE_URL
	config_source = "default(localhost)"


func _ready() -> void:
	print("[AppConfig] API_BASE_URL=%s  (source=%s)" % [API_BASE_URL, config_source])
	print("[AppConfig] user_data_dir=%s" % OS.get_user_data_dir())
