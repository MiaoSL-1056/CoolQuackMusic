<p align="center">
  <img src="docs/logo.png" alt="CoolQuackMusic Logo" width="120" height="120" />
</p>

<h1 align="center">CoolQuackMusic</h1>

<p align="center">
  <strong>一个第三方音乐客户端</strong>
  <br />
  Material 3 界面 多端适配 本地 Rust 引擎 低内存占用
</p>

---

## 关于本项目

| 项目 | 内容 |
|---|---|
| 项目名称 | **CoolQuackMusic**（应用名：**CoolQuack**） |
| 作者 | **MiaoSL** |
| 许可证 | [MIT](LICENSE) |
| 包名 | `coolquack.miaosl.cxy`（新包名；旧 `kggm.miaosl.cxy` 不再覆盖安装） |
| 仓库 | [MiaoSL-1056/CoolQuackMusic](https://github.com/MiaoSL-1056/CoolQuackMusic) |

## 更新日志

当前版本：**v1.25**

- CoolQuack 侧边栏缩窄、展开/收起加速；选中项改为玻璃胶囊；新增明暗切换按钮
- 推荐页改整页纵向（推荐 → 新歌速递 → 排行榜 → 电台），移除搜索框与三个分区按钮
- 底部胶囊更紧凑，支持点击/上划放大进入播放页与收起动画；右上新增玻璃定位按钮
- 设置、集合弹层、队列、定位按钮等玻璃化；CQ「我的」显示用户信息/未登录状态；登录页简洁化
- 歌曲列表支持长按操作面板；搜索加载更多移至列表底部；当前播放高亮贴边且封面保留内边距；MD3 字体与 CQ 一致

更早版本的完整更新内容见 [update.md](update.md)。

<details>
<summary>历史版本摘要</summary>

- **v1.13**：应用名 CoolQuack、包名 coolquack.miaosl.cxy；无黑框卡通主题；进度条/首页回退；封面裁剪与毛玻璃。
- **v1.12**：CoolQuackMusic 更名与仓库更名；封面存相册、音乐存公共目录；B站源标记与专用播放器；历史日志与主题；后续在 v1.13 回退了进度条/首页等改动。
- **v1.11**：移除 CoolQuack 主题；长按封面下载；自绘小圆头进度条；B站选集 cid 修复；唱片与底栏动画。
- **v1.10**：更名 CoolQuack；新图标；B站播放页音乐模式重排；评论回到左滑第二页。
- **v1.9**：关于页重排与更新日志压紧；B站播放页重构；默认主题色 #6399FC。
- **v1.8**：bilibili 源新增「视频样式 / 传统音乐样式」开关；传统音乐样式封面 1:1 裁切；新增外部音源歌词源。
- **v1.7**：B站源专用播放页（标题/原比例封面/清晰度/弹幕/选集/下载/评论/进度同步）；音源行简化；编号与改名。
- **v1.6**：仅保留可用音源（〇一网易云 / 〇二B站）；B站视频播放与下载移入原播放页；音源行与筛选菜单样式。
- **v1.5**：新增 O7–O10 音源（网易云官方 Web API）；B站视频页支持下载音频。
- **v1.4**：搜索结果支持加载更多；下载可同时保存封面；B站支持排序/时长筛选；新增 O1–O6 音源。
- **v1.3**：新增内置「花濑音乐」音源；B站封面统一 1:1。
- **v1.2**：B站源改用官方 stream 接口并按码率选轨；外部音源歌曲支持下载。
- **v1.1 – v1.1.2**：自定义音源系统（洛雪 / MusicFree 脚本、B站源、多源聚合与回退链）；修复桥接与初始化顺序问题。
- **v1.0**：正式版；独立包名与全新图标。

</details>

## 主要特性

- **Material 3 设计**：层级化圆角（24 / 16 / 8 / 4）、统一 8dp 间距基准、深浅色自适应
- **悬浮胶囊底栏**：跟手拖动、弹性落位、唱片随播放旋转、外圈显示播放进度
- **统一搜索体验**：全局胶囊搜索框，点击上移过渡后淡入搜索页
- **整页平移切换**：首页与「我的」左右联动，弹簧曲线
- **播放界面**：按钮分级统一、亮暗双段进度条、歌词点击定位
- **B站播放页**：视频 / 传统音乐样式切换、清晰度、弹幕、选集、评论、视频与音频下载、进度同步、全屏
- **歌词**：内嵌歌词 + 外部音源歌词源（网易云直取，B站经网易云检索匹配）
- **主题系统**：默认蓝 `#6399FC` + 多种纯色预设（可切换 Material You 动态取色）；CoolQuack 卡通主题固定日间与默认色
- **多端适配**：手机 / 车机 / 平板 / 桌面
- **自定义音源**：内置 〇一 bilibili源（搜索 / 音频 / 视频 / 弹幕 / 选集 / 评论）与 〇二 网易云（搜索 / 播放 / 歌词 / 封面）；脚本音源导入为实验性功能
- **多源聚合**：并行搜索已启用音源，跨源去重，播放失败自动换源

## 下载

最新版本：**v1.25**

| 架构 | 文件 | 说明 |
|---|---|---|
| arm64 | [CoolQuackMusic-v1.25-skia-arm64.apk](https://github.com/MiaoSL-1056/CoolQuackMusic/releases/download/v1.25/CoolQuackMusic-v1.25-skia-arm64.apk) | 推荐，Skia 渲染，兼容性优先 |
| arm64 | [CoolQuackMusic-v1.25-impeller-arm64.apk](https://github.com/MiaoSL-1056/CoolQuackMusic/releases/download/v1.25/CoolQuackMusic-v1.25-impeller-arm64.apk) | Impeller 渲染，新设备可选 |
| arm32 | [CoolQuackMusic-v1.25-skia-arm32.apk](https://github.com/MiaoSL-1056/CoolQuackMusic/releases/download/v1.25/CoolQuackMusic-v1.25-skia-arm32.apk) | 32 位老设备/车机可选 |

历史版本与 Windows / Linux / iOS 产物见 [Releases](https://github.com/MiaoSL-1056/CoolQuackMusic/releases)。

> 安装包文件名沿用 `CoolQuackMusic-v…`；应用内展示名为 CoolQuack。

安装说明：

1. 下载 APK 后直接安装（新包名 `coolquack.miaosl.cxy`，不会覆盖旧 KGGM 包，可与旧版并存）；
2. 首次启动需要登录（手机号或扫码）；
3. 若系统提示「未知来源」，需在设置中允许当前文件管理器安装应用。

## 构建

```bash
flutter pub get
flutter build apk --release --flavor skia --target-platform android-arm64
```

## 致谢与上游关系

本项目早期基于 [umr-xiaomai/kgka_Music_hl](https://github.com/umr-xiaomai/kgka_Music_hl) 与 [bamboostrip/shiyin-music](https://github.com/bamboostrip/shiyin-music) 二次开发，感谢原作者的卓越工作。

经过 M3 界面重构、多音源聚合、B站播放页、桌面端适配、本地音频引擎等重构，本仓库架构已与上游显著分化，不再从上游同步，只围绕自己的多音乐源方向独立发展。

本仓库中作者原创部分采用 MIT 许可证；上游代码及第三方接口、内容、商标等不属作者可授权范围，仍遵循原权利人条款。若本声明与 LICENSE 冲突，以 LICENSE 及原权利人授权条款为准。

## 免责声明

本项目为独立第三方技术学习项目，按“现状”提供，不托管、不分发任何媒体内容，仅通过第三方接口解析。作者原创部分采用 MIT 许可证；上游代码、第三方接口、内容及商标仍受原权利人条款约束，本声明不修改仓库 LICENSE。

使用者应自行确保行为合法合规，不得用于侵权、绕过付费或未经授权传播；商业使用、再分发前应自行取得必要授权。在适用法律允许范围内，作者不对使用或无法使用本项目产生的间接损害负责，但依法不能排除的责任除外。权利人可提交权属证明通知移除。使用即视为知悉上述风险并自行承担合规责任。本声明不构成法律意见。
当前版本：**v1.24**

- CoolQuack 主页去掉收藏/下载切换；右划开侧栏、左划关闭（不变暗）；推荐页复用 MD3 首页结构；搜索按钮简化为放大镜
- 默认使用 CoolQuack 主题（原默认为 MD3主题）；启动页默认「收藏」
- 圆角统一为连续曲率 squircle（含 MD3）；CoolQuack 新增简洁推荐页与重做侧边栏（主页/我的/推荐 + 设置/关于）
- 顶栏/底栏玻璃覆盖内容真实虚化；迷你播放器唱片圆形；播放队列选中项左右贴边
- 播放界面恢复实心 Material 图标；进度条去除半透明圆点；音质框统一半透明灰色；B站清晰度显示实际画质且移除不可达档位
- 设置项：去掉主题按钮注释、CoolQuack 隐藏主题色切换、启动页选项随主题变化、彩色图标、字体同步；背景仅作用于播放页


