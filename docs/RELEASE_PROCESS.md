# 发布流程

1. 以当前开发版 `version.properties` 为基线。功能版本递增第二位并将第三位清零，修复版递增第三位。每个新版本的 versionCode 加一。同一未发布功能候选继续修订时沿用其号码。每次完成功能或修复都按此流程推送源码和正式 Release，沿用用户的长期授权。签名发布前再次核验上一个线上版本和标签。
2. 一起更新 README 的中英文版本说明、`CHANGELOG.md` 和 `CHANGELOG.en.md`。准备发布的代码先执行 `./scripts/android.ps1 -Action Verify`、`git diff --check`，完成 Flutter widget 测试、真实设备交互、同手势 AOT 性能对照并检查当次截图，在 CURRENT_AUDIT.md 中逐项登记结果。外部服务不可用时，记录受影响的功能、测试结果和可用替代入口，并随版本发布。
3. 检查待发布文件，确保不包含个人账号资料、会话令牌、私钥、本机路径或运行时缓存。
4. 将源码、测试、工作流和项目文档提交到 `main`，推送至 `https://github.com/Raveniume/Refuge-Pro`。
5. 配置 GitHub Actions secrets：`KEYSTORE_BASE64`、`KEY_STORE_PASSWORD`、`KEY_PASSWORD` 和 `KEY_ALIAS`。Release workflow 会拒绝在缺少任一 secret 时构建或上传未签名 APK。
6. 为本次交付版本创建 `v<versionName>` 标签并推送。Release 工作流检查标签和两份日志、运行 Flutter 测试、Android 单测与 lint，构建含对应 ABI 引擎和 AOT 内容的签名 APK，再把同一版本的中英文更新说明和 APK 发布到 GitHub Release。
7. 安装前核验 APK 包名、versionCode 和证书。设备与正式包证书一致时，使用 `adb install -r` 覆盖安装进行最终检查。共享模拟器若仍是旧 debug 证书，禁止卸载或清数据来伪造覆盖通过；安装同签名 review 验证保留会话，并分别核对前后正式 Release 的证书和递增版本号。在验收文档和交付中注明未在该设备执行正式签名覆盖，不将签名核验等同于实机覆盖测试。
