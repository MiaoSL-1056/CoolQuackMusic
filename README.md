<p align="center">
  <img src="docs/logo.png" alt="KGGM Logo" width="120" height="120" />
</p>

<h1 align="center">KGGM</h1>

<p align="center">
  <strong>一个第三方酷狗概念版应用的客户端</strong>
  <br />
  Material 3 界面 多端适配 本地 Rust 引擎 低内存占用
</p>

---

## 关于本项目

| 项目 | 内容 |
|---|---|
| 项目名称 | **KGGM** |
| 作者 | **MiaoSL** |
| 参考项目 | <https://github.com/umr-xiaomai/kgka_Music_hl> <br> <https://github.com/bamboostrip/shiyin-music> |
| 许可证 | [MIT](LICENSE) |

## 更新日志

v1.0
优化部分UI位置、调整部分圆角

v0.9
完成 Material 3 重构：统一间距与圆角分级；搜索框统一为胶囊组件并加上移过渡；悬浮底栏支持跟手拖动与弹性落位；页面切换改为整页平移；新增动态取色与纯色主题开关；播放页重排按钮并改用亮暗双段进度条。

## 主要特性

- **Material 3 设计**：层级化圆角（24 / 16 / 8 / 4）、统一 8dp 间距基准、深浅色自适应
- **悬浮胶囊底栏**：跟手拖动、弹性落位、唱片随播放旋转、外圈显示播放进度
- **统一搜索体验**：全局胶囊搜索框，点击上移过渡后淡入搜索页
- **整页平移切换**：首页与「我的」左右联动，弹簧曲线
- **播放界面**：按钮分级统一、亮暗双段进度条、歌词点击定位
- **主题系统**：纯色预设（可切换 Material You 动态取色）
- **多端适配**：手机 / 车机 / 平板 / 桌面

## 下载

最新正式版：**v1.0**

| 架构 | 文件 | 说明 |
|---|---|---|
| arm64 | [KGGM-1.0-skia-arm64.apk](https://github.com/MiaoSL-1056/KGGMucic/releases/latest) | 推荐，绝大多数手机 |
| arm64 | [KGGM-1.0-impeller-arm64.apk](https://github.com/MiaoSL-1056/KGGMucic/releases/latest) | Impeller 渲染后端 |

安装说明：

1. 下载 APK 后直接安装（`kggm.miaosl.cxy`，与旧包名不冲突）；
2. 首次启动需要登录（手机号或扫码）；
3. 若系统提示「未知来源」，需在设置中允许当前文件管理器安装应用。

## 构建

```bash
flutter pub get
flutter build apk --release --flavor skia --target-platform android-arm64
```

## 免责声明

本工具为独立第三方开源软件，按“现状”提供，不托管、不分发任何媒体内容，仅通过第三方接口解析。依据《民法典》第506条、第496条及第1165条过错责任原则，作者已以合理方式提示风险，不控制内容、不参与分发，对使用或无法使用本工具产生的任何直接、间接损害不承担赔偿责任；开源许可证“AS IS”条款亦构成约定免责基础。用户应自行确保使用行为合法合规，严禁商用、二次分发或绕过付费机制。权利人可提交权属证明通知移除。使用即视为知悉并同意本声明。
