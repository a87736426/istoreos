#!/bin/bash
# diy-part2.sh — 在 feeds 安装、.config 就位后执行
# 目标：追加 M28C 设备定义到 armv8.mk、冲突修复、中文/主题/IP/扩容/BBR 首次启动配置

# 兼容两种调用位置：若当前目录不是源码根（无 target/linux），则尝试进入 openwrt
[ -d target/linux ] || { [ -d openwrt/target/linux ] && cd openwrt || true; }

# ============================================================
# 1. 追加 M28C 设备定义到 armv8.mk（若不存在）
# ============================================================
if ! grep -q 'widora_mangopi-m28c' target/linux/rockchip/image/armv8.mk; then
cat >> target/linux/rockchip/image/armv8.mk <<'EOF'

define Device/widora_mangopi-m28c
  $(Device/rk3528)
  DEVICE_VENDOR := Widora
  DEVICE_MODEL := MangoPi M28C
  DEVICE_DTS := rk3528-mangopi-m28c
  DEVICE_PACKAGES := kmod-aic8800-sdio aic8800-sdio-firmware wpad-openssl kmod-hwmon-pwmfan kmod-thermal
endef
TARGET_DEVICES += widora_mangopi-m28c
EOF
  echo "[diy2] 已追加 M28C 设备定义"
fi

# ============================================================
# 2. Golang 版本：使用 iStoreOS 原生的 Go 1.27
#    - adguardhome 0.107.79 的 go.mod 要求 go >= 1.26.6
#    - v2dat 0.1.7 的 go.mod 要求 go >= 1.27
#    原生 feed 自带 golang1.27 (1.27.1)，把 GO_DEFAULT_VERSION 设为 1.27
#    即可让 golang/host 拉 golang1.27/host，所有 Go 包统一用 1.27。
#    不要用 kenzok8/golang（会降到 1.24.13，两个包都编译失败）。
#    实际修改放在 feeds update/install 之后（见第 3 节末），避免被覆盖。
# ============================================================
GO_VER=$(grep -m1 '^GO_DEFAULT_VERSION:=' feeds/packages/lang/golang/golang-values.mk 2>/dev/null | sed 's/.*:=//')
echo "[diy2] 原生默认 Go 版本: ${GO_VER:-unknown} (将在 feeds install 后升为 1.27)"

# ============================================================
# 3. 冲突包清理（第三方源优先保留官方稳定版）
# ============================================================
for d in mosdns adguardhome luci-app-mosdns luci-app-adguardhome; do
  find feeds/kenzo feeds/small -type d -name "$d" -exec rm -rf {} + 2>/dev/null
done
# vantage tailscale 与 luci-app-tailscale 冲突，保留 vantage
find feeds/kenzo feeds/small -type d -name 'luci-app-tailscale' -exec rm -rf {} + 2>/dev/null

./scripts/feeds update -a >/dev/null 2>&1
./scripts/feeds install -a >/dev/null 2>&1

# ============================================================
# 3a. 升级默认 Go 到 1.27（须在 feeds update 之后，否则被覆盖）
#     adguardhome 需 >=1.26.6，v2dat 需 >=1.27；原生 golang1.27=1.27.1
#     golang/host 会因 GO_DEFAULT_VERSION=1.27 而拉 golang1.27/host
# ============================================================
if [ -f feeds/packages/lang/golang/golang-values.mk ]; then
  sed -i 's/^GO_DEFAULT_VERSION:=.*/GO_DEFAULT_VERSION:=1.27/' feeds/packages/lang/golang/golang-values.mk
  GO_VER=$(grep -m1 '^GO_DEFAULT_VERSION:=' feeds/packages/lang/golang/golang-values.mk | sed 's/.*:=//')
  echo "[diy2] 已将默认 Go 版本设为 ${GO_VER} (v2dat 需 >=1.27)"
else
  echo "[diy2] WARN: golang-values.mk 不存在，无法升级 Go 版本"
fi

# ============================================================
# 3b. 修复第三方源日期式版本号（APK 包管理器不接受 x.y.z-YYYYMMDD）
#     luci-theme-design: 5.8.0-20240106 -> 5.8.0，否则编译报
#     "ERROR: info field 'version' has invalid value"
# ============================================================
for _mk in $(find feeds/kenzo feeds/small -name Makefile -type f 2>/dev/null); do
  sed -i -E 's/^(PKG_VERSION:=)([0-9]+\.[0-9]+\.[0-9]+)-[0-9]{8}(-[a-z0-9]+)?$/\1\2\3/' "$_mk" 2>/dev/null || true
done
echo "[diy2] 已修复第三方源日期式版本号 (含 luci-theme-design)"

# ============================================================
# 4. 默认主题 / LAN IP / 中文
# ============================================================
# 默认主题设为 Design（Argon 仍编入，可在后台切换）
sed -i 's/luci-theme-bootstrap/luci-theme-design/g' feeds/luci/collections/luci/Makefile 2>/dev/null || true
# 默认 LAN IP
sed -i 's/192\.168\.1\.1/192.168.6.1/g' package/base-files/files/bin/config_generate 2>/dev/null || true
# 默认时区
sed -i "s/'UTC'/'CST-8'/g" package/base-files/files/bin/config_generate 2>/dev/null || true

# ============================================================
# 5. 首次启动配置脚本（中文 / Wi-Fi / BBR / 分区扩容）
# ============================================================
mkdir -p files/etc/uci-defaults files/usr/sbin files/etc/init.d

cat > files/etc/uci-defaults/99-m28c-custom <<'EOF'
#!/bin/sh
# 首次启动：语言、时区、Wi-Fi、BBR、主题
uci set luci.main.lang='zh_cn'
uci set luci.main.mediaurlbase='/luci-static/design'
uci commit luci

uci set system.@system[0].timezone='CST-8'
uci set system.@system[0].zonename='Asia/Shanghai'
uci commit system

# 开启 Wi-Fi（AIC8800 通常为 wifi-device[0]）
uci set wireless.@wifi-device[0].disabled='0'
uci set wireless.@wifi-device[0].country='CN'
uci set wireless.@wifi-iface[0].ssid='M28C_5G'
uci set wireless.@wifi-iface[0].key='password123'
uci set wireless.@wifi-iface[0].encryption='psk2'
uci commit wireless

# BBR 拥塞控制（fq + bbr）永久生效
cat >> /etc/sysctl.conf <<'SYS'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
SYS

exit 0
EOF
chmod +x files/etc/uci-defaults/99-m28c-custom

# 分区扩容脚本（首次启动把 rootfs 扩到 eMMC 末尾）
cat > files/usr/sbin/m28c-growroot <<'EOF'
#!/bin/sh
# 扩展 overlay 分区到 eMMC 末尾（仅首次，成功后打标记）
[ -f /etc/.m28c_grown ] && exit 0
DEV="$(findmnt -n -o SOURCE /overlay 2>/dev/null | sed 's/\[.*//')"
case "$DEV" in
  /dev/mmcblk*p*) DISK="/dev/$(echo "$DEV" | sed -E 's/(mmcblk[0-9]+)p[0-9]+/\1/')"; PN="$(echo "$DEV" | sed -E 's/.*p([0-9]+)/\1/')" ;;
  *) exit 0 ;;
esac
command -v sgdisk >/dev/null 2>&1 || exit 0
LAST=$(sgdisk -E "$DISK" 2>/dev/null) || exit 0
sgdisk -d "$PN" -n "$PN:0:$LAST" -c "$PN:rootfs_data" "$DISK" >/dev/null 2>&1 || exit 0
partx -u "$DISK" >/dev/null 2>&1
resize2fs "$DEV" >/dev/null 2>&1
touch /etc/.m28c_grown
EOF
chmod +x files/usr/sbin/m28c-growroot

cat > files/etc/init.d/m28c-growroot <<'EOF'
#!/bin/sh /etc/rc.common
START=99
start() {
  /usr/sbin/m28c-growroot >/dev/null 2>&1
}
EOF
chmod +x files/etc/init.d/m28c-growroot
ln -sf ../init.d/m28c-growroot files/etc/rc.d/S99m28c-growroot 2>/dev/null || true

echo "[diy2] M28C 设备定义/主题/中文/Wi-Fi/BBR/扩容 配置完成"
