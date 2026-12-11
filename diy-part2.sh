#!/bin/bash
#
# https://github.com/P3TERX/Actions-OpenWrt
# File name: diy-part2.sh
# Description: OpenWrt DIY script part 2 (After Update feeds)
#
# Copyright (c) 2019-2024 P3TERX <https://p3terx.com>
#
# This is free software, licensed under the MIT License.
# See /LICENSE for more information.
#

# Modify default IP
sed -i 's/192.168.1.1/192.168.100.1/g' package/base-files/files/bin/config_generate

# Modify default theme
#sed -i 's/luci-theme-bootstrap/luci-theme-argon/g' feeds/luci/collections/luci/Makefile

# Modify hostname
#sed -i 's/OpenWrt/P3TERX-Router/g' package/base-files/files/bin/config_generate


# ==============================================================================
# 内存优化（RE-SS-01 / IPQ6018 / 512MB）
#
# 实测 MemTotal 395.5MB。dmesg 显示 q6@4ab00000 预留 65536 KiB 给无线基带，
# 而本机作为有线主路由使用，WiFi 完全未启用（uci show wireless 为空、
# ath11k 未加载）。以下改动永久移除 WiFi 能力，换取约 56MB 可用内存。
#
# Q6 固件实测 /lib/firmware/IPQ6018/ 共 4.3MB，8MB 区域足够 remoteproc 加载，
# 因此 q6v5_wcss 节点保持不动，只压缩预留区大小。
# ==============================================================================

# --- 1. Q6 无线基带预留 64MB -> 8MB -------------------------------------------
# ipq6018-nowifi.dtsi 把 q6_region 压到 8MB，并同步重排 q6_etr / m3_dump /
# ramoops 三个区域的地址（必须一起改，否则区域重叠）。这四个区域在
# nowifi.dtsi 中已按 8MB 布局定义好，直接替换 include 即可。
DTS="target/linux/qualcommax/dts/ipq6000-re-ss-01.dts"
if [ -f "$DTS" ]; then
	sed -i 's|#include "ipq6018.dtsi"|#include "ipq6018-nowifi.dtsi"|' "$DTS"
	# 禁用 wifi 节点（ath11k 驱动本就未编译，此处仅为防止固件被误用）
	sed -i '/^&wifi {/,/^};/ s|status = "okay";|status = "disabled";|' "$DTS"
	echo "[mem-opt] q6_region 64MB -> 8MB, wifi node disabled"
else
	echo "[mem-opt] WARNING: $DTS not found, q6 预留未优化"
fi

# 注意：保留 ipq-wifi-jdcloud_re-ss-01 固件包。remoteproc 的 q6v5_wcss 节点
# 仍会加载 /lib/firmware/IPQ6018/q6_fw.mdt，移除固件包会导致加载失败。

# --- 2. 启用 zram 压缩交换 ----------------------------------------------------
# 原固件在 eMMC 上挂 8GB swapfile，而 eMMC life_time 已达 0x0b（超设计寿命）。
# zram 走 RAM（优先级 100），热点数据不再落盘；eMMC swapfile（优先级 -2）
# 保留作兜底，只有真正溢出的冷数据才写闪存。
sed -i 's|^# CONFIG_PACKAGE_zram-swap is not set$|CONFIG_PACKAGE_zram-swap=y|' .config
sed -i 's|^# CONFIG_PACKAGE_kmod-zram is not set$|CONFIG_PACKAGE_kmod-zram=y|' .config

# zstd 压缩后端：不显式开启的话 zram_comp_algo=zstd 会在运行时静默降级为 lzo
# 注意：仓库 .config 末尾没有换行符，追加前必须先补 \n，否则新行会拼接到
# "# end of Qualcomm IPQ Options" 后面被当作注释丢弃（实测踩过）。
sed -i 's|^# CONFIG_KERNEL_ZRAM_BACKEND_ZSTD is not set$|CONFIG_KERNEL_ZRAM_BACKEND_ZSTD=y|' .config
sed -i 's|^# CONFIG_KERNEL_ZRAM_DEF_COMP_ZSTD is not set$|CONFIG_KERNEL_ZRAM_DEF_COMP_ZSTD=y|' .config
for sym in CONFIG_KERNEL_ZRAM_BACKEND_ZSTD CONFIG_KERNEL_ZRAM_DEF_COMP_ZSTD; do
	if ! grep -q "^${sym}=y$" .config; then
		[ -n "$(tail -c1 .config)" ] && echo >> .config
		echo "${sym}=y" >> .config
	fi
done
echo "[mem-opt] zram-swap enabled with zstd backend"

# --- 3. zram 运行时参数 -------------------------------------------------------
# zram-swap 默认大小 = MemTotal/2048 ≈ 225MB，对 512MB 机器过于激进。
# 固定 96MB：zstd 压缩比约 3 倍，等效 250MB+ 交换空间，压缩后实占 30~40MB。
# 优先级 100 > eMMC swapfile 的 -2，保证优先使用 zram。
mkdir -p package/base-files/files/etc/uci-defaults
cat > package/base-files/files/etc/uci-defaults/99-zram-tune <<'EOF'
uci -q set system.@system[0].zram_size_mb='96'
uci -q set system.@system[0].zram_comp_algo='zstd'
uci -q set system.@system[0].zram_priority='100'
uci -q commit system
exit 0
EOF
chmod +x package/base-files/files/etc/uci-defaults/99-zram-tune
echo "[mem-opt] zram: 96MB / zstd / prio 100"


# ==============================================================================
# MaoFan 主题（luci-theme-maofan 1.2.0）
#
# 四个包均由 kenzok8/openwrt-packages feeds 提供（见 diy-part1.sh 说明），
# 此处只需在 .config 中启用。maofan-data 依赖 ucode-mod-* 全家桶（已开启）。
# ucode-mod-socket 未启用：主题自带 maofan-stun 静态二进制作为首选探测工具，
# stun.uc 中 require('socket') 已用 try/catch 包裹，缺失不会导致崩溃。
# ==============================================================================

for pkg in luci-theme-maofan luci-app-maofan maofan-data maofan-stun; do
	# 符号可能已存在为 is not set / =m，统一改成 =y；都没有则追加
	if grep -qE "^# CONFIG_PACKAGE_${pkg} is not set$" .config; then
		sed -i "s|^# CONFIG_PACKAGE_${pkg} is not set\$|CONFIG_PACKAGE_${pkg}=y|" .config
	elif grep -qE "^CONFIG_PACKAGE_${pkg}=[ym]$" .config; then
		sed -i "s|^CONFIG_PACKAGE_${pkg}=[ym]\$|CONFIG_PACKAGE_${pkg}=y|" .config
	else
		# 仓库里的 .config 末尾没有换行符，直接 >> 会把新行拼到上一行末尾
		# （实测会产出 "# end of Qualcomm IPQ OptionsCONFIG_PACKAGE_xxx=y"，
		#  导致该符号被当作注释静默丢弃）。必须先确保末尾有换行。
		[ -n "$(tail -c1 .config)" ] && echo >> .config
		echo "CONFIG_PACKAGE_${pkg}=y" >> .config
	fi
	echo "[maofan] enable ${pkg}"
done



