# 构建与设备验收

## 环境

- Windows PowerShell 7.4+，Android SDK `D:\Android\Sdk`。Gradle 和 Android lint 使用 JDK 21。应用保留 `jvmToolchain(17)`，需同时安装 JDK 17 供 Gradle 编译。CI 与 Release 安装这两个工具链并以 21 为 Gradle 运行时。
- 本机的共享 Gradle JDK 位于 `D:\Android\jdk-21`。Verify 优先使用指向 JDK 21 的 `JAVA_HOME`，其次使用该共享目录。直接运行 Gradle wrapper 时，在当前终端设置 `$env:JAVA_HOME = 'D:\Android\jdk-21'`。其他机器可使用相同主版本的 Temurin。sqflite_android 的双向文本 lint 检查会使用 JDK 21 的 List API。[Temurin 安装说明](https://adoptium.net/installation/archives/)
- 生产界面使用 Flutter 3.50.0（Dart 3.14.0），本机共用 `D:\Android\flutter`。用其他位置的 SDK 时设置 `FLUTTER_ROOT`。四个主页面共用 Flutter 渲染树。应用 ID 仍为 `com.refuge.next.compose`，签名相同可原位覆盖。
- `ANDROID_HOME`、`ANDROID_SDK_ROOT` 指向同一 SDK；`local.properties` 配置 `sdk.dir=D:/Android/Sdk`，不提交。
- 读取 `app/build.gradle.kts` 的 compileSdk/minSdk/targetSdk，以代码为准；使用仓库 Gradle wrapper，不另装 Gradle。
- 唯一模拟器 `Shared_Pixel7_API35`，配置保留 `hw.keyboard=yes`，不新建 AVD。
- APK 包含 arm64-v8a、armeabi-v7a、x86_64 三种完整的 Flutter 引擎，review/release 构建包含 Dart AOT 产物。发布前检查每个声明的 ABI 均含 libflutter.so 和 libapp.so。

## 标准命令（仓库根目录）

```powershell
./scripts/android.ps1 -Action Start
./scripts/android.ps1 -Action Verify
# 已从同一份源码构建 deviceTest、对应 androidTest 与 review 时，可单独执行设备部分。
# 单测、lint、review 构建仍需在同一份源码上通过。
./scripts/android.ps1 -Action TestDevice
# 仅诊断一组测试；不能作为全量验收
./scripts/android.ps1 -Action Verify -TestClass com.refuge.next.material.RefugeOnlineRefreshTest
./scripts/android.ps1 -Action Install -Apk app/build/outputs/apk/review/app-review.apk
```

Verify 先在 `flutter_chrome` 执行 `flutter pub get --enforce-lockfile`、`flutter analyze --no-pub` 和 `flutter test --no-pub`，再执行 Android 单元测试、lint、deviceTest/测试 APK/review 构建，以 `adb install -r` 覆盖安装并运行 instrumentation。首次在 Android Studio 或命令行直接运行 Gradle 前，先在同一模块执行上述 pub get 命令生成本机的 Android 集成文件。Gradle 编译期间应保持这些生成文件稳定。不得卸载应用或清空数据来绕过签名、登录或迁移问题。

设备全量回归使用 AndroidJUnitRunner 分成四组，在同一台模拟器上顺序执行，每组使用新进程。任何一组失败都会使整轮失败。所有组的结果都写入 `qa/current/instrumentation.txt`。

同一候选版本使用 `-TestClass` 定向复测时，保留本轮全量日志和其他用例的截图，只更新该次生成的截图。最近一次定向结果写入 `qa/current/instrumentation-targeted.txt`。重新执行全量回归会替换上轮设备证据。

## Flutter 与真机验证

在 `flutter_chrome/` 中运行 `flutter pub get --enforce-lockfile`、`flutter analyze`、`flutter test --no-pub`。机库与商店的 widget 测试使用模拟平台通道。真实设备测试通过 Flutter 公开的无障碍节点操作生产页面，避免依赖旧版 Compose 节点名。

在同一共享模拟器上使用 review AOT 包采样。商店在列表顶部，各重复三次展开/关闭搜索、上滑/下滑。保持分辨率、密度、账户和数据相同。当前验收工具及 trace 放在忽略提交的 `app/build/performance-tools/`、`qa/current/performance/`；将同口径摘要录入审查记录。设备回归使用可调试 Android 宿主的 `deviceTest`。它连接 release 版 Flutter，脚本会核对该设备 ABI 的 `libapp.so` 与 review 包哈希一致，再采集真实触摸和截图。常规 `debug` 保留 JIT 供开发使用。

## 输出与判断

冷启动和商店性能测试使用仓库脚本。先装好待测 review 包，执行第一条命令。它记录三次从新进程到可用机库内容的时间、Android 首帧和安装包哈希。第三次启动后点进商店，把商品列表滚到顶部，再执行余下命令。对照包使用 `preopt` 代替 `after`，显示设置与手势参数保持一致。分析命令使用 Perfetto 的 trace_processor，可用 `--processor` 指定文件。

```powershell
python scripts/store_frames.py startup after
python scripts/store_frames.py capture after --scheduler --renderer "Flutter AOT / standard glass"
python scripts/store_frames.py analyze after
python scripts/store_frames.py compare preopt after
```

机库采样使用同一台设备和同一账户，停在机库清单顶部，核对主题、玻璃和双层开关后运行以下命令。本轮对照包使用 `inventory-final`，调整字号和玻璃底图后的候选包使用 `inventory-tuned`。冷启动单独采集。若采样时宿主机负载变化或有效帧过少，在验收记录中附上样本数。

```powershell
python scripts/store_frames.py startup inventory-tuned
python scripts/store_frames.py capture inventory-tuned --route hangar --scheduler --swipe 610 1740 610 1120 --renderer "Flutter AOT / dark / double glass"
python scripts/store_frames.py analyze inventory-tuned
python scripts/store_frames.py compare inventory-final inventory-tuned
```

- APK：`app/build/outputs/apk/{debug,deviceTest,review,release}/`；JUnit/lint：`app/build/reports/`。
- 当前设备证据：`qa/current/`。逐张检查四主页面深浅色、详情 1+3+1、设置玻璃开关、面板、导航按压/拖动/释放与升级流程。
- 测试输出的 skipped/assumption failure 单独统计。live 测试需要有效 RSI 会话；fixture 不能替代。
- 修改代码后旧报告失效，重跑受影响测试以及交付硬门槛。正式签名包必须检查包名、版本号、证书、哈希；review 包不是正式 Release。
- 当前状态唯一入口：`docs/CURRENT_AUDIT.md`。历史 QA 文档不能用作本轮通过证据。

## 本机苹方字库

自用安装包可用 `python scripts/build-personal-apk.py "<苹方 TTF 所在目录>"` 构建。脚本在忽略的构建目录生成字体，显式启用 personal 变体，验签后输出 `app/build/outputs/apk/personal/app-personal.apk`。首次启动即加载随包字重，简体使用 400、500、600、700，繁体使用 400、500、600。APK 仅供字体持有人本地使用，GitHub 工作流始终构建 release 变体。

自用变体沿用 review 的签名规则。本机配置自有正式签名时优先使用，否则由已有的 Android 调试证书签名。原地升级需与已安装包的签名匹配。公开版用户也可保留已安装的正式包，通过下面的 ADB 字体脚本写入私人字库。

设备上已装的应用私有苹方字体会随覆盖更新保留。未安装该字体时，Android 使用系统回退；普通设备持有人可通过下面的本地安装脚本写入自己的字体。Android 系统选择器与官网结算网页仍使用宿主字体。

安装应用后运行 `python scripts/install-local-typefaces.py "<简体、繁体 TTF 所在的目录>"`。脚本用 Python fontTools 校正本地工作副本的字重，使用 ADB 写入应用私有目录。应用逐个校验 SHA-256 后原子切换字体包。应用下次启动生效。覆盖安装 APK 保留字体；清除应用数据或卸载后需重新安装。物理设备可传入 `--serial <设备序列号>`。字体文件由设备持有人提供；仓库和公开 APK 仅包含加载逻辑。未安装字体时使用系统回退字体。

## 舰船资源与体积控制

公开包与个人包使用相同的 3D 资源规则。`app/src/main/assets/ships` 只允许 162、163、164 三份 RUV1 几何、共用的三张 WebP 和 underside 目录。其他优化网格放在 APK 源集之外的 `model_data`，经 `python scripts/verify_ship_assets.py --index` 生成下载索引。当前内容的不可变远端路径固定在已上传的提交 45435c1。变更远端几何时需先发布资源并同步修改 HoloMesh.ASSET_BASE 和目录结构。不能使用过期的旧前缀。缺少增强网格或校验失败时会回退到对应的 RSI CTM。

普通构建不需要原始 FBX、GLB、CTM 或字体。若更新机腹颜色，先用本机 StarBreaker 将舰船导出为 materials colors、LOD 1、no-interior、no-lights 的 GLB，按小写 class_name 命名。使用 `python scripts/bake_underbody.py <GLB目录> <编号到类名的JSON>` 生成底视投影。按编号检查朝向、底色与边缘。脚本跳过已有图，需要重烘时先指定空的 `--out` 目录验收。全量预计算网格可用 `scripts/pack_local_fleet.py` 更新。通过 `scripts/review_ship_models.py --fleet` 检查压缩网格和着色器。构建后运行 `python scripts/verify_ship_assets.py <APK>` 逐项比较内置文件和索引，并限制意外体积增长。

## 大力神和透明玻璃

重新烘焙时可在打包通用舰队前执行 `python scripts/bake_hercules.py "<FBX 及贴图目录>" "<A2 含座舱的 GLB>"`。使用独立的 Python 进程，需要 bpy、NumPy、Pillow、SciPy。输入为 hercules.fbx、hercules_BaseColor.png、hercules_Normal.png、hercules_MaskMap.png。同一份 FBX 仅作为大力神三型的共同外壳。A2 的源场景可由 StarBreaker 的 `entity export CRUS_Starlifter_A2 herculesCab.glb --no-lights --materials colors --lod 1` 生成，保留驾驶舱。RUV1 按 28 字节存储顶点，包含位置、法线、底色、UV 与含方向符号的切线。风挡索引排在最后，在实体物件后单独绘制。贴图复用同一份资源。

旧版烘焙模型可重跑 `bake_local_ship.py` 生成同编号的 .panes 表，使用该脚本保留的玻璃颜色识别透明三角形。构建后执行 `python scripts/review_ship_models.py --personal` 检查自备模型的六视角和法线。仅提交运行时网格、玻璃索引和处理后的材质。


## 5.1 舰船材质和武器数据

备用模型的顶视和侧视图与 `ship_views.json` 共用编号。用 `<编号>-top.image`、`<编号>-side.image` 和 `python scripts/bake_ship_paint.py <原图目录> app/src/main/assets/ships/paint` 生成贴图和 `crop.json`。5.6 使用下文的分层模型，300 系列首次查看时按型号获取详情。

用 StarBreaker 的 dcb query 导出 AmmoParams 为 ammo.log，EntityClassDefinition 分别以 *_rifle_*、*_pistol_*、*_smg_*、*_lmg_*、*_shotgun_*、*_hmg_*、*_sniper_*、*_special_*、*_crossbow_*、*_medgun_* 和 *_glauncher_* 过滤成 dcb-类型.txt。工作目录和原始游戏文件不提交。用 export_armory.py 建立渲染目录 arms，补充导出 asad_rifle_energy_01、ksar_lmg_energy_01 和 ksar_pistol_energy_01 到 arms/fixed。将各物品的库存预览按小写 class_name 保存为 WebP，使用 [Loot Verse](https://loot-verse.com/) 的同款预览图。运行 `python scripts/build_fps.py <工作目录> <武器 JSON> <arms> <库存图目录>` 生成资料及 enhanced.json，再运行 render_armory.py 及 bake_armory.py，后者使用 enhanced.json。渲染输出和 arms 应放在同一父目录。核验新索引和关联图片后替换生成文件。

光束只计持续直接伤害，不合并眩晕和畸变。射击参数优先取同一 DataCore 构建中的武器、弹匣、弹药和发射器记录。以 [Star Citizen Wiki](https://starcitizen.tools/Parallax_Energy_Assault_Rifle) 核对装备和配件，以 [StoppingPower](https://stoppingpower.io/w/parallax-energy-assault-rifle/) 核对视差的热量切换。游戏版本变更后重新核对这些记录和构建号。

## 5.6 交易、采矿和制造资料

普通构建使用已提交的 `app/src/main/assets/data`。重新导入时，先核对 Wiki、Erkul LIVE、SCM 与 SCMDB 的游戏版本。在 `qa/current/field` 准备同一版本的 `missions.json`、`language.json` 和 `blueprints.json`。如果蓝图目录与版本不变，第一条可以加 `--missions-only` 复用现有蓝图。使用 Python 3 和 requests 执行以下命令。

```powershell
python scripts/project_references.py qa/current/field
python scripts/project_wiki.py qa/current/field/wiki --fetch --dest qa/current/field/preview-wiki.json
python scripts/project_wiki.py qa/current/field/wiki
python scripts/project_field_guide.py qa/current/field --fetch --dest qa/current/field/preview
python scripts/project_field_guide.py qa/current/field
python scripts/project_loot.py qa/current/field --fetch --dest qa/current/field/loot-preview.json
python scripts/project_loot.py qa/current/field
python scripts/refresh_armory.py qa/current/field/wiki qa/current/field --fetch
python scripts/refresh_armory.py qa/current/field/wiki qa/current/field --write
.\gradlew.bat :app:projectReferenceIndex
.\gradlew.bat :app:testDeviceTestUnitTest
```

带 `--fetch` 的命令只将响应与预览写到本地。核对页数、版本、标识和行数后，再从同一批原始数据生成正式文件。Wiki 分类各占一个 JSON 行，保留脚本的 UTF-8 和 LF。任务投影会把相同声望、前置任务和地点表合并，重复的英文说明按原文键读取，生成时核对每条还原结果。

武器导入脚本对照 Wiki 的实体编号、游戏内类名、配件尺寸和各射击模式中的最高 DPS，保留 StarBreaker 渲染的挂点坐标。新增外观要先检查弹药、各射击模式、厂商、尺寸和挂点完全相同，再复用标准版的结构示意图。每种颜色仍使用自身的库存图片。刷新武器前须准备同版本的射击模式数据。外观的图鉴来自 Loot Verse 的公开缩略图，导入脚本会核对游戏编号，拒绝重复图片。

最后两条命令从公开资源创建并复核 `reference_search.tsv`。生成器与应用使用相同 Kotlin 代码，不读取设备、凭据、玩家资料或在线缓存。需要更新的输入包括名称、图片目录、挂点分类、任务、蓝图、商品、矿物、Erkul 或 Wiki 投影。校验会逐一比较中英文结果、目标页面和常用关键词的顺序。构建后用 `python scripts/verify_ship_assets.py app/build/outputs/apk/review/app-review.apk` 核对实际打包内容。原始响应、日志和第三方数据目录保留在忽略提交的工作区。

## 5.6 舰船模型与光照

1. 使用 Python 3、NumPy、SciPy、ModernGL、PyOpenGL、Pillow、meshoptimizer 0.2.30a0 与 StarBreaker CLI 0.4.0。原始资料与候选包留在忽略提交的 `qa/` 或 `build/` 目录。按 `scripts/flight_sources.json` 的游戏类名导出同构建 GLB。使用 `--materials all --mip 3 --no-interior --no-lights` 并保留附件。通常使用 `--lod 0`，大型舰船按三角面预算保留完整外形。将可动部件所用的 CAF 和 DBA 按 `Data/Animations/Spaceships/Ships` 下的原目录展开到工作区。
2. 运行 `python scripts/bake_studio_light.py` 生成压缩环境贴图和 BRDF 查找表。桌面预检与安卓使用同一个 `ShipSurface.kt` 材质和 `lighting/studio.bin`。调整时要比较五视图、机腹、侧面近景和反光边缘。保留独立参考图。
3. L-21 和 L-22 的 GLB 分别命名为 `krig_l21_wolf.glb`、`krig_l22_alphawolf.glb`。用 `python scripts/bake_wolves.py <机炮预检目录> --glbs <GLB目录> --clips <解包目录>/Data/Animations/Spaceships/Ships/krig --full-detail`。脚本检查关节、展开炮口数量、朝向、左右间距和前伸量。逐项检查 `views` 里的炮尾护罩、滑轨和盖板。两款的高清模型按步骤 6 发布。
4. 运行 `python scripts/bake_flight_materials.py <本地预检目录> --glbs <GLB目录> --detail-limit 275000` 核对银河和流星，将两套核对过的 `flight` 文件放进 `app/src/main/assets/ships/flight/`。记录控制台输出的两组 `extent`，以型号编号为键写入比例 JSON。保留 `flutter_chrome/assets/flight_views/` 的参考视图。
5. 其余型号按 `python scripts/review_flight_sources.py <GLB目录> --ids <编号列表>` 比对轮廓，再运行 `python scripts/project_flight_scenes.py <GLB目录> --out <预检目录> --flight-clips <解包目录> --detail-limit 315000 --review --ids <编号列表>`。原始模型未带齐枪管时，将脚本点名的同型号独立武器导出至 `<GLB目录>/modules/`。检查总览、顶部、侧面、正面、后面与机腹，核对机翼和炮管的展开姿态、引擎数量、颜色和舱门位置。
6. 对审核通过的编号运行 `python scripts/select_flight_scenes.py --stage <预检目录> --ids <编号列表>`。提交并推送 `model_data/flight` 后执行 `python scripts/select_flight_scenes.py --pin <完整提交号>` 和 `python scripts/select_flight_scenes.py --verify`。逐个读回公开文件并核对长度及摘要。以 `python scripts/ship_frames.py --sources <预检目录> <机炮预检目录> --scale-file <比例JSON>` 构建取景和尺寸索引。重建备用型号时，`--ctm` 指向按下载地址摘要存储的本地原件目录。
7. 使用 Node.js 和 `meshoptimizer@1.3.0`。运行 `python scripts/generate_ship_preview.py --optimizer <模块目录>/index.js --out <首屏预检目录> --faces 48000 --review --ids <编号列表>`，通过后将新摘要对应的 `.hull` 放入 `app/src/main/assets/flight_previews/`。逐个确认新文件后清理同型号的旧摘要。执行 `python scripts/verify_ship_assets.py <APK路径>` 逐一比对包内数据、顶点、贴图和重复资源。最后在共享设备上核对首次下载、缓存、断网和全屏切换。
