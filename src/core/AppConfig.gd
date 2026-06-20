# res://src/core/AppConfig.gd
# 全域連線設定。在 Project → Autoload 以 "AppConfig" 名稱載入。
#
# 所有 HTTP client 的 api_base_url 預設值都指向這裡；
# 若要切換環境（本機 / 遠端），只需改這一個檔案。
extends Node

# WSL2 內的 FastAPI 後端位址。
# WSL2 已切換為 mirrored 網路模式（.wslconfig networkingMode=mirrored），
# Windows 與 WSL 共用 localhost，故直接用 127.0.0.1 即可，不再依賴會變動的虛擬網卡 IP。
# Port 8001：8000 已被 Godot AI MCP server 佔用（mirrored 下兩端共用 localhost，會撞）。
const API_BASE_URL: String = "http://127.0.0.1:8001"
