# 液态玻璃来源与迁移边界

## 4.1.0 生产界面

四个根页面、详情、输入、弹窗与导航都在 Flutter 内绘制，采用当前页面内的 prism_ui 光学采样。FlClash 源码提供搜索展开、取消与反向手势的动效，页面按 iOS 的系统分组、字号、留白与语义色独立设计。Android 承担数据、系统文件选择、设备授权及官方结算 WebView。依赖版本、改动和许可证见 [Flutter 来源说明](../flutter_chrome/NOTICE.md)。

上下导航采用 Kyant 示例中的模糊与折射比例。顶部按钮模糊 2 dp、透镜 12/24 dp；底部轨道模糊 8 dp、透镜 24/24 dp，按压时选中项透镜增至 10/14 dp。Flutter 着色器保留低亮度的轮廓光。[LiquidBottomTabs](https://github.com/Kyant0/AndroidLiquidGlass/blob/eb4a0ea2e17542ea28c2e71088f7dd9acf77aad5/app/src/commonMain/kotlin/com/kyant/backdrop/catalog/components/LiquidBottomTabs.kt) · [LiquidButton](https://github.com/Kyant0/AndroidLiquidGlass/blob/eb4a0ea2e17542ea28c2e71088f7dd9acf77aad5/app/src/commonMain/kotlin/com/kyant/backdrop/catalog/components/LiquidButton.kt)

设置开关在 Flutter 中采用 Kyant 示例的 64 × 28 dp 轨道、40 × 24 dp 静止透镜、20 dp 行程和 1.5 倍按压尺寸。[AndroidLiquidGlass 的 LiquidToggle 源码](https://github.com/Kyant0/AndroidLiquidGlass/blob/eb4a0ea2e17542ea28c2e71088f7dd9acf77aad5/app/src/commonMain/kotlin/com/kyant/backdrop/catalog/components/LiquidToggle.kt)

下方保留此前对照方案的来源与技术记录，其中 Compose 移植、原生底图回传和混合渲染描述属于早期版本。最终设备结果以[当前审查](CURRENT_AUDIT.md)为准。

顶部选择条按 LiquidBottomTabs 的 78/56 按压比例抬起镜片。玻璃开启时，标签先绘制，独立镜片再采样标签与底图，按压渐入 10 dp / 14 dp 折射和色散；固定中心的分类条只裁剪滚动文字。玻璃关闭时选区在文字后方绘制。

## 上游核查

- [BiliPai](https://github.com/jay3-yy/BiliPai) 是 Kotlin/Compose。README 致谢 Miuix、Haze；design-system 依赖 Haze 2.0.1、Cupertino alpha 和 Miuix。`AppLiquidValueControls.kt` 明确标注开关、滑块和阻尼动画来自 Kyant AndroidLiquidGlass（Apache-2.0），并增加水平手势归属、可访问性、任务中断、相邻图层采样。其改进主要在组件集成，不是一个可以替换所有控件的“更强 iOS 库”。
- [BiliPai 控件来源](https://github.com/jay3-yy/BiliPai/blob/01712e7d7ff7cc5e9ff2b1b39eccf9fb8450d724/design-system/src/main/java/com/android/purebilibili/core/ui/components/AppLiquidValueControls.kt)。搜索组件把原生输入层放在共享玻璃底座上，避免在弹窗里重新采样错误窗口。底栏有独立材质参数、滚动反馈和性能分支。
- Refuge 使用 FlClash 固定提交及该提交引用的 prism_ui 子模块。搜索来自原始 scaffold_search.dart，菜单及二级菜单由 prism_ui 执行。上游版本、源文件校验值、许可证和第三方声明记录在模块清单中。[来源清单](../flutter_chrome/NOTICE.md)
- FlClash 搜索源与 prism_ui 随模块分发，保留 GPL 和第三方许可声明。BiliPai 用于对照 Compose 交互。原有 Kyant 移植保留 Apache 声明。

## Refuge 实现

- 保留 `backdrop:2.0.0`、`shapes:1.2.0` 和 compose-hig；统一设置和筛选开关到已有 Kyant 液态透镜，而不是普通 CupertinoSwitch。
- 开关有 44dp 触摸高度、Switch 状态/无障碍动作；水平拖动才接管，纵向滚动不切换；通过最新回调提交当前状态。
- 持久化的“双层液态玻璃”控制支持双层采样的原生控件。Flutter 顶栏跟随全局玻璃开关，使用 prism_ui 的 ultra 玻璃或 tonal 控件。
- 机库、商店、终端和工具目录使用 FlClash 搜索动画。关闭圆钮的分离单独计时，输入框与圆钮共用 prism_ui 轮廓。Android 发送工具栏位置、遮挡和查询，Flutter 测量已绘制的动作组并驱动展开、收起、标题消隐及中断反向动画。光学背景通过 Android 原生页面的降采样纹理传入。[FlClash 搜索源](https://github.com/chen08209/FlClash/blob/afe7136002271fd64f098b154e7fff40be721eb8/lib/ui/scaffold/scaffold_search.dart)
- 搜索编辑器、清空与取消动作运行于 Flutter，业务过滤仍使用原生页面保存的查询。[prism_ui SearchField](https://github.com/chen08209/prism_ui/blob/6c47901cc80b5325bdb9650579ca2e000a60b39e/lib/search_field.dart)
- 详情、筛选和二级面板按实际面板高度计算拖动进度。Android 参照使用 dokar3/sheets 的 Compose 实现。该实现从当前位移与实测内容高度计算进度，在同一个 graphicsLayer 内读取进度，更新页面缩放、平移和圆角，并在横屏减小缩放。Refuge 的面板没有半展开停靠点，使用整个呈现区间，保留横屏 0.95 比例和宽屏 640dp 上限。上游为 Apache-2.0。[原始 Compose 变换](https://github.com/dokar3/sheets/blob/2c9fee56ccac809457fc3b37cda38f802bc0e394/sample/src/commonMain/kotlin/com/dokar/sheets/sample/iOSBottomSheetTransitions.kt#L11) · [实际位移归一化](https://github.com/dokar3/sheets/blob/2c9fee56ccac809457fc3b37cda38f802bc0e394/sheets-core/src/commonMain/kotlin/com/dokar/sheets/BottomSheetState.kt#L153)
- Refuge 把 Flutter 官方 CupertinoSheetRoute 的前后景曲线、顶边锚点、遮罩和交互释放逻辑移植到原生 Compose 面板。入场和返回使用 500ms；竖屏底页缩至 0.9165 并下移屏高的 7%，随进度裁成 12dp 连续圆角，浅色叠黑色、暗色叠浅灰色，最高 10%。嵌套时前一张面板上移自身高度的 0.5%。业务面板保留各自请求的高度并贴底；系统栏和底部导航保持原布局。拖动时进度线性跟手，超过每秒两倍面板高度的甩动按方向决定关闭或返回，其余按 0.52 停靠阈值。交互释放 300ms。减少动态时切换不播放缩放或滑入。设备上的 Flutter 代码及本次原生移植均固定到同一 SDK 提交，BSD-3-Clause 许可及移植说明可在设置中查阅。[Flutter 原始路由](https://github.com/flutter/flutter/blob/ab2912035e160d9cad6306df307576da6128ebdb/packages/flutter/lib/src/cupertino/sheet.dart) · [Flutter 原始曲线](https://github.com/flutter/flutter/blob/ab2912035e160d9cad6306df307576da6128ebdb/packages/flutter/lib/src/animation/curves.dart#L1507)
- 光学材质用于功能控件和浮动导航。普通数据分组使用 RefugePalette 的实色层级。Android 和 Flutter 两端接收同一组主题、玻璃和动画设置。

## 验收

具体设备测试结果见 `CURRENT_AUDIT.md`。需额外检查开关纵向手势、双层开关持久化、搜索清除、面板拉回/关闭和两种主题；不得以研究上游或编译通过替代设备验证。

顶部省略号通过 prism_ui 的锚点弹窗及子菜单连接实际业务动作，Flutter 负责按钮按压、主菜单和子级的进退过渡。Android 宿主负责外部触摸分发与返回入口，菜单打开时暂时从无障碍树隐藏被遮挡的原生页面。[prism_ui 弹窗源码](https://github.com/chen08209/prism_ui/blob/6c47901cc80b5325bdb9650579ca2e000a60b39e/lib/popup.dart)


## 4.3 源码核对

- FlClash 的 SelectionSheet 给同组选项分配首尾位置，选中行在右侧显示 SelectionCheck，分组左右各留 16 dp。Refuge 把这些选择行为放入与机库详情相同的标题和关闭栏，使用同源 prism_ui 的 SnapSheetRoute 支持拖动。机库筛选的二级舰船选项沿用 NestedPagedSheet 与 PagedSheetRoute，在原面板内推进和返回。[选择页源码](https://github.com/chen08209/FlClash/blob/afe7136002271fd64f098b154e7fff40be721eb8/lib/features/form/selection_sheet.dart) [嵌套面板源码](https://github.com/chen08209/FlClash/blob/afe7136002271fd64f098b154e7fff40be721eb8/lib/ui/nested_sheet.dart)
- 主题色沿用 FlClash 色板的 44 dp 触控区、32 dp 色点、2.5 dp 选择环和 200 ms 勾选动画。导航按钮的材质参考 Kyant 的 vibrancy、2 dp 模糊和 12/24 dp 透镜参数，由 Flutter 的 prism_ui 着色器绘制。[色板源码](https://github.com/chen08209/FlClash/blob/afe7136002271fd64f098b154e7fff40be721eb8/lib/views/theme.dart) [按钮源码](https://github.com/Kyant0/AndroidLiquidGlass/blob/eb4a0ea2e17542ea28c2e71088f7dd9acf77aad5/app/src/commonMain/kotlin/com/kyant/backdrop/catalog/components/LiquidButton.kt)
- RefugeNext 的购买升级页由同一控制器管理起始舰船、目标舰船和目标 SKU。两处选择入口保存各自的搜索、已选 ID 和列表位置。Refuge 的两个槽位在首次打开时均可编辑。先选起点会按 RSI 返回的目标 SKU 过滤目录，先选目标会按该版本筛选起点。选船弹层关闭后回到双舰摘要。多个可售版本在摘要中直接切换，单一版本自动选中，底部确认面板复核两艘船、版本及官方差价。星河避难所的规划服务按来源归集候选报价，并分别记录回购与商店库存。[购买升级源码](https://github.com/summerkirakira/RefugeNext/blob/main/lib/src/widgets/shop/upgrade_shop/upgrade_page.dart) [选船面板源码](https://github.com/summerkirakira/RefugeNext/blob/main/lib/src/widgets/shop/upgrade_shop/ship_select_bottomsheet.dart) [升级确认面板源码](https://github.com/summerkirakira/RefugeNext/blob/main/lib/src/widgets/shop/upgrade_shop/upgrade_checkout_bottomsheet.dart) [规划服务源码](https://github.com/summerkirakira/RefugeNext/blob/main/lib/src/services/ccu_planning_service.dart)
- 2026-12-11 实查 Erkul Finder 部署代码。其价格表按组件 ref 查找购买地及报价，通过 className 打开对应详情。CCUGame 的创建链页面使用起点投入与逐步累计的回收价值。网站部署包文件名可随版本变化。[Finder 报价读取](https://erkul.games/chunk-NZKJ3AJ5.js) [Finder 详情入口](https://erkul.games/chunk-72W52UKF.js) [CCUGame 创建链前端](https://ccugame.app/chunk-DHEOJ2HK.js)
