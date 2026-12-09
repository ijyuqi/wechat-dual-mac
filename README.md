# 微信双开助手（macOS）

一个双击即用的 macOS 微信双开工具：保留官方微信，另外生成一个**完全独立**的副本，用不同微信号同时登录。

![微信双开图标](docs/icon.png)

- 原微信：`/Applications/WeChat.app`，**只读，不修改、不退出**。
- 双开副本：`~/Applications/微信双开.app`，Bundle ID 为 `com.tencent.xinWeChat.dual`。
- 副本数据：`~/Library/Containers/com.tencent.xinWeChat.dual/`，与原来微信的容器完全分开。
- 控制器：`~/Applications/微信双开助手.app`，双击打开。

> 本项目与腾讯无关，仅用于个人正常使用。多开是否触发微信风控不在工具控制范围内，请自行评估。

## 功能

- 首次点击“创建并启动”：从官方微信复制一份副本，改独立 Bundle ID、显示名和图标，保留相机/麦克风/网络等普通权限，去掉沙盒与腾讯 App Group 身份，重新签名后启动。
- 副本有自己的扫码登录、聊天记录、通知和 Dock 图标。
- 原微信和副本可同时运行；构建/重建/卸载都不会动原微信。
- 微信在 App Store 更新后，控制器会提示“建议重建副本”；重建会保留副本的聊天数据，但可能需要重新扫码，屏幕录制/麦克风/相机也可能需要重新允许。
- 副本图标为本项目自绘的双窗口 + 对话气泡，不依赖微信原图；Dock 名称显示“微信双开”。

## 系统要求

- macOS 13+（开发验证环境：macOS 14.8.7，Apple Silicon）。
- 微信必须是 **App Store 版**（本工具 v1 不支持官网版：官网版自带更新器，副本可能被自动更新覆盖）。
- 本地构建需要 Xcode Command Line Tools（`xcode-select --install`），Swift 6 可用。
- 不需要 Apple Developer 账号，不需要 `sudo`。

## 安装 / 使用

### 从源码构建（推荐）

```bash
git clone <你的仓库地址> wechat-dual-mac
cd wechat-dual-mac

make build          # 编译 CLI + 控制器，生成 dist/微信双开助手.app
make install        # 复制控制器到 ~/Applications（不需要 sudo）
make test           # 快速检查（不构建 1GB 副本）
make test-full      # 完整构建并校验一份测试副本（1～2 分钟）
```

首次运行后，控制器会从 `/Applications/WeChat.app` 生成双开副本。用**第二个微信号**扫码登录副本；原微信保持登录即可，两个账号可同时收发消息。

### 直接使用（如果你已经安装）

1. 确认 `~/Applications/微信双开助手.app` 存在。
2. 双击打开控制器。
3. 如果显示“副本已就绪”，点“启动双开微信”。
4. 用第二个微信号扫码登录副本。

命令行工具：

```bash
./build/wechat-dual status
./build/wechat-dual doctor
./build/wechat-dual build --launch
./build/wechat-dual rebuild
./build/wechat-dual quit
./build/wechat-dual uninstall            # 保留聊天记录
./build/wechat-dual uninstall --purge-data --yes
```

### 重新生成图标

微信自带 `Assets.car` 并在 Info.plist 中声明了 `CFBundleIconName=AppIcon`，macOS 会优先使用资产目录里的旧图标。构建副本时会移除副本的 `CFBundleIconName`（保留 `Assets.car` 供微信 UI 使用），让系统回退到我们替换的 `AppIcon.icns`。

图标由 `Resources/CloneIcon.icns` 提供，完全由 `tools/make_clone_icon.swift` 用形状、颜色和文字绘制，**不读取、不合成微信原图**。需要重新生成时：

```bash
make icon
```

生成结果会写到 `Resources/CloneIcon.icns`，同时更新预览 `docs/icon.png`。不想改图标时，构建副本时设置 `WECHAT_DUAL_ICON=none`。

### 换成自己的图片

准备一张 **1024×1024 的正方形 PNG**（建议透明背景），然后：

```bash
make icon-from-png PNG=/path/to/your-icon.png
make install
```

这会：

1. 生成 `Resources/CloneIcon.icns`；
2. 更新预览 `docs/icon.png`；
3. 把控制器重新安装到 `~/Applications/微信双开助手.app`。

最后退出“微信双开”，在控制器里点“重建副本”；或直接：

```bash
./build/wechat-dual quit
./build/wechat-dual build --launch
```

几点注意：

- `Resources/CloneIcon.icns` 是**控制器和副本共用的图标源**。只替换文件但不执行 `make install`，已安装的控制器重建副本时仍会用它自己 Bundle 里的旧图标。
- `docs/icon.png` 只是预览，不参与 App 打包。
- 不要直接修改已安装 App 里的 `AppIcon.icns`：那会破坏代码签名，必须重新构建/重签。
- 换图标后重建副本会保留聊天数据，但可能需要重新扫码；Dock 缓存旧图标时退出副本重开，或执行 `killall Dock`。
- 仓库自带的 `make icon` 会**覆盖** `Resources/CloneIcon.icns`；如果你要保留自己的图片，不要在后面跑 `make icon`。

## 路径与数据

| 内容 | 路径 |
|---|---|
| 原微信（只读） | `/Applications/WeChat.app` |
| 双开副本 | `~/Applications/微信双开.app` |
| 副本数据（登录/聊天） | `~/Library/Containers/com.tencent.xinWeChat.dual/` |
| 控制器 | `~/Applications/微信双开助手.app` |
| 状态文件 | `~/Library/Application Support/微信双开助手/state.json` |
| 日志 | `~/Library/Logs/微信双开助手/wechat-dual.log` |
| 原微信数据（不动） | `~/Library/Containers/com.tencent.xinWeChat/` |

重建副本时只替换 `~/Applications/微信双开.app`，不会删除上面的副本数据目录。卸载时默认也保留数据；只有显式选择“删除应用和聊天记录”才会删除。

## 微信更新后

- App Store 只会更新 `/Applications/WeChat.app`，不会更新副本（副本是自己的 Bundle ID）。
- 副本不会被微信内置更新器改回官方包（该 App Store 构建没有内置更新器）。
- 打开控制器时如果检测到源版本变化，会提示“建议重建副本”。
- 重建前需要退出副本；原微信可以继续开着。重建后：
  - 聊天记录保留；
  - 可能要求重新扫码；
  - 屏幕录制/麦克风/相机可能需要重新允许（副本使用本机 ad-hoc 签名，重建后签名身份会变化）。
- 如果一直不重建，副本仍可继续用旧版本，但版本差太多后微信可能提示版本过低。

## 卸载

控制器里点“卸载副本”，或：

```bash
./build/wechat-dual quit
./build/wechat-dual uninstall
# 需要连聊天记录一起删除时：
./build/wechat-dual uninstall --purge-data --yes
```

只会删除副本和副本数据，原微信及其数据不会被删除。

## 常见问题

**双击副本提示“无法打开”或“已损坏”？**

这是本地 ad-hoc 签名被 Gatekeeper 拦截的典型提示，不是文件真的损坏。副本是在本机生成的，通常没有 quarantine；如果出现，可执行：

```bash
xattr -dr com.apple.quarantine "$HOME/Applications/微信双开.app"
```

然后右键副本 →“打开”。`spctl --assess` 对本地 ad-hoc 副本显示 rejected 是正常的，不影响启动；以 `codesign --verify --deep --strict` 通过和实际能启动为准。

**Dock 还显示旧图标？**

副本图标文件已经替换、`CFBundleIconName` 已移除并通过签名校验。macOS 的 LaunchServices/Dock 可能缓存旧图标，退出副本再打开，或在 Finder 中确认新图标；必要时执行 `killall Dock` 让 Dock 重新加载，或把 Dock 里的旧图标移除后重新拖入。

**提示“另一个实例正在运行”？**

先退出副本（控制器“退出双开微信”或 `wechat-dual quit`），等待约 10 秒，再启动/重建。不要退出原微信。

**首次启动没有数据目录？**

扫码登录后微信才会在 `~/Library/Containers/com.tencent.xinWeChat.dual/` 下创建数据。

**重建后录屏/麦克风/相机失效？**

到“系统设置 → 隐私与安全性”里重新允许“微信双开”。这是 ad-hoc 签名变化导致的，聊天数据不受影响。

**如何查看原因？**

```bash
open "$HOME/Library/Logs/微信双开助手/wechat-dual.log"
./build/wechat-dual doctor
```

## 隐私

- 工具本身不联网、不上传数据、不收集账号信息；所有操作都在本机完成。
- 本仓库**不包含**任何微信账号、wxid、手机号、聊天记录、登录凭证、`state.json` 或运行日志。
- 登录态和聊天记录只写入你本机的 `~/Library/Containers/com.tencent.xinWeChat.dual/`，不会进入仓库。
- 控制器 Bundle ID 使用通用的 `com.wechatdual.helper`；代码和文档中不包含个人用户名或本机绝对路径。
- 如果你要提交 issue，请先删掉日志/截图里的账号、手机号、二维码和文件路径等个人信息。

## 原理与安全边界

副本是官方微信的完整克隆：

1. APFS 克隆复制（不修改源 App）；
2. 修改副本 Info.plist / 本地化显示名，Bundle ID 使用 `com.tencent.xinWeChat.dual`；
3. 去掉副本的沙盒、App Group、Keychain Group、`com.apple.developer.*` 等绑定腾讯身份的权限；保留相机、麦克风、网络、文件等普通权限；注入 Hardened Runtime 需要的库校验/JIT 权限；
4. 对 43 个嵌套 bundle 由深到浅重签名，最后用新 Bundle ID 签根 App；
5. 校验签名和权限后原子替换，启动副本。

副本为了突破“同一 Bundle ID 只能一个实例”和共享容器，**去掉了沙盒**。因此副本拥有普通用户权限，不是安全隔离边界；但工具不会主动读写原微信数据，实际运行时会检查副本只使用自己的容器。

副本没有修改微信的聊天逻辑，不注入 dylib，不做防撤回/抢红包等改动，也不联网上报任何数据。

## 已知限制

- 仅支持 App Store 版微信；官网版会被拒绝。
- 只创建一个双开副本；更多副本需要后续扩展。
- 副本使用 ad-hoc 本地签名，不做 Apple 公证；重建后系统隐私授权可能需要重新允许。
- 微信未来大版本若改变内部结构/权限，重建可能失败；工具会报错并保留旧副本，不会静默产出坏包。
- 多开是否触发微信账号风控，工具无法保证。

## 目录

```
wechat-dual-mac/
├── Sources/Core/          # 源检测、权限、重签名、状态、启动
├── Sources/CLI/           # wechat-dual 命令行
├── Sources/App/           # AppKit 控制器
├── Resources/             # 控制器 Info.plist、自绘 CloneIcon.icns
├── docs/                  # 图标预览
├── tools/                 # 图标生成脚本
├── Tests/smoke.sh         # 冒烟测试
├── Makefile
├── LICENSE
└── README.md
```

## 许可

- 本项目代码和自绘图标使用 MIT License，见 [LICENSE](LICENSE)。
- `Resources/CloneIcon.icns` / `docs/icon.png` 是本项目原创图标，不包含微信原图素材。
- “微信 / WeChat”名称及相关商标归腾讯所有；本项目与腾讯无关联。

## 致谢

权限处理与“副本 + 独立 Bundle ID + 重签名”的思路参考了开源项目 [WeChatTweak](https://github.com/zengtianli/WeChatTweak) 的公开实现；本项目代码为独立实现。
