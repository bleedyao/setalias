#!/bin/bash

# Terminal 应用崩溃修复脚本
# 使用方法: ./fix_terminal.sh

echo "========================================="
echo "   Terminal 应用崩溃修复工具"
echo "========================================="
echo ""

# 颜色定义
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 备份目录
BACKUP_DIR="$HOME/Desktop/Terminal_Backup_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BACKUP_DIR"

echo -e "${BLUE}步骤 1: 备份 Terminal 相关文件...${NC}"
echo ""

# 备份保存的窗口状态
if [ -d "$HOME/Library/Saved Application State/com.apple.Terminal.savedState" ]; then
    echo -e "${YELLOW}  - 备份窗口状态文件...${NC}"
    cp -R "$HOME/Library/Saved Application State/com.apple.Terminal.savedState" "$BACKUP_DIR/" 2>/dev/null || true
fi

# 备份偏好设置
if [ -f "$HOME/Library/Preferences/com.apple.Terminal.plist" ]; then
    echo -e "${YELLOW}  - 备份偏好设置文件...${NC}"
    cp "$HOME/Library/Preferences/com.apple.Terminal.plist" "$BACKUP_DIR/" 2>/dev/null || true
fi

echo -e "${GREEN}  ✅ 备份完成: $BACKUP_DIR${NC}"
echo ""

echo -e "${BLUE}步骤 2: 清理损坏的 Terminal 配置文件...${NC}"
echo ""

# 删除保存的窗口状态（这是导致崩溃的主要原因）
if [ -d "$HOME/Library/Saved Application State/com.apple.Terminal.savedState" ]; then
    echo -e "${YELLOW}  - 删除窗口状态文件...${NC}"
    rm -rf "$HOME/Library/Saved Application State/com.apple.Terminal.savedState"
    echo -e "${GREEN}    ✅ 已删除${NC}"
fi

# 删除偏好设置文件
if [ -f "$HOME/Library/Preferences/com.apple.Terminal.plist" ]; then
    echo -e "${YELLOW}  - 删除偏好设置文件...${NC}"
    rm -f "$HOME/Library/Preferences/com.apple.Terminal.plist"
    echo -e "${GREEN}    ✅ 已删除${NC}"
fi

# 删除缓存（如果存在）
if [ -d "$HOME/Library/Caches/com.apple.Terminal" ]; then
    echo -e "${YELLOW}  - 删除缓存文件...${NC}"
    rm -rf "$HOME/Library/Caches/com.apple.Terminal"
    echo -e "${GREEN}    ✅ 已删除${NC}"
fi

echo ""
echo -e "${GREEN}=========================================${NC}"
echo -e "${GREEN}   清理完成！${NC}"
echo -e "${GREEN}=========================================${NC}"
echo ""
echo -e "${BLUE}下一步操作：${NC}"
echo ""
echo "1. 强制退出所有 Terminal 进程（如果还有残留）："
echo -e "   ${YELLOW}killall Terminal 2>/dev/null || true${NC}"
echo ""
echo "2. 重新启动 Terminal 应用"
echo ""
echo "3. Terminal 将使用默认设置启动（窗口状态已重置）"
echo ""
echo -e "${YELLOW}注意：所有备份文件已保存到：${NC}"
echo -e "${YELLOW}   $BACKUP_DIR${NC}"
echo ""
read -p "是否现在强制退出 Terminal 进程并尝试重启？(y/n) " -n 1 -r
echo ""
if [[ $REPLY =~ ^[Yy]$ ]]; then
    echo ""
    echo -e "${BLUE}正在强制退出 Terminal 进程...${NC}"
    killall Terminal 2>/dev/null || true
    sleep 1
    
    echo -e "${BLUE}正在启动 Terminal...${NC}"
    open -a Terminal
    
    echo ""
    echo -e "${GREEN}✅ Terminal 已启动！${NC}"
    echo ""
else
    echo ""
    echo -e "${YELLOW}请手动重启 Terminal 应用${NC}"
fi

