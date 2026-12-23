# ZWRT 云编译仓库（SK-D840N / SK-D847N / HX5-9saLite / F7005MV3，ZX279133）
auto wan/lan, but cost only 软件流量卸载, not 硬件流量卸载

在 GitHub Actions 里按需编译 **fxfall/ZWRT（ImmortalWrt 25.12 + Linux 7.3，target `zte` / 子目标 `zx279133`）** 固件。
同一个仓库可选 **4 个机型**，跑之前自己勾插件，并可选集成 **有线口 WAN/LAN 盲插**。

> **固件默认网络与账号**：首启默认 LAN 地址 `192.168.2.1/24`，LuCI / SSH 用户名 `root`，密码 `root`。
> 由 `files/common/etc/uci-defaults/99-zz-zx279133-defaults` 在首次启动时写入；不会改变盲插的 WAN/LAN 端口角色。

---

## 一、这里有什么

```
.
├── .github/workflows/build.yml             # 工作流本体（手动触发）
├── configs/
│   ├── base.config                         # 公共基础项（target、squashfs、ccache、中文界面）
│   └── plugins/
│       ├── passwall-core.config            # PassWall 标准档：仅 Sing-Box 内核 / SmartDNS（不含 Xray、haproxy）
│       ├── passwall-full.config            # PassWall 全档增量：Hysteria2 / ShadowTLS / Brook
│       ├── openclash.config                # OpenClash（含 ruby 依赖；配合内置 Clash.Meta 核心）
│       ├── istore.config                   # iStore 软件中心
│       ├── adguardhome.config              # AdGuard Home
│       ├── zerotier.config                 # ZeroTier
│       ├── upnp-wol-ddns.config            # UPnP / 网络唤醒 / DDNS(Cloudflare)
│       ├── diskman.config                  # DiskMan 磁盘管理
│       ├── diag-tools.config               # ttyd 网页终端 + iperf3 / tcpdump / htop
│       └── port-blind.config               # WAN/LAN 盲插依赖的 zte-wan-ports / kmod-zte-npu
├── files/
│   ├── common/                             # 所有机型都会注入的默认配置 overlay
│   │   └── etc/uci-defaults/
│   │       └── 99-zz-zx279133-defaults    # 首启默认 LAN 192.168.2.1/24、账号 root/root
│   └── port-blind/                         # 盲插 overlay（勾 port_blind 时才注入 openwrt/files）
│       ├── usr/sbin/port-blind             # 守护进程：哪个 lan 口有上游就切成 WAN
│       ├── etc/config/portblind            # 参数：enabled / probe_timeout / ppp_extra / ...
│       ├── etc/config/network              # 4 口初始布局：lan1~3 归 br-lan，lan4 初始作 WAN，LAN 192.168.2.1
│       ├── etc/init.d/port-blind           # procd 服务
│       └── etc/uci-defaults/
│           ├── 99-port-blind               # 首次开机启用服务、补齐缺失的 wan/wan6/br-lan
│           └── 99-fw-fullcone              # 关闭 ZTE 默认 fullcone 与硬件流卸载
├── packages/
│   └── openclash-core-meta/
│       └── Makefile                        # 预编译 Clash.Meta(mihomo) aarch64 核心小包定义
└── scripts/
    ├── gen-config.sh                       # 机型 + 勾选 → .config 种子 + 期望包清单
    └── verify-config.sh                    # defconfig 后逐项断言，被裁掉就停
```

### 设计要点

- **不 fork 上游源码**：每次编译现拉 `fxfall/ZWRT@next`，仓库里只有配置、工作流和少量 overlay。
- **不允许静默缺插件**：`gen-config.sh` 生成期望清单，`verify-config.sh` 在 `make defconfig` 后逐项比对，少一项就失败。
- **OpenClash 内置核心**：勾选 OpenClash 时，把官方预编译的 `clash-linux-arm64.tar.gz` 做成 `openclash-core-meta` 包，装到 `/etc/openclash/core/clash_meta`，开机即用，不依赖路由器联网下核心。
- **盲插来自实测方案**：移植自 [MIGAO22/F7005MV3-OpenWrt-build](https://github.com/MIGAO22/F7005MV3-OpenWrt-build)。`port-blind` 只改 UCI + netifd，并调用上游 `zx279133-wan-ports` 切换端口角色；构建时还会检查脚本确实进了 rootfs。

> 盲插说明：默认初始 `lan1~lan3` 在 `br-lan`、`lan4` 为 WAN；插哪个口有上游（DHCP / PPPoE / 静态）就自动把哪个口切成 WAN，其余口归 LAN；网线换口自动跟随。**只处理有线 `lan1~lan4`**，无线和 USB 出口不参与。若你要用光口 PON 做 WAN，或不想用盲插，跑的时候把 `port_blind` 关掉即可。
>
> 盲插参数在路由器上 `/etc/config/portblind` 修改，例如关闭：`uci set portblind.global.enabled='0'; uci commit portblind; /etc/init.d/port-blind restart`；查看状态：`/usr/sbin/port-blind status`。

---

## 二、一次性准备

1. GitHub 新建一个仓库，例如 `zwrt-zx279133-build`（Public / Private 都行）。
2. 把本目录**全部内容**上传上去，务必包含隐藏的 `.github/` 和 `files/`。
   - 网页上传：先把 zip 解压；在仓库首页点 `Add file → Upload files`，把解压后的全部内容（包括 `.github` 文件夹）拖进去。
   - 如果网页拖拽总漏 `.github`，用 GitHub Desktop 或命令行：
     ```bash
     git init && git add -A && git commit -m "zwrt zx279133 cloud build"
     git branch -M main
     git remote add origin git@github.com:<你的用户名>/zwrt-zx279133-build.git
     git push -u origin main
     ```
3. 仓库 → **Settings → Actions → General → Workflow permissions** 选 **Read and write permissions**（发 Release 需要）。

依赖、工具链、feeds 全部由工作流自己装，本地什么都不用准备。

---

## 三、跑一次

仓库 → **Actions** → 左侧 **Build ZWRT Firmware** → 右上 **Run workflow** → 选机型、勾插件 → 绿色 **Run workflow**。

首次 60~100 分钟（全量工具链 + ccache 冷启动），之后命中缓存约 15~30 分钟。

### 四个机型

| 机型 (`device`) | 说明 |
|---|---|
| `skyworth_sk-d840n` | 创维 SK-D840N，无 Wi-Fi |
| `skyworth_sk-d847n` | 创维 SK-D847N，Wi-Fi 6 MT7916（自动附带无线驱动包） |
| `cmdc_hx5-9salite` | CMDC HX5-9saLite，无 Wi-Fi |
| `zte_f7005mv3` | 中兴 ZXHN F7005MV3，无 Wi-Fi（盲插原版实测机型） |

下拉里还保留 `skyworth_sk-d841n`、`star_sg350h`、`zte_g7615v2` 等其它同 target 机型。

### 输入项

| 输入 | 默认 | 说明 |
|---|---|---|
| `device` | `skyworth_sk-d840n` | 目标机型 |
| `passwall` | `standard` | `none` / `standard`（仅 Sing-Box 内核 + SmartDNS，不打包 Xray）/ `full`（再加 Hysteria2、ShadowTLS、Brook）；haproxy、NaiveProxy 默认关闭 |
| `openclash` | `true` | 集成 OpenClash，并内置 Clash.Meta 核心（不再联网下核心） |
| `istore` | `false` | iStore 软件中心（自动注入 linkease/istore 源） |
| `adguardhome` | `false` | AdGuard Home（需和 dnsmasq 让出 53 端口） |
| `zerotier` | `false` | ZeroTier 异地组网 |
| `upnp_wol_ddns` | `true` | UPnP 映射 + 网络唤醒 + DDNS(Cloudflare) |
| `diskman` | `true` | DiskMan（USB 存储分区 / 格式化 / SMART） |
| `diag_tools` | `true` | ttyd 网页终端 + iperf3 / tcpdump / htop / nano |
| `port_blind` | `true` | **WAN/LAN 有线口盲插**（端口盲插 + 关闭 fullcone/硬件流卸载） |
| `initramfs` | `true` | 同时出 `initramfs.itb`（首刷 TFTP 引导、救砖用） |
| `extra_packages` | 空 | 自由追加，空格分隔，如 `luci-app-mosdns kmod-usb-net-rndis`；前缀 `!` 表示强制排除 |
| `source_ref` | `next` | ZWRT 分支/提交，想钉死版本可填短哈希 |
| `publish_release` | `true` | 关掉就只在 Actions 留 artifact |

**内存提醒**：这些光猫都是 512MB 内存。PassWall 全套约吃 80~150MB，OpenClash 约 150~250MB；两个都编进去没问题，但**实际只启用一个**，同时开互抢 nftables 和 53 端口。日常建议 `passwall=standard` + `openclash=false`。

---

## 四、产物与刷机

Release（或 Actions artifact）里会有：

| 文件 | 用途 |
|---|---|
| `zwrt-zte-zx279133-<机型>-squashfs-sysupgrade.bin` | 正式固件，`sysupgrade` 用 |
| `zwrt-zte-zx279133-<机型>-initramfs.itb` | 内存版，TFTP 引导验证 / 救砖 |
| `sha256sums` | 校验，刷之前先对一遍 |
| `*.manifest` | 固件里装了哪些包（核对插件、`zte-wan-ports` 等） |
| `config.buildinfo` / `profiles.json` | 本次完整配置，便于复现 |

刷机前确认 `sha256sum`；首刷/救砖用 `initramfs.itb` 走 TFTP；D840N/D847N 的 `bootm` 记得带 FIT 配置号 `#conf@133`。之后升级只推 `sysupgrade.bin`，不动 bootloader 分区。

盲插首次刷入后：开机等 10~30 秒，把上级网线插到任意一个 LAN 口即可；管理地址默认 `http://192.168.2.1`，账号 `root / root`。查看状态用 `/usr/sbin/port-blind status`，日志 `logread | grep port-blind`。

---

## 五、出问题先看这几条

| 症状 | 原因 / 处理 |
|---|---|
| `verify-config.sh` 报某包被裁掉 | 包名不在当前 feeds，或依赖当前 target 不提供 |
| `make download` 失败 | 上游源偶发 403/超时，工作流带重试；重跑一次利用缓存 |
| `openclash-core-meta` 报 package version invalid | apk 要求版本号数字开头，`Makefile` 里已用 `2026.10.12` |
| 盲插没生效 | 确认跑的时候勾了 `port_blind=true`；首次刷机需重启一次；看 `/etc/config/portblind` 是否 `enabled='1'`、`/usr/sbin/port-blind status` |
| 插 lan 口后上不了网 | 先确认上游是 DHCP 还是 PPPoE：LuCI 网络 → 接口 → WAN 把协议改成对应类型（盲插不会改协议）；PPPoE 账号密码也在这里填 |
| 想用 PON 光口做 WAN | 不要勾 `port_blind`（或在设备上把 `portblind.global.enabled` 设 0 后重启服务） |
| Release 403 / 不发布 | Settings → Actions → General → Workflow permissions 改成 Read and write |

---

## 六、改成你要的样子

- **只加几个包**：不改代码，跑的时候在 `extra_packages` 写包名。
- **固化一套组合**：新建 `configs/plugins/my-set.config`，在 `scripts/gen-config.sh` 里加 `frag my-set.config` 和一个 `INPUT_xxx` 开关，在 `build.yml` 加一个 `type: boolean` 输入。
- **加新机型**：`build.yml` 的 `device.options` 加 slug（上游 `target/linux/zte/image/boards/**/*.mk` 或 `pon-onus.mk` 里的 `TARGET_DEVICES` 名），并在 `gen-config.sh` 的 `KNOWN_DEVICES` 里补上。
- **调整盲插参数默认值**：改 `files/port-blind/etc/config/portblind`（例如 `probe_timeout`、`ppp_extra`、`down_grace`）。
- **更新 Clash.Meta 核心**：改 `packages/openclash-core-meta/Makefile` 的 `PKG_VERSION`（必须数字开头，如 `2026.10.12`）和 `PKG_HASH`。

## 七、本地复现

```bash
git clone --depth=1 -b next https://github.com/fxfall/ZWRT.git zwrt && cd zwrt
./scripts/feeds update -a && ./scripts/feeds install -a
# 回到本仓库，生成种子
INPUT_DEVICE=skyworth_sk-d840n INPUT_PASSWALL=standard INPUT_OPENCLASH=true bash scripts/gen-config.sh build/seed.config
cp build/seed.config zwrt/.config && cd zwrt && make defconfig
make -j$(nproc) download && make -j$(nproc)
```

产物在 `zwrt/bin/targets/zte/zx279133/`。
