# iOS 26 界面风格调整

## 本轮调整

1. **iOS 主导航改用 `GlassTabBar.bottom`**
   - 使用项目已经依赖的 `liquid_glass_widgets` 1.25.2。
   - 账单、资产、存钱、图表作为同级导航项。
   - 「记账」通过 `GlassTabBarExtraButton` 独立呈现为主操作，不再伪装成同级 Tab。
   - 只在 iOS 平台启用；Android / Web 保留既有轻量导航，避免把 iOS 导航模式强加到其他平台。
   - 由组件负责浮动玻璃材质、交互和安全区处理。

2. **玻璃视觉预设从 ios27 改为 ios26**
   - 目标是 Apple 当前公开的 iOS 26 设计规范，不提前采用依赖库中标记为 iOS 27 的未来预设。

3. **恢复平台系统字体**
   - 移除全局强制 `NotoSansSC` 字体覆盖及 pubspec 字体注册。
   - iOS 使用系统字体回退，避免全局覆盖系统字体的字形和字重表现。
   - 字体文件仍保留在 assets 目录，方便回滚。

## 设计边界

- Apple HIG 将 Liquid Glass 定位于导航和控制层，不建议把它铺到内容卡片层。
- iOS 26 Tab Bar 是悬浮于内容之上的独立导航层。
- 本轮只调整主导航、玻璃预设和全局字体，不批量改动所有卡片、图表、表单，避免把“像 iOS”误解成全界面都做玻璃。
- iPad 宽屏仍使用侧边导航结构，符合采用 sidebar 的方向；侧栏细节可作为下一轮单独精修。

## 验证

当前执行环境没有 Flutter SDK，无法运行 `flutter analyze`、`flutter test` 或 iOS 构建。请在 Flutter 3.41+ 环境执行：

```bash
flutter pub get
flutter analyze
flutter test
flutter build ios --no-codesign
```
