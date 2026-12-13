# ForYou RP 模式契约 v1

> 许可证说明：梨园 Liyuan 主项目为 PolyForm Noncommercial，**不得把其源码 / 提示词 / 资源复制进本仓库**。本契约只借用公开的产品结构（台上/幕后、世界状态、设定集、分支改稿），实现必须是 ForYou 自己的代码（Rust + Dart）。

## 产品结构

- 首页顶部新增模式切换：`聊天` / `扮演`。两者共用角色卡与模型配置；`扮演` 进入 RP 场景。
- RP 场景（Scene）= 角色卡 + 世界设定 + 设定集（Lore）+ 世界状态（State）+ 回合（Turn）+ 分支（Branch）。
- 台上只显示：正文/旁白、角色对话、分岔选项、用户输入、导演备注（瞬时，不落历史）。
- 幕后：世界状态、登场名录、设定检索、改稿、回滚分支。过程数据（提示词、工具回执）不得进入用户可见历史。

## Rust API（`rust/src/api/rp/`，FRB 导出）

```rust
pub struct RpSceneDto { id, card_id, title, world, created_at_ms, updated_at_ms, turn_count: u32 }
pub struct RpLoreDto  { id, scene_id, title, keys: Vec<String>, content, constant: bool, enabled: bool }
pub struct RpTurnDto  { id, scene_id, branch_id, kind: String /* user | assistant | narration */,
                        text: String, created_at_ms: i64, edited: bool }
pub struct RpChoiceDto { id: String, label: String }
pub struct RpStateDto { time: String, place: String, present: Vec<String>, threads: Vec<String> }
pub struct RpOutcomeDto { turn: RpTurnDto, narration: Option<String>, choices: Vec<RpChoiceDto>,
                          state: RpStateDto, error: Option<String>, used_model: String }

rp_mode_get() -> String                         // "chat" | "roleplay"
rp_mode_set(mode: String)
rp_create_scene(card_id: String, title: String, world: String) -> RpSceneDto
rp_list_scenes() -> Vec<RpSceneDto>
rp_scene(scene_id: String) -> Option<RpSceneDto>
rp_delete_scene(scene_id: String)
rp_turns(scene_id: String, branch_id: Option<String>, limit: u32) -> Vec<RpTurnDto>
rp_send(scene_id: String, text: String, director_note: Option<String>, request_id: Option<u32>) -> RpOutcomeDto
rp_rewrite(scene_id: String, turn_id: String, instruction: String, request_id: Option<u32>) -> RpOutcomeDto
rp_branch(scene_id: String, from_turn_id: String) -> String
rp_state(scene_id: String) -> RpStateDto
rp_lore_list(scene_id: String) -> Vec<RpLoreDto>
rp_lore_save(lore: RpLoreDto) -> RpLoreDto
rp_lore_delete(scene_id: String, lore_id: String)
```

- 复用现有 `send_chat_completion(messages, system_prompt_override, card_id, request_id, …)` 完成模型调用，不另写 HTTP/鉴权。
- 存储：`rp.sqlite3`（WAL、synchronous=FULL、busy_timeout 5s），表见实现；WAL + 每场景分支。
- 分支：`branch_id` 为从根到该回合的路径标识；`rp_branch` 基于某回合新建分支，旧分支数据保留。
- 改稿：追加修订（`rp_turn_revisions`），读取时投影；不改写原行。
- 分岔：模型回复允许输出 `[[CHOICE: 选项A | 选项B | 选项C]]`（2–4 项），由 Rust 解析并剥离；没有则返回空。
- 旁白：模型回复允许 `[[NARRATION]]` 前缀块，或纯文本按段落判定；实现须稳定、可测。

## Flutter（`lib/rp/**`）

- `RpStore` 抽象 + `FakeRpStore`（测试）+ 后续 `RustRpStore` 适配生成绑定。
- `RpHomeScreen`：场景卡列表（纸质），新建/删除/进入；空态有创建入口；无死按钮。
- `RpStageScreen`：复用 `LunaChatFeed` 的视觉语言；正文/旁白块、角色气泡、分岔卡、输入条（含导演备注）。
- 改稿：最近一条 AI 回合上的“改稿”入口；分支：回合长按菜单“从这里重开”。
- 状态/设定：抽屉或纸卡面板，只读 + 设定 CRUD。
- 视觉：沿用 `LunaDesign` / `LunaPaperStyle` / `LunaPaperCard`；不得引入第二套色板或默认 Material 控件风格。
- 所有按钮必须有实现；不可用的功能要么隐藏，要么禁用并说明原因。

## 验收

- `flutter analyze` 0 issue；RP 相关单测 + 既有全量测试通过。
- 手动路径：切换模式 → 新建场景 → 发一句 → 看到旁白/对话/选项 → 选一个 → 改稿 → 分支 → 删除场景；每步都有可见反馈。
- 截图对照 UI 一致性；检查无死按钮、无空回调、无 TODO 占位。

## v2：对齐梨园行为（仅行为规格，代码需自行实现）

> 只移植**行为**，不复制 TS 源码、提示词原文或资源。文件命名/结构按 ForYou 自己的风格。

### 世界状态（State）
- 字段：`time`、`location`、`characters{ name: {affinity:-100..100, status, notes, at} }`、`inventory[]`、`flags{}`、`plot_threads[]`、`roster{characters,places,items,events}`。
- 补丁语义：time/location 整体替换；characters 按名合并、`null` 删除；inventory/plot_threads **整组替换**；flags 按键合并、`null` 删除；未知顶层键拒绝并回告警。
- 角色键归一：大小写/首尾空白不敏感，避免同名多份。
- 地点归一：location 变化时，未显式指定离场的角色 `at` 归空（跟随场景）。
- 名录：每次补丁后登记新出现的角色/地点/物品/剧情线，记“首次登场时间”；容量 100/100/60/30，超限丢最旧；索引**全量列名字**（宁可不带时间也不能截名）。

### 台上装配（Rust）
- system 静态区：角色卡（描述/性格/场景/示例）、用户扮演、世界设定（常驻设定条目）、消息流约定、卡作者附加指令。**字节稳定**，利于前缀缓存。
- 动态尾部（作为 user 块，顺序固定）：【世界状态】→【登场名录】→【相关设定】（命中条目标题）→【设定集索引】（非蓝灯标题，≤约 2000 字，超出截断并注明剩余数）→【剧情记忆】（可选）→【卡作者末端指令】→【导演备注】（用户瞬时输入，不落历史）。
- 历史只回放定稿正文（套用改稿投影后），不含过程/工具/修订。
- 设定集分三档：常驻（全文进 system）、关键词命中（给标题+按需检索）、索引（全量标题）。提供 `rp_lore_search` 按需取正文。

### 分支 / 改稿 / 压缩
- 分支：一条会话树，模式是视图；story 视图过滤非剧情条目。分支切换必须携带截止回合。
- 改稿：追加式修订，读取时投影；改稿请求本身不进历史。
- 压缩：保留最近 6 拍原文；可裁正文 ≥2000 字才触发；摘要条目记录 `covers_through`，后续压缩合并旧摘要；旁路生成期间若分支变化则丢弃（叶守卫）；被裁正文先归档再落摘要。
- 分岔：模型可输出 2–4 个选项；用户选择即作为下一条用户输入。

### Flutter 呈现
- 前情提要作为流首的纸面块（非气泡），可展开。
- 状态/名录：纸卡面板，可编辑（角色好感/状态/备注、物品、剧情线、时间地点）。
- 设定集：列表 + 搜索 + 新增/编辑/删除 + 常驻开关。
- 压缩中：输入条上方细进度提示；失败可重试。
