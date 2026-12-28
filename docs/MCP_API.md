# Z-Snap MCP API 规范（MCP_API）

> 服务名：`zsnap-mcp` ｜ 版本：`2.5.0` ｜ 协议版本：`2025-06-18` ｜ 传输：Streamable HTTP（`POST /mcp`）与 stdio（换行分隔 JSON-RPC）

## 1. 接入方式

### 1.1 HTTP（随 ZSnap.exe 主程序自动启动）

- 默认地址：`http://127.0.0.1:19893/mcp`
- 监听范围：仅回环地址 `127.0.0.1`，端口可在设置文件 `settings.ini` 的 `MCPPort` 修改（1024–65535）。
- 鉴权：设置 `MCPToken` 为空时不校验；非空时每个请求必须带 `Authorization: Bearer <token>`，否则返回 `-32001 unauthorized`。
- 请求体上限 8 MiB；`GET /` 返回服务标识与版本。

```json
{
  "mcpServers": {
    "zsnap": {
      "url": "http://127.0.0.1:19893/mcp"
    }
  }
}
```

### 1.2 stdio（独立进程，不依赖 GUI）

```json
{
  "mcpServers": {
    "zsnap": {
      "command": "zsnap-cli.exe",
      "args": ["--stdio"]
    }
  }
}
```

stdin / stdout 每行一条 JSON-RPC 消息。stdio 进程不持有交互悬浮层，`zsnap_capture` 的 `mode=region` 会返回明确错误并提示改用正在运行的 GUI 进程或 `full` / `monitor` / `rect`。

## 2. 协议方法

- `initialize`：返回 `protocolVersion`（回显客户端请求版本，缺省 `2025-06-18`）、`serverInfo: {name: "zsnap-mcp", version: "2.5.0"}`、`capabilities: {tools: {}}`。
- `notifications/initialized`：通知，无响应体。
- `tools/list`：返回 6 个工具的定义数组。
- `tools/call`：`params.name` 必填，`params.arguments` 为对象；返回 `content` 数组（文本块 + 可选图片块）与 `isError`。
- `ping`：返回空对象结果。
- 未知方法：`-32601`；参数缺失：`-32602`；JSON 解析失败：`-32700`；非法请求：`-32600`。

标准错误响应形如：

```json
{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}}
```

工具结果信封：

```json
{
  "content": [
    {"type": "text", "text": "{\"ok\":true,\"path\":\"...\"}"},
    {"type": "image", "data": "<PNG base64>", "mimeType": "image/png"}
  ],
  "isError": false
}
```

## 3. 工具清单

### 3.1 `zsnap_capture`

抓取屏幕区域，同时写入 Z-Snap 历史（最新在前），可选保存文件、复制剪贴板并返回 PNG 图片块。

- 参数：`mode`；类型：string；默认：`full`；说明：`full` 整个虚拟桌面；`monitor` 单个显示器；`rect` 显式矩形；`region` 在运行中的 GUI 桌面程序里弹出交互式悬浮层由用户框选
- 参数：`x` `y` `w` `h`；类型：integer；默认：—；说明：`mode=rect` 必填，`w`、`h` 必须为正
- 参数：`monitor`；类型：integer；默认：`0`；说明：`mode=monitor` 的显示器序号（从 0 开始，主屏不一定为 0，可先用 `zsnap_list_displays` 查询）
- 参数：`save`；类型：boolean；默认：`true`；说明：是否把图片写入磁盘；提供 `path` 时强制为 `true`
- 参数：`path`；类型：string；默认：空；说明：输出文件完整路径；扩展名 `.jpg` / `.jpeg` → JPEG，`.webp` → WebP，其余按 PNG 编码；省略时使用历史目录中的默认文件
- 参数：`format`；类型：string；默认：`png`；说明：`png` / `jpeg` / `webp`；仅在未指定 `path` 扩展名时生效
- 参数：`quality`；类型：integer；默认：`92`；说明：JPEG / WebP 质量，范围 40–100
- 参数：`copy`；类型：boolean；默认：`false`；说明：同时把结果写入 Windows 剪贴板
- 参数：`include_image`；类型：boolean；默认：`true`；说明：是否在响应中附带 PNG 图片块（设为 `false` 可减小响应体积）


成功时文本块内容示例：

```json
{
  "ok": true,
  "path": "ZSnap_20261227_101500_123.png",
  "width": 1920,
  "height": 1080,
  "source": "mcp:full",
  "history_id": "20261227_101500_123",
  "copied": false,
  "saved": true,
  "image_included": true
}
```

失败时 `isError=true`，文本块为 `{"ok":false,"error":"..."}`；常见错误：`rect mode needs positive w and h`、`unknown mode; use full, monitor, rect or region`、`screen capture returned no pixels`、`interactive region capture is not available in this process; ...`、`failed to write <path>`。

### 3.2 `zsnap_list_displays`

无参数。返回虚拟桌面边界与显示器列表（序号、`primary` 标志、像素边界）：

```json
{
  "ok": true,
  "virtual_screen": {"x": 0, "y": 0, "width": 1920, "height": 1080},
  "displays": [
    {"index": 0, "primary": true, "bounds": {"x": 0, "y": 0, "width": 1920, "height": 1080}}
  ]
}
```

### 3.3 `zsnap_history_list`

- 参数：`limit`；类型：integer；默认：20；说明：1–200
- 参数：`offset`；类型：integer；默认：0；说明：跳过前 N 条


返回 `{"ok":true,"total":<全部条数>,"items":[{id,path,width,height,bytes,created,source}, ...]}`，按新增在前排序。

### 3.4 `zsnap_history_get`

- 参数：`id`；类型：string；必填：是；说明：历史条目 id


返回该条目的元数据与 PNG 图片块；id 不存在时 `isError=true`。

### 3.5 `zsnap_history_delete`

- 参数：`id`；类型：string；必填：是；说明：历史条目 id


同时删除索引条目与磁盘图片文件；id 不存在时 `isError=true`。

### 3.6 `zsnap_capabilities`

无参数。返回服务版本、协议版本、可用采集模式、支持格式、当前生效热键、保存目录与历史目录等能力描述，用于客户端自检。

## 4. 最小调用序列（curl 示例）

```bash
curl -s http://127.0.0.1:19893/mcp \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"demo","version":"1.0"}}}'

curl -s http://127.0.0.1:19893/mcp \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'

curl -s http://127.0.0.1:19893/mcp \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"zsnap_capture","arguments":{"mode":"rect","x":0,"y":0,"w":640,"h":400,"include_image":false}}}'

curl -s http://127.0.0.1:19893/mcp \
  -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"zsnap_history_list","arguments":{"limit":5}}}'
```

## 5. 安全边界

- 只监听 `127.0.0.1`，不对外网开放；不要在不可信网络下把端口反向代理到公网。
- `zsnap_capture` 可读取当前桌面可见内容，`zsnap_history_list` / `zsnap_history_get` 可读取历史截图；请只接入可信的 AI 客户端。
- 需要鉴权时在设置中填写 `MCPToken`，客户端按 `Authorization: Bearer <token>` 发送。
- `mode=region` 由用户亲手框选，是「AI 请求、用户授权画面」的交互式隐私闸门。
