# WrapPin 1.0.30（Build 123）

[English](Release-1.0.30.md)

- 修复 [#79](https://github.com/suversal/WrapPin/issues/79) 中配对握手提前断开时误报「iPhone 拒绝了已保存的配对会话」的问题。首次握手意外断开时，WrapPin 会新建连接重试一次。
- 连接检测收到有效的配对握手响应后才显示可达。开始定位时，iPhone 仍会验证已保存的配对。
- 选择 Shadowrocket 时，WrapPin 固定通过 `10.7.0.1` 连接本机，避免误连同网段的其他地址。

如果仍遇到 `UnexpectedEof`，请保留配对文件，确认 Shadowrocket「设置 → 其它」中的「包含路由 10.7.0.1/32」已开启，在 Wi-Fi 下重连 VPN 后重试。也可以用同一份配对文件切换到 LocalDevVPN 对比。[排查步骤](ShadowrocketIntegration.zh-CN.md)

两版均为 iOS/iPadOS 18.0+ 未签名 IPA。使用 SideStore 请选择 Standard。Tunnel 的主 App 和内置扩展都需要匹配的 Packet Tunnel 签名配置。覆盖升级时沿用原版本类型和签名身份。[安装说明](Installation.zh-CN.md)
