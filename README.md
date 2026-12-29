<div align="right"><a href="#refuge-pro">简体中文</a> · <a href="#refuge-pro-en">English</a></div>

<div align="center">

# Refuge Pro

**《Star Citizen》账户、机库、商店与舰船配置工具**

[![Latest release](https://img.shields.io/github/v/release/Raveniume/Refuge-Pro?display_name=tag&style=for-the-badge)](https://github.com/Raveniume/Refuge-Pro/releases/latest)
[![Android](https://img.shields.io/badge/Android-10%2B-3DDC84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/Raveniume/Refuge-Pro/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-prism__ui-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://github.com/Raveniume/Refuge-Pro)

[下载最新 APK](https://github.com/Raveniume/Refuge-Pro/releases/latest) · [查看更新日志](CHANGELOG.md) · [报告问题](https://github.com/Raveniume/Refuge-Pro/issues)

</div>

Refuge Pro 是一款采用 Flutter 界面、Kotlin 账户与数据服务的《Star Citizen》第三方 Android 客户端，支持 Android 10 及以上平台，帮助玩家在移动端管理 RSI 账号、查看机库、浏览商店和使用舰船工具。界面提供中文体验，常用公开目录可离线浏览；登录后的账户内容会按账户保存在本机，并在网络可用时更新。

## 功能一览

### 机库与账户

- 查看 RSI 账户中的舰船、礼包、装备、回购项目和历史记录。竖滑顶部卡片切换舰船，右侧圆点短暂显示当前位置。
- 浏览舰船图片、制造商、价值、已付金额、保险、入库时间和条目详情。同一认购里有多份保险时显示最长期限，120 个月保险也能在「10年及以上」筛选中找到。
- 通过机库入口查看升级选项；已拥有的 CCU 收纳在独立的二级页面。
- 登录状态和账户资料保存在应用私有空间，更新安装时保留现有数据。

### 商店与升级

- 浏览商店商品、舰船、制造商、图片、价格和折扣信息。
- 优先显示本地可用目录，并在后台更新 RSI 数据；网络不可用时保留最近一次有效内容。
- 普通商品可以保存到当前会话的本地清单，或先核对官网 SKU、美元价格和可购数量再确认加购。付款在独立的 RSI 官方结算页完成。
- 升级角标显示当前有折扣的目标舰数量，点数字或升级图标均可选船。
- 商店 CCU 默认按价格排列。选择目标、版本和起点后核对实时报价，确认加购后进入 RSI 官网完成购买。本端购物车已有同款时可直接前往官网。机库规划显示逐段升级路线及待购金额。

### 终端与 Wiki

- 在终端右上角跨类别搜索舰船、装备、矿物、货物、蓝图和任务。中英文可以混用，型号可以省略空格和连字符。也可以直接输入矿物扫描信号，例如 3170。点书签查看收藏与最近浏览。
- 从载具详情打开跑商路线，自动带入载量和最大箱型。输入本金或选择起终点，查看装箱、报价时间和毛利。路线详情可找返程货物。
- 在「贸易行情 → 购租」查商店、购船和租船价格。点加号选入采购清单，打开右上角的提袋，改数量、选星系、比较分站采购方案。缺报价的品种单列。
- 在「矿物精炼」输入扫描信号，点矿点反查产出，比较精炼厂加成、工艺和设备。点蓝图材料查产地，按矿物档位试算属性，批量生成用料清单。
- 查任务的报酬、声望、前置任务、交货要求、舰船和奖励。点「任务原文」切换简要与全文，页面支持中英文切换。

### 舰船改装

- 在改船页切换 SCM 和 NAV，点按能源格直接分配电力。两个模式分别保留分配值，炮塔与子挂点可展开更换组件。
- 切换 LIVE / PTU 数据，调整电力分配和组件启用状态。
- 查看武器 DPS、护盾、电力、散热与性能汇总。
- 在 LIVE 改船菜单中打开「配装采购单」，查看相对原厂多出的组件、导弹数量与购买地点。这张清单只读，不修改手工采购记录。
- 保存和调用配置方案。当前会话可撤销、重做最近 20 步修改，切换舰船、版本和存档时各自独立。
- 使用本地目录快速打开规划器，并在后台刷新可用数据。

### 个性化

- 深色和浅色显示模式。
- 头像状态菜单与即时状态指示。
- 个人头像只从账户数据加载；未登录或图片不可用时使用通用占位图。

## 隐私

收藏、最近浏览和采购清单只在本机保存。终端搜索不保存关键词。社区报价请求使用独立客户端，不携带 RSI 会话。

默认只在本次验证时使用密码。勾选“自动登录”并成功登录后，应用才会在本机保存由 Android Keystore 密钥加密的密码。关闭自动登录或退出账户会删除这份凭据。验证码不保存。RSI 会话和机库缓存保存在 Android 应用私有存储中。仓库测试使用合成凭据。

反馈问题或分享日志、截图前，请检查是否包含邮箱、账户头像地址、Cookie、令牌或个人资料。

## 下载与安装

从 [Releases](https://github.com/Raveniume/Refuge-Pro/releases/latest) 下载最新 APK，安装后使用 RSI 账户登录。后续安装较新版本时可直接覆盖安装，以保留登录状态和应用内缓存。

## 参考资料

- [UEX](https://uexcorp.space/api/documentation) 提供玩家上报的价格、交易点和精炼工艺。跑商毛利只算买卖差价，装箱估算不含舱位摆放、税费或航程成本。
- [SCMDB](https://scmdb.net/) 和 [SCM](https://scm.flowcld.com/) 提供任务、采矿和制造资料。[Loot Verse](https://loot-verse.com/) 提供物品图鉴和本地化参考。

- [RefugeNext](https://github.com/summerkirakira/RefugeNext)：既有页面结构、筛选项与资料组织参考。
- [Erkul Games Calculator](https://erkul.games/calculator)：舰船配置与性能计算参考。
- [Star Citizen Tools](https://starcitizen.tools/)：舰船和装备 Wiki 资料参考。
- [compose-hig](https://github.com/ienground/compose-hig)：早期 Compose 界面参考。
- [AndroidLiquidGlass](https://github.com/Kyant0/AndroidLiquidGlass)：拖动与玻璃光学效果参考。

## 本地构建

**5.6.0（51）** 舰船视图可连续转动，放大后保留当前角度。半人马座补回下方两组发动机，L‑21、L‑22 展开机炮，尺寸按当前模型标注。银河、流星和三款大力神的完整模型随包安装。其余 303 款首次查看时按需下载，缓存上限 160 MiB。46 款载具可先转动轻量模型，高清细节就绪后保留原来的角度和缩放。改船按 Erkul 当前目录匹配挂点，成对武器可一起更换或单独调整。终端支持跨类别搜索、收藏、跑商路线、采购清单、采矿精炼和离线制造试算。机库回收可在核对明细后用系统锁屏验证。

**5.5.0（50）** 在载具详情查看实弹与能量装甲阈值。添加武器，拖动受击面盾量，直接比较每颗弹丸的击穿条件。六艘船恢复独立预览和按飞行姿态匹配的贴图，另有两艘修正涂装。

**5.4.0（49）** 机库能筛出附带涂装的舰船，商店列表可直接打开载具资料。L-21、L-22 等八艘船使用内置模型和配套视图，机炮保持展开。改船改回连续列表，可更换兼容量子引擎。

**5.3.0（48）** 武器页可选头部、躯干或四肢，切换轻中重甲，按距离查看伤害和击倒时间。改船时可比较组件差值，按分类查看挂点，选择单独或批量安装。商店自动刷新升级折扣数。

**5.0.1（45）** 可直接覆盖安装。任务详情并排显示声望和冷却时间，合并重复地点，点击可搜索。下拉到顶时标题栏不再出现阴影。

离线内置 A2、M2、C2 和 300 系列，其他舰船的网格打开时按需下载，近期使用的模型留在缓存里。219 个型号新增机腹投影材质，Nox 和 Nox Kue 的标尺为长 5.15、宽 1.45、高 1.32 米。光灯节会优先采用领取成功回执。

在「终端 → 手机互联」输入电脑的局域网 IPv4 地址和游戏遥测口令。游戏中打开 Options → Comms, FOIP, VR & Head Tracking，将 Game Telemetry 设为 Yes，允许 Local Services Access 局域网访问。实时显示当前可用的飞行、生命体征、位置和性能数据。需要手动控制时另开 Game Telemetry Actions。仅在可信网络使用，游戏的 2942 端口使用明文传输。应用只记住地址，口令仅驻留当前页面。

武器侧视图标出模型的长、宽、高和配件尺寸。点按伤害曲线下方的外观图，可放大、横屏或左右翻看。

商店已整理 666 件公开商品的中文介绍，可查看套装内容、涂装适用型号和交付条件。

登录页或「我的 → 设置 → 网络诊断」可测试服务连接并导出本次运行日志。资料库支持外观切换、伤害曲线和获取方式。蓝图可跳转到成品与关联任务，查看声望、冷却和奖励概率。4.12.1 的全量模型包已撤回。

**4.12.0（41）** 导弹按架更换，选择列表统一使用「名称」。商品与涂装的缩略图留出上下边距。会话失效时先尝试自动恢复。3D 在详情页预先渲染，按屏幕尺寸提高画面精度。大力神改为长 94 米、宽 70 米、高 23 米。C2、M2、A2 分别采用白、灰、深色机身。

**4.11.0（40）** 修复自动登录时 RSI 首页跳转导致的核验失败。3D 预览支持双指平移和最高 8 倍的定点缩放，可查看风挡与机身细节。检索点防御时仍可展开同组炮塔。带自备资源的个人版可显示实体座舱、透光玻璃及大力神各型的独立挂载。

**4.10.0（39）** 在「我的 → 工具目录 → 添加好友」按用户名或 @Handle 搜索，核对后发送 Spectrum 好友申请。开启自动登录时，验证页会带上选择。改船可单独更换父挂架与子件，同型炮塔可展开。3D 预览支持全屏缩放，横屏切到舰船侧向视角。公开版首次打开模型需要网络，之后使用本地缓存。个人构建可另外内置离线几何。

**4.9.0（38）** 改船按品类与等级搜索组件，更换时可按关键性能排序。全屏查看舰船、照片和 3D 模型时可切换横竖屏。货舱用同色箱缝和紧凑图例，支持直接切到横屏。阿波罗按模型外廓标尺显示。资料库隐藏维克洛特别版，保留账户持有记录。

**4.8.0（37）** 在终端查看 143 个舰船版本的分舱装箱图，点选箱型、旋转或放大货舱。飞行图比较常规与加力数据。3D 预览保留公开模型的完整几何，支持预载和 GPU 渲染。按制造商查看原厂搭载舰船，在改船中统一分配多面护盾的电力。升级规划可比较三条路线、固定或排除步骤。

**4.7.0（36）** 可选在本机加密保存密码并在会话失效后自动登录。终端支持舰船与组件双向查询、涂装和商店跳转、自动续页与实验性 3D 预览。改船保留原厂挂架层级。机库 CCU 可按节约金额排序。商店的限量舰船页面支持按公告时间导出多轮日历提醒。

当前正式版为 **4.3.0（31）**。支持中英文界面、独立的物品译名和双语搜索。商店按账号显示目录，升级规划区分机库、商店和回购来源；工具统一收录在「我的 → 工具目录」。正式 APK 由 GitHub Releases 提供。参与开发前请阅读 [全局规则](AGENTS.md)、[文件管理](docs/FILE_MANAGEMENT.md)、[构建与验收](docs/BUILD.md) 和 [当前审查](docs/CURRENT_AUDIT.md)。

外观以 iOS 26 为准。「设置 → 主题色」可更改导航和控件强调色。机库详情、日志、筛选以弹层打开；蓝图的材料品质可逐项调整。

机库日志按日期展示，点事件可展开，向下浏览会自动续载。打开数据页先显示本地快照，使用期间在整点更新，返回应用时补刷错过的更新。

机库清单的美元金额与物品名左对齐，日期、赠送和回收在同一行。普通字号以旧版野马阿尔法清单为参照，放大系统字体时底行可以换行。已登录时，应用启动即可从本地账户快照读取机库。

玻璃保留背景模糊和折射，边缘带柔和的轮廓光。物品详情保留方形主图、中英文名称和编号，仅包含物品的小图使用横向 3:2 裁切。CCU 详情在配图右侧对齐起止舰船与价格。可通过构建文档中的脚本安装本地苹方字库。任务库可直接切换中文与英文，显示报酬、地点变量及原文强调的任务要求。

在「我的 → 快捷入口」点「Loot Verse 地图」即可在浏览器查看星系和战利品位置，也可在工具目录搜索。机库刷新遇到登录失效时，可以保留当前清单并重新验证 RSI 账户。

4.1.0 的机库、商店、终端、我的，以及详情、表单和导航，都在一棵全屏 Flutter 界面树中运行。四个标签沿用 4.0 的图标与页头间距，切换时横向滑动。机库筛选支持多选，起始与目标舰船可按名称搜索。详情中的包含物品配图为 120 × 80 dp。机库列表把日期、赠送和回收图标排在物品名称下方，顶部按日志、搜索排列，更多操作单列。FlClash 提供搜索展开、取消等动效参考，prism_ui 提供玻璃、菜单、导航和弹层。机库和商店的顶部搜索按钮可展开为输入框。商店列表可直接筛选和排序。机库省略号提供三种 Excel 导出清单和游戏日志；配装详情通过“更多操作 → 配装方案”保存或调用方案。RSI 邮箱、密码与验证码使用同款表单。二步验证码直接接受大小写字母、数字和粘贴，可用手机输入法提交。

本机构建使用 JDK 21 运行 Gradle 和 lint，JDK 17 编译应用，并需要 Android SDK 和 Flutter SDK。先按构建说明从 `flutter_chrome/` 恢复锁定依赖，再运行 Gradle。

```powershell
.\gradlew.bat assembleDebug
```

APK 输出位置：`app/build/outputs/apk/debug/app-debug.apk`

本机共用的 Android SDK 位于 `D:\Android\Sdk`，唯一模拟设备为
`Shared_Pixel7_API35`。所有 IDE 共用用户环境变量 `ANDROID_HOME`、
`ANDROID_SDK_ROOT` 和 `ANDROID_AVD_HOME`；更改环境变量后重新启动 IDE。
不要为不同项目或测试额外创建模拟器。项目迁移后需在未跟踪的
`local.properties` 中设置 `sdk.dir=D\:/Android/Sdk`。

```powershell
.\scripts\android.ps1 Start   # 启动或复用唯一设备
.\scripts\android.ps1 Verify  # 构建、单元测试、lint、设备回归并收集当前证据
.\scripts\android.ps1 Install # 覆盖安装 review APK，保留应用数据
```

当前设备测试结果与画面存放在被 Git 忽略的 `qa/current`。认证测试需要在
模拟器中自行登录 RSI；跳过的认证测试不能作为真实账户验收通过。

---

<div id="refuge-pro-en"></div>

# Refuge Pro (English)

<div align="right"><a href="#refuge-pro">简体中文</a></div>

Refuge Pro is a third-party Android client for *Star Citizen*, with a Flutter interface and Kotlin account and data services for Android 10 and later. It helps players manage an RSI account, review a hangar, browse the store, and use ship tools from a mobile device.

Refuge Pro brings RSI account hangar data, store and upgrade listings, ship references, and a ship loadout planner into one Android app. Public reference data remains available offline. Account data is stored locally and refreshed when a connection is available.

## Features

### Account and Hangar

- Browse ships, packages, equipment, buyback entries, and account history. Swipe the top card vertically to browse your fleet. Page dots briefly appear along the right edge.
- Review ship images, manufacturers, values, paid amounts, insurance, acquisition dates, and item details. Pledges with multiple insurance terms show the longest one. The ten-year filter includes 120-month policies.
- Open upgrade options from the hangar; owned CCUs live in a dedicated secondary view.
- Keep sign-in state and account data in app-private storage across in-place updates.

### Store and Upgrades

- Browse store items, ships, manufacturers, images, prices, and discounts.
- Show the local catalog first and refresh RSI data in the background, retaining the last usable copy when offline.
- Save an ordinary product to the session-local list, or confirm its exact SKU, live USD price and permitted quantity before adding it to the official RSI cart. Checkout opens separately in an RSI WebView.
- The upgrade badge counts discounted target ships. Tap the count or the upgrade icon to choose a ship.
- Browse CCUs by price and choose a destination, edition and source. Confirm the live quote to add the upgrade and continue on the official RSI checkout. Open an existing matching cart item directly. The hangar planner displays each leg and its additional cost.

### Terminal and Wiki

- Search ships, equipment, commodities, minerals, blueprints and missions in English or Chinese. Try a compact model code such as P4AR or an ore signature such as 3170. Open the bookmark for saved and recent entries.
- Open trade routes from a vehicle to use its cargo capacity and largest crate size. Set a budget or endpoints, inspect load sizes and price times, and look for a return trip.
- Check purchase and rental prices under Trade. Use + in the shop list, open the bag, set quantities and a star system, and compare shopping plans. Missing quotes stay visible.
- Search minerals by scan signature. Select a location to see its other deposits, compare refinery bonuses and equipment, and calculate batches and material quality from an offline blueprint.
- Check mission payouts, standings, prerequisites, cargo options, ship pools and rewards. Expand the briefing to read the original markers in either language.

### Ship Loadout Planner

- Switch between SCM and NAV, tap individual power segments and expand turret mounts to replace components. Each flight mode retains its own allocation.
- Switch between LIVE and PTU data, adjust power distribution, and toggle component operation.
- Review weapon DPS, shields, power, cooling, and performance summaries.
- Open the loadout shopping list in LIVE mode to price only the extra parts and ammunition. This list is read-only and stays separate from your shopping notes.
- Save and restore loadout plans. Undo or redo up to 20 changes per ship, data version and slot during this session.
- Open quickly from local data while available online data refreshes in the background.

### Personalization

- Light and dark appearance.
- Avatar presence menu with an immediate visual indicator.
- Account avatars are loaded from account data; a generic placeholder is used when unavailable.

## Privacy

Bookmarks, recently opened entries and shopping notes stay on the device. The Terminal does not store typed searches. Community price requests use a separate client without RSI sessions.

By default passwords are used only for the current sign-in. If you enable automatic sign-in and successfully authenticate, the password is encrypted on this device with an Android Keystore key. Turning it off or signing out deletes the saved credential. Verification codes are never stored. RSI sessions and account caches are kept in Android app-private storage. Repository tests use synthetic credentials.

Before sharing logs or screenshots, check for email addresses, avatar URLs, cookies, tokens, or profile details.

## Download

Download the latest APK from [GitHub Releases](https://github.com/Raveniume/Refuge-Pro/releases/latest), install it, and sign in with your RSI account. Newer versions can be installed over the existing app to retain sign-in state and local data.

## References

- [UEX](https://uexcorp.space/api/documentation) provides community prices, terminals and refinery methods. Trade estimates use reported stock, capacity and maximum crate size. They exclude physical packing layouts, travel costs and fees.
- [SCMDB](https://scmdb.net/) and [SCM](https://scm.flowcld.com/) provide missions, mining and crafting data. [Loot Verse](https://loot-verse.com/) provides item images and localization references.

- [RefugeNext](https://github.com/summerkirakira/RefugeNext): existing page structure, filters, and data organization.
- [Erkul Games Calculator](https://erkul.games/calculator): ship loadout and performance calculations.
- [Star Citizen Tools](https://starcitizen.tools/): ship and equipment reference articles.
- [compose-hig](https://github.com/ienground/compose-hig): Design reference for the earlier Compose interface.
- [AndroidLiquidGlass](https://github.com/Kyant0/AndroidLiquidGlass): Reference for drag behavior and glass optics.

## Build from source

**5.6.0 (51)** Rotate between views and keep the same angle in full screen. The Centaurus has its lower engine banks, both Wolves show deployed guns, and the dimensions follow each model’s current pose. The Galaxy, Meteor and three Hercules models ship in the app. The other 303 models download on first view and share a 160 MiB cache. On 46 vehicles you can rotate a lighter model while the detail loads, with no change to the angle or zoom. Edit paired weapons together or separately using the current Erkul catalog. Search across the Terminal, save favorites, plan trade routes and shopping, compare refineries and calculate crafting batches offline. Review a reclaim and confirm with your device lock when a password is saved.

**5.5.0 (50)** Compare shots against intact armor in vehicle details. Add weapons and move the shield slider to see when each shot gets through. Six ships now have independent previews and pose-matched paint, with two additional livery fixes.

**5.3.0 (48)** Compare head, torso and limb damage across armor classes and ranges. Filter hardpoints and compare parts before fitting one or all compatible slots. The store refreshes the discounted upgrade count automatically.

**5.0.1 (45)** installs in place. Compact mission details group reputation, cooldowns and searchable locations. Pulling past the top no longer darkens pinned controls.

The A2, M2, C2 and 300 series have onboard geometry. Other ships download on demand and recent models remain cached. Includes 219 underside projections, corrected Nox dimensions and the Luminalia receipt fix. The large 4.12.1 package has been withdrawn.

Open Terminal → Link game. In the game's Comms settings, enable Game Telemetry and permit LAN clients under Local Services Access. Enter the computer's private IPv4 address and the game passphrase on your phone. Optionally enable Game Telemetry Actions for confirmed manual controls. The game's port 2942 uses plaintext. Use a trusted network. Only the computer address is saved.

Weapon side views show model dimensions and attachment sizes. Tap a finish below the damage chart to zoom, rotate or swipe through other photos.

Chinese descriptions for 666 public offers include compatible models, bundle contents and delivery terms.

Open Network diagnostics on the login page or in Settings to test connectivity and export the current session log. The item reference adds skin selection, damage falloff charts and acquisition details. Blueprints link to items and mission requirements, including rank, cooldown and reward chance.

**4.12.0 (41)** replaces missiles by rack, labels the name column consistently and gives product thumbnails more breathing room. Confirmed expiry triggers recovery before a sign-in prompt. 3D scenes preload on the details page and use a screen-sized render target. The Hercules diagram now shows 94 m length, 70 m beam and 23 m height. C2, M2 and A2 use distinct finishes.

**4.11.0 (40)** handles the localized RSI home page during automatic sign-in. Pan with two fingers and zoom up to 8× around the pinch point. Matching point-defense turrets stay grouped during search. Personal builds with owner-supplied assets support transparent cockpit glass and Hercules variant mounts.

**4.10.0 (39)** adds confirmed Spectrum friend requests in Profile → Tools → Add friend. Sign-in honors the automatic login switch. Grouped turrets expand into separate mounts with independent parent and child pickers. The 3D camera uses the whole viewport and frames the ship side-on in landscape. Public builds download models on first use and cache them locally. Personal builds can bundle offline geometry.

**4.9.0 (38)** supports component class and grade searches and sortable replacement lists. It adds landscape controls to full-screen previews and a compact cargo legend with softer crate edges. Apollo rulers use measured model bounds. Wikelo special editions are hidden from the directory without removing owned items.

**4.8.0 (37)** adds rotatable cargo layouts for 143 ship variants, crate highlighting and flight charts. The GPU viewer preserves source geometry and supports preloading. Browse factory fleets by manufacturer and manage multiple shields in a single power column. Compare up to three CCU plans and pin or exclude steps.

**4.7.0 (36)** adds optional encrypted sign-in recovery, links between ships, components and store offers, continuous scrolling and an experimental 3D viewer. Loadouts preserve mount hierarchies. Sort owned upgrades by savings. Export a calendar for multiple announced sale waves under Limited-stock ships.

**4.3.0 (31)** adds Chinese and English interfaces, bilingual item search, account-specific listings and inventory-aware CCU planning. Profile now contains a single tools directory above Settings. Published builds are available in GitHub Releases. See the [English changelog](CHANGELOG.en.md), [build instructions](docs/BUILD.md), and [current acceptance status](docs/CURRENT_AUDIT.md).

The hangar log groups events by day and loads older entries as you scroll. Read-only pages show saved data on entry, revalidate during use and catch up on missed clock hours when resumed.

The glass controls retain blur and refraction with a faint edge light. CCU details show the two ships and prices beside the illustration. The build guide includes the local PingFang installer. The mission catalogue offers Chinese and English, with rewards, marked placeholders and emphasis from the original contract.

Inventory amounts align with the item title. The default text sizes follow the original Mustang Alpha row. The date, gift and reclaim controls share the footer, which reflows for larger text. Signed-in launches read the local hangar snapshot during UI startup.

The interface follows the iOS 26 reference. Choose an accent in Settings. Hangar opens detail, log and filter sheets. Blueprint materials have independent quality controls.

Open Loot Verse Map under Profile → Shortcuts or search for it in the tools directory. If RSI confirms the session has expired, Hangar keeps the saved list available during sign-in and refreshes after verification.

Version 4.1.0 runs Hangar, Store, Terminal, Profile, navigation, forms and detail pages in one full-screen Flutter tree. Root pages slide horizontally between the four tabs. Hangar filters support multiple selections and searchable CCU endpoints. Included items use 120 × 80 dp illustrations. Inventory rows place dates, gift and reclaim icons beneath the item name. The Hangar header groups Log and Search next to a separate More button. Search expansion and dismissal adapt FlClash motion. Menus, navigation, optical materials and sheets use prism_ui. In Hangar and Store, tap Search to expand the header into an editor. The hangar menu offers three Excel reports and game logs. The Store list has direct filtering and sorting. Email, password and verification use matching Cupertino form rows. The verification field accepts mixed-case codes, paste and the mobile keyboard’s Done action.

Builds use JDK 21 for Gradle and lint, JDK 17 for the application toolchain, and the Android and Flutter SDKs. Restore the locked Flutter dependencies as described in the build guide before invoking Gradle.

```powershell
.\gradlew.bat assembleDebug
```

APK output: `app/build/outputs/apk/debug/app-debug.apk`


## 源码许可 / Source licenses

Refuge Pro 自有代码沿用应用设置中标示的 GNU AGPLv3。嵌入的 FlClash 和 prism_ui 代码使用 GNU GPLv3，对应的源文件、版本和署名随仓库提供。第三方库与游戏素材保留各自的声明。

Refuge Pro's own code is distributed under the GNU AGPLv3. The embedded FlClash and prism_ui sources retain their GNU GPLv3 licenses. Third-party libraries and game assets retain their respective notices. [Refuge Pro license](LICENSE) · [Flutter module provenance](flutter_chrome/NOTICE.md) · [Asset sources](docs/ASSET_SOURCES.md)
