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
# 分工说明：
#   包的启用/内核选项（zram-swap、kmod-zram、ZSTD 后端、maofan 四件套）
#   已直接写入仓库 .config，本脚本不再重复 sed —— 单一事实来源，便于审查。
#   本脚本只处理 .config 表达不了的两件事：
#     1. 设备树源文件修改（q6 预留、wifi 节点）
#     2. 运行时 uci 默认值（uci-defaults 文件）
#

# Modify default IP
sed -i 's/192.168.1.1/192.168.100.1/g' package/base-files/files/bin/config_generate

# Modify default theme
#sed -i 's/luci-theme-bootstrap/luci-theme-argon/g' feeds/luci/collections/luci/Makefile

# Modify hostname
#sed -i 's/OpenWrt/P3TERX-Router/g' package/base-files/files/bin/config_generate


# ==============================================================================
# 1. 设备树：Q6 无线基带预留 64MB -> 8MB（RE-SS-01 / IPQ6018 / 512MB）
#
# 实测 MemTotal 395.5MB，其中 q6@4ab00000 预留 65536 KiB 给无线基带固件。
# 本机为有线主路由，WiFi 未启用（uci show wireless 为空、ath11k 未加载）。
# 此改动永久移除 WiFi 能力，换取约 56MB 可用内存。
#
# ipq6018-nowifi.dtsi 把 q6_region 压到 8MB，并同步重排 q6_etr / m3_dump /
# ramoops 三个区域的地址（必须一起改，否则区域重叠）。这四个区域在
# nowifi.dtsi 中已按 8MB 布局定义好，直接替换 include 即可。
#
# Q6 固件实测 /lib/firmware/IPQ6018/ 共 4.3MB，8MB 区域足够 remoteproc 加载，
# 因此 q6v5_wcss 节点保持不动，ipq-wifi 固件包也保留（移除会导致加载失败）。
# ==============================================================================

DTS="target/linux/qualcommax/dts/ipq6000-re-ss-01.dts"
if [ -f "$DTS" ]; then
	sed -i 's|#include "ipq6018.dtsi"|#include "ipq6018-nowifi.dtsi"|' "$DTS"
	# 只改 &wifi 节点内的 status，不影响其余 5 处 status = "okay"
	sed -i '/^&wifi {/,/^};/ s|status = "okay";|status = "disabled";|' "$DTS"
	echo "[mem-opt] q6_region 64MB -> 8MB, wifi node disabled"
else
	echo "[mem-opt] WARNING: $DTS not found, q6 预留未优化"
fi


# ==============================================================================
# 2. zram 运行时参数
#
# zram-swap 包与 ZSTD 内核后端已在 .config 中启用（见 CONFIG_PACKAGE_zram-swap /
# CONFIG_KERNEL_ZRAM_BACKEND_ZSTD）。此处只设定运行期默认值：
#   - 大小固定 96MB：zram-swap 默认取 MemTotal/2048 ≈ 225MB，对 512MB 机器过于激进
#   - zstd 压缩比约 3 倍，等效 250MB+ 交换空间，压缩后实占 30~40MB
#   - 优先级 100 > eMMC swapfile 的 -2，保证优先使用 zram；
#     eMMC 上的 8GB swapfile 保留作兜底，只有真正溢出的冷数据才写闪存
# ==============================================================================

mkdir -p package/base-files/files/etc/uci-defaults
cat > package/base-files/files/etc/uci-defaults/99-zram-tune <<'EOF'
uci -q set system.@system[0].zram_size_mb='96'
uci -q set system.@system[0].zram_comp_algo='zstd'
uci -q set system.@system[0].zram_priority='100'
uci -q commit system
exit 0
EOF
chmod +x package/base-files/files/etc/uci-defaults/99-zram-tune
echo "[mem-opt] zram runtime: 96MB / zstd / prio 100"
