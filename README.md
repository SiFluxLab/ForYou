# ForYou

**为你而写的 AI 角色聊天。** Flutter + Rust + Impeller，本地优先、自带 Key、零后端。

> 本项目基于 MIT 许可的 [Luna](https://github.com/younai666/luna) 改造，保留原始版权与许可（见 `LICENSE`、`NOTICE`）。

## 这一版做了什么

- **角色卡首页**：全屏窗光、海雾、细雨或掠月云，在停留和左右循环滑卡时都在动。卡片各有纸张材质，Dock 下方不再有底板。
- **角色头像**：自选头像优先；未设置时只显示名字首字。四张内置肖像可以在人设页手动选择。
- **模型配置**：模型目录独立全页，可搜索、刷新和手动添加；常用连接信息集中显示，六档思考强度有说明。
- **聊天音效**：在「我」中开启，可单独调整发送和收到消息声。不会为历史补齐或后台消息播放聊天音效。
- **交互修复**：Android 14 及以上接入系统预见性返回进度；从私聊或群聊点击照片时，即使高清原图尚未解码，大图也有稳定的内容区域。

- **新视觉**：奶油纸画布 + 珊瑚红气泡，MiSans（中文）+ Nunito（拉丁）字体，Tabler 线性图标；Android 自适应图标与启动页同步换肤。
- **新包名**：`com.foryou.app`，应用名 ForYou。
- **修复**：移除「语音通话」死按钮；自己发出的图片现在也能点开全屏（Hero 与 AI 图一致）。
- **节奏重构**：打字节奏以 Rust `CadenceTuning` 为唯一事实源，去掉 `%` 伪随机改为确定性哈希，新增 8s 阅读上限 / 9s 单泡上限 / 图片气泡独立预算 / 时间严格单调；Dart 侧只保留无原生引擎时的降级实现。
- **平板适配**：新增 `LunaResponsive`（600 / 840 / 1200 断点），聊天列 720、设置列 840、Dock 520 居中、横屏压缩顶部留白、成员网格自适应列数。
- **测试**：新增节奏边界、图片查看器、响应式断点等用例（CI 全量跑 Flutter + Rust 测试）。
- **预见性返回**：开启 Android 13+ 的 `enableOnBackInvokedCallback`，`LunaGlassPageRoute` 自己接管 `handleStartBackGesture/Update/Cancel/Commit`，返回手势跟手位移 + 缩放，取消可回弹。
- **细节**：对话列表改为纸质卡片；首页换成大标题 `ForYou` + 副标题；设置页昵称/性别补上线性图标（随包 Tabler 图标字体）。

## 构建与发布

`main` 分支每次 push 触发 `.github/workflows/ci.yml`（analyze + test + Rust test + 未签名 arm64 APK）。
打 tag（如 `v0.1.0`）触发 `.github/workflows/release.yml`：用仓库 Secrets 里的 keystore 签名，并创建 GitHub Release 附 APK 与 SHA256SUMS。

需要的 Secrets：`FORYOU_KEYSTORE_BASE64`、`FORYOU_KEYSTORE_PASSWORD`、`FORYOU_KEY_ALIAS`、`FORYOU_KEY_PASSWORD`。

## 许可

MIT，见 `LICENSE`；第三方字体/图标许可见 `NOTICE`。
