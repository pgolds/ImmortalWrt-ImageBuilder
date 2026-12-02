# tutuicmptunnel kmod

以下 workflow 提供默认勾选的 `enable_tutuicmptunnel`：

| Workflow | 机型 | 构建方式 |
| --- | --- | --- |
| Build 24.10.x Wireless Router | `redmi_ax6` / `redmi_ax6-stock` | `24.10.6`、`qualcommax/ipq807x` SDK |
| Build 25.12.x Wireless Router | `redmi_ax6` / `redmi_ax6-stock` | `25.12.2`、`qualcommax/ipq807x` SDK，生成 APK |
| Build 24.10.x RaspBerryPi | `rpi-4` | 所选 `luci_version`、`bcm27xx/bcm2711` SDK |
| Build 24.10.x N1 | N1 | 所选 `luci_version` 的 `armsr/armv8` SDK 构建用户工具；Flippy 源码同时构建内核与模块 |

其他 profile 不集成；关闭此选项沿用原构建流程。
N1 和 RPi 4 目前仍只有 24.10 workflow，本次未新增这两种设备的 25.x 构建入口。

## 25.12 APK

25.12 无线 workflow 的 SDK 版本与现有 ImageBuilder 的 `25.12.2` 标签一致。
SDK 必须启用 `CONFIG_USE_APK=y`，编译输出为 `tutuicmptunnel-<版本>.apk`
和 `kmod-tutuicmptunnel-<版本>.apk`，同时构建 `luci-app-tutuicmptunnel` APK；
不会重命名或复用 24.10 IPK。
以后升级该 workflow 的 AX6 ImageBuilder 版本时，需同步修改 SDK 步骤的版本。

使用 ImageBuilder 自带的本地 APK 仓库索引与签名流程，不关闭签名或内核依赖检查。
APK 在 `apk-prepare-packages.sh` 清理包目录后注入；缺少任一包或存在多个候选时直接失败。

## 固件内容

- `tutuicmptunnel` 用户工具：`ktuctl`、`tuctl_server`、`tuctl_client`。
- `tutuicmptunnel.ko` 内核模块及开机自动加载配置。
- 上游默认的内置 tucrypto 构建，不切换到 libsodium。
- `luci-app-tutuicmptunnel`，含简体中文界面和 UCI 启停服务。

不自动创建隧道或添加防火墙规则。管理页面默认不启用转发。

## LuCI 管理

入口：**服务 → tutuicmptunnel**，包含配置、状态两个页面。
与 `enable_tutuicmptunnel` 共用构建开关，不新增 workflow 输入。
24.10 接入 N1、AX6、RPi 4；25.12 仅 AX6。

统一管理两个后端：

| 后端 | 控制工具 | 加载方式 | XOR |
| --- | --- | --- | --- |
| kmod | `ktuctl` | `modprobe tutuicmptunnel` | 可选，2–128 个十六进制字符，长度为偶数 |
| eBPF | `tuctl` | `tuctl load iface <设备>` | 不支持 |

这里的“用户态版”实际是用户态工具配置 eBPF，并非一个常驻转发进程。
两个控制工具执行后即退出，页面显示的是配置是否应用及后端状态，不以进程数判断运行，
也不把“配置已应用”当作端到端连通性检测。

现有四条 workflow 继续安装 **kmod 后端**；没有额外编译 eBPF 工具或修改内核的
BPF/BTF/kprobe 配置。eBPF 管理适用于已经具备上游所需内核功能且装好 `tuctl`
及其依赖的固件；仅安装 LuCI 包不会让普通内核自动支持 eBPF。
LuCI 包不强制依赖任一后端，以免 eBPF 用户被迫安装 kmod。

配置方式：

1. 选择后端、客户端或服务端角色、实际承载流量的网络设备，例如 `eth0` 或 `pppoe-wan`。
2. 添加节点，设置 UID、对端地址、UDP 目标端口；客户端和服务端的 UID 一致。
3. 服务端节点的“对端地址”是**客户端的公网来源地址**，不是本地 UDP 服务地址；
   客户端节点的“对端地址”才是服务端地址。
4. kmod 可选 XOR，两端需一致；这只是混淆，不能替代上层加密。
5. 勾选启用并保存应用，在状态页检查实际配置与日志。

与 udp2raw 不同，这两个后端直接转换选定网络设备上的 UDP/ICMP 包，
不会创建 `127.0.0.1:本地端口` 的转发监听器。上层客户端仍访问服务端 IP 与 UDP
目标端口，后端将匹配流量转成 ICMP。需自行按上游说明设置 ICMP/ICMPv6 与后端
UDP 服务的防火墙策略，插件不自动修改防火墙、路由或 MTU。

角色是全局的，不能在同一个后端中让某些节点作为客户端、另一些作为服务端。
服务端 UID 不得重复；客户端同一 UID/地址或同一地址/UDP 端口不能重复。
首版管理静态节点，不启动 `tuctl_server`、自动注册或 IP 变化同步服务。
域名在应用配置时由控制工具解析，地址变化后需要重新应用。
接口重建（例如 PPPoE 重拨）后也应检查状态并重新应用。

**后端由本插件独占管理。** kmod 启用或重配时会卸载并重新加载模块，
清除旧节点和会话；不要与手工 `ktuctl` 脚本或 `tuctl_server` 同时管理同一模块。
eBPF 检测到未由插件记录的运行配置时会拒绝接管，需先由管理员卸载。
停用时 kmod 卸载整个模块，而非仅清空接口白名单（上游空白名单意味着允许全部接口）。
eBPF 按运行时记录的旧接口卸载，避免修改 UCI 后卸载错设备。
卸载失败会保留记录并返回错误，不能据此认为转发已停止。

UCI 位于 `/etc/config/tutuicmptunnel`，运行记录和最近日志位于
`/var/run/tutuicmptunnel/`。配置和运行目录限制为 root 访问。
配置默认关闭，但 init 服务随固件开机执行；启用后的配置在重启时自动应用。
手工安装包后可执行：

```sh
/etc/init.d/tutuicmptunnel enable
/etc/init.d/tutuicmptunnel start
/etc/init.d/tutuicmptunnel reload
/etc/init.d/tutuicmptunnel stop
/etc/init.d/tutuicmptunnel status
```

`status` 输出 JSON，无活动配置时返回非零；它不是进程守护服务。
服务使用 procd 的 UCI 重载触发器，不用空转进程伪造运行状态。
RPC 只读权限只能访问状态；写权限才允许启停及更改 UCI，不开放任意 shell 执行。

## N1 的区别

启用时不能选择 `skip_imagebuilder`，两者同时选择会在开始编译前报错。

按照 `openwrt_kernel` 的精确版本，在对应 `unifreq/linux-<系列>.y`
仓库的 Makefile 历史中定位版本提交，不会静默改用最新内核。找不到时直接失败。
以 `unifreq/arm64-kernel-configs` 中该系列最新的配置为模板，
经 `olddefconfig` 适配所选源码，并使用 GCC 交叉编译。
重编后的内核版本后缀为 `-flippy-tutu+`，不冒充原来的预编译内核。

内核、全部内核模块、DTB 和 initramfs 一起生成；自定义模块使用同一内核构建目录
和符号表编译，并检查 vermagic。使用 arm64 Debian 容器和 initramfs-tools
生成新 initramfs，不复用旧内核的 initrd。

构建结果预置到 `/opt/kernel/stable/<版本>/`，现有 Flippy action
使用该本地目录，继续执行原来的 N1 镜像打包。模块在这个目录的
`modules-*.tar.gz` 中，而不是放在会被打包器排除的 rootfs 模块目录。
N1 用户工具 IPK 去除 armsr SDK kmod 依赖，避免引入不匹配的内核包。

同一轮 SDK 构建中解析并固定 tutuicmptunnel 源码提交，N1 模块复用这份源码。
`tutuicmptunnel-packages/build-info.txt` 记录 SDK 版本、软件包及模块源码提交，
N1 还记录内核和配置提交。该文件保留在本次 runner 工作目录中。

首次完整 N1 编译明显慢于原来的 ImageBuilder 打包；不同旧内核是否能编译当前
上游模块仍受上游兼容性限制。脚本不会强制忽略 ABI 检查或在失败时回退到旧模块。

## 验证

本地逻辑测试：

```bash
bash tests/tutuicmptunnel.sh
bash tests/n1-tutuicmptunnel.sh
bash tests/tutuicmptunnel-service.sh
node tests/tutuicmptunnel-luci.js
```

SDK 校验下载文件的 SHA-256；ImageBuilder 安装 SDK kmod 时保留内核依赖检查。
逻辑测试涵盖 24.10 IPK 和 25.12 APK、格式隔离、缺包及错误 SDK 配置；
SDK 下载、编译过程使用模拟，不代表已完成 25.12 的真实交叉编译。
服务测试模拟 UCI 和控制工具，覆盖角色、XOR 校验、重复节点、旧接口清理、
后端切换、无效配置保留旧运行状态及失败处理。LuCI 测试模拟框架，
覆盖表单验证、启停按钮、轮询错误、只读权限和 ACL；不代替真实浏览器及设备验证。
N1 检查源代码版本、模块 vermagic、模块归档内容和内核包 SHA-256。
完整编译、设备启动和隧道连通性需要在 GitHub Actions 和实际设备上验证。

设备刷入后可检查：

```sh
uname -r
lsmod | grep tutuicmptunnel
command -v ktuctl tuctl_server tuctl_client
dmesg | grep -i tutu
```

## 上游依据

- [OpenWrt 软件包构建说明及 Makefile](https://github.com/hrimfaxi/openwrt-tutuicmptunnel-kmod)
- [模块及用户工具源码](https://github.com/hrimfaxi/tutuicmptunnel-kmod)
- [ImmortalWrt SDK 内核构建文件清单](https://github.com/immortalwrt/immortalwrt/blob/openwrt-24.10/target/sdk/Makefile)
- [25.12 APK 命名与打包规则](https://github.com/immortalwrt/immortalwrt/blob/openwrt-25.12/include/package-pack.mk)
- [25.12 ImageBuilder 本地 APK 索引、签名与安装流程](https://github.com/immortalwrt/immortalwrt/blob/openwrt-25.12/target/imagebuilder/files/Makefile)
- [Flippy 内核配置与构建脚本](https://github.com/unifreq/arm64-kernel-configs)
- [N1 打包脚本](https://github.com/unifreq/openwrt_packit/blob/master/mk_s905d_n1.sh)
- [Flippy 模块、boot、DTB 和 headers 打包格式](https://github.com/unifreq/arm64-kernel-configs/blob/main/kernel_scripts/post-kernel.sh)
