# ReaMD

轻量、美观、零干扰的 iOS Markdown 阅读器。纯原生 SwiftUI，只引入 Apple 的 swift-markdown 负责解析。

> 📱 App Store 即将上架，名字 = Read + MD

![icon](store/icon-1024.png)


## 特性

- 📖 渲染遵循 CommonMark + GFM：标题 / 粗斜体 / 删除线 / 行内代码 / 代码块 / 表格 / 图片 / 引用 / 多级列表 / 任务列表 / 页内锚点
- 🎨 五款精心调校的阅读主题：纸张 · 经典 · 羊皮 · 夜间 · 护眼
- 🔍 文档大纲导航 + 文内搜索 + 书库全文检索
- 📐 字号无级调节，iPad 宽屏自动限宽
- 📌 自动记忆阅读进度，首启示例文档
- 🛡 零追踪、零上传、无账号（见 [隐私政策](store/privacy-policy.md)）

## 架构与许可（双层）

```
Packages/MarkReaderCore/   ← Markdown 解析（基于 swift-markdown，与界面无关，68 个单测）
Sources/                    ← SwiftUI App 层（iOS 17+, Observation）
```

| 部分 | 许可 | 说明 |
|------|------|------|
| `Packages/MarkReaderCore` | **MIT**（[LICENSE-CORE](LICENSE-CORE)） | 自由使用、修改、再分发，可用于商业项目 |
| 其余（App 层） | **源码可见**（[LICENSE-APP](LICENSE-APP)） | 可阅读、学习、个人非商业修改；禁止再分发与商店上架衍生品 |

官方 App Store 发行版与商业授权归作者所有。

## 开发

```bash
# 解析器测试（macOS / Linux 均可，需要 Swift 6.2 以上工具链）
cd Packages/MarkReaderCore && swift test

# 生成 Xcode 工程（需 Mac + XcodeGen）
xcodegen
open MarkReader.xcodeproj   # Cmd+R
```

## 致谢

Markdown 解析由 Apple 的 [swift-markdown](https://github.com/swiftlang/swift-markdown) 提供，许可全文随 App 分发。

设计灵感来自所有把「读」当作头等大事的阅读器。
