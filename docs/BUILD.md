# 构建 HG999

构建使用 [RootHide Theos](https://github.com/roothide/theos)、iPhoneOS 16.5 SDK、Clang 和 `dpkg-deb`。CI 使用 macOS Intel 运行器和 Xcode 16.4。三个构建方案均以 iOS 15.0 为最低部署目标，包含 arm64 和 arm64e。

```sh
export THEOS=/path/to/theos
sh build.sh rootful
sh build.sh rootless
sh build.sh roothide
```

也可以执行 `sh build.sh all`。每个方案独立清理并构建，产物位于 `packages/`。GitHub Actions 在同一提交上分别打包，版本为 `5.2.0-<工作流运行编号>`。用于单独分发的 `HG999.dylib` 从同版 Rootful DEB 原样提取。

## 源码结构

- `Hooks/` 存放播放、布局、广告过滤、显示判定和设置接入。
- `Sources/` 存放配置、设置与弹窗等实现。
- `Headers/HG999NativeInterfaces.h` 集中声明红果私有接口。参考资料见 [头文件说明](../Research/Headers/README.md)。
- `Tests/` 包含主机回归和生产 C 策略用例。

```sh
for test in Tests/check_*.py; do python3 -B "$test" || exit 1; done
```

包标识为 `com.ygxmm.hg999`，过滤器仅匹配 `com.phoenix.video`。包内的 `Conflicts` 和 `Replaces` 指向旧包，避免重复注入。偏好设置保存在红果容器内的 `Library/Application Support/HG999/preferences.plist`。
