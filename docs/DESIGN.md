# ForYou 设计基线

## 1. 参考与素材

| 用途 | 来源 |
| --- | --- |
| 材质/排版基调 | 用户提供的《存根》复刻包帧 F45（设置）、F01（概览）、F50（深色） |
| 图标 DNA | 用户提供的 LUMI 图标（折叠信纸 + 两条白色短划） |
| 字体 | MiSans 400/500/600（中文正文）、Nunito 800（Latin 字标）、Tabler Icons（线性功能图标） |

生图统一走 `openai-compat` + `gpt-image-2.6-flare`，quality=high，参考图通过 `edit_image(source_path…)` 上传，提示词只描述"要改什么"，材质与构图交给参考图约束。

## 2. 色彩

| Token | 值 | 用途 | 对比度 |
| --- | --- | --- | --- |
| canvas | `#EEEBDE` | 设置/列表底色 | 与墨色 14.9:1 |
| chatCanvas | `#F3EDE1` | 聊天底色 | — |
| paper | `#FFFBF1` | AI 气泡、卡片 | 与墨色 16.8:1 |
| ink | `#1C1A17` | 主文字 | — |
| mutedInk | `#6E6659` | 次要文字 | 4.86:1 |
| coral | `#C8433A` | 主强调、我的气泡 | 白字 4.86:1 |
| coralSoft | `#E86A5C` | 高亮、渐变 | 黑字 5.5:1 |
| nightCanvas / nightCard | `#0B0B0B` / `#17171A` | 深色外观 | 与 `#F2EFE9` 15.2:1 |

主色刻意压在黑白对比交叉点（亮度 0.17913）之下，这样 `LunaColors.onFill` 会稳定返回白色，避免珊瑚底上出现黑字。

## 3. 字体与字号

- 正文：MiSans 400 / 16sp / 行高 1.42 / 字距 0.15（聊天气泡）
- 行标题：MiSans 600 / 16–17sp
- 说明：MiSans 400 / 12.5–13.5sp，色 `mutedInk`
- 字标：Nunito 800，`-0.5` 字距，随页面墨色自动取色

## 4. 形态

- 卡片圆角 22，气泡 22（连续气泡收窄到 8），胶囊半高圆角
- 描边 0.8，颜色 `paperBorder`（`#1F4A3A28`）
- 单层阴影，模糊不超过 8，禁止彩色光晕

## 5. 动效

- 弹性统一走 `LunaSpringValue` 与 `LunaGlassMotion` 的弹簧表
- 玻璃层在高速转场时自动降到 1-tap 采样（`LiquidGlassFastMotion`）
- 系统返回手势：`LunaGlassPageRoute` 接管 predictive back，跟手位移 96% 屏宽、缩放 0.95，取消回弹、提交交给 pop 弹簧
- 所有动画入口尊重 `MediaQuery.disableAnimationsOf`

## 6. 生图提示词（存档）

**图标（初版，最终采用）**
> A premium mobile app icon, 1024x1024, for an AI companion chat app named "ForYou". Design: a soft folded-paper / origami letter form rendered in a warm coral-red gradient (#F4574F to #E23B3B), slightly tilted like a card being handed to you, with a subtle inner fold shadow. On the folded face, two short rounded white dashes stacked vertically near the upper-left, reading like gentle closed eyes / a tiny smiling face. The shape sits centered on a warm ivory-white (#FBF7F0) rounded-square background with a very soft, wide ambient shadow beneath it, and a faint warm glow. Style: modern iOS app icon, flat vector with soft 3D paper depth, clean edges, no text, no letters, no border, no mockup frame, minimal, elegant, high-end, App Store award-winning aesthetic, crisp at small size.

**首页列表（参考 F45）**
> Take only the material and typography language from the reference: warm cream canvas (#EEEBDE), flat paper cards (#FDF8EC) with 20-22px radius and a 1px warm hairline border (no heavy shadows), near-black ink (#1C1A17), muted warm-grey captions, one coral accent (#C8433A), thin line icons, generous spacing, big calm headings. … four conversation cards … floating cream glass capsule bar … separate coral circular plus button … flat, quiet, premium. No device frame, no watermark, no 3D, no heavy gradients.

**设置页（参考 F45）**
> Use the reference only for its calm grouped-card settings language: cream background (#EEEBDE), grouped paper cards (#FDF8EC) with ~22px radius, hairline dividers, 20px thin line icons on the left of each row, near-black titles, 12.5px warm-grey subtitles, coral accent for values and switches. … 用户昵称 / 性别 segmented control / 人设集 / 记忆集 / 外观 / 模型与 Key / 检查更新 / 全局日志 / 关于 ForYou …

**平板双栏（参考 F45）**
> Use the reference only for its visual language … LANDSCAPE TABLET UI mockup (2048x1536) … left paper sidebar with 5 conversations, right chat pane with floating glass pill, paper/coral bubbles, quoted reply, reaction, cream glass composer … no bottom navigation on tablet.

**对话页（参考 F45 材质）**
> Mobile app UI design mockup … warm ivory #F3EDE1 … floating glass status pill … paper-white incoming bubbles, coral outgoing bubbles, quoted reply block, reaction pill … cream glass composer …
