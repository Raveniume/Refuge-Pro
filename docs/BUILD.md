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

## 个人版离线几何

先用 ModelReviewTest 生成当前公开目录对应的解码网格，放在 `qa/current/meshcheck/`。有本地材质烘焙的船优先使用 `scripts/bake_local_ship.py` 的产物。运行 `python scripts/pack_local_fleet.py` 可将剩下的网格按来源去重，烘焙遮蔽并写入忽略提交的 `app/build/generated/personalAssets/ships/fleet/`。该步骤需要 NumPy、ModernGL 和可用的本机 OpenGL 上下文。运行 `python scripts/review_ship_models.py --fleet` 检查压缩数据和六个视角，然后按上节构建个人版。构建脚本会在离线目录存在时校验每个舰船编号的来源与文件。清理 Gradle 产物后需要重新生成。

公开版保留按需下载，不打包上述模型或个人字体。个人版仅几何可离线，附加视图纹理仍取自缓存或网络。材质缺少底面来源时，使用侧面、原始法线与遮蔽信息着色。

## 大力神和透明玻璃

个人构建可在打包通用舰队前执行 `python scripts/bake_hercules.py "<FBX 及贴图目录>" "<A2 含座舱的 GLB>"`。使用独立的 Python 进程，需要 bpy、NumPy、Pillow、SciPy。输入为 hercules.fbx、hercules_BaseColor.png、hercules_Normal.png、hercules_MaskMap.png。同一份 FBX 仅作为大力神三型的共同外壳。A2 的源场景可由 StarBreaker 的 `entity export CRUS_Starlifter_A2 herculesCab.glb --no-lights --materials colors --lod 1` 生成，保留驾驶舱。RUV1 按 28 字节存储顶点，包含位置、法线、底色、UV 与含方向符号的切线。风挡索引排在最后，在实体物件后单独绘制。贴图复用同一份资源。

旧版烘焙模型可重跑 `bake_local_ship.py` 生成同编号的 .panes 表，使用该脚本保留的玻璃颜色识别透明三角形。构建后执行 `python scripts/review_ship_models.py --personal` 检查自备模型的六视角和法线。所有输入、贴图和生成物仅供本机使用。

## 离线模型包

生成私人版大力神三型后，执行 `python scripts/package_hercules.py`，在忽略提交的 `app/build/outputs/models/` 中得到 `Hercules-HD.zip`。源码仅保留六个解压后文件的 SHA-256 清单。更新源文件后须重新生成清单并测试相应构建。不要将压缩包、原始模型、贴图或游戏文件加入公开仓库或 Release。

公开签名版在设置中通过系统文档选择器打开自备包，不需要存储权限。只解出清单内名称，限制归档与各文件体积，六项都通过校验后再发布到应用私有目录。导入失败保留原数据。自用版已包含文件时显示已安装。
