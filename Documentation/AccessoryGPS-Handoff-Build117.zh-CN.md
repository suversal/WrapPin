# WrapPin 外设定位开发交接 · Build 117

更新于 2026-12-14（上海时间）｜测试版 WrapPin GPS 1.0.29（117）｜iPhone 16 Pro Max

## 1. 接手先看

**先在现有工作区复测 Build 117，重点看跨国换点、定点误报警和锁屏持续性。** 用户在旧版遇到国内切巴黎、停止后直接启动巴黎都无法生效，手动关闭再打开系统定位服务后曾成功。随后又遇到每隔几秒出现「定位回读中断」。新版已修正短间隔误判，并优化了换点后的第一笔回读。真机已安装并启动，尚无证据证明巴黎问题和长时间后台问题已解决。

| 项目 | 交接时状态 |
|---|---|
| 工作区 | `/Users/sue/Workspace/chatgpt/IOS地址修改/WrapPin`，项目 Git 根目录在这一层 |
| 分支与基点 | `codex/accessory-gps-probe`，HEAD 为 `1d417bd13763beac23a28ac9ed0ad2678afc2671`，对应 1.0.29 合并提交 |
| 工作树 | 写本文前有 33 项已跟踪修改和 29 项未跟踪条目，暂存区为空。**本轮功能未提交、未推送、未发布** |
| 当前测试版 | Standard 真机 Release，主程序 `com.suversal.wrappin.accessoryprobe`，实时活动扩展后缀 `.live`，回调 scheme 为 `wrappinaccessoryprobe` |
| 版本差异 | [Version.xcconfig](../Configuration/Version.xcconfig) 默认仍是 1.0.29（108）。117 来自构建参数，新测试包建议从 118 开始，先核对是否已有更新包 |
| 设备验证 | Xcode 已安装、回查版本为 117、成功启动，随后查到应用进程。主程序与扩展验签通过，描述文件包含该设备，有效期至 2026-12-21 |
| 安装包 | [WrapPin-GPS-1.0.29-build117-device.ipa](../../WrapPin-GPS-1.0.29-build117-device.ipa)，在仓库上一级目录，仅供已授权设备本地测试 |
| IPA SHA-256 | `d1f92433ca78c7ddd9d593717344f5cbbd4ff32a5ea11e53797189ce1a69354d` |

**务必保留现有工作树。** 四个 `AccessoryGPS*.swift`、多个界面、实时活动目录、测试脚本及本文都在未跟踪文件中。单独拉取分支、复制 `git diff` 或从 HEAD 建新工作树都会遗漏内容。先在原目录核对，若换机器则连同相关未跟踪文件一起迁移。不要清理现有修改，也不要把 IDE 文件、旧发布目录、私有配置或凭据一并提交。

```sh
cd '/Users/sue/Workspace/chatgpt/IOS地址修改/WrapPin'
git status --short --branch
git rev-parse HEAD
git diff --stat
git ls-files --others --exclude-standard -- WrapPin WrapPinLive WrapPinLiveShared Configuration scripts Documentation
```

## 2. 当前体验与仍待确认的问题

| 阶段 | 已观察到的事实 | 下一步判断依据 |
|---|---|---|
| 旧版跨国定位 | 用户选择埃菲尔铁塔后长时间等待，先后出现外设有数据但目标未生效、最新位置并非外设。停止恢复后直接启动巴黎也曾失败 | 区分订阅、发送、链路 ACK、系统回读来源和坐标匹配。ACK 只说明链路确认，无法证明 iOS 已采用目标 |
| 手动刷新 | 用户反馈关开系统定位总开关后巴黎曾经生效，后续切换仍可能需要再次操作 | 先在不动总开关的条件下复测。缓存、系统筛选和坐标转换都没有被证明是唯一根因 |
| Build 116 | 已有设置跳转、画中画、换点加速、手绘、路线循环和固定海拔等。旧定点逻辑把约 3 秒无新回读判为异常 | 离线重放两次约 3.5 秒间隔可触发旧问题。该现象本身不能证明外设断线 |
| Build 117 | 已分开判断回调间隔、连续偏移、来源变化、订阅丢失和连接断开。离线重放不再弹中断提示或重连 | 本轮无法通过 iPhone 镜像操作界面。尚未真机验证实际提示频率、位置误差、换点成功率、设置直达及锁屏时长 |

**用户偏好**　优先自行复现、修复、安装和验证，减少要求用户反复操作的步骤。汇报时区分代码检查、离线回归、安装启动和真机业务验收。不要将代理、防回弹规则或手动关开系统定位设为默认前提。

## 3. Build 117 的行为与验收边界

### 首次启动、换点与停止

1. 空闲时可选择开发者定位或外设 GPS。外设模式限 iOS 真机，需要有效的外设身份凭据、位置授权和精确位置。运行中切换引擎时先确认旧会话清除，开发者模式还需配对与可用隧道。清除无法确认时不启动第二个引擎。
2. 从已生效的固定点换到新目标时复用连接，更新目标版本号并加速发送。收到对应版本的首次发送事件后立即启动独立回读，保留原导航定位请求。旧目标、旧版本和新目标发出前的回调都不能确认成功。
3. 首次启动和换点常规确认窗口为 20 秒。以首帧实际发出为起点，仍未确认时在第 2、5 秒静默刷新，第 8 秒才展开提示。未获订阅有独立的 8 秒超时。只有符合条件的回读问题才显示「刷新定位服务」。
4. 手动刷新最多保留会话 90 秒，尝试跳转系统设置。画中画默认提示 15 秒，可选 7 或 30 秒。总开关由用户手动操作，会影响整机。返回后重新校验外设来源和新目标。此窗口与自动重连的 90 秒间隔相互独立。
5. 停止后最多等 20 秒，要求停止之后取得新的真实来源回读，外设、软件模拟标记均明确为假，水平精度有效且不超过 100 米。不能用最后一个模拟点填充真实位置缓存。

### 回读判定与后台恢复

- **成功条件**　外设来源为真、软件模拟标记不为真，样本时间不早于对应首次发送，时间差在 −1 至 6 秒内，水平精度为 0 至 10 米，距目标严格小于 5 米。近距离换点还受新旧点间距一半约束。这里是代码的确认门槛，真机实际误差仍待测。
- **路线进度**　只消费已发送且匹配的轨迹点，延迟回调不能倒退进度。终点需在 3 米内并满足与前一位置的区分条件，6 秒内取得两笔不同时间戳的有效回读。未确认终点时不进入下一段。
- **短暂停顿**　重复时间戳不重复计数。连续两次非外设来源或连续三次未匹配且已距上次匹配至少 2 秒时先静默刷新。系统暂停回调也会触发刷新。持续偏移至 6 秒可提前重新验证。静默刷新后至少留 2 秒取新样本。

| 已确认后的场景 | 无新回读时静默刷新 | 持续未匹配时通过原连接重新验证 |
|---|---:|---:|
| 定点 | 25 秒 | 35 秒 |
| 移动速度低于 3 m/s | 5 秒 | 9 秒 |
| 3 至不足 10 m/s | 4 秒 | 7 秒 |
| 10 m/s 及以上 | 3 秒 | 6 秒 |

重新验证期间冻结路线推进。可恢复错误才进入自动重连，首次生效前最多重试 1 次，曾生效后最多 2 次。稳定 60 秒可重置次数，两次实际自动重连至少间隔 90 秒。等待期间可取消，也会检查授权与定时停止。后台定位请求、外设订阅、系统回读、实时活动是四个独立信号，任何单项都不足以证明持续定位成功。

## 4. 代码入口

以下路径相对仓库根目录。建议按「会话协调 → 回读判定 → 传输与定位探针 → 界面」排查。

| 文件 | 关键入口和责任 |
|---|---|
| [AppModel.swift](../WrapPin/App/AppModel.swift) · [LocationMethod.swift](../WrapPin/Models/LocationMethod.swift) | `switchActiveMethod`、`setLocationMethod`、凭据导入、测试版初始化与前台恢复 |
| [LocalDeviceSessionCoordinator.swift](../WrapPin/Services/Tunnel/LocalDeviceSessionCoordinator.swift) | `startAccessory`、`retargetAccessory`、`updateAccessoryRoute`、`verifyAccessoryRestoration`。管理状态、失败快照和恢复回调 |
| [AccessoryGPSLocationSession.swift](../WrapPin/Services/AccessoryGPSLocationSession.swift) | 首选排查文件。跟踪 `retarget`、`.locationSent`、`checkLocation`、`requestConfirmation`、`holdForSettings`、`waitForRetry` 和 `confirmRestored` |
| [AccessoryGPSProtocol.swift](../WrapPin/Services/AccessoryGPSProtocol.swift) | `AccessoryGPSFixRequest` 校验来源、精度、时间和距离，`AccessoryGPSTrackingWatchdog` 判断刷新与重验，`AccessoryGPSRetryBudget` 限制重试 |
| [AccessoryGPSConnection.swift](../WrapPin/Services/AccessoryGPSConnection.swift) · [LocationAccuracyProbe.swift](../WrapPin/Services/LocationAccuracyProbe.swift) | 分别检查外设订阅及发包、持续导航请求及独立确认读数。重点看 `accelerateConfirmation`、`updateTarget`、`refreshNavigation` 和 `startConfirmationRead` |
| [FixedCoordinateMode.swift](../WrapPin/Services/FixedCoordinateMode.swift) · [MapViewModel.swift](../WrapPin/Features/Map/MapViewModel.swift) | 判断坐标来源、GCJ-02 转换、WGS 84 直通、真实位置缓存过滤。明确标为 WGS 84 的点优先使用原坐标 |
| [HomeView.swift](../WrapPin/Features/Home/HomeView.swift) · [LocationSelectionCard.swift](../WrapPin/Features/Map/LocationSelectionCard.swift) · [LocationRefreshGuide.swift](../WrapPin/Features/Home/LocationRefreshGuide.swift) | 首页等待、取消和设置刷新引导。遇到弹窗先检查 `guidanceVisible`、`refreshingServices`、`phase` |
| [ConnectionHealthView.swift](../WrapPin/Features/Settings/ConnectionHealthView.swift) · [AccessoryPreferencesView.swift](../WrapPin/Features/Settings/AccessoryPreferencesView.swift) | 「连接检测」现场状态、复制诊断、刷新等待时长、代理模板和会话偏好 |
| [WalkingSimulationController.swift](../WrapPin/Features/Map/WalkingSimulationController.swift) · [RouteDrawingView.swift](../WrapPin/Features/Map/RouteDrawingView.swift) · [RouteOptionsView.swift](../WrapPin/Features/Map/RouteOptionsView.swift) | 轨迹推进、暂停接续、反向、手绘、闭合、折返与循环 |
| [TerrainController.swift](../WrapPin/Services/TerrainController.swift) · [SimulationLiveStatus.swift](../WrapPin/Services/SimulationLiveStatus.swift) · [LocationRuleFormat.swift](../WrapPin/Services/LocationRuleFormat.swift) | 可选地面高程、锁屏实时活动、代理规则模板 |

## 5. 下一轮真机任务

先记录 iOS 版本、Build、精确位置授权、测试点来源与坐标模式。保持网络和代理配置不变，先跑无手动刷新基线。测试点用公开地标，记录时间差和误差即可。若手机锁定或镜像需要本人验证，单独记录设备限制，继续离线工作。

| 优先级 | 复现步骤 | 通过标准与失败时要留的证据 |
|---|---|---|
| P0 跨国换点 | 真实位置 → 巴黎埃菲尔铁塔（WGS 84，48.8584, 2.2945）→ 国内公开地标 → 巴黎，重复 3 轮。另测停止并确认恢复后直接启动巴黎 | 每次记录首次发送到确认耗时、来源、距离、精度、重连次数和是否需手动刷新。用独立地图查看当前位置，不能把目标图钉当作生效。正常换点不应重建会话 |
| P0 定点误报 | 国内和巴黎各静置 10 分钟，分别观察前台、切其他应用、回前台。保留两次约 3.5 秒间隔的离线用例 | 短暂缺回读时首页不反复告警。确认长期无回读或真实偏移仍会触发恢复，记录最长回读间隔及提示次数 |
| P0 停止与近点 | 在同一地点选相距约 3 米、10 米、50 米的目标，逐次换点。正常停止、等待确认时取消、重连倒计时中停止各测一次 | 旧坐标不能确认新目标，停止后获得新真实来源回读，旧会话不再自动重连，地图缓存不残留模拟位置 |
| P0 后台持续性 | 定点和移动路线分别锁屏 30 分钟，通过后延长至 2 小时。关掉定时停止，记录开始电量和时间 | 记录最长无回读时长、最大偏差、重连次数、路线是否跳段和电量变化。只看到实时活动或回前台后恢复，不能据此认定全程有效 |
| P1 刷新恢复 | 基线失败后再单独测设置直达、仅打开设置首页、画中画禁用、授权回调错过、取消和 90 秒超时 | 不自动修改系统开关。用户手动关开后检查同一目标重新验证，旧回调无效，浮窗及时退出。分别统计有无刷新成功率 |
| P1 轨迹和扩展 | 步行、骑行、驾车分别测暂停、冻结、折返、闭合循环和中段起跑。补测手绘、GPX、摇杆、海拔、定时停止及锁屏停止 | 未确认不推进，断线恢复不跳段，换点不延长停止时间。旧实时活动不能结束新会话 |

### 失败后如何定位

打开「设置 → 连接检测」，在会话仍运行时观察订阅、回读状态、最近系统更新、最近匹配、连续未匹配次数、静默刷新次数、距离、水平精度和下次重连时间。失败后可查看保留的 `readbackReport`。复制诊断仅包含部分状态，关键时间和误差单独记。

| 观察 | 优先查哪里 |
|---|---|
| 未订阅、`sent=0` | 授权、外设订阅事件、首帧发送及超时。不要先改坐标转换 |
| 已发送且 `linkAck=true`，但 `samples=0` 或 `oldUpdate` | 比较 `firstSentAt`、`lastObservation` 和样本时间戳，检查独立读数、暂停恢复和应用挂起 |
| `notAccessory`、`sourceUnknown`、`software` | 检查来源标记和模式切换时旧会话是否确实清除。保留失败判定，分别记录手动刷新前后结果 |
| `offTarget` 或 `uncertainty` | 对照目标版本、实际发送点、前一确认点、坐标来源、GCJ-02 是否重复转换和水平精度。不要靠放宽 5 米门槛消除报错 |
| 匹配正常但仍反复提示 | 联查 `watchdog.action`、`onRecovering`、`guidanceVisible` 和首页显示条件。区分原连接重验与真正新建连接 |

若现有诊断不足，下一次开发优先补充仅调试版可用的会话事件时间线。记录相对时间、目标版本、订阅变化、首帧、来源标记、误差、拒绝原因与恢复动作。避免记录真实坐标、设备标识、配对资料、私钥和完整偏好。先把真机失败序列变成离线回归用例，再改对应逻辑。

## 6. 可直接复跑的离线检查

在装有 Xcode 和 Python 3 的 Mac 上，从仓库根目录执行。以下检查在 Build 117 开发期间通过。会话脚本使用模拟连接和定位回调，不能验证 iOS 实际采用目标或后台执行时长。

```sh
(
  set -e
  work="$(mktemp -d)"
  xcrun swiftc -parse-as-library -module-cache-path "$work/cache" \
    scripts/test-accessory-gps-fix.swift WrapPin/Services/AccessoryGPSProtocol.swift \
    -o "$work/fix"
  "$work/fix"
  python3 scripts/test-accessory-gps-session.py
  python3 scripts/test-accessory-gps-probe.py
  python3 scripts/test-background-session.py
  python3 scripts/test-location-continuity.py
  python3 scripts/test-method-switch.py
  python3 scripts/test-custom-route-recovery.py
  python3 scripts/check-localization.py
  git diff --check
)
```

重点用例已覆盖两次 3.5 秒静默、单次来源异常、持续偏移、轨迹冻结与终点确认、巴黎往返同连接换点、丢订阅、断线、刷新取消与超时、停止后恢复。历史记录中的 25 组检查和双版本构建发生在本轮回读改动之前，不能作为 117 全量复测结果。若要发布，另跑完整回归、标准版与隧道版构建和真机验收。

## 7. 继续构建同一测试版

下例只构建和验签。沿用现有设备可用的本地开发团队，通过环境变量 `DEVELOPMENT_TEAM` 提供。私有设置由 Xcode 读取，不要将 `Configuration/Local.private.xcconfig`、签名身份、设备标识或外设凭据写入共享文档、仓库或日志附件。切换包标识或签名团队可能影响现有测试数据和钥匙串访问。

```sh
(
  set -e
  umask 077
  : "${DEVELOPMENT_TEAM:?请在本机设置已有开发团队}"
  build="${NEXT_BUILD:-118}"
  out="$(mktemp -d)"
  printf '本次构建目录 %s\n' "$out"
  xcodebuild -project WrapPin.xcodeproj -scheme 'WrapPin Standard' \
    -configuration Release -destination 'generic/platform=iOS' \
    -derivedDataPath "$out/xcode" DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
    WRAPPIN_BUNDLE_IDENTIFIER=com.suversal.wrappin.accessoryprobe \
    WRAPPIN_CALLBACK_SCHEME=wrappinaccessoryprobe \
    'WRAPPIN_DISPLAY_NAME=WrapPin GPS' CURRENT_PROJECT_VERSION="$build" \
    WRAPPIN_BUILD_TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    build >"$out/build.log" 2>&1
  app="$out/xcode/Build/Products/Release-iphoneos/WrapPin.app"
  codesign --verify --deep --strict --verbose=2 "$app"
  for bundle in "$app" "$app/PlugIns/WrapPinLive.appex"; do
    plutil -extract CFBundleIdentifier raw "$bundle/Info.plist"
    plutil -extract CFBundleVersion raw "$bundle/Info.plist"
  done
)
```

需要继续已授权的真机安装时，通过 `xcrun devicectl list devices` 核对目标设备，将下面的 `PHONE` 和 `APP` 环境变量分别设为本机设备标识与上一步生成的 `WrapPin.app` 绝对路径。保留现有应用数据，勿先卸载。安装后回查的是测试包标识。

```sh
xcrun devicectl device install app --device "$PHONE" --timeout 90 "$APP"
xcrun devicectl device info apps --device "$PHONE" --bundle-id com.suversal.wrappin.accessoryprobe
xcrun devicectl device process launch --device "$PHONE" com.suversal.wrappin.accessoryprobe
```

Build 117 的本机临时记录在 `/private/tmp/wpgps117.MysSl1B2/`，包括 `session.log`、`release.log`、`install.log`、`apps.log`、`launch.log`。目录可能随时被清理，包含本机签名及设备信息，勿整包分享。测试版未内置自动启动巴黎的入口。

## 8. 已有功能与后续候选

- **已接入，验收程度各异**　双引擎切换、手绘与撤销、单程、单次往返、持续折返、闭合循环、反向、GPX 导出、摇杆、固定海拔和可选在线高程、实时活动、15/30/60/120 分钟定时停止。代理功能只生成可复制或分享的可选规则，没有替用户改代理配置，实际防回弹效果仍待验证。
- **稳定性验收后再排期**　收藏与路线整库备份、常用路线及坐标快捷指令、手绘平滑预览与双指移图、地图源和语言。以上为参考候选，未承诺实现。先处理可复现的定位问题。
- **项目资料**　[操作与验收清单](SimulationControls.zh-CN.md) · [Build 116 与 iReloc 的逐项对照](AccessoryExperience116.zh-CN.md) · [隐私说明](Privacy.zh-CN.md) · [构建与发布](BuildAndRelease.md)。
- **用户指定参考项目**　[iReloc](https://github.com/copymuse/iReloc) · [Reloc](https://github.com/Reukix/Reloc) · [WLOC](https://github.com/ios151/wloc-ios-source)。如需复核旧实现，优先查看对照文档中固定提交的源码链接，避免将上游后续行为套用到当前测试版。
