# iStoreOS M28C 定制固件编译

基于 `a87736426/istoreos`（istoreos-25.12，内核 6.12），为 **Widora MangoPi M28C**（RK3528 5G CPE）定制的固件编译配置。

## 为什么能编译 M28C

istoreos 原有完整的 RK3528 系列支持（M28K/H28K/E20C/E24C/Sige1 等），但缺 M28C 设备定义。本配置做了最小移植：

- **内核设备树** `target/linux/rockchip/dts/rk3528/rk3528-mangopi-m28c.dts`
  - 基于同厂 M28K DTS 派生，增加：AIC8800 Wi-Fi 6、5G 模组电源/复位 GPIO 导出、PWM 风扇（pwm3）+ 内核温控曲线。
- **AIC8800 驱动** `package/kernel/aic8800/`
  - 从 ImmortalWrt 移植，含内核 6.15/6.16 API 适配补丁（兼容 6.12）。
- **设备 profile** 由 diy-part2.sh 追加到 `armv8.mk`（`widora_mangopi-m28c`）。
- **U-Boot**：沿用设备原厂 U-Boot（sysupgrade 镜像不覆盖 U-Boot，避免变砖）。

## 已集成组件

| 需求 | 实现 |
|---|---|
| M28C 固件 | `widora_mangopi-m28c` profile |
| QModem | `qmodem` + `luci-app-qmodem-next` + 中文包，FUjr/QModem 源 |
| Wi-Fi 6 | `kmod-aic8800-sdio` + 固件，首次启动开启，SSID `M28C_5G`/`password123` |
| PWM 风扇 | `kmod-hwmon-pwmfan` + DTS 温控曲线（38℃起转，68℃满载） |
| Tailscale | `tailscale` + `luci-app-vantage-tailscale` 管理界面 |
| BBR | `kmod-tcp-bbr`，首次启动写 sysctl（fq + bbr） |
| 双主题 | Argon + Design，默认 Design，后台可切换 |
| ttyd | `ttyd` + `luci-app-ttyd` |
| 分区扩容 | parted + sgdisk + resize2fs，开机自启扩容脚本 |
| 中文后台 | `luci-i18n-base-zh-cn` + `CONFIG_LUCI_LANG_zh_Hans` + 首次启动设置 |

默认 LAN：`192.168.6.1`

## 文件结构

```
.config                                   完整编译配置
diy-part1.sh                              追加 feeds 源（kenzo/small/QModem）
diy-part2.sh                              追加 M28C 设备定义、冲突修复、中文/主题/Wi-Fi/BBR/扩容
.github/workflows/build-m28c.yml           Actions 编译工作流
target/.../rk3528-mangopi-m28c.dts        M28C 内核设备树
package/kernel/aic8800/                    AIC8800 Wi-Fi 6 驱动 + 补丁
```

## 使用

工作流已推送到仓库，触发方式：

- GitHub 仓库 → Actions → **Build iStoreOS M28C Firmware** → Run workflow

编译约 1–3 小时。成功后固件发布到 Releases，下载 `...widora_mangopi-m28c-squashfs-sysupgrade.img.gz`。

## 风险提示

- 这是内核级移植，首次编译可能因包符号/DTS 细节失败，需按日志迭代修复。
- 刷机前请备份原厂固件；sysupgrade 不覆盖 U-Boot，但仍有变砖风险，务必确认设备为 M28C（RK3528）。

## 换电脑后如何续编（重要）

编译全在 GitHub Actions 云端，**换电脑不影响正在运行的编译**。本仓库已包含全部配置，新电脑只需：

```bash
git clone -b istoreos-25.12 https://github.com/a87736426/istoreos.git
cd istoreos
# 配置文件已在仓库对应路径：.config / diy-part1.sh / diy-part2.sh /
# .github/workflows/build-m28c.yml / target/.../rk3528-mangopi-m28c.dts / package/kernel/aic8800/
```

查看编译结果：仓库 → Actions → 最新 **Build iStoreOS M28C Firmware** → 点进 run 看各步骤。
成功固件在 Releases（tag `m28c-*`）。

### 若编译失败，按日志定位（附历史诊断）

| 步骤 | 错误 | 修复 |
|---|---|---|
| Load custom configuration | `diy-part2.sh: Permission denied` | workflow 里 `cp` 后对 openwrt 内副本 `chmod +x` |
| Load custom configuration | `cd: openwrt: No such file` | diy-part2.sh 开头改为兼容当前目录已是源码根 |
| Compile firmware | `ERROR: info field 'version' has invalid value`（luci-theme-design 5.8.0-20240106） | diy-part2.sh 加 sed 把 `x.y.z-YYYYMMDD` 改为 `x.y.z`（**已修复并推送**） |

已确认：`target/linux compile` 成功、内核 6.12.112 模块齐全、**M28C DTS 无 dtc 错误**；aic8800/adguardhome 首次 download 网络抖动经 `make -j1` 重试可过。递归依赖（fchomo/homeproxy 等）是非致命警告。

拉取失败日志的方法（需一个有 repo 权限的 PAT）：
```bash
# 列出 run 的 job，找失败步骤
curl -H "Authorization: Bearer $TOKEN" \
  https://api.github.com/repos/a87736426/istoreos/actions/runs/<RUN_ID>/jobs
# 下载 job 日志（返回 zip 或纯文本）
curl -L -H "Authorization: Bearer $TOKEN" \
  https://api.github.com/repos/a87736426/istoreos/actions/jobs/<JOB_ID>/logs -o joblog.tmp
```
把日志拖给我即可继续定位修复。当前版本的关键修复（版本号 sed）已在仓库最新提交中，无需重做。
