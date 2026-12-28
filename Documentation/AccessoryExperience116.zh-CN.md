# 外设定位体验对照与验证记录

2026-12-14 · WrapPin GPS 1.0.29 Build 116 · [操作与验收清单](SimulationControls.zh-CN.md)

本次参考 [copymuse/iReloc 的 e9fbb9c 版本](https://github.com/copymuse/iReloc/tree/e9fbb9c9a69ee8edac54891245ba96edaa962bbf)。用户在上一版验证了手动重开定位服务后巴黎可生效。该结果适用于这次操作，无法确定缓存机制，也无法推断其他设备需要同样时长。

## 已接入

| 场景 | WrapPin 的处理 | 参考实现 |
|---|---|---|
| 跨城、跨国换点 | 保持原会话，12 秒内按订阅允许的频率加快发送，最快每秒 4 次。新目标重新计时和验证。上个地点、软件模拟来源、超出容差的读数均不能确认成功。 | [换点逻辑](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/Core/Swift/iRelocViewModel.swift#L1647-L1662) |
| 刷新定位服务 | 按钮启动 90 秒恢复窗口，尝试跳转，画中画按观察到的定位授权变化计时。用户需要手动操作总开关。若 App 没有收到关开回调，返回前台会重新验证。 | [设置跳转](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/Core/Swift/iRelocViewModel.swift#L3074-L3107) · [画中画](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/Core/Swift/LocationRefreshPresenter.swift) |
| 路线模式 | 区分单程、单次往返、持续折返和闭合循环。支持在编辑器反向或添加回到起点的一段。直线模式会直连，贴路模式按道路规划。 | [轨迹引擎](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/Core/Swift/TrajectoryEngine.swift#L232-L246) |
| 手绘 | 通过「绘制」与「移动地图」切换，支持分笔续画、撤销、重绘、自动闭合。避免缩放地图时误画。 | [手绘交互](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/UI/FreehandDrawingOverlay.swift) |
| 海拔 | 保留已有可选在线采样和插值，增加外设固定海拔。显示设定值或地面估计值，不能据此推断系统实测高度。 | [在线高程采样](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/Core/Swift/TrajectoryEngine.swift#L799-L829) |
| 防回弹 | 只提供可复制和分享的规则片段，仅精确匹配两个目标域名。未加入关键字、后缀或泛域名拦截。实际使用仍会影响整机其他应用。 | [代理规则生成](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/Core/Swift/CredentialStore.swift#L129-L168) |
| 定时停止 | 默认持续运行。可选 15、30、60、120 分钟，从首次确认开始，换点和重连不重置。进程被系统挂起或终止时无法保证准点执行。 | [会话设置](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/UI/ConfigurationView.swift#L135-L188) |

## 仍值得借鉴的功能

1. **收藏和路线的整库备份**。现有 GPX 适合单条轨迹。建议参照[备份设置](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/UI/ConfigurationView.swift#L500-L580)，增加 JSON 导入预览、合并去重，保留名称、坐标模式和速度。排除凭据、配对记录、历史与当前真实位置。
2. **收藏路线快捷指令和坐标快捷指令**。参考[路线和坐标入口](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/Core/Swift/iRelocAppIntents.swift#L270-L449)。把当前收藏点操作延伸至常用路线，参数明确坐标系，需手动刷新时打开应用，避免自动化误报成功。
3. **手绘平滑预览和双指移图**。参考[轨迹简化](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/Core/Swift/TrajectoryEngine.swift#L870-L931)。保留原始轨迹，显示调整前后长度差异，防止平滑削掉急弯。
4. **地图源和界面语言**。参照[地图与外观设置](https://github.com/copymuse/iReloc/blob/e9fbb9c9a69ee8edac54891245ba96edaa962bbf/iReloc/UI/ConfigurationView.swift#L407-L499)。接入其他地图前先确认瓦片授权、坐标基准及第三方数据访问范围。

不建议默认给固定点加入随机漂移。它会主动改变目标，也会干扰小距离换点验证。发送间隔需要服从外设订阅，任意调慢可能触发停更检测。刷新时长是操作提示，不能当作 iOS 固定阈值。

## 验证边界

- 真机签名、主程序及扩展版本、安装后设备列表已核对。手机锁定拒绝启动，镜像要求 Touch ID。
- 离线回归覆盖旧回调拒绝、巴黎换点复用会话、刷新期间取消和断连、权限变化、定时停止、真实位置恢复、后台状态、模式切换、轨迹往返与闭合、GPX、高程插值和代理模板范围。
- 尚未真机确认设置能否直达、画中画呈现、换点是否仍需刷新、手绘手感、锁屏持续时间及代理客户端实际效果。未修改手机的代理、VPN 或定位总开关。
