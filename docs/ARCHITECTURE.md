# 应用架构

## 从启动到数据

已登录时，Activity 在后台启动账户快照及翻译表的预读，与 Dart 引擎启动重叠。机库和回购清单通过 prism_ui 的 `LiquidGlassSource` 标记每个列表项的绘制边界。导航栏采样背景时可跳过不与玻璃相交的列表项。

Android 的 `MainActivity` 继承 `FlutterFragmentActivity`，托管一个完整的 Flutter 界面。`flutter_chrome/lib/main.dart` 进入 `refuge_shell.dart`。壳层创建 prism_ui 的主题、光学材质和导航，包含机库、商店、终端、我的四个标签。搜索、详情、登录、菜单、弹层和导航栏在同一 Flutter 树中完成布局、命中测试和无障碍语义。Android 的安装包名沿用 `com.refuge.next.compose` 以支持覆盖升级。

机库直接使用启动参数中的账户及外观设置读取库存。账号重新验证成功会重建该账号的标签页。普通切页保留滚动位置，暂停隐藏页面的动画。公开商品图与船图按显示宽度解码。`network_photo.dart` 将原图和缩略图存入专用磁盘缓存，上限为 160 个文件、96 MiB，过期周期为 21 天。头像缓存键同时包含账户及图片地址。在设置中清理图片缓存时，正在读取的图片先完成，机库快照和登录会话各自保留。

| 边界 | 职责 |
|---|---|
| `flutter_chrome/lib/pages/` | 页面、列表和筛选状态、排序、局部进度、错误、确认和返回 |
| `flutter_chrome/lib/page_header.dart`、`flclash/`、`vendor/prism_ui/` | 搜索与标题切换、菜单、多级选项、共享导航和弹窗手势 |
| `app_api.dart` → `refuge/app` → `com.refuge.next.flutter.RefugeData` | 将操作路由给对应的数据仓库；Android 工作线程完成数据准备和结果编码，主线程处理触摸、系统界面与页面事件 |
| `app/src/main/java/com/refuge/next/data/` | RSI、Erkul、SCM/SCMDB 等数据源，账号隔离、刷新合并、校验和本地草稿 |
| Android 平台服务 | 用户选择文档、设备凭据确认、官方结算 WebView 和外部链接 |

商品列表通过 `StoreUiBridge` 先查询当前快照，再查询在线目录。商品详情用同一条 SKU 加载规格。用户确认普通商品或升级报价时，页面提交内存报价引用，Kotlin 重新检查账户及报价并单次发送加购请求。结算页把 WebView 嵌入 Flutter 页面，RSI Cookie 留在 Android 层。退出或切换登录账户后重新建立隔离的购物清单。

RSI 登录、图形挑战和二步验证码由 Flutter 输入表单处理，Kotlin 保持挑战 Cookie 与已登录会话隔离。返回或取消新挑战保留既有账户。通过认证的机库及账户响应可以更新该账户的合法凭据，每次登录代次及每项 Cookie 的修订号阻止迟到响应覆盖新值。站点 Cookie 以官方来源和实际 Path 单独保存。更具体的路径优先，明确过期仅撤销该路径。旧空 Path 按签发端点的目录还原。密码与验证码只用于当前请求。

## 数据契约

1. 缓存读取只负责快速首屏，不能代表在线成功。
2. 用户刷新使用显式 refresh API，绕过缓存时间限制。仓库仅在完整解析/校验成功后提交快照。
3. UI 保留最近有效内容，独立展示刷新错误；不把错误吞成空列表或旧数据成功。
4. 请求合并、取消、账户隔离在仓库处理；页面不直接操作网络客户端。
5. Erkul 配装草稿与远端目录分开存储；刷新目录不重置草稿。网站版本、缺失数据及近似计算须区分。

## UI 契约

### 机库叠放与单件操作

机库仓库保存逐件原始记录，页面按原始名称、状态、实付金额、赠送与回收资格、按顺序排列的包含项和子物品标题分组。Android 还区分保险、是否为升级、可升级资格、CCU 起止舰船和最终舰船，避免将同名变体混在一起。组内记录保留各自的 pledge ID、入库日期和网页页码。旧缓存只含一组编号时仍可选具体 ID，缺失的日期或页码显示为未知。没有编号的额外数量无法用于批量回收。[上游分组函数](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/funcs/hangar_utils.dart#L39-L62) · [上游解析](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/network/parsers/hangar_parser.dart#L100-L202)

清单中的数量表示份数，用户展开重复项目后选择编号进入该件详情。日志、赠送、召回与已拥有升级入口均使用所选编号。多件回收先列出具体编号供核对，并将当前选中的那件排在首位。详情保留左右各一项、中间三项的工具栏。[上游数量标记](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/widgets/hangar/hangar_item_widget.dart#L195-L211) · [上游回收逻辑](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/widgets/hangar/ship_reclaim_modal.dart#L72-L103)

赠送与召回每次操作一个选定的 ID。用户核对物品、收件信息或待召回的礼物，确认后通过 Android 系统凭据验证。仓库从当前账户重新读取该件状态，再执行一次请求。账户与物品编号共同限定本地提交记录，记录只含动作与确认状态。服务器明确拒绝时显示返回原因，响应不明确时仅用读取机库的方式核对。请求体中的密码和收件资料不写入提交记录。[上游 API](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/network/api_service.dart#L254-L269) · [设备验证](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/funcs/validation.dart)

主题、普通材质、光学玻璃和减少动态由 Flutter 根统一配置。列表与模态路由共用 prism_ui 的导航和手势。详情工具栏 1+3+1 是产品约束。

机库和回购使用 `SliverList.builder` 按需构建行。排序和筛选通过 `findChildIndexCallback` 找回相同的 pledge 或回购行。叠放组的键使用完整组内最小的有效 pledge ID，因此按价格或日期排序后，展开项仍属于原组。头像变化、展开子项或切换分区时复用上一次筛选结果。回购首次打开读取清单，再次进入保留当前数据，手动刷新才强制重新拉取。升级分区在返回机库时保留已选舰船和规划结果。这些做法参考了 FlClash 的列表订阅和组件键管理。[代理分组列表](https://github.com/chen08209/FlClash/blob/afe7136002271fd64f098b154e7fff40be721eb8/lib/views/proxies/list.dart#L146-L209) · [RecordFeedList](https://github.com/chen08209/FlClash/blob/afe7136002271fd64f098b154e7fff40be721eb8/lib/widgets/record_feed_list.dart#L95-L119)

## 来源

- https://github.com/summerkirakira/RefugeNext
- https://github.com/Kyant0/AndroidLiquidGlass
- [FlClash 搜索控件](https://github.com/chen08209/FlClash/blob/afe7136002271fd64f098b154e7fff40be721eb8/lib/ui/scaffold/scaffold_search.dart) 及 [prism_ui](https://github.com/chen08209/prism_ui/tree/6c47901cc80b5325bdb9650579ca2e000a60b39e)
- `LIQUID_GLASS_SOURCES.md`、`ASSET_SOURCES.md` 记录现有来源与许可边界。


### 商店购物车

CCU 购买页先选目标舰与 SKU，再按 RSI 返回的来源集合选起点。报价同时读取本端已认证购物车，按起始舰 ID、目标舰 ID 和目标 SKU 核对已有数量。同款已经在车内时直接打开官网。新加购在确认后重新核价，以升级服务签发的 JWT 提交到官网购物车，再进入同一端的 RSI 结算页面。付款由用户在官网操作。签发 JWT 失败可以重新报价，只有提交购物车时才写入待核对状态。未知结果须查看官网后再重试。[上游升级控制器](https://github.com/summerkirakira/RefugeNext/blob/main/lib/src/widgets/shop/upgrade_shop/upgrade_controller.dart) · [升级凭据](https://github.com/summerkirakira/RefugeNext/blob/main/lib/src/network/graphql/shop/upgrade_add_to_cart.dart) · [官网购物车提交](https://github.com/summerkirakira/RefugeNext/blob/main/lib/src/network/graphql/shop/apply_upgrade_token.dart)


本地购物清单属于当前应用会话。普通商品详情与清单的“官网加购”都按同一已登录账户在线读取准确 SKU、当前美元价格、购买上下限和官网购物车已有数量。用户确认件数后再次读取，然后向 RSI 发送一次 GraphQL 加入请求。网络中断后保留待核对记录，用户可在官网购物车查看并重新获取报价。“打开 RSI 官网购物车”单独进入官方结算，测试只通过 fixture 验证写操作。接口来源为 [RefugeNext 可购数量查询](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/network/graphql/shop/catalog_purchase_availability.dart) 与 [加购接口](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/network/graphql/shop/add_cart_item.dart)。

### 机库文件

机库菜单的“导出机库”使用 Android 系统文档选择器，按当前账户库存生成完整机库、CCU 或舰船清单 XLSX。金额是数值单元格，舰船清单按包内单舰参考价和整包折扣分摊；缺少单舰价格时留空。Android 上从“游戏日志”选择 `LIVE/Game.log` 或备份日志。应用在后台流式读取文件，在当前窗口的临时 SQLite 索引上检索、筛选和分页，关闭窗口后删除索引。RSI 机库交易日志保留独立入口。


### 配装数据来源（4.2）

Flutter 的配置／性能分段共用同一份草稿。ErkulUiBridge 统一读取 Erkul 舰体、装备、挂点和能源矩阵。离线优先使用相同分支的缓存或内置 LIVE 目录，Wiki 只补充图文。武器百科按 UUID 或唯一 className 打开，蓝图检索保留武器原名，奖励任务通过 SCM 数据返回的任务 ID 打开。[Star Citizen Wiki API](https://github.com/StarCitizenWiki/API)

## 4.7 的会话与资料

只有用户在登录时同意自动登录且认证成功，才持久化按账户绑定的加密密码。RSI 明确返回匿名身份时，同一代会话只发起一次恢复，失败后有 15 分钟冷却期。遇到验证码转回用户验证。读取失败保留缓存并区分在线状态。购买、兑换与机库操作始终由用户发起。报价和购物车校验分开处理，校验失败时仅保留展示金额。官网结账由可直接接收触摸事件的 WebView 承载。

终端以目录身份消除重复记录，原厂配装通过挂点与物品 UUID 双向关联。在线目录不可用时，配装可读取随应用分发的版本化快照。跨版本汉化复用要求键、英文原文和变量一致。任务本身仍校验完整版本。列表接近末尾时请求下一批，在途请求和页面末尾不重复发起。

船图使用按需缓存。HoloMesh 合并同一模型的并发请求，限制同时下载的数量并串行处理大块几何解码。清理退化面后，重合位置共享平滑法向，超过 45° 的分组保留硬边。ShipSurface 在后台 EGL 上下文中渲染带深度测试的纹理。Flutter 负责预览、旋转、缩放和复位，退出后释放纹理。方向图晚到时保留当前视角。

ShipCharts 通过舰船类名和 UUID 校验货物数据。每个货箱保存三维起点与尺寸，单位为一个 SCU 网格边长。Flutter 按相机方向绘制等距投影并按箱型高亮。加速度来自原厂推力与总质量，转向速率来自原厂飞控。改船按系统汇总显示，写入时按真实挂点拆分电力。

升级规划按舰价递增搜索，保留最多三种不同路径。固定和排除按起点与终点的组合生效。已持有、回购、已确认可购和待核实的步骤分开统计，起始认购与升级链分别计价。刷新失败时保留结果和来源状态。

限量舰船的时间由用户按公告填写。日历导出使用 Android 文件选择器，所有轮次写成 UTC 时间，导入后由用户的日历应用处理提醒。

### 全屏预览与资料目录

全屏预览仅在当前路由中改变布局和安全边距。页面旋转时保留 Flutter 子树和摄像机状态，返回时原资料页方向不变。图片与模型使用 360 毫秒的旋转过渡，减弱动态效果或货舱页面直接切换。货舱相机旋转和界面横竖切换是两个独立操作。

维克洛版本在资料库分组及分页前过滤，同时处理原厂搭载、版本列表与改船候选。按名称和舰船类名识别，保留同前缀的 PYAM 及 ATLS 色款。账户、商品和原始缓存不删除。

组件品类与等级由 Kotlin 按数据源的 i18n.class、grade 和匹配的 Wiki 字段组合，不从厂商名称或价格推断。改船按挂点兼容性提供候选，指标以键、名称、数值和单位分别传入。更换列表共享尺寸和列标题，按数值排序时不修改当前方案。


## 5.1 舰船与单兵武器

HoloMesh 从安装包解码基础材质。300 系列使用 Gradle 从 model_data 引入的四个网格和玻璃索引。大力神仍使用三套 UV 网格，其余机型沿用带摘要校验的几何缓存。详情页可以预热本地资源。打开 3D 视图后才触发可选的高清请求，包括移动网络。高清图和内置图共用飞行状态投影范围，解码失败时清理无效图片缓存，保留已上传的贴图。ShipSurface 在准备场景时生成光源深度图和两个可见性投影。转动时复用这些数据。透明玻璃不参与阴影投射。没有对应几何的舱内细节不会由投影生成。

WikiTerminalRepository 在内置、磁盘和在线目录加载后按编号补入额外武器，不把补充条目写进在线快照。WeaponViews 分开管理带真实挂点的尺寸渲染、库存外观图和武器射击参数。图片按实体编号关联、按内容复用。只有新鲜度足够的独立射击档案替代旧目录的数值区。主视图的型号与外观浏览器相互独立，外观翻页不会触发 terminal.detail。

FireMode 按距离在衰减起止点间线性插值。直接伤害计入物理、能量、热与生化通道。命中次数向上取整。连发从首发命中到末发命中，间隔数比命中次数少一。连射组之间加入冷却，满蓄力射击加入后续蓄力。视差超过初始射击段时切换为光束计算剩余血量，超出光束范围时不显示虚假的连续击杀时间。这些结果为游戏内的理论估计。

## 5.3 射击、配装和百科

射击模拟使用同一套护甲与命中部位系数。曲线的纵轴以轻甲头部伤害为上限，横轴在衰减段和全程之间切换。点击和拖动使用同一距离，连续光束与交替弹药也计入模拟。计算规则参照 [StoppingPower 的视差表](https://stoppingpower.io/w/parallax-energy-assault-rifle/)，交互参考 [BF6 Tracker 的分部位曲线](https://battlefield6tracker.com/weapons/hk433/)。

批量换装参考 [Erkul](https://erkul.games/calculator)。候选列表和实际提交均按当前飞船的挂点能力、尺寸、操作席和标签计算，跳过锁定挂点。单架导弹仍是一组。折扣角标在进入商店时先读当前账户的缓存，再走同一个升级目录请求。

运行 python scripts/sync_star_guide.py 从[星际公民玩家助手](https://star.lglrxg.com/#/encyclopedia)刷新公开条目。按游戏类名或唯一英文名关联。图片优先使用已打包的外观，百科补图失败时回到原图。未声明游戏版本的来源只补充图文、中文别名和任务线索。

## 5.4 实体材质与入口

- 对飞行姿态与图库不相符的载具，HoloMesh 直接载入 ships/flight 下的彩色网格，跳过网络模型、第三方高清图与腹面投影。每个顶点保留位置、法向、分部件材质和环境遮蔽。ShipGallery 用相同编号选择打包的总览和四向视图。其他载具分别记录左右、顶面、底面深度，检查投影点到最近表面的实际距离。
- 机库按实际持有的舰船或载具礼包分类，CCU 单独判断。标题包含涂装不会抹掉舰船身份。首页统一显示可融，金额仍属于整份捐赠，升级规划的单舰成本规则不变。
- 商店用同一 Wiki 目录的去重结果生成单船快捷入口。套装和多义名称保留商品详情。载具详情带 VEHICLES 分类，避免先请求组件目录。
- Erkul 的 QuantumDrive 记录缺少 subType 且具备 qdrive 参数时按 QDrive 匹配。同尺寸驱动器缺少子挂点时保留随船的跃迁模块和配置。子挂点缺少 editable 标志时，须有 swappable 和可接受类型。保留尺寸、明确子类型、不可编辑标记和挂点标签约束。供电变更不插入临时加载行，仪表保留原布局和动画状态。

## 5.5 舰船防护和视图校准

- ArmorProfile 从同一份 Erkul LIVE 目录读取舰船与舰炮，缺少完整防护参数时整组回到内置版本。弹丸取主射击动作的伤害倍率，不合计散弹数量或多门炮。档案中没有原厂护盾的车辆不显示盾量滑块。
- ArmorImpact 以完整装甲和近距离命中为基准。受击面盾量为 s，抗性 R 和吸收 A 分别在数据端点间线性插值。盾量大于零时抵甲伤害为 D × (1 − R) × (1 − A)，归零时为 D。按 0.1% 的滑块刻度二分查找仍达到偏转阈值的最大 s。可击穿仅表示通过偏转判定。依据 [CIG 5.0](https://robertsspaceindustries.com/en/comm-link/Patch-Notes/21486-Star-Citizen-Alpha-50) 和 [Citadel](https://www.citadelsc.com/en/guides/armor) 区分盾面、偏转和内部穿透。插值和边界属于估算。
- 保留 L-21 与 L-22 的展开姿态。其余六款本地模型独立存放图库预览和几何。烘焙先比对姿态，再按法向和深度筛除遮挡，缺少视角的顶点在三维空间内插值。运行时叠加固定顶面和侧面，禁止第三方同 URL 资源替换。通用模型缓存仍按摘要校验，未命中时从固定版本的 model_data 下载。
