# Godot AI

Connect AI assistants to a live Godot editor via the [Model Context Protocol](https://modelcontextprotocol.io/introduction) (MCP).

Godot AI bridges Claude Code, Codex, Antigravity, and other MCP clients with your editor — inspect scenes, create nodes, modify properties, run tests, search project files, and more, all from a prompt.

## Quick Start

1. Copy `addons/godot_ai/` into your project's `addons/` folder
2. Enable the plugin: **Project > Project Settings > Plugins > Godot AI**
3. Pick your MCP client in the **Godot AI** dock and press **Configure**

The plugin auto-starts the MCP server and connects over WebSocket. No manual configuration required.

## Requirements

- Godot 4.3+ (4.4+ recommended)
- [uv](https://docs.astral.sh/uv/) (used to install the Python server)
  <details>
  <summary>Install uv</summary>

  **macOS / Linux:**
  ```bash
  curl -LsSf https://astral.sh/uv/install.sh | sh
  ```

  **Windows (PowerShell):**
  ```powershell
  powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"
  ```

  **Homebrew (macOS / Linux):**
  ```bash
  brew install uv
  ```

  **pipx:**
  ```bash
  pipx install uv
  ```

  See the [uv install docs](https://docs.astral.sh/uv/getting-started/installation/) for more options.

  </details>
- An MCP client ([Claude Code](https://docs.anthropic.com/en/docs/claude-code) | [Codex](https://openai.com/index/codex/) | [Antigravity](https://www.antigravity.dev/))

## Documentation

Full documentation, contributing guide, and source code: [github.com/hi-godot/godot-ai](https://github.com/hi-godot/godot-ai)

## License

[MIT](LICENSE)

---

# 📓 專案本地筆記：友人 Web 測試部署備忘

> ⚠️ 這段是 **personality-dungeon 專案自己的部署備忘**，附在第三方外掛 README 末尾，**升級 godot_ai 外掛時可能被覆蓋**。權威版本請看後端 repo 的 `docs/友人web測試_部署SOP.md`。
> 兩份 repo（不同檔！）：**Windows `/mnt/c/Users/n1166/personality-dungeon`** = Godot 前端（編輯/匯出在這）；**WSL `/home/user/personality-dungeon`** = Python 後端 + venv + production 資料（後端、tunnel 都在這跑）。

## 1. 每次 Godot Export 後 → 必做 copy

Godot 匯出的 web build 落在 **Windows 端** 的 `web_build/`，但後端是用 **WSL 端** 的 `web_build/` 來 serve。**每次 Export 完都要把檔案 copy 過去**，否則朋友看到的還是舊版。

```bash
# 在 WSL：
cd /home/user/personality-dungeon
rm -rf web_build && mkdir -p web_build
cp /mnt/c/Users/n1166/personality-dungeon/web_build/* web_build/
```

- 匯出設定：Godot ▸ Project ▸ Export ▸ **Web** preset ▸ Export Project ▸ **取消 Export With Debug** ▸ 存到 `web_build\index.html`（覆蓋）。
- 後端用 StaticFiles 即時讀盤 → **只改前端、copy 完免重啟後端**（只有改 `api/`、`simulation/` 才要重啟）。
- 驗證有換到新 build：`curl -s -I https://<tunnel>/play/index.pck | grep -i content-length`（看大小有變）。
- 朋友若看起來像舊版 = 瀏覽器快取 → 請他**硬重新整理**（或無痕視窗）。

## 2. 後端 server 開 / 關（在 WSL）

```bash
# 開（一定要用這個 script，帶隔離 env + detach，關終端機不會死）
cd /home/user/personality-dungeon
bash scripts/run_playtest_server.sh

# 關
kill $(cat logs/playtest_server.pid)     # 或：pkill -f 'api.server'
```

- 後端聽 **port 8001**。script 有防呆：8001 已在跑就不會重複啟動（會提示既有 PID）。
- ⚠️ **絕不手打 `python -m api.server`** —— 沒帶隔離 env 會去讀寫 production 資料（ecology 211）。一律用 script（它把四個 store 的 OUT_DIR 改寫到 `reports/playtest_2026/`，與 production 完全隔離）。

## 3. Tunnel 方式 + 外曝風險

用 **Cloudflare quick tunnel**（cloudflared）把本機 8001 暴露到公網：

```bash
# 開通道
~/.local/bin/cloudflared tunnel --url http://localhost:8001 --no-autoupdate > logs/cloudflared.log 2>&1 &
# 取得網址
grep -oE "https://[a-z0-9-]+\.trycloudflare\.com" logs/cloudflared.log | head -1
# 關通道
pkill -f 'cloudflared tunnel --url'
```

- **朋友連結 = `<上面網址>/play/`**（一定要帶 `/play/`，根 `/` 回 404 是正常）。同源 serve 遊戲 + API，免 CORS。

**⚠️ 網路外曝風險（公開測試前要知道）：**
- **完全公開、零帳號**：拿到網址的任何人都進得來，沒有登入/驗證。網址是隨機子網域，但**只是「靠難猜」**——一旦被截圖/轉傳/貼到聊天室就等於公開。
- **所有 API 端點全部可達**（`/pvp`、人格分析等），可能被亂打、灌資料、或被自動掃描。
- **後端跑在你自己的機器上**：api.server 若有 bug/漏洞，攻擊面會落到你本機；只開測試需要的時段、測完就關通道。
- **資料隔離但仍會被寫**：playtest 寫進 `reports/playtest_2026/`（不碰 production 211），但朋友送的遺言文字等會存在你機器上。
- **Cloudflare 是中間人**：所有流量經 Cloudflare 代理，內容可被其記錄/快取（quick tunnel 本就是給臨時測試、非正式生產，可能不穩或被限流）。
- **降風險**：只在測試時段開、結束立刻 `pkill cloudflared`；連結只私下給信任的朋友、別公開貼；別在同台機器上同時跑含 production 的服務在 8001。

## 4. Server / tunnel 重開 → 會產生新網址，要重發連結

quick tunnel **每次重啟 URL 都會變**（隨機子網域）。

- 重開後：**只需把新的 `<新網址>/play/` 重發給朋友**。
- 不必重匯出、不必改任何前端設定（web 走同源 `window.location.origin`，tunnel 換網址自動跟著對）。
- 例外：只有「在 Godot 編輯器內」開發要連 tunnel 時，才需改 `config.cfg` 那一行。
