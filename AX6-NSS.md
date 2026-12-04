# Redmi AX6 Stock NSS/PPE

本构建位于 `codex/ax6-stock-nss` 分支，独立于原有 24.10 / 25.12
ImageBuilder 工作流，仅供 **Redmi AX6 (stock layout)**。
不适用于 `redmi_ax6` expand layout，也不能用于 AX6S。

## 来源与差异

- 构建脚本：ZqinKing/wrt_release，默认锁定
  `e6f909a5bc9e5a949af3d8bea2ca60ffe0b87972`。
- 固件源码：VIKINGYFY/immortalwrt 的 `owrt` 分支，默认锁定
  `f916023909726d51d5fd4ec1ff840e35f5a98f1c`。
- 沿用 ZqinKing 当前 AX6 ImmortalWrt 配置：**有线 PPE + 无线 NSS**，
  包含 `kmod-nss-wifi-drv`、`ath11k-firmware-ipq8074-ddwrt` 和 `qca-ppe-qos`。
- 此源码采用 6.18 内核，并非原有官方 25.12.2 ImageBuilder，
  也不是旧固件 `r0-1f5215e` 的原样复刻。
- 只锁定以上两个主仓库；上游准备脚本仍会更新 feeds/第三方源码，
  因此不保证逐字节可重现。实际 feeds 提交随产物记录。

手动运行时可填写 `upstream_ref` 和 `source_ref`，支持提交、标签或分支。
例如分别填写 `main` 和 `owrt` 可追踪分支；构建开始时会将源码解析为具体提交。
默认固定提交方便排查回归，填写其他分支不保证兼容，stock/NSS 检查仍会执行。

构建前会兼容 ZqinKing 的旧 Wi-Fi 默认值钩子与 VIKINGYFY 的新版
`wifi config --hotplug`。新版保留原生 ucode 配置生成、延迟重试和默认值，
不再插入旧版 `992_set-wifi-uci.sh`，避免并发写入无线配置。
旧式热插拔仍走上游原检查；无法识别的新版生成器继续拒绝构建。

## 构建

提交并推送该分支后，在 Actions 选择 **Build AX6 Stock NSS-PPE**，
选择本分支并运行。若新 workflow 尚未显示，可先将 workflow 文件合入默认
分支以注册手动构建入口，再选择本分支运行。

这是完整源码构建，首次需要下载和编译工具链，不是原先数分钟的 ImageBuilder。
缓存仅复用下载文件和 ccache，不复用其他固件的内核或模块。

插件按本项目 25.12 的清单重新选择，不再叠加 ZqinKing 的额外应用：

- 沿用 `shell/apk-custom-packages.sh`，不读取 24.10 的 `custom-packages.sh`。
- `small-package-recipes.txt` 中被选中的配方优先覆盖旧配方；
  命中某行后，同时选中该行列出的配套包（如 Passwall 主插件与中文包），
  避免仅选翻译包时被 `defconfig` 因主插件未启用而移除。
  上游 feeds 缺少的所选包也会尝试从 small-package 补充源码，找不到则失败。
- 默认包含 Bandix、Lucky、MosDNS、Passwall 及所选核心、EasyTier 等；
  修改清单可同步调整 NSS 版的插件选择。清除上游继承的可选包选择后，
  保留平台默认硬件包，再启用项目包、翻译对应的主插件及其依赖。
- NSS 版仅保留 Vantage 主题及中文包，不包含 Argon、Argon 配置插件或
  Bootstrap；沿用上游 LuCI 对 Vantage 的主题依赖，不额外启用 Vantage dashboard。
- 额外保留 NSS 固件、无线 NSS 驱动、PPE QoS 及其管理页面；
  不保留上游额外启用的 OAF、PBR、NetWiz、SmartDNS、VLMCSd 等应用。
  Passwall 的可选核心只按项目清单启用，避免默认选项重新带入
  Sing-box、Shadowsocks Rust、HAProxy 等未选核心。
  `defconfig` 后检查多余应用/核心和必选包，检查失败时停止构建。
- EasyTier 使用源码配方的 `easytier` 包名并关闭 Web Console，不混入旧 APK。
- tutuicmptunnel 用户态、`kmod-tutuicmptunnel`、本地
  `luci-app-tutuicmptunnel`、udp2raw 及其 LuCI 均在同一 NSS 源码树编译。
  tutuicmptunnel 的 CMake 配置将交叉编译器与 ccache launcher 分开传入，
  避免将 `ccache gcc` 整串误识别为编译器文件名；不关闭全局 ccache。
- ShadowQUIC 沿用现有 v0.4.14 下载和 SHA-256 校验，
  放入 `/usr/bin/shadowquic`，并检查其进入最终 rootfs。

不会下载官方 25.12 SDK 或导入旧 IPK/APK；全部包由本次源码构建解决依赖。
同步的是插件功能选择，不是包版本、底层硬件包或最终镜像大小；
NSS 源码平台默认驱动和必需依赖仍会保留。
第三方配方、tutuicmptunnel 源码及 ShadowQUIC 信息保存在 `project-sources.txt`。
插件较多会增加编译时间和镜像体积，仍需检查 stock 分区是否容得下最终镜像。

成功后会自动发布独立的 `ax6-stock-nss-<run_number>-<run_attempt>` Release，
不覆盖原来的 AX6 Release。同时保留 `ax6-stock-nss-ppe-*` artifact：

- `*-redmi_ax6-stock-squashfs-sysupgrade.bin` 与对应 manifest。
- `SHA256SUMS`、`build.config`、`source-revisions.txt`、
  `project-packages.txt`、`project-sources.txt`；构建日志放在 artifact。

完整源码构建的目标级 `IMG_PREFIX.manifest` 也可作为收集输入；
仅接受与 stock 镜像前缀一致的文件，校验后统一以设备专属文件名发布。
它是目标级包清单，不是从镜像内提取的逐设备清单。
artifact 中的 `target-files.txt` 和 `collect.log` 记录实际产物名称及收集过程；
找不到唯一的 stock 镜像时仍会拒绝发布。

工作流会拒绝非 stock 配置、缺少 NSS/PPE 或项目所选包的 manifest、
空镜像或缺少镜像；检查通过后才会创建 Release。
构建失败也会尽可能上传诊断日志。

## 刷机前后

先备份配置并确认实际分区布局、镜像支持的设备标识及剩余空间。
当前界面显示 stock layout 不是兼容性保证；请在设备上先运行
`sysupgrade -T /tmp/<固件文件名>`，检查失败时不要强刷或添加 `-F`。
跨源码分支迁移建议不保留旧配置，具体操作需在备份与恢复方案就绪后进行。

构建与 manifest 检查只能确认包已进入固件，不能证明硬件加速已实际生效。
刷机后还需检查驱动加载、启动日志，并通过真实有线/无线转发流量观察加速计数。
代理、隧道等流量不保证能被 NSS/PPE 加速。
