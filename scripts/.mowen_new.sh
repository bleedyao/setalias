#!/bin/bash

# MOWEN API 交互式 Shell
# 使用方法: ./mowen_new.sh

# 颜色定义
GREEN='\033[0;32m'
BLUE='\033[0;34m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# 检查是否设置了 API Key
if [ -z "$MOWEN_API_KEY" ]; then
    echo -e "${RED}错误: 未设置 MOWEN_API_KEY 环境变量${NC}"
    echo "请先设置: export MOWEN_API_KEY='your_api_key'"
    exit 1
fi

# API 配置
API_BASE_URL="https://open.mowen.cn"
API_ENDPOINT="${API_BASE_URL}/api/open/api/v1/note/create"

echo -e "${BLUE}================================${NC}"
echo -e "${BLUE}   MOWEN API 交互式 Shell${NC}"
echo -e "${BLUE}================================${NC}"
echo -e "${YELLOW}输入你的消息,可以多行输入${NC}"
echo -e "${YELLOW}输入 'ok' 后按回车提交${NC}"
echo -e "${YELLOW}输入 'quit' 或 'exit' 退出${NC}"
echo -e "${BLUE}================================${NC}\n"

# 使用 Python 构建 JSON 请求体（使用临时文件处理长文本）
build_json_payload() {
    local input_file="$1"
    local output_file="$2"
    
    python3 - "$input_file" "$output_file" <<'PYTHON_SCRIPT'
import json
import sys

try:
    # 检查参数
    if len(sys.argv) < 3:
        sys.stderr.write("Error: Missing arguments\n")
        sys.exit(1)
    
    input_file = sys.argv[1]
    output_file = sys.argv[2]
    
    # 从文件读取文本（避免命令行参数长度限制）
    with open(input_file, 'r', encoding='utf-8') as f:
        text = f.read()
    
    # 将文本按行分割，保留所有换行
    lines = text.split('\n')
    # 移除最后一个空行（如果有）
    if lines and lines[-1] == '':
        lines = lines[:-1]
    
    # 每一行都成为一个独立的段落（简化输入，每次回车就是新段落）
    paragraphs = []
    for line in lines:
        # 每一行（包括空行）都作为一个独立的段落
        paragraphs.append([line])
    
    # 如果没有段落，创建一个空段落
    if not paragraphs:
        paragraphs = [[]]
    
    # 构建段落节点
    invite_link_url = 'https://note.mowen.cn/note/vip?inviteCode=V-ODWSX6COJR'
    
    content_nodes = []
    total_paras = len(paragraphs)
    
    for idx, para_lines in enumerate(paragraphs):
        # 现在每行都是独立段落，para_lines 只包含一行
        line = para_lines[0] if para_lines else ''
        
        # 检查是否包含链接标记
        if 'LINK_START' in line and 'LINK_END' in line:
            try:
                # 分割链接前后的文本
                parts = line.split('LINK_START', 1)  # 最多分割一次
                before_link = parts[0] if parts else ''
                
                if len(parts) > 1 and parts[1]:
                    link_parts = parts[1].split('LINK_END', 1)  # 最多分割一次
                    link_text = link_parts[0] if link_parts and len(link_parts) > 0 else ''
                    after_link = link_parts[1] if len(link_parts) > 1 else ''
                    
                    # 构建文本节点数组
                    text_nodes = []
                    
                    # 添加链接前的文本
                    if before_link:
                        text_nodes.append({'type': 'text', 'text': before_link})
                    
                    # 添加链接文本节点（带 link marks）
                    if link_text:
                        text_nodes.append({
                            'type': 'text',
                            'text': link_text,
                            'marks': [
                                {
                                    'type': 'link',
                                    'attrs': {
                                        'href': invite_link_url
                                    }
                                }
                            ]
                        })
                    
                    # 添加链接后的文本
                    if after_link:
                        text_nodes.append({'type': 'text', 'text': after_link})
                    
                    # 如果没有文本节点，创建一个空节点
                    if not text_nodes:
                        text_nodes = [{'type': 'text', 'text': ''}]
                else:
                    # 格式错误，直接添加原始文本
                    text_nodes = [{'type': 'text', 'text': line}]
            except Exception as e:
                # 处理链接时出错，直接添加原始文本
                text_nodes = [{'type': 'text', 'text': line}]
        else:
            # 普通行，直接添加为文本节点
            text_nodes = [{'type': 'text', 'text': line}]
        
        # 判断是否为空段落
        is_empty = not line.strip() if line else True
        
        # 创建段落节点
        content_nodes.append({
            'type': 'paragraph',
            'content': text_nodes
        })
        
        # 如果不是最后一个段落，且当前段落不是空段落，在段落后添加一个空段落（用于间距）
        if idx < total_paras - 1 and not is_empty:
            # 检查下一个段落是否为空
            next_line = paragraphs[idx + 1][0] if idx + 1 < total_paras and paragraphs[idx + 1] else ''
            next_is_empty = not next_line.strip() if next_line else True
            
            # 检查是否是日期段落（包含📅）和广告段落（包含💡）相邻的情况
            # 如果日期和广告相邻，不添加空段落，让它们紧凑在一起
            is_date_line = '📅' in line
            is_adv_line = '💡' in (next_line if next_line else '')
            
            # 只有当下一个段落不是空段落，且不是日期和广告相邻的情况时，才添加空段落
            if not next_is_empty and not (is_date_line and is_adv_line):
                content_nodes.append({
                    'type': 'paragraph',
                    'content': [{'type': 'text', 'text': ''}]
                })
    
    payload = {
        'body': {
            'type': 'doc',
            'content': content_nodes
        },
        'settings': {
            'autoPublish': True,
            'tags': []
        }
    }
    
    # 将 JSON 写入输出文件
    with open(output_file, 'w', encoding='utf-8') as f:
        json.dump(payload, f, ensure_ascii=False)
except Exception as e:
    import traceback
    sys.stderr.write(f"Error: {e}\n")
    sys.stderr.write(traceback.format_exc())
    sys.exit(1)
PYTHON_SCRIPT
}

# 主循环
while true; do
    echo -e "${GREEN}你 >${NC} "
    
    # 读取多行输入（启用行编辑功能，支持退格删除）
    user_input=""
    should_submit=false
    
    while IFS= read -e -r line; do
        # 检查退出命令
        if [[ "$line" == "quit" ]] || [[ "$line" == "exit" ]]; then
            echo -e "\n${BLUE}再见!${NC}"
            exit 0
        fi
        
        # 检查是否输入 ok 提交
        if [[ "$line" == "ok" ]]; then
            should_submit=true
            break
        fi
        
        # 累积输入
        if [ -z "$user_input" ]; then
            user_input="$line"
        else
            user_input="$user_input"$'\n'"$line"
        fi
    done
    
    # 如果输入为空且没有标记提交,继续下一轮
    if [ -z "$user_input" ] && [ "$should_submit" = false ]; then
        continue
    fi
    
    # 如果标记了提交但内容为空，也跳过
    if [ -z "$user_input" ] && [ "$should_submit" = true ]; then
        echo -e "${YELLOW}提示: 内容为空，跳过提交${NC}\n"
        continue
    fi
    
    # 获取当前日期（中文格式）
    current_date=$(date '+%Y年%-m月%-d日')
    week_day=$(date '+%u')
    case $week_day in
        1) week_name="周一" ;;
        2) week_name="周二" ;;
        3) week_name="周三" ;;
        4) week_name="周四" ;;
        5) week_name="周五" ;;
        6) week_name="周六" ;;
        7) week_name="周日" ;;
    esac
    
    # 在内容底部添加日期和广告（添加适当的换行，确保格式清晰）
    # 使用特殊标记来标识链接，稍后在 Python 脚本中处理为 link marks
    # 格式：--- 前空一行，--- 后空一行；日期与广告之间只换行，不空行
    user_input="$user_input"$'\n'$'\n'"---"$'\n'$'\n'"📅 ${current_date}${week_name}"$'\n'"💡 欢迎使用LINK_START我的邀请码LINK_END购买会员。"
    
    echo -e "\n${BLUE}正在发送请求...${NC}\n"
    
    # 创建临时文件存储输入文本和 JSON（避免长文本导致的问题）
    temp_input_file=$(mktemp)
    temp_json_file=$(mktemp)
    
    # 设置临时文件权限（确保可读写）
    chmod 600 "$temp_input_file"
    chmod 600 "$temp_json_file"
    
    # 将用户输入写入临时文件
    printf '%s' "$user_input" > "$temp_input_file"
    
    # 构建 JSON 请求体（按照 API 文档格式）
    if ! build_json_payload "$temp_input_file" "$temp_json_file"; then
        echo -e "${RED}错误: 无法构建 JSON 请求体，请确保已安装 Python 3${NC}\n"
        rm -f "$temp_input_file" "$temp_json_file"
        continue
    fi
    
    # 检查 JSON 文件是否生成
    if [ ! -s "$temp_json_file" ]; then
        echo -e "${RED}错误: JSON 请求体为空${NC}\n"
        rm -f "$temp_input_file" "$temp_json_file"
        continue
    fi
    
    # 发送 API 请求（从文件读取 JSON，避免命令行长度限制）
    response=$(curl -s -X POST "$API_ENDPOINT" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer $MOWEN_API_KEY" \
        --data-binary "@$temp_json_file")
    
    # 清理临时文件
    rm -f "$temp_input_file" "$temp_json_file"
    
    # 检查 curl 是否成功
    if [ $? -ne 0 ]; then
        echo -e "${RED}错误: 无法连接到 API${NC}\n"
        continue
    fi
    
    # 解析并显示响应
    echo -e "${GREEN}MOWEN >${NC}"
    
    # 尝试使用 Python 解析 JSON（不依赖 jq）
    if command -v python3 >/dev/null 2>&1; then
        error_msg=$(echo "$response" | python3 -c "
import json
import sys
try:
    data = json.load(sys.stdin)
    if 'message' in data:
        print(data['message'])
    elif 'reason' in data:
        print(data['reason'])
except:
    pass
" 2>/dev/null)
        
        if [ -n "$error_msg" ]; then
            echo -e "${RED}错误: $error_msg${NC}"
            echo "$response" | python3 -m json.tool 2>/dev/null || echo "$response"
        else
            note_id=$(echo "$response" | python3 -c "
import json
import sys
try:
    data = json.load(sys.stdin)
    if 'noteId' in data:
        print(data['noteId'])
except:
    pass
" 2>/dev/null)
            
            if [ -n "$note_id" ]; then
                echo -e "${GREEN}✅ 笔记创建成功!${NC}"
                echo "笔记 ID: $note_id"
                
                # 拼接公开笔记链接
                note_url="https://note.mowen.cn/detail/$note_id"
                echo "笔记链接: $note_url"
                
                # 调用 mmview 脚本打开链接并触发小墨 AI 总结
                echo -e "${BLUE}正在打开链接并触发小墨 AI 总结...${NC}"
                
                # 调用 mmview 脚本（在后台运行，不阻塞）
                if [ -f "$HOME/.mowen_view.sh" ]; then
                    "$HOME/.mowen_view.sh" "$note_id" &
                    echo -e "${GREEN}✅ 已启动 mmview 脚本，正在后台处理...${NC}"
                else
                    echo -e "${YELLOW}警告: 未找到 mmview 脚本，请运行 ./setup.sh 安装${NC}"
                    echo -e "${BLUE}手动打开链接: $note_url${NC}"
                fi
                
                # 提交成功后退出脚本
                exit 0
            else
                echo "$response" | python3 -m json.tool 2>/dev/null || echo "$response"
            fi
        fi
    else
        # 没有 Python，直接显示响应
        echo "$response"
    fi
    
    # 如果有错误，继续循环；如果成功，上面已经 exit 0 了
    echo -e "\n${BLUE}--------------------------------${NC}\n"
done
