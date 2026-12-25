# 移糖豆大作战（Tangdou Online）

<p align="center">
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

<p align="center">
  <img src="docs/screenshots/gameplay-battle.png" alt="移糖豆大作战运行截图" width="860" />
</p>

一款支持 **双人实时联机**、**跨端互通** 与 **实时语音连麦** 的 2D 卡通策略桌游。双方各自秘密排布 25 颗五色糖豆，通过石头剪刀布决出先手，轮流选择颜色从对手队底踢飞补位，终局全景揭晓并支持逐回合复盘。

---

## 核心特性

- **五阶段权威联机状态机（`tangdou-online-v1`）**
  1. **房间集合（`lobby`）**：支持一键快速自动匹配（`/ws?mode=quick`）与 4–8 位房号直连，支持房间上锁/解锁（上锁房自动跳过快速匹配，仅房号直连进入）。
  2. **秘密布阵（`prep`）**：3 分钟限时排布 25 颗五色糖豆（红/绿/蓝/黄/褐各 5 颗），支持点选移动、拖拽及一键预设（随机打乱 / 彩虹交替 / 同色分组），双方排列互不可见。
  3. **猜拳定先手（`rps`）**：石头剪刀布每轮限时 10 秒，超时自动判负，平局自动重赛。
  4. **攻击阶段（`battle`）**：轮流选择一种颜色，从对手队底（`#1`）向队尾（`#25`）扫描首颗同色糖豆，连同其前方糖豆一并踢飞并向前补位；攻方在分出胜负前看不到攻击效果，受击方即时看到最新队列与被踢飞明细。率先清空对手 25 颗糖豆者获胜。
  5. **终局全景揭晓与复盘（`finished`）**：完整公开双方初始 25 颗糖豆队列、胜负统计，内置可调倍速（0.75x / 1x / 1.5x / 2x）的逐回合动态复盘播放器，支持双方确认「再来一局」。
- **多端客户端互通**
  - **Godot 4.7 客户端（桌面 / Web）**：原生 2D 卡通桌面渲染与动画，可导出 WebAssembly 网页版。
  - **Uni-app 轻量化客户端（H5 / 微信小程序 / 支付宝 / 抖音 / App）**：Vue 3 + TypeScript 实现，完整复刻五阶段联机玩法与终局复盘，与 Godot 网页版共享同一权威服务端直接互通对战。
- **三层跨端实时语音连麦**
  - 浏览器之间（H5 / Godot Web ↔ H5 / Godot Web）：标准 **WebRTC** 点对点实时语音。
  - 微信小程序之间：微信官方实时语音 **`wx.joinVoIPChat`**。
  - 跨平台（小程序 ↔ 浏览器）或受限网络：自动降级为 **按住说话（`voice_clip`）** 实时对讲。
- **断线重连与服务端高可靠保护**
  - 私有 `resume_token` 持久化，支持「最近未结束对局」一键返回。
  - 掉线默认保留原席位 **4 分钟**，布阵 / 猜拳 / 攻击阶段倒计时自动暂停；支持在线对手选择「继续等待」「生成 6 位一次性接管口令（换设备恢复）」或「超时判胜」。
  - 关键状态变更自动原子落盘 JSON 快照，服务端重启后自动恢复活跃房间。

---

## 项目结构

```text
.
├── project.godot              # Godot 4.7 主客户端工程配置
├── scenes/                    # Godot 主场景
├── scripts/                   # Godot 游戏逻辑、联机协议与 WebRTC 语音桥接
│   ├── game/                  # prep / rps / battle / reveal 等各阶段脚本
│   ├── net/                   # WebSocket 连接、协议编解码、语音信令
│   └── main.gd                # 主状态控制器
├── autoload/                  # Godot 全局单例（音效、存档、国际化、调参）
├── localization/              # 中文本地化文案
├── server/                    # Node.js (ws) 权威联机服务端与自动化测试
│   ├── authoritative_server.mjs
│   ├── server.test.mjs
│   └── e2e_clients.mjs
├── clients/
│   └── uni-app/               # Vue 3 + TypeScript 多端轻量化客户端（H5 / 小程序 / App）
│       ├── src/core/          # 协议、连接、三层语音引擎、本地存储、音效
│       ├── src/components/    # 糖豆槽位、顶栏、语音浮层、掉线恢复、设置与隐私弹窗
│       ├── src/pages/         # 主对局页（index）与用户协议/隐私页（legal）
│       └── tests/             # 协议核心单元测试
├── docs/screenshots/          # README 展示截图
├── test/                      # Godot 测试套件
└── tools/                     # 校验、构建与截图脚本
```

---

## 快速开始

### 1. 启动 Node.js 权威联机服务端

环境要求：Node.js 18+（推荐 20+）

```bash
cd server
npm install   # 或 pnpm install --frozen-lockfile --prod
HOST=0.0.0.0 PORT=8788 node authoritative_server.mjs
```

启动后可访问：
- 健康检查：`http://127.0.0.1:8788/healthz`
- WebSocket 入口：`ws://127.0.0.1:8788/ws`

运行服务端自动化测试：

```bash
cd server
node --test server.test.mjs
```

### 2. 运行 / 构建 Uni-app 多端客户端（H5 & 微信小程序）

```bash
cd clients/uni-app
npm install
```

- **本地启动 H5 开发预览**：
  ```bash
  npm run dev:h5
  ```
- **构建 H5 生产包**（输出至 `clients/uni-app/dist/build/h5`）：
  ```bash
  npm run build:h5
  ```
- **构建微信小程序包**（输出至 `clients/uni-app/dist/build/mp-weixin`，用微信开发者工具导入运行）：
  ```bash
  npm run build:mp-weixin
  ```
- **构建 Android APK 安装包**（需要 JDK 17 + Android SDK；也可直接从 [GitHub Releases](https://github.com/CambridgeZ/tangdou-online/releases) 下载现成 APK）：
  ```bash
  npm run build:android
  ```
  > 安装 APK 后，可在首页底部点击「服务器」胶囊或右上角「设置」，自由填写任意局域网 IP:端口或域名并点击连通性检测。
- **类型检查与协议单元测试**：
  ```bash
  npm run type-check
  npm test
  ```

> 环境变量配置可参考 [`clients/uni-app/.env.example`](clients/uni-app/.env.example)（支持自定义默认 `VITE_DEFAULT_WS_URL`、微信小程序 `VITE_WECHAT_APPID` 及云开发语音签名配置）。

### 3. 运行 / 导出 Godot 4.7 客户端

- 使用 **Godot 4.7+** 打开根目录 [`project.godot`](project.godot) 即可运行。
- 导出 Web 版本：
  ```bash
  npm run export
  ```

---

## 权威服务端环境变量

| 环境变量 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `HOST` | `127.0.0.1` | 监听地址（局域网/公网联机请设为 `0.0.0.0`） |
| `PORT` | `8788` | HTTP 与 WebSocket 端口 |
| `RPS_DURATION_MS` | `10000` | 猜拳每轮限时（毫秒） |
| `RECONNECT_GRACE_MS` | `240000` | 掉线席位保留时长（毫秒，默认 4 分钟） |
| `TAKEOVER_CODE_TTL_MS` | `300000` | 一次性 6 位接管口令有效期（毫秒） |
| `VOICE_RECONNECT_GRACE_MS` | `15000` | 语音闪断自动恢复宽限期（毫秒） |
| `VOICE_ICE_SERVERS_JSON` | Google STUN | 自定义 WebRTC STUN/TURN 服务器 JSON 数组 |
| `STATE_SNAPSHOT_FILE` | `server/data/rooms_snapshot.json` | 房间状态原子快照路径（设为 `off` 可关闭） |

---

## 开源许可

本项目基于 [MIT License](LICENSE) 开源。部分内置字体与第三方素材遵循其各自开源协议，详见 `docs/provenance/` 目录。
