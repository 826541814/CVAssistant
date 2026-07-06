# CVAssistant

面向中国 Mac 用户的轻量级剪贴板历史工具。当前阶段目标是本机可运行可用；Developer ID 签名和公证流程已脚本化，上架和自动更新后续处理。

## 当前可用能力

- 菜单栏常驻。
- 后台记录纯文本和 URL 剪贴板内容。
- 支持识别文本中的链接，右键可打开或复制全部链接。
- 连续重复内容去重。
- 本地 SQLite 持久化，重启后保留历史。
- `Option + Command + V` 呼出历史窗口。
- 历史窗口支持搜索、方向键选择、Enter 复制回剪贴板、Delete 删除、Escape 关闭。
- 支持单条删除、清空全部历史。
- 设置页支持最大历史条数、自定义呼出快捷键、从运行中 App 选择排除。
- 菜单栏支持暂停/恢复记录。
- iCloud 同步先保留为关闭状态，后续里程碑再实现。

## 运行

```bash
swift run CVAssistant
```

首次运行后应用会出现在 macOS 菜单栏。按 `Option + Command + V` 可呼出历史窗口。

## 本机安装包

生成未签名、未公证的本机测试包：

```bash
swift Scripts/generate_icon.swift
Scripts/package_app.sh
```

构建完成后可直接打开 `dist/CVAssistant.app`，也可以把它拖到 `/Applications`。压缩包会同时输出到 `dist/CVAssistant.zip`。

生成 DMG 时会在安装窗口根目录附带 `使用说明.txt`，说明安装、唤起、复制、粘贴、链接打开和托盘退出。

生成 Developer ID 签名包：

```bash
Scripts/sign_and_notarize.sh
```

未设置公证凭据时，脚本会输出签名后的 `dist/CVAssistant-signed.zip` 和 `dist/CVAssistant-signed.dmg`，并跳过 Apple 公证。

如果本机已保存 Apple 公证凭据，可同时提交公证并装订 ticket：

```bash
xcrun notarytool store-credentials CVAssistantNotaryProfile --apple-id <Apple ID> --team-id <Team ID>
NOTARY_PROFILE=CVAssistantNotaryProfile Scripts/sign_and_notarize.sh
```

公证流程会先公证 zip 并给 `.app` 贴票，再生成、签名、公证并贴票 DMG。公证成功后会输出 `dist/CVAssistant-notarized.zip` 和 `dist/CVAssistant-notarized.dmg`。

## 验证

```bash
swift test
python ~/.codex/skills/cvassistant-dev/scripts/quality_gate.py --root /Users/kerck/Workplace/CVAssistant
git diff --check
```

## 手动验收重点

- 从 Safari、Chrome、微信、钉钉、飞书、VS Code、Terminal、WPS/Office 复制中文、英文、数字、URL 和混排文本。
- 确认历史顶部出现新内容，连续复制同一内容不重复保存。
- 搜索中文词、英文词、数字、URL 域名。
- 选中历史项后按 Enter，再粘贴到 TextEdit 或备忘录确认内容一致。
- 暂停记录后复制内容不新增；恢复后正常新增。
- 设置最大历史条数为较小值后确认旧记录被裁剪。
