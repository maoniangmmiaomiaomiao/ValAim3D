# ValAim3D

**瓦洛兰特风格的 3D 本地瞄准训练器 · Godot 4 制作 · 绿色便携零安装**

A Valorant-style 3D aim trainer built with Godot 4 — 8 training modes, true Valorant
sensitivity math (0.07 yaw), fully portable, zero install, zero external assets.
*(English summary at the bottom.)*

![主菜单](docs/screenshots/menu.png)

## 这是什么

给瓦洛兰特（VALORANT）玩家的本地瞄准训练器：下载、双击、全屏开练。
不联网、不安装、不写注册表——删掉文件夹就等于彻底卸载。

**核心卖点：灵敏度和瓦洛严格同公式。** 视角转动角度 = 鼠标计数 × 0.07 × 灵敏度，
和瓦洛本体一字不差（与 DPI 无关）。把你游戏里的灵敏度数字原样填进设置，
这里的一次甩枪就是瓦洛里的那一次甩枪（cm/360 完全一致）。

## 八个训练模式

| 模式 | 对标 | 练什么 |
|---|---|---|
| 定点爆头 Gridshot | Aim Lab Gridshot | 3 常驻靶，手速 + 准度基本功 |
| 六目标 1w6t | KovaaK 经典 1wall6targets | 6 球同屏快速清，社区最出名的点击科目 |
| 追踪 Tracking | Tracking 类 | 准星贴住游走球（不点击），拼在靶时间 |
| 爆头横移 Strafing | Tile Frenzy Strafing 类 | 爆头线上的移动头，随机变向像真人 AD 走位 |
| 甩枪 Flick | Flick 类 | 单靶大跨度（新靶保证 ≥3m 外），练大幅甩枪 |
| 微甩微调 Small Flicks | Small Flicks 类 | 靶总在准星附近冒出，练瓦洛最吃的小幅修正 |
| 小靶精准 Microshot | 1w6t extra small | 微靶（≈0.9° 视角），极限精度 |
| 双靶切换 Switch | Target Switch 类 | 两球只打金色，打错按纪律计脱靶 |

靶子的**角度大小对齐 KovaaK 原版场景数据**（标准 1w6t ≈1.7°、微靶 ≈0.9°，
依据社区场景文件 dump 的原始参数换算），不是拍脑袋定的。

60 秒一局，结算给 **S / A / B / C / D 评级** + 命中率 + 平均击杀间隔 / 在靶率，
并显示各评级线；每个模式独立保存最高分。

![六目标](docs/screenshots/sixshot.png)
![追踪](docs/screenshots/tracking.png)
![结算](docs/screenshots/results.png)

## 快速开始

**方式一（推荐，懒人包）**：去 [Releases](../../releases) 下载完整 zip（内含引擎），
解压后双击 `启动游戏.bat`。

**方式二（从源码）**：
1. 克隆本仓库
2. 双击 `setup_engine.bat` —— 自动从 Godot 官方下载 4.7 标准版（约 80 MB）、
   校验 SHA-512、解压到 `engine\`
3. 双击 `启动游戏.bat`

> 系统要求：Windows 10/11，任意近十年的独显/核显（游戏渲染极简，很容易跑满高帧）。

## 按键

| 键 | 作用 |
|---|---|
| 鼠标 | 转视角 / 左键射击 |
| ESC | 暂停 / 继续（暂停立即释放鼠标；Alt+Tab 切出会自动暂停） |
| P | 显示 / 隐藏性能角标（帧率 / 分辨率 / 显卡） |

## 设置

菜单「设置」里可改：瓦洛灵敏度（默认 0.15）、鼠标 DPI（只影响 cm/360 换算显示，
不影响手感）、准星颜色 / 长度 / 粗细 / 间隙 / 中心点（实时预览）。

![设置](docs/screenshots/settings.png)

## 数据与卸载

所有数据（设置、最高分）存在游戏文件夹内的 `save\` 里——**不写 AppData、不写注册表**。
存档采用原子替换+崩溃自愈，断电也毁不掉纪录。卸载 = 删除整个文件夹。
（引擎启动时会在 AppData 留一个恒为空的文件夹壳，启动器每次顺手清掉。）

## 工程特色

- 纯 GDScript + 全代码构建 UI / 合成音效 / 程序化图标 —— **零外部资源，源码不足 100KB**
- 显示与命中判定共用同一份靶数据（结构上杜绝"看着打中却不算分"）
- 内置 **127 项自动化验收**（`--autotest`）：计分公式手算例、评级边界、存档往返、
  8 模式 UI 全流程、防"暂停死锁"回归——改完代码跑一遍就知道有没有搞坏
- 详见 [CONTRIBUTING.md](CONTRIBUTING.md)（含代码"铁律"清单）

## 许可

[MIT](LICENSE)。引擎为 Godot Engine（MIT），声明见 [THIRDPARTY.md](THIRDPARTY.md)。

---

## English

**ValAim3D** is a portable, zero-install 3D aim trainer for VALORANT players, built
with Godot 4.7 (pure GDScript, no external assets, source < 100KB).

- **8 modes**: Gridshot, 1wall6targets, Tracking, Strafing heads, Flick, Small Flicks,
  Microshot, Target Switch — target angular sizes calibrated against original KovaaK
  scenario data (~1.7° for 1w6t, ~0.9° for micro).
- **Exact VALORANT sensitivity math**: `angle = counts × 0.07 × sens`, identical to the
  game and DPI-independent — enter your in-game sens and get the same cm/360.
- **S/A/B/C/D grading** per 60s round, per-mode high scores, crosshair customization.
- **Fully portable**: all data lives in the game folder (`save\`), atomic save writes,
  delete the folder to uninstall. Alt-Tab auto-pauses; ESC always releases the mouse.
- **127 built-in self-checks** (`--autotest`): scoring hand-calc examples, grade
  boundaries, save round-trip, full UI flow across all 8 modes.

**Quick start**: grab the full zip from [Releases](../../releases) and double-click
`启动游戏.bat` (the launcher), or clone + run `setup_engine.bat` (downloads Godot 4.7
from the official release with SHA-512 verification). Windows 10/11.

UI is currently Chinese-only; English localization is on the roadmap. License: MIT.
