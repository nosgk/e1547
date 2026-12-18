# AGENTS.md

## e621 API（改网络相关代码前必读）

任何涉及 e621 接口、搜索语法、响应解析的改动，先读 **[docs/e621-api.md](docs/e621-api.md)**：两份权威资料（`docs/e621-openapi.yaml`、根目录 `e621-api文档.htm`）＋ 逐项实测的事实表 ＋ curl 验证模板。禁止凭记忆写参数——同功能端点路径会变（例：总数端点老路径 `/counts/posts.json` 已 404，现行 `/posts/count.json`），差一个词就是另一个路由。

## 推送到 GitHub 前的本地检查（固定收尾）

- GitHub Actions 构建脚本（如 `deployment.yml`、`landing.yml`）仅负责构建与打包，禁止在其中塞入 lint / 格式化 / 静态分析检查。
- **任何改动在提交并推送到 GitHub 仓库前，必须在本地完成以下检查且全部通过**：
  - 新 UI 文案同步补 `assets/i18n/zh-CN.json`（单行条目：en/zh/ctx，占位符 `{name}`，保持既有键的排序与缩进风格；可用 `dart run tools/i18n_check.dart` 核对无缺失词条）
  - 主工程门禁：`dart format <改动文件>`（推送前可用 `dart format --output=none --set-exit-if-changed lib test` 确认无未格式化文件）→ `flutter analyze` → 清空代理后 `flutter test`（`http_proxy`/`https_proxy`/`all_proxy` 置空，否则 `flutter_tester` 的本地 WebSocket 连不上）
  - 若改动涉及 `landing/` 独立子包，还需在 `landing/` 目录下执行 `flutter pub get`、`dart format --output=none --set-exit-if-changed .` 与 `flutter analyze`
