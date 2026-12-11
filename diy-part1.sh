#!/bin/bash
#
# https://github.com/P3TERX/Actions-OpenWrt
# File name: diy-part1.sh
# Description: OpenWrt DIY script part 1 (Before Update feeds)
#
# Copyright (c) 2019-2024 P3TERX <https://p3terx.com>
#
# This is free software, licensed under the MIT License.
# See /LICENSE for more information.
#

# Uncomment a feed source
#sed -i 's/^#\(.*helloworld\)/\1/' feeds.conf.default

# Add a feed source
sed -i '1i src-git kenzo https://github.com/kenzok8/openwrt-packages' feeds.conf.default
sed -i '2i src-git small https://github.com/kenzok8/small' feeds.conf.default

# Add git repository
git clone --depth 1 --branch master https://github.com/muink/luci-app-netspeedtest.git package/external/luci-app-netspeedtest

git clone --depth 1 --branch main https://github.com/WNotCoder/luci-app-ap-modem.git package/external/luci-app-ap-modem

# --- MaoFan 主题（luci-theme-maofan 1.2.0）-------------------------------------
# 已核实：kenzok8/openwrt-packages 源中已收录全部四个包
# （luci-theme-maofan / luci-app-maofan / maofan-data / maofan-stun），
# 版本 1.2.0 与上游 huladabang/luci-theme-maofan main 分支完全一致（逐文件 diff 无差异）。
# 因此无需额外 clone，直接走 feeds 即可，避免与 feeds 中的同名包冲突。
#
# 若日后 kenzok8 源更新滞后，可注释上面的 feeds 方案，改用下面的上游直取：
# MAOFAN_REF="v1.2.0"   # 或 main
# git clone --depth 1 --branch "$MAOFAN_REF" \
#     https://github.com/huladabang/luci-theme-maofan.git /tmp/maofan-src || exit 1
# for p in luci-theme-maofan luci-app-maofan maofan-data maofan-stun; do
#     rm -rf "package/external/$p"
#     cp -r "/tmp/maofan-src/packages/$p" "package/external/$p"
# done
# rm -rf /tmp/maofan-src
