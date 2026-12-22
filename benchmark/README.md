# Android 阅读性能测试

使用解锁的 arm64 真机，先登录测试账号，使用中文或英文界面。测试会控制屏幕、重启应用进程，避免同时操作手机。目标 APK **与本地 Debug 共用包名和签名配置**，会替换当前安装的应用。签名不匹配时应换测试设备，不要为跑分卸载主应用或清数据。

## 测量

在仓库根目录执行，连接多个设备时先设好 `ANDROID_SERIAL`：

```bash
bash ./gradlew -PperformanceTests :app:assembleBenchmark :benchmark:assembleBenchmark
adb install -r -t app/build/outputs/apk/benchmark/app-benchmark.apk
adb install -r -t benchmark/build/outputs/apk/benchmark/benchmark-benchmark.apk
pkg=moe.yumeyuka.yumehub.benchmark
adb shell am instrument -w -e class "$pkg.ReadingBenchmark" "$pkg/androidx.test.runner.AndroidJUnitRunner"
```

- **ReadingBenchmark**：每项运行三轮。冷启动记录首次显示时间，不代表在线数据就绪；探索页滚动四次，内容会受账号、缓存和网络影响；本地长文档滚动八次，固定 80 节标题、段落、动画 SVG、代码、列表和表格。测试页走应用的原生 Markdown 预览，不依赖远程图片，仅测试构建包含此 Activity。
- **LiveProfileBenchmark**：把命令中的类名换成该类，单独测 FengYing1314 个人页。需要可访问 GitHub 的网络。若主页加载失败，不应使用本地长文档指标代替。
- 比较同一设备、刷新率、温度、编译状态和构建方式的结果。查看输出的 `frameDurationCpuMs` 和 `frameOverrunMs` 分位数，后者为正表示超出帧预算。按日志中的路径用 `adb pull` 导出 Perfetto 轨迹，仅在本地分析。主套件用 `CompilationMode.Ignore()` 保留已有编译状态，不是 Baseline Profile 的开关对照实验。

## 采集 Baseline Profile

采集需要原始符号。重新构建并安装两包，然后运行独立采集类：

```bash
bash ./gradlew -PperformanceTests -PcollectProfile :app:assembleBenchmark :benchmark:assembleBenchmark
adb install -r -t app/build/outputs/apk/benchmark/app-benchmark.apk
adb install -r -t benchmark/build/outputs/apk/benchmark/benchmark-benchmark.apk
pkg=moe.yumeyuka.yumehub.benchmark
adb shell am instrument -w -e class "$pkg.ReadingProfile" "$pkg/androidx.test.runner.AndroidJUnitRunner"
mkdir -p build/benchmark
adb pull "/sdcard/Android/media/$pkg/ReadingProfile_collectReading-baseline-prof.txt" build/benchmark/
```

采集探索页和本地阅读路径，最多五轮。检查是否收敛，人工筛选实际应用入口、热点及稳定符号，排除测试 Activity 和临时生成类，不要用原始结果直接覆盖 `app/src/main/baselineProfiles/baseline-prof.txt`。执行 `bash ./gradlew :app:mergeReleaseArtProfile` 检查合并结果。采集包不做 R8 优化；测量包默认开启 R8，但不等于最终加壳 Release。合并通过不代表最终安装时已启用预编译或已获得性能提升。

## 恢复 Debug

先导出需要保留的测试报告，再恢复应用并仅卸载测试驱动：

```bash
bash ./gradlew :app:assembleDebug
adb install -r -t app/build/outputs/apk/debug/app-debug.apk
adb uninstall moe.yumeyuka.yumehub.benchmark
```
