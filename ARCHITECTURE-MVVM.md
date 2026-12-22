# Samae MVVM 分层契约

| 层 | 位置 | 职责 | 依赖 |
|---|---|---|---|
| View | `Sources/App/*Tool.swift`、`*View.swift` | 只渲染，@State 只留纯 UI 临时状态 | → ViewModel |
| ViewModel | `Sources/App/ViewModels/`、`AppModel.swift`(+`AppModel+Access.swift`) | @Published 状态 + 意图方法，编排 Store | → Model/Foundation |
| Model | `Sources/Core/`（Store+领域数据）、`Sources/Access/`（ObjC 垫片） | 数据与系统访问，不 import SwiftUI | → Foundation |
| Foundation | `Sources/Foundation/`（SamaeLog、L() 本地化） | Core/App/Widget 共同依赖 | 无上层依赖 |

红线：
- Core 不 import SwiftUI、不放 ObservableObject；新 VM 一律进 `Sources/App/ViewModels/` 独立文件。
- 新 Tool 页模板：`XxxTool.swift`（View）+ `ViewModels/XxxModel.swift`（ViewModel）成对新增，不改 AppModel；加工具必须改 AppModel 说明编排该下沉。
- Widget 共享文件在 project.yml 显式列举，共享的只能是 Foundation/Core 文件，不复制假类顶替。
- 内部搬家不改类型名/方法签名/存储 key；契约变更单独提交并说明。

待办（随改随抽）：16 个 Tool 页存量 View=VM（LockScreen 24 个 @State 最多，试点抽 VM 需真机/CI 编译验证后推进）；Hotd0g static 状态收进可注入 session；Widget 改 SamaeShared target。
