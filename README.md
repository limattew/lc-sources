# li 的补漏源

给 LiveContainer / SideStore / AltStore 用的补漏软件源，收录官方没有更新源的应用。能自动跟随上游 GitHub Release 的每日自动刷新；无上游源的 IPA 验包后托管在本仓库，手动更新。

添加地址：

```
https://raw.githubusercontent.com/limattew/lc-sources/main/apps.json
```

收录应用（6 个）：

- **ALink Apps+** 1.2.6（com.pcgger.alink.apps.plus）— 在 iPhone 上运行 Android 应用与 Linux 终端，上游 pcgger/alink-apps-plus，自动跟随 Release
- **是你的益达** 1.4.4（com.xinqiu.yidaapp）— 小说/漫画/影视/听书聚合阅读，上游 xiaohucode/yidaRule（已归档，1.4.4 为最终版）
- **玻璃助手** 1.5.6（com.ssdsl.qqglasshelper）— 给微信/QQ/X/微博/京东/淘宝开液态玻璃（依赖 worse_query，iOS 26–27.3 beta 1，签名需 AppGroup 权限），IPA 托管于本仓库 `ipa/`，手动更新
- **Facet** 0.2.5（com.huami.facet）— 不越狱改钱包卡面/状态栏/应用图标，上游 huami1314/Facet，自动跟随 Release

自动跟随的应用 IPA 从上游官方 Release 下载；玻璃助手 IPA 验包后托管于此仓库。
- **Cloudn** 1.4.2（com.mengangs.Cloudn）— 网盘分享高速解析下载（19+网盘含迅雷），上游 mengangs/Cloudn，自动跟随 Release；客体装不占 App ID 但无分享扩展/跳转，真侧载独立 App 功能完整
- **Samae** 2.7（com.hitori.samae）— WQ（worse_query）+ hotd0g 整合型免越狱多功能工具箱（图标主题/动态壁纸/状态栏/分辨率/红点/液态玻璃/钱包卡面/清理等），iOS 26.0–27.3，上游 Mikasa-san/Samae，自动跟随 Release；签名 Bundle ID 须与证书一致，改系统文件前先备份
