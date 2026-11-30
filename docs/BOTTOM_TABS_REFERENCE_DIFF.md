# 底部导航的运行时来源

当前四个根页面在同一个 FlutterSurface 中绘制。RefugeShell 使用 FlClash 固定版本的 prism_ui，直接挂载 NavigationDock 和 FloatingNavigationBar。机库、商店、终端、我的共用一个导航控件。详情或面板由同一 Navigator 展示。[导航控件](https://github.com/chen08209/prism_ui/blob/6c47901cc80b5325bdb9650579ca2e000a60b39e/lib/navigation_dock.dart)

| 操作 | 运行行为 |
| --- | --- |
| 普通点击 | 按下时抬起透镜，释放时选择目标。再次点击当前页，列表先回顶，已在顶部时调用该页刷新。 |
| 拖动与取消 | 连续位置驱动透镜、速度形变和边缘伸展。跨过选项时产生触感，释放时使用上游速度投影。系统取消手势时返回已选入口。 |
| 光学 | 页面、底栏和透镜在同一渲染树。外层 LiquidGlassHost 在合成时从实际图层采集玻璃覆盖区，按相叠深度组合图像。没有原生截图、纹理传输或底栏最低白色透明度。 |
| 控件分层 | 上游分别处理承托底栏、移动透镜和裁切字形。Refuge 采用 60dp 栏、24dp 图标，未选中为轮廓，选中图标填充；淡中性材料与四页共享的 label、secondaryLabel、groupedBackground 一致。关闭玻璃后保留同一控件、选择与拖动路径。 |
| 减弱动态 | 系统或应用选项可取消弹簧等待时间。手指仍能选择和拖动。 |
| 导航保留 | 首次访问时创建页面，之后保留列表和搜索，离屏页面暂停 ticker。 |
| 访问性 | 控件为每个目标公开名称、可操作按钮和选中状态。字体缩放会影响标签和底栏的高度。 |

上游在合成时识别已存在的外层 host。用于页面转场快照的内层 host 仅在独立快照中采样，避免逐控件或整屏重复截图。运行时测试位于 `flutter_chrome/test/root_navigation_test.dart`。模拟器当前证据见 `docs/CURRENT_AUDIT.md`。[捕获实现](https://github.com/chen08209/prism_ui/blob/6c47901cc80b5325bdb9650579ca2e000a60b39e/lib/liquid_glass_capture.dart)

商店普通商品行公开自己的实际绘制范围。采样时跳过与玻璃区无交集的行。高密度屏幕上，普通玻璃的宽幅磨砂静态底栏在 1.5 像素/逻辑像素的局部图像中运行相同 shader，最后组合全分辨率的轮廓与文字。按压或超高质量保留原始分辨率。`dock_optics_test.dart` 在 2.5 倍密度下实际读取深浅两色、两种质量的像素，核对按住时页面换色的响应以及关闭光学后材质的稳定性。

历史 Compose 实现参考 Kyant 的模糊承托栏、独立透镜和手势行为。该版本还为底栏指定了浅色 0.82 / 深色 0.76 的最低填充透明度，遮住了按压透镜需要读取的大部分页面颜色。Flutter 迁移保留该参考的交互目标，运行时由上述 prism_ui 源码实现。[Kyant LiquidBottomTabs](https://github.com/Kyant0/AndroidLiquidGlass/blob/kmp/app/src/commonMain/kotlin/com/kyant/backdrop/catalog/components/LiquidBottomTabs.kt)
