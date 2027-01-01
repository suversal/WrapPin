# WrapPin 外设 GPS 开发交接 · Build 127

2026 年 12 月 28 日，上海时间。适用于本地实验版 WrapPin GPS 1.0.29（127）。

**下一步是用 Build 127 验收换点、锁屏、双向切换和停止恢复。** Sue 已在一台 iOS 26 设备上成功使用外设模拟，具体小版本和当时的构建号未记录。Build 127 在这次反馈之后生成，已经通过离线回归和签名检查，尚未在本轮安装或实测。Sue 负责下面四项真机测试，接手人根据结果跟进。

**先检查签名有效期。** 本地 [Build 127 真机包](../../WrapPin-GPS-1.0.29-build127-device.ipa) 的主程序描述文件于 2026-12-29 21:07:57 到期，实时活动扩展于 21:07:59 到期，均为北京时间。过期后先续签或重建，再排查定位。保留原测试 App 和数据，沿用原团队及 Bundle ID 覆盖安装。

## 1. 四项真机验收

先从「设置 → 连接检测」核对构建号和定位方式。外设 GPS 需要有效的 MFi 身份、定位授权和精确位置。单测外设不需要配对文件或 VPN。第 3 项还需要在这份测试 App 内准备开发者配对和可用的外部设备隧道。

| 项目 | 操作和判断依据 | 结果 |
| --- | --- | --- |
| ① 跨国换点 | 国内定点生效后选巴黎，先不点「更换位置」。按钮应立即可用，苹果地图蓝点应保持在原处。点击后再确认新位置，国内与巴黎往返 3 轮。记录每次耗时、是否重试或手动刷新。 | 待测 |
| ② 锁屏保持 | 外设定位生效后锁屏 30 分钟。解锁后先看独立地图，再看连接检测中的最后回读时间、事件和重连次数。注明测的是定点还是路线。只看到解锁后位置正常时，记录为「解锁后正常，锁屏期间待核实」。 | 待测 |
| ③ 双向切换 | 同一定点依次使用外设 GPS → 开发者定位 → 外设 GPS。两次都要核对地图位置。切换中允许短暂回到真实位置。旧会话清除未确认时，必须阻止启动第二个会话。 | 待测 |
| ④ 停止恢复 | 在已生效的外设定点按「停止模拟并恢复」，核对苹果地图是否回到真实位置、App 是否确认恢复、再次启动是否可用。记录耗时和残留旧点的情况。 | 待测 |

如果换点自然超时，先观察一次不手动干预的结果。记录出现提示、结束确认、恢复检查完成三个时间点。不必为复现故障反复开关全机定位服务。

可直接复制这段记录结果，地点用代号即可。

```text
设备型号 / iOS 小版本 / Build：
跨国往返：成功 __ / 6，最长 __ 秒，重试 __ 次，手动刷新 __ 次
锁屏：定点或路线 __，时长 __，解锁后地图 __，回读间隔或重连 __
切换：外设 → 开发者 __，开发者 → 外设 __，使用的外部隧道 __
停止：地图恢复用时 __，App 恢复状态 __，重新启动 __
异常：最后一次操作、屏幕原文、脱敏后的 Readback / Restoration / Timeline
```

## 2. Build 127 改了什么

旧版有两段等待。地图已有坐标，主按钮却要等反向地理编码完成，远距离警告又排在按钮前。提交后，如果外设一直有订阅却收不到匹配位置，程序会每隔 12 秒推迟确认期限。Build 127 解除了地址查询对外设主按钮的限制，也取消了确认期限的循环延长。

| 阶段 | 当前行为 |
| --- | --- |
| 预览 | 选点只更新地图和地址，外设主按钮排在坐标设置前。预览其他点时隐藏上一目标的确认提示。收藏和路线预览仍可能等待地址查询。 |
| 提交 | 点击「更换位置」才提交所选坐标及坐标模式。换点优先复用已订阅的连接，为目标分配新版本号。旧位置回调不能提前确认新目标。 |
| 等待 | 从该目标首次发送起，约第 2、5 秒静默刷新，约第 8 秒仍未确认才展开提示。可优先点「重试」，不必先去系统设置。 |
| 重试或刷新 | 「重试」重新发送，并开始新的确认窗口。「刷新定位服务」由用户主动选择，最多保留目标 90 秒。返回后重新校验。关闭系统定位总开关会影响所有 App。 |
| 确认超时 | 固定点首次启动和换点通常从创建确认请求起计 20 秒。已发出目标却无法确认时，记录 `confirmation_timeout` 和失败原因，结束模拟，检查真实位置是否恢复。该错误不会自动进入断线重连。 |
| 停止与恢复 | 已发送过位置时，恢复核对最多另等 20 秒。恢复未确认会保留相应提示。换点超时不会自动退回上一个模拟点。 |

**20 秒是一次确认的时限。** 它与首次发送后的 8 秒提示使用不同的起点。权限等待、未订阅、实际断线、用户重试、设置刷新和恢复检查分别计时。排查时先看当前阶段，不要把总耗时都算成同一次确认。

## 3. 如何定位失败

出现异常后尽量在重新启动会话前，到「设置 → 连接检测」复制诊断。外设报告包含最近 15 条事件。重点保留 `Readback`、`Failure stage`、`Restoration`、`Reconnect attempts` 和 `Timeline`。对外分享前检查脱敏，不附真实坐标、配对文件、MFi 凭据、私钥、描述文件或设备标识。

| 看到的现象或事件 | 接下来查哪里 |
| --- | --- |
| 选点后按钮仍晚出现 | 看当前是否正在停止、切换引擎、重连或手动刷新。若仅地址查询未完成，检查 [LocationSelectionCard](../WrapPin/Features/Map/LocationSelectionCard.swift) 的 `isPrimaryDisabled`、[HomeView](../WrapPin/Features/Home/HomeView.swift) 的 `onStart` 和 [MapViewModel](../WrapPin/Features/Map/MapViewModel.swift) 的 `selectCoordinate`。 |
| 还没提交就出现旧目标的刷新提示 | 检查 `isPreviewingAnotherAccessoryPoint` 和 `pendingAccessoryTargetID`。预览点与已发送目标要分开。 |
| `accessory_setup_failed` | 查看阶段码。当前 [LocationMethod](../WrapPin/Models/LocationMethod.swift) 对 iOS 27.4 及以上真机限制外设入口。源码记录的样本 24D5036h 在认证前失败，其他版本需分别验证。 |
| 有 `iap2_authenticated`，没有 `location_subscribed` | 查外设订阅和 [AccessoryGPSConnection](../WrapPin/Services/AccessoryGPSConnection.swift)。未订阅有独立的 8 秒超时，和已发送但未确认的超时不同。 |
| 有 `first_nmea_sent` 或 `location_link_ack`，没有 `location_confirmed` | 链路确认只代表传输进度。按 `rev` 对照新目标，查看 `issue`。例如 `notAccessory` 表示来源不符，`offTarget` 表示位置未匹配，`noUpdate` 表示没有新回读。 |
| 一直确认或重试后误报成功 | 查 [AccessoryGPSLocationSession](../WrapPin/Services/AccessoryGPSLocationSession.swift) 的 `requestConfirmation`、`checkLocation`、`retryVerificationNow` 和 `holdForSettings`。关注是否重复创建请求，以及样本时间是否早于该次首次发送。提示和设置跳转见 [LocationRefreshGuide](../WrapPin/Features/Home/LocationRefreshGuide.swift)。 |
| 超时后卡在恢复，或无法再次启动 | 对照 [LocalDeviceSessionCoordinator](../WrapPin/Services/Tunnel/LocalDeviceSessionCoordinator.swift) 的 `startAccessory` 和 [AppModel](../WrapPin/App/AppModel.swift) 的 `applyDeviceSessionPhase`、`switchActiveMethod`。区分位置确认失败、恢复未确认和切换被阻止。 |

**精度以 [AccessoryGPSProtocol.swift](../WrapPin/Services/AccessoryGPSProtocol.swift) 为准。** 一般定点要求回读来自外设、软件模拟标记不为真、样本新鲜且不早于首次发送、距目标小于 25 米、水平精度有效且不超过 50 米。近距离换点还有更严格的相对距离限制。路线终点要求误差小于 3 米，并在 6 秒内获得两次不同时间戳的合格回读。停止恢复要求停止后的新回读、两个模拟来源标记均明确为假、水平精度有效且不超过 100 米。

[旧交接](AccessoryGPS-Handoff-Build117.zh-CN.md) 和 [模拟控制说明](SimulationControls.zh-CN.md) 中标为 Build 117 的 5 米及 10 米阈值属于历史版本。需要判断实际误差时看 `location_confirmed` 的 `err`，不能仅凭「已确认」推断误差在 5 米以内。

## 4. 工程、产物与复核

| 项目 | 交接时状态 |
| --- | --- |
| 实验版 | `/Users/sue/Workspace/chatgpt/IOS地址修改/WrapPin`，分支 `codex/accessory-gps-probe`，HEAD `a6c07cf5617ec5121a9b0a42ef8f18fdb659b016`。写本文前有 16 个已跟踪文件改动，暂存区为空。 |
| 正式版 | 同级 [WrapPin-main](../../WrapPin-main/README.md)，本地 `main` 为 `8ae0c7d`，正式版 1.0.30（123）。Standard 与 Tunnel 均使用开发者定位。外设功能尚未合入正式版。 |
| 构建 | Xcode 27.2（27B52），`WrapPin Standard`，Release，通用 iOS 真机。工程 [版本配置](../Configuration/Version.xcconfig) 默认仍是 1.0.29（108），127 由构建参数覆盖。 |
| 安装身份 | `WrapPin GPS`，主程序 `com.suversal.wrappin.accessoryprobe`，实时活动扩展后缀 `.live`，回调 `wrappinaccessoryprobe`。包内没有 Packet Tunnel 扩展。 |
| 包校验 | Build 127 IPA 的 SHA-256 为 `5636c3c2c13ab2864f5df3d49dfdeb2a9f4b1b8fb1b4e860351c7a1ed639cb84`。主程序及扩展均为 127，覆盖 Build 126 描述文件中的设备。 |

**保留原工作树。** 单独检出 HEAD 得不到 Build 127。未提交内容包含这次换点修复和更早的系统兼容性改动。不要用重置或清理命令覆盖它们。原有未跟踪目录包括 `.idea/`、`Releases/Issue79-build122/` 和 `Releases/NoShortcuts-build68/`。迁移时单独保留源码差异和本文，私有配置、签名材料与设备包留在本机。

在实验仓库根目录执行以下命令，可核对工作树并重跑离线检查。

```sh
cd '/Users/sue/Workspace/chatgpt/IOS地址修改/WrapPin'
git status --short --branch
git rev-parse HEAD
git diff --check HEAD
git diff --binary --no-ext-diff HEAD | shasum -a 256
shasum -a 256 ../WrapPin-GPS-1.0.29-build127-device.ipa
for check in test-accessory-gps-session test-accessory-gps-probe test-method-switch test-background-session test-location-continuity check-localization
do
    python3 "scripts/$check.py" || break
done
```

交接时已跟踪差异的 SHA-256 为 `0d9f39f9bcc405d0b7f1b29e9fed42f0f5216c237f2ffa10f0692216b8181657`，不含未跟踪文件。它用于识别本地差异，无法替代源码备份。

构建 127 时上述五组离线回归和本地化检查均已通过。重点用例在 [test-accessory-gps-session.py](../scripts/test-accessory-gps-session.py)，覆盖地址未返回时的按钮状态、旧样本拒绝、连续换点、手动重试、初次和换点超时、恢复及重新启动。测试使用模拟设备回调和加速时间条件，未在真机上测量按钮出现时间或跨国成功率。Release 构建、系统签名验证和 IPA 完整性检查通过。

如需重建，使用原本机开发团队，先确认下一构建号未占用。下面示例生成新的真机 App，不覆盖现有 IPA，也不执行安装。若描述文件已过期，先在 Xcode 为主程序和实时活动扩展更新签名。

```sh
cd '/Users/sue/Workspace/chatgpt/IOS地址修改/WrapPin'
work=$(mktemp -d /private/tmp/wpgps.XXXXXXXX)
xcodebuild -project WrapPin.xcodeproj -scheme 'WrapPin Standard' \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$work/xcode" DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:?请先设置原开发团队}" \
  WRAPPIN_BUNDLE_IDENTIFIER=com.suversal.wrappin.accessoryprobe \
  WRAPPIN_CALLBACK_SCHEME=wrappinaccessoryprobe 'WRAPPIN_DISPLAY_NAME=WrapPin GPS' \
  CURRENT_PROJECT_VERSION="${NEXT_BUILD:?请先指定未占用的构建号}" \
  WRAPPIN_BUILD_TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)" build &&
codesign --verify --deep --strict --verbose=2 "$work/xcode/Build/Products/Release-iphoneos/WrapPin.app"
```

## 5. 后续优先级

1. 先收齐四项结果。优先处理停止后残留、未确认却显示成功、旧会话尚未清除就启动新会话等问题。若只在跨国换点失败，先按事件定位故障阶段，保留实际误差和是否手动刷新两项信息。
2. 正式版的 [#79](https://github.com/suversal/WrapPin/issues/79) 属于开发者定位和外部隧道问题。Issue 已关闭，最后核对时对方尚未确认恢复。LocalDevVPN 下架和小火箭开关变化涉及安装指引，另行处理。不要把它们当成外设模式的前置条件。
3. 本轮未发布 GPS 版。公开测试前另行评估支持范围、凭据管理和两种引擎的真机结果。任何对外回复先给 Sue 看完整草稿，明确确认后再发。
