# 支持的第三方软件列表如下 

## small-package 新版构建

24.10 的 N1、RPi4、Redmi AX6，以及 25.12 的 Redmi AX6，默认使用匹配固件版本和 target 的 SDK 编译 `kenzok8/small-package` 中已接入的应用配方。N1 选择跳过 ImageBuilder 时不会执行此步骤，其他机型保持原行为。

- 每次构建拉取仓库默认分支的最新提交，并将提交号、Go 工具链提交号、SDK 版本和包版本记录在 `small-packages` Actions artifact 中。
- 范围由 `shell/small-package-recipes.txt` 与现有 `custom-packages.sh` / `apk-custom-packages.sh` 的选择共同限定。清单每行第一列是配方目录，后续列是该配方需要导出的包名；未匹配的配方不编译。只写 LuCI 配方不会强制重新编译它依赖的所有核心。
- AX6 25.12 的现有选择是 `easytier-noweb`。要用 small-package 更新它，清单中需有 `luci-app-easytier/easytier-noweb easytier-noweb`；仅保留 `easytier` 行不会匹配该选择，会继续使用原来的 release APK 来源。
- Bandix、Aurora、TurboACC、iStore 等未列入配方清单的软件继续使用原来源。tutuicmptunnel、udp2raw 和内核模块保持专用构建流程，不用这个仓库替换系统包或内核包。
- 注入发生在旧第三方包解包和其他下载完成之后：移除本地同名旧包，24.10 明确安装本次生成的本地 IPK 文件（opkg 的手动文件优先级），25.12 使用 `包名=本次版本` 精确约束，不依赖官方仓库版本排序。缺配方、缺产物或编译失败会直接中止，不静默退回旧包。
- 25.12 构建在本地包注入后补齐缺失的 EasyTier noweb/LuCI APK，启用 small-package 不再跳过补齐；已有 SDK 产物优先。构建前仅修正受影响 ImageBuilder `FormatPackages` 的版本残留问题，避免上一项的版本约束串到后续系统包。
- 新版 Go 应用使用 `sbwml/packages_lang_golang` 的 `26.x` 分支构建工具，替换的仅是临时 SDK 中的 Go 工具目录。其他依赖沿用匹配 SDK 的 feeds；不将 SDK 生成的 libc、系统库或 kmod 复制进镜像。
- 已核对的纯 LuCI 配方（PassWall、Lucky、Vantage、AdGuardHome）和二进制重打包配方（Lucky、EasyTier）仅调度自身及必需构建工具，不额外调度其运行依赖。包内依赖声明不变，运行依赖仍由 ImageBuilder 安装校验。配方新增本地源码或自定义编译步骤时恢复完整 SDK 构建；未核对的其他配方也使用完整构建。
- 日志中的 `[small-package]` 标记分别显示 SDK 准备、配方拉取、feeds、配置、各配方构建和导出的耗时。SDK 和 feeds 仍需准备，不保证固定总时长；实际耗时以 Actions 日志为准。

这里的“最新”是 small-package 当前 Makefile 指定的版本，不保证是稳定版，也不保证覆盖每个项目刚发布的版本。有些配方下载上游预编译二进制重新打包，并非从源码编译核心。新版应用可能增大镜像或改变配置格式；AX6 刷机前仍需检查空间。新增配方需同时核对其输出包名、运行依赖与 24.10/25.12 兼容性。

本地回归：`python tests/small-package-plan.py`、`bash tests/small-packages.sh`（SDK 编译使用模拟，真实交叉编译需在 Actions 验证）。
APK 专项回归：`python tests/imagebuilder-apk.py`、`bash tests/easytier-apk.sh`；版本残留复现使用 GNU Make，未安装时跳过该项，也可通过 `GNU_MAKE` 指定其路径。
 > 第三方软件就是ImmortalWrt仓库以外的软件包


| 第三方软件名称                  | 简介 / 功能描述                        | 来源 / 项目地址                                                                           |
| --------------------- | -------------------------------- | ----------------------------------------------------------------------------------- |
| luci-app-store        | iStore应用商店(0.1.30-1)             | [linkease/luci-app-store](https://github.com/linkease/istore)                 |
| luci-app-amlogic             | 晶晨宝盒(仅限ARM-64平台) | [ophub/luci-app-amlogic](https://github.com/ophub/luci-app-amlogic)                       |
| luci-app-adguardhome  | 本地 DNS 去广告解决方案                   | [AdGuardTeam/AdGuardHome](https://github.com/AdguardTeam/AdGuardHome)               |
| luci-app-advancedplus | 高级设置                   | [sirpdboy/luci-app-advancedplus](https://github.com/sirpdboy/luci-app-advancedplus)                                                                 |
| luci-app-netspeedtest | 网络测速插件-支持 Speedtest 测试           | [sirpdboy/luci-app-netspeedtest](https://github.com/sirpdboy/luci-app-netspeedtest)  |
| luci-app-netwizard    | 网络配置向导插件                          | [sirpdboy/luci-app-netwizard](https://github.com/sirpdboy/luci-app-netwizard)                                                                 |
| luci-app-partexp      | 分区扩容插件         | [sirpdboy/luci-app-partexp](https://github.com/sirpdboy/luci-app-partexp)                             |
| luci-app-quickstart   | iStore首页和网络向导                  | [linkease/luci-app-quickstart](https://github.com/kiddin9/kwrt-packages/tree/main/luci-app-quickstart)                                                                 |
| luci-app-turboacc     | TurboACC 网络加速器（集成BBR、shortcut）   | [chenmozhijin/turboacc](https://github.com/wukongdaily/store/tree/master/run/x86/luci-app-turboacc) |
| luci-theme-kucat      | 酷猫主题                  | [sirpdboy/luci-theme-kucat](https://github.com/sirpdboy/luci-theme-kucat)                 |
| luci-app-mosdns                | 高性能 DNS 分流器，支持 DoH/DoQ 等         | [sbwml/luci-app-mosdns](https://github.com/sbwml/luci-app-mosdns)                     |
| luci-app-nekobox               | 代理工具      | [Thaolga/luci-app-nekobox](https://github.com/Thaolga/openwrt-nekobox)       |
| luci-app-nikki                 | 代理工具               | [nikkinikki-org/nikki](https://github.com/nikkinikki-org/OpenWrt-momo)                                                                     |
| luci-app-momo                 | 代理工具               | [nikkinikki-org/momo](https://github.com/nikkinikki-org/OpenWrt-momo)                                                                     |
| luci-app-passwall2             | 代理工具           | [Openwrt-Passwall/openwrt-passwall2](https://github.com/Openwrt-Passwall/openwrt-passwall2)       |
| luci-app-ssr-plus              | 代理工具                | [coolsnowwolf/luci-app-ssr-plus](https://github.com/fw876/helloworld) |
| tailscale             | ZeroTier 类似的 VPN 工具，基于 WireGuard | [tailscale/tailscale](https://github.com/tailscale/tailscale)                       |
| luci-app-lucky           | Lucky大吉,软硬路由公网神器,ipv6/ipv4 端口转发,反向代理 | [程序 gdy666/lucky](https://github.com/gdy666/lucky) [ipk仓库](https://dl.openwrt.ai/packages-24.10/aarch64_cortex-a53/kiddin9/)                      |
| luci-app-gecoosac           | 集客AC                | [lwb1978/openwrt-gecoosac](https://github.com/lwb1978/openwrt-gecoosac) |
| luci-app-taskplan             | 任务计划 |                        |
| luci-app-easytier             | 组网 | https://github.com/EasyTier/luci-app-easytier                       |
| luci-app-unishare             | 统一文件共享 | webdav共享                      |
| luci-app-uninstall             | 高级卸载1.1.8 | [用于彻底卸载插件 点这里出处](https://www.bilibili.com/video/BV1dK1xBVEHF)                     |
| luci-theme-aurora      | 极光主题 0.9                 | [eamonxg/luci-theme-aurora](https://github.com/eamonxg/luci-theme-aurora)                 |
| luci-app-bandix      | Bandix流量监控 0.11                 | [timsaya/luci-app-bandix](https://github.com/timsaya/luci-app-bandix)                 |
| luci-app-rtp2httpd      |  IPTV 流媒体转发服务器                 | [stackia/rtp2httpd](https://github.com/stackia/rtp2httpd)                 |                    |
