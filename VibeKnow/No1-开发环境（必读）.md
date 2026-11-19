# 卷 01 · 开发环境与接口规范

## 1. 引擎与语言
- **引擎**：Godot 4.7.2
- **语言**：GDScript（不用C#）
- **对话系统**：Dialogic 2（仅作表现层），核心逻辑全由 JSON 驱动。

## 2. 平台与 UI 规范
- **目标**：PC (Windows) > Web > Android。
- **UI 基准**：横屏 1920×1080，`Stretch Mode: canvas_items`，`Aspect: keep`（黑边底色 `#0B0D12`）。
- **Web 约束**：禁用多线程（需取消 Thread Support），必须有“点击开始”页解锁音频，提供存档文本码（Base64）。

## 3. 数据与单例 (已建)
数据位于 `res://data/`：
- `character_pool.json`（随机姓名/立绘池）
- `events.json`（事件池）
- `schedule.json`（时间表，支持 `random:池名`）

**Autoload 单例**：
- `GameState`：存 `current_week`、`current_day`、`current_half`、五维数值(float)、`current_event_data`。
- `CharacterManager`：`generate_class_npcs()` 生成 NPC 并存入 `GameState.npcs`。
- `EventManager`：`get_event_for_current_time()` 获取当前事件；`execute_option()` 结算选项与 Buff。
- `BuffManager`：`add_buff()` / `advance_time()` 处理隐藏状态倒计时。

## 4. 当前进度与下一步
- **已完成**：JSON 驱动逻辑跑通，UI 骨架（HUD、底部按钮）搭好，`Main.gd` 已接通数据刷新。
- **下一步**：用 `Main.gd` 唤醒 Dialogic 2（`Dialogic.start()`），读取 `GameState.current_event_data` 动态显示文本，并在 `timeline_ended` 信号中推进时间。

