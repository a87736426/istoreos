#!/bin/bash
# diy-part1.sh — 在 clone 源码后、feeds update 前执行
# 目标：追加第三方 feeds 源（主题/QModem/常用插件）

# Kenzo / Small 源：Argon、Design 主题、argon-config、常用插件
echo 'src-git kenzo https://github.com/kenzok8/openwrt-packages' >> feeds.conf.default
echo 'src-git small https://github.com/kenzok8/small' >> feeds.conf.default

# QModem（Next）5G 模块管理插件源
echo 'src-git qmodem https://github.com/FUjr/QModem.git;main' >> feeds.conf.default

echo "[diy-part1] feeds.conf.default 已更新:"
tail -n 8 feeds.conf.default
