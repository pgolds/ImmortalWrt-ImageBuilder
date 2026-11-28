# tutuicmptunnel kmod

在以下 **24.10** workflow 中新增了默认勾选的 `enable_tutuicmptunnel`：

| Workflow | 机型 | 构建方式 |
| --- | --- | --- |
| Build 24.10.x Wireless Router | `redmi_ax6` / `redmi_ax6-stock` | `24.10.6`、`qualcommax/ipq807x` SDK |
| Build 24.10.x RaspBerryPi | `rpi-4` | 所选 `luci_version`、`bcm27xx/bcm2711` SDK |
| Build 24.10.x N1 | N1 | 所选 `luci_version` 的 `armsr/armv8` SDK 构建用户工具；Flippy 源码同时构建内核与模块 |

其他 profile 不集成；关闭此选项沿用原构建流程。本次未修改 25.12/APK workflow。

## 固件内容

- `tutuicmptunnel` 用户工具：`ktuctl`、`tuctl_server`、`tuctl_client`。
- `tutuicmptunnel.ko` 内核模块及开机自动加载配置。
- 上游默认的内置 tucrypto 构建，不切换到 libsodium。

不自动创建隧道或添加防火墙规则。上游没有提供 LuCI 页面，本次也未添加。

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
```

SDK 校验下载文件的 SHA-256；ImageBuilder 安装 SDK kmod 时保留内核依赖检查。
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
- [Flippy 内核配置与构建脚本](https://github.com/unifreq/arm64-kernel-configs)
- [N1 打包脚本](https://github.com/unifreq/openwrt_packit/blob/master/mk_s905d_n1.sh)
- [Flippy 模块、boot、DTB 和 headers 打包格式](https://github.com/unifreq/arm64-kernel-configs/blob/main/kernel_scripts/post-kernel.sh)
