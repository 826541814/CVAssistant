# 产品需求规格：轻量级 Mac 剪贴板记录 App

## Metadata（元信息）

- **Product:** 轻量级 Mac 剪贴板记录 App
- **Platform:** macOS
- **Author:** Codex
- **Date:** 2026-06-24
- **Status:** Draft
- **Reviewers:** 产品、macOS 工程、设计、隐私与安全

## Context（背景）

macOS 系统剪贴板默认只能保留当前一条内容。对于中文办公、开发、客服、运营、设计等用户来说，复制内容经常在微信、企业微信、钉钉、飞书、浏览器、IDE、Terminal、Office/WPS 之间来回切换，上一条内容被覆盖后很难找回。

目标产品是一款常驻后台的轻量级剪贴板记录工具。它要解决的不是复杂自动化，而是一个高频、明确的问题：用户复制过的内容应该能被快速找回、搜索、再次复制或粘贴。

首要要求是轻便。剪贴板工具会长期驻留，用户对内存、CPU、启动速度和电量消耗非常敏感。产品必须像系统小工具一样安静可靠，而不是像大型效率软件一样占用注意力。

功能可参考 CopyLess 2 的方向：后台捕获剪贴板、历史列表、搜索、收藏、快捷键、预览、iCloud 同步。但本产品面向中国用户，文案、默认设置、隐私提示、常见 App 排除能力和中文搜索体验都应作为一等需求处理。

## Target Users（目标用户）

- 经常在微信、企业微信、钉钉、飞书和浏览器之间复制文本、链接、表格片段的办公用户。
- 需要频繁复制代码、命令、日志、配置片段的开发者。
- 需要复用话术、地址、订单号、客户信息的客服和运营人员。
- 关注隐私，希望本地优先、可选择 iCloud 同步的 Mac 用户。

## Product Goals（产品目标）

- G-1: 后台可靠记录剪贴板变化。
- G-2: 低内存、低 CPU，长时间常驻不影响用户工作。
- G-3: 用户能在两秒内呼出、搜索并找回常用历史内容。
- G-4: 用户能自由设置最多保存多少条历史。
- G-5: 用户可选择开启 iCloud 同步，但同步不是默认行为。
- G-6: 用户可自定义呼出历史窗口的全局快捷键。
- G-7: 对中文用户的常见 App 和中文内容检索有良好体验。

## Functional Requirements（功能需求）

- FR-1: 应用 MUST 以菜单栏工具形式运行，并 SHOULD 提供是否显示 Dock 图标的设置。
- FR-2: 应用 MUST 在后台监听系统剪贴板变化。
- FR-3: 应用 MUST 识别重复内容，连续重复内容不重复保存；非最新的已存在内容再次被复制时，MUST 更新原记录时间并移动到历史顶部，而不是插入第二条。
- FR-4: 应用 MUST 将剪贴板历史保存在本地。
- FR-5: 应用 MUST 允许用户设置最大历史条数。
- FR-6: 应用 MUST 自动执行最大历史条数限制。
- FR-7: 应用 MUST 提供可搜索的历史窗口。
- FR-8: 应用 MUST 支持把选中的历史内容重新复制到系统剪贴板。
- FR-9: 应用 SHOULD 在获得辅助功能权限后支持直接粘贴到当前前台应用。
- FR-10: 应用 MUST 支持配置全局呼出快捷键。
- FR-11: 应用 SHOULD 对明显冲突或不可用的快捷键给出提示。
- FR-12: 应用 MUST 提供可选的 iCloud 同步。
- FR-13: iCloud 同步 MUST 默认关闭。
- FR-14: 应用 MUST 在开启 iCloud 同步前展示清晰的隐私提示。
- FR-15: 应用 MUST 支持清空全部历史。
- FR-16: 应用 MUST 支持删除单条历史，并 SHOULD 支持右键删除、Delete 快捷键删除和撤销最近一次删除。
- FR-17: 应用 SHOULD 支持收藏或置顶常用内容。
- FR-18: 收藏或置顶内容 SHOULD 默认不被普通历史清理策略删除。
- FR-19: MVP MUST 至少支持纯文本和 URL。
- FR-20: 应用 SHOULD 支持图片和文件记录；图片在本机保存可恢复数据和缩略图，文件只记录路径等元数据；RTF 和 HTML 后续再扩展。
- FR-21: 应用 MUST 支持按 App 排除记录，例如密码管理器、银行、办公 IM 或用户指定的敏感应用。
- FR-22: 应用 MUST 支持暂停记录和恢复记录。
- FR-23: 应用 MUST 支持开机登录后自动启动。
- FR-24: 菜单栏菜单 MUST 包含显示历史、暂停/恢复、设置、清空历史、退出。
- FR-25: 设置页 MUST 展示存储占用和同步状态。
- FR-26: 搜索 SHOULD 对中文、英文、数字、URL 和常见符号混合内容有稳定表现。
- FR-27: 应用 MUST 全局单实例运行。用户重复启动应用时，MUST 唤醒已有实例并显示历史窗口，而不是启动第二个后台记录进程。
- FR-28: 应用 SHOULD 记住历史窗口和设置窗口关闭前的大小与位置，下次打开时恢复；若保存位置已不可见，SHOULD 回到当前屏幕中央。
- FR-29: 应用 SHOULD 提供可选的收藏夹隐私锁。开启后，查看收藏内容前 SHOULD 使用系统身份认证，例如 Touch ID 或系统密码；未解锁时，收藏内容 MUST 不在收藏 Tab、全部列表、搜索结果、缩略图、文件路径或复制动作中泄露。
- FR-30: 应用 SHOULD 自动识别文本历史中的 http/https 链接，并在历史行悬停操作区提供“提取 URL”和“打开 URL”入口，同时保留右键和键盘快捷操作。
- FR-31: DMG 安装包 SHOULD 附带 HTML 格式中文使用教程，覆盖安装、唤起、搜索、复制、粘贴、链接打开、暂停记录、排除 App 和菜单栏退出。
- FR-32: 历史窗口底部搜索区 SHOULD 提供快速内容类型筛选，至少支持全部、文本、链接、图片、文件。

## Non-Functional Requirements（非功能需求）

- NFR-1: 在 Apple Silicon 设备上，500 条纯文本历史的空闲内存 SHOULD 低于 35 MB。
- NFR-2: 普通剪贴板轮询状态下，空闲 CPU SHOULD 低于 1%。
- NFR-3: 500 条纯文本历史下，历史窗口首次可用 SHOULD 在 150 ms 内完成。
- NFR-4: 1,000 条纯文本历史下，搜索结果 SHOULD 在 100 ms 内更新。
- NFR-5: 剪贴板监听 MUST NOT 阻塞主线程。
- NFR-6: 本地数据 MUST 存储在用户容器内，不写入全局可读位置。
- NFR-7: iCloud 同步 MUST 使用用户自己的 Apple ID/iCloud 能力，MUST NOT 引入自建账号系统。
- NFR-8: iCloud 不可用时，应用 MUST 保持本地历史可用。
- NFR-9: 被排除 App 的剪贴板内容 MUST NOT 被保存。
- NFR-10: 应用 MUST 提供清空历史、暂停记录、关闭同步等明确控制。
- NFR-11: 历史窗口 SHOULD 可完全通过键盘操作。
- NFR-12: 核心控件 SHOULD 支持 VoiceOver 标签。
- NFR-13: 除 iCloud 外，应用 MUST NOT 依赖外部网络服务。
- NFR-14: 遇到异常、过大或不支持的剪贴板内容时，应用 MUST NOT 崩溃。
- NFR-15: 日志 MUST NOT 输出剪贴板正文、图片内容、文件路径详情或用户隐私内容。

## Acceptance Criteria（验收标准）

### AC-1: 后台记录文本 (FR-1, FR-2, FR-4, FR-19)

Given（前置条件）应用在菜单栏后台运行，When（触发动作）用户在其他 App 复制新的纯文本，Then（期望结果）该内容在一个轮询周期内出现在历史列表顶部。

### AC-2: 连续重复内容不重复保存 (FR-3)

Given 应用正在运行，When 用户连续两次复制完全相同的文本，Then 历史中只保存一条对应记录。

### AC-2a: 已存在内容再次复制后置顶 (FR-3)

Given 历史中已有某条非最新文本记录，When 用户再次复制完全相同的文本，Then 应用更新原记录时间并把它显示到历史顶部，不新增重复记录。

### AC-3: 历史条数限制生效 (FR-5, FR-6, FR-18)

Given 最大历史条数设置为 100，When 第 101 条非置顶记录被保存，Then 最旧的非置顶记录被删除，并且置顶记录仍然保留。

### AC-4: 搜索过滤历史 (FR-7, FR-26)

Given 历史窗口已打开，When 用户输入中文、英文、数字或 URL 查询词，Then 列表只展示匹配内容、来源 App、标题或 URL 的记录。

### AC-5: 选中内容可复制回剪贴板 (FR-8)

Given 用户选中一条历史记录，When 用户按 Enter 或点击复制动作，Then 该内容被写回系统剪贴板。

### AC-6: 直接粘贴需要明确权限 (FR-9)

Given 用户已授予辅助功能权限且直接粘贴已开启，When 用户选择直接粘贴，Then 应用切回目标 App 并触发粘贴。

### AC-7: 呼出快捷键可修改 (FR-10, FR-11)

Given 用户在设置中修改全局快捷键，When 快捷键注册成功，Then 新快捷键可以呼出历史窗口，旧快捷键不再生效。

### AC-8: iCloud 同步默认关闭 (FR-12, FR-13, FR-14)

Given iCloud 同步未开启，When 剪贴板发生变化，Then 应用不会向 iCloud 写入历史记录，并且开启同步前必须展示隐私确认。

### AC-9: iCloud 同步可传播支持内容 (FR-12, NFR-7)

Given 用户在两台 Mac 上使用同一 iCloud 账号且已开启同步，When Mac A 新增一条支持同步的文本或 URL 记录，Then 该记录最终出现在 Mac B 的历史中。

### AC-10: 清空历史删除本地记录 (FR-15)

Given 用户确认清空全部历史，When 清空动作完成，Then 本地历史为空，历史窗口显示空状态。

### AC-11: 删除单条记录不影响其他记录 (FR-16)

Given 历史窗口中有多条记录，When 用户删除选中的一条记录，Then 只有该记录被删除，其他记录顺序保持不变。

### AC-11a: 删除后可撤销 (FR-16)

Given 用户刚删除一条历史记录，When 用户按 Command+Z，Then 被删除的记录恢复到历史列表中，收藏状态和原内容保持不变。

### AC-12: 收藏和置顶可被快速找回 (FR-17, FR-18)

Given 用户收藏或置顶一条记录，When 用户打开收藏筛选，Then 该记录可见，并且不会被普通历史条数清理删除。

### AC-13: 排除 App 不记录内容 (FR-21, NFR-9)

Given 某个 App 已被加入排除列表，When 用户在该 App 内复制内容，Then 应用不创建任何历史记录。

### AC-14: 暂停状态不记录新内容 (FR-22)

Given 用户已暂停记录，When 剪贴板内容发生变化，Then 应用不保存新记录，直到用户恢复记录。

### AC-15: 登录启动生效 (FR-23)

Given 用户开启登录启动，When 用户重新登录 macOS，Then 应用在后台自动启动并出现在菜单栏。

### AC-16: 菜单栏提供核心命令 (FR-24)

Given 用户点击菜单栏图标，When 菜单展开，Then 用户可以看到显示历史、暂停/恢复、设置、清空历史和退出动作。

### AC-17: 设置页展示存储和同步状态 (FR-25)

Given 用户打开设置页，When 进入历史或同步设置，Then 当前历史条数、存储占用、同步状态可见。

### AC-18: 图片和文件不阻塞界面且可再次复制 (FR-20)

Given 当前版本支持图片和文件，When 用户复制图片或文件，Then 应用保存安全元数据和预览信息，列表滚动和搜索不被阻塞，并且用户从历史中复制该记录后可以正常粘贴到其他 App。

### AC-19: iCloud 不可用时本地仍可用 (NFR-8)

Given iCloud 暂时不可用，When 用户打开历史窗口，Then 本地历史仍可搜索、复制和删除，并且同步状态显示异常。

### AC-20: 历史窗口打开性能达标 (NFR-3)

Given 本地已有 500 条纯文本历史，When 用户按快捷键呼出历史窗口，Then 首帧可操作时间不超过 150 ms。

### AC-21: 搜索性能达标 (NFR-4)

Given 本地已有 1,000 条纯文本历史，When 用户输入搜索关键词，Then 可见结果在 100 ms 内更新。

### AC-22: 日志不泄露剪贴板内容 (NFR-15)

Given 应用开启调试日志，When 用户复制文本、链接、图片或文件，Then 日志中不出现剪贴板正文、图片内容、完整文件路径或可识别隐私内容。

### AC-23: 重复启动只保留单实例 (FR-1, FR-2, FR-27)

Given CVAssistant 已在菜单栏运行，When 用户再次打开应用，Then 系统中仍只有一个 CVAssistant 记录进程，并且已有实例被激活显示历史窗口。

### AC-24: 窗口恢复上次位置和大小 (FR-7, FR-28)

Given 用户调整过历史窗口或设置窗口的大小和位置，When 用户关闭窗口后再次打开，Then 窗口恢复到上次可见的大小和位置，而不是回到默认尺寸和居中位置。

### AC-25: 收藏夹隐私锁不泄露收藏内容 (FR-29, NFR-15)

Given 用户开启收藏夹隐私锁且当前未通过系统认证，When 用户打开收藏 Tab、全部列表或执行搜索，Then 应用不显示收藏项正文、图片缩略图、文件完整路径，也不能通过键盘或右键复制收藏项。

### AC-26: 收藏夹解锁后可正常使用 (FR-29)

Given 用户开启收藏夹隐私锁，When 用户通过 Touch ID 或系统密码认证成功，Then 当前窗口会话内收藏内容可查看、搜索和复制；窗口关闭或系统锁屏后应重新锁定。

### AC-27: 文本内链接可快速处理 (FR-30)

Given 历史记录正文包含一个或多个 http/https 链接，When 用户把鼠标悬停在该记录上，Then 收藏按钮前应显示“提取 URL”和“打开 URL”按钮；When 用户使用按钮、右键菜单或快捷键，Then 应用可打开第一个链接，并可把全部链接按行复制到系统剪贴板。

### AC-28: DMG 附带中文使用教程 (FR-31)

Given 用户打开 DMG 安装包，When 安装窗口显示，Then 用户可以看到 HTML 格式中文使用说明文件，并了解如何安装、唤起、复制、粘贴和从菜单栏退出。

### AC-29: 底部类型筛选生效 (FR-32)

Given 历史窗口已打开，When 用户在底部快速筛选中选择链接、图片或文件，Then 列表只显示对应类型的历史记录，并且搜索关键词仍可继续叠加过滤。

## Edge Cases（边界场景）

- EC-1: 用户在一秒内连续复制多次。应用应按 `changeCount` 变化处理，避免重复读写和 UI 抖动。
- EC-2: 剪贴板内容是未知二进制格式。应用应忽略或仅保存安全元数据，不能崩溃。
- EC-3: 剪贴板文本特别大。应用应执行单条大小限制，列表只显示截断预览。
- EC-4: 用户在密码管理器、银行、企业内网工具中复制内容。若 App 被排除，内容不能进入本地库。
- EC-5: 用户开启同步后退出 iCloud。应用应保留本地数据，并显示同步不可用。
- EC-6: 同一条记录在多台设备上被修改收藏状态或删除。应用应按确定性规则解决冲突。
- EC-7: 全局快捷键注册失败。应用应提示失败原因并继续保留旧快捷键。
- EC-8: 用户拒绝辅助功能权限。应用应禁用直接粘贴，但保留复制到剪贴板能力。
- EC-9: 本地数据库损坏。应用应备份损坏文件、创建新库并提示用户。
- EC-10: 存储达到上限。应用应优先清理非置顶旧记录，而不是拒绝保存新记录。
- EC-11: 用户从中文 IM 复制带格式文本。MVP 可降级保存纯文本，后续版本再保存富文本。
- EC-12: 用户复制文件或文件夹。应用应记录文件路径元数据，若文件已移动或删除，复制历史记录不能导致应用崩溃，并应给出失败状态。

## API Contracts（内部服务契约）

这是一个本地原生应用，不暴露网络 API。下面的契约用于描述内部模块边界，HTTP 风格命令名只用于测试和职责拆分。

```http
POST /internal/clipboard/poll
POST /internal/history/query
POST /internal/history/item
DELETE /internal/history/item/{id}
DELETE /internal/history
PATCH /internal/settings
POST /internal/sync/enable
POST /internal/sync/disable
```

```ts
type ClipboardContentType =
  | "plainText"
  | "url"
  | "image"
  | "file"
  | "rtf"
  | "html"
  | "unsupported";

interface ClipboardHistoryItem {
  id: string;
  contentType: ClipboardContentType;
  previewText: string;
  fullText?: string;
  binaryBlobId?: string;
  sourceAppBundleId?: string;
  sourceAppName?: string;
  contentHash: string;
  createdAt: string;
  updatedAt: string;
  lastUsedAt?: string;
  useCount: number;
  isFavorite: boolean;
  isPinned: boolean;
  isSynced: boolean;
  syncState: "localOnly" | "pending" | "synced" | "conflict" | "failed";
}

interface HistoryQuery {
  text?: string;
  contentTypes?: ClipboardContentType[];
  includeFavorites?: boolean;
  limit: number;
  offset: number;
}

interface HistoryQueryResult {
  items: ClipboardHistoryItem[];
  total: number;
  hasMore: boolean;
}

interface AppSettings {
  maxHistoryItems: number;
  enableICloudSync: boolean;
  globalShortcut: string;
  launchAtLogin: boolean;
  showDockIcon: boolean;
  recordImages: boolean;
  recordFiles: boolean;
  directPasteEnabled: boolean;
  excludedBundleIds: string[];
}

interface ClipboardRecorder {
  start(): void;
  stop(): void;
  pause(): void;
  resume(): void;
  pollNow(): Promise<void>;
}

interface HistoryStore {
  addItem(item: ClipboardHistoryItem): Promise<void>;
  deleteItem(id: string): Promise<void>;
  clearAll(options: { includeFavorites: boolean }): Promise<void>;
  query(query: HistoryQuery): Promise<HistoryQueryResult>;
  trimToLimit(maxItems: number): Promise<void>;
}
```

## Data Models（数据模型）

| 实体 | 字段 | 类型 | 约束 |
| --- | --- | --- | --- |
| ClipboardHistoryItem | id | UUID string | 主键 |
| ClipboardHistoryItem | contentType | enum | 必填 |
| ClipboardHistoryItem | previewText | string | 必填，用于列表展示 |
| ClipboardHistoryItem | fullText | string? | 可选，纯文本完整内容 |
| ClipboardHistoryItem | binaryBlobId | string? | 可选，二进制内容引用 |
| ClipboardHistoryItem | sourceAppBundleId | string? | 可选，来源 App bundle id |
| ClipboardHistoryItem | sourceAppName | string? | 可选，来源 App 名称 |
| ClipboardHistoryItem | contentHash | string | 必填，用于去重 |
| ClipboardHistoryItem | createdAt | Date | 必填，索引 |
| ClipboardHistoryItem | updatedAt | Date | 必填 |
| ClipboardHistoryItem | lastUsedAt | Date? | 可选 |
| ClipboardHistoryItem | useCount | Int | 默认 0 |
| ClipboardHistoryItem | isFavorite | Bool | 默认 false |
| ClipboardHistoryItem | isPinned | Bool | 默认 false |
| ClipboardHistoryItem | syncState | enum | 必填 |
| Settings | maxHistoryItems | Int | 默认 500，建议范围 20-5000 |
| Settings | enableICloudSync | Bool | 默认 false |
| Settings | globalShortcut | String | 建议默认 Option+Command+V |
| Settings | excludedBundleIds | [String] | 默认空 |

## Privacy Requirements（隐私要求）

- PR-1: 应用 MUST 明确把剪贴板历史视为敏感本地数据。
- PR-2: 应用 MUST NOT 将剪贴板内容发送到第三方分析、广告或自建服务器。
- PR-3: MVP SHOULD 不做产品行为分析；若后续加入，必须默认不包含剪贴板内容。
- PR-4: 开启 iCloud 同步前 MUST 提醒用户：剪贴板可能包含验证码、客户信息、公司资料、代码和私密链接。
- PR-5: 应用 SHOULD 支持单条内容大小限制。
- PR-6: 应用 SHOULD 在菜单栏提供一键暂停记录。
- PR-7: 应用 SHOULD 给中国用户预置常见敏感 App 排除建议，但最终由用户确认。

## Out of Scope（不做事项）

- OS-1: 不做自建云账号和自建同步服务器，原因是隐私风险和维护成本过高。
- OS-2: 不做团队共享剪贴板，原因是剪贴板历史高度私人化。
- OS-3: MVP 不做 iPhone/iPad 伴随应用。
- OS-4: MVP 不做图片 OCR。
- OS-5: MVP 不做复杂自动化工作流。
- OS-6: 不把产品做成密码管理器，敏感内容通过排除和暂停机制处理。
- OS-7: MVP 不做插件系统和脚本系统，避免扩大安全边界。
- OS-8: MVP 不做云端全文搜索。

## Success Metrics（成功指标）

- SM-1: 500 条文本历史下，历史窗口打开时间中位数低于 150 ms。
- SM-2: 纯文本模式空闲内存低于 35 MB。
- SM-3: Beta 期间常见复制场景不出现高优先级数据丢失问题。
- SM-4: 80% 以上测试用户能保留默认快捷键或成功配置自己的快捷键。
- SM-5: 开启 iCloud 同步后，少于 2% 的会话进入不可恢复同步错误状态。
- SM-6: 中国用户高频场景下，微信/企业微信/钉钉/飞书/浏览器/IDE 的文本复制记录稳定。
