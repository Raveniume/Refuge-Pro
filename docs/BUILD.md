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

使用与 ship_views.json 中编号一致的顶视和侧视原图，以 <编号>-top.image 和 <编号>-side.image 放在构建临时目录。运行 `python scripts/bake_ship_paint.py <原图目录> app/src/main/assets/ships/paint` 生成按飞行网格轮廓校正的贴图和 crop.json。327 无对应视图，使用 StarBreaker 导出的 argo_atls_ikti.glb 运行 bake_underbody.py 的 --angle top 和 --angle side，目标表的键分别为 327-top 和 327-side。300 系列直接引用 model_data 中已提交的网格，Gradle 通过 stageCabinAssets 打包。运行 review_ship_models.py --personal 或 --fleet 检查桌面渲染，--ids 可指定少量编号。

用 StarBreaker 的 dcb query 导出 AmmoParams 为 ammo.log，EntityClassDefinition 分别以 *_rifle_*、*_pistol_*、*_smg_*、*_lmg_*、*_shotgun_*、*_hmg_*、*_sniper_*、*_special_*、*_crossbow_*、*_medgun_* 和 *_glauncher_* 过滤成 dcb-类型.txt。工作目录和原始游戏文件不提交。用 export_armory.py 建立渲染目录 arms，补充导出 asad_rifle_energy_01、ksar_lmg_energy_01 和 ksar_pistol_energy_01 到 arms/fixed。将各物品的库存预览按小写 class_name 保存为 WebP，使用 [Loot Verse](https://loot-verse.com/) 的同款预览图。运行 `python scripts/build_fps.py <工作目录> <武器 JSON> <arms> <库存图目录>` 生成资料及 enhanced.json，再运行 render_armory.py 及 bake_armory.py，后者使用 enhanced.json。渲染输出和 arms 应放在同一父目录。核验新索引和关联图片后替换生成文件。

光束只计持续直接伤害，不合并眩晕和畸变。射击参数优先取同一 DataCore 构建中的武器、弹匣、弹药和发射器记录。以 [Star Citizen Wiki](https://starcitizen.tools/Parallax_Energy_Assault_Rifle) 核对装备和配件，以 [StoppingPower](https://stoppingpower.io/w/parallax-energy-assault-rifle/) 核对视差的热量切换。游戏版本变更后重新核对这些记录和构建号。

## 5.5 离线飞行模型

1. 安装 NumPy、ModernGL、Pillow、SciPy 和 meshoptimizer 0.2.30a0。用 StarBreaker 导出 302、305 的 GLB，选项为 `--materials colors --no-interior --no-lights --lod 1`。运行 `python scripts/bake_flight_hulls.py <GLB目录> <预检目录>`。默认只构建两款 Wolf。L-21 左炮管来自同船右炮管镜像。检查机炮的开合与几何层级。更新对应的 flight 文件后，`python scripts/review_ship_models.py --views flutter_chrome/assets/flight_views` 只写入这两款的五向预览。
2. 35、174、265 用仓库中的 StarBreaker 飞行姿态。若要重新导出，先用上一步命令附加 `--ids 35 174 265` 生成几何，核对后放到 ships/flight 中作为供体。222、244、301 用 ship_models.json 指向的压缩网格。为这六款下载 ship_views.json 的 views 中 oblique、top、side、front、back 至输入目录，命名为 `<id>-<angle>.image`。流星与银河沿用安装包原有顶面和侧面。从 [Hangar Link](https://hangar.link/ships.json) 同型号默认公开版本取得 174、222、265 的 top_l 和 profile_l，在输入目录的 starjump 子目录中保存为 <id>-top.image 和 <id>-side.image。在线文件会变，先对照 RSI 标准涂装。
3. 运行 `python scripts/bake_registered_hulls.py <输入目录> <预检目录>`。检查输出的逐向轮廓交并比和贴图。检查通过后将 flight、paint 放入 app/src/main/assets/ships 对应子目录，flight_views 放入 flutter_chrome/assets/flight_views。不要用材料名配色的中间网格覆盖发布资产。
4. 用 `python scripts/review_ship_models.py --fleet --out <QA目录>` 对照渲染。另用 `--personal` 复核座舱与大力神。检查阴影、座舱下方、翼间遮挡、机腹和选中型号。包内检查还会核对实际视图字节和索引范围。
