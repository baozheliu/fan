# FanControl

非官方的 WITRN（维简）智能风扇 iOS 客户端。使用 SwiftUI 与 CoreBluetooth，支持扫描连接、档位与无级调速、自然风曲线、电池与电机状态查看，以及离线模拟设备调试。

本项目与 WITRN / 维简官方无隶属、赞助或背书关系。风扇型号、商标与固件权利归原权利人所有。

## 功能

- 按主服务 `FFF0` 扫描并连接 W96D / W96P / W66D 等设备
- 开关、档位、无级风速、Turbo、自然风与定时关机
- 自然风 128 点曲线编辑、保存与恢复默认
- 电池、端口、电机电流与固件信息展示
- 内置虚拟风扇，便于在模拟器中调试界面与协议流程

## 环境要求

- macOS，Xcode 16 或更新版本
- iOS 17.0 及以上
- 真机调试需要可用的 Apple 开发者签名

## 打开与运行

1. 用 Xcode 打开 `FanApp.xcodeproj`
2. 在 FanApp target 的 Signing & Capabilities 中选择你自己的 Team
3. 选择模拟器可直接运行虚拟设备；连接真机风扇时请使用 iPhone / iPad 真机
4. 不要在系统设置里手动配对风扇，应在 App 内扫描连接

也可以单独测试 Swift Package：

```bash
cd Packages/FanKit
swift test
```

协议说明见 [docs/WITRN_BLE_PROTOCOL.md](docs/WITRN_BLE_PROTOCOL.md)。

## 致谢

感谢以下公开项目与资料为本仓库的协议理解、控制流程和兼容性判断提供了参考：

- [gggxbbb/w96p-control](https://github.com/gggxbbb/w96p-control)：维简 W96P / W66D 第三方 Web Bluetooth 控制面板、SDK 与 BLE 协议文档（MIT）
- [Halcao/witrn-fan-control](https://github.com/Halcao/witrn-fan-control)：面向 WITRN W96D NEW 的 CLI/TUI 控制器，以及模式互斥、重试与回读实践
- [WITRN 官网](https://www.witrn.com)：产品说明书、公开控制页说明、固件与 OTA 指南

更完整的第三方说明见 [NOTICE](NOTICE)。

## 许可证

本项目基于 [MIT License](LICENSE) 开源。
