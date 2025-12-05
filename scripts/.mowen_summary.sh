#!/bin/bash

# 墨问笔记一周总结脚本
# 功能：自动获取一周内的公开笔记，使用 AI 总结，并发表汇总笔记

# ============================================
# 全局变量和配置
# ============================================

# 颜色定义
GREEN='\033[0;32m'
BLUE='\033[0;34m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# API 配置
API_BASE_URL="https://open.mowen.cn"
API_ENDPOINT="${API_BASE_URL}/api/open/api/v1/note/create"

# DeepSeek AI 配置
DEEPSEEK_API_BASE="https://api.deepseek.com"
DEEPSEEK_API_ENDPOINT="${DEEPSEEK_API_BASE}/chat/completions"

# 笔记列表页面 URL
NOTES_LIST_URL="https://note.mowen.cn/my/notes?tab=public"

# 临时文件存储笔记数据
TEMP_NOTES_FILE=$(mktemp)
TEMP_SUMMARY_FILE=$(mktemp)

# ============================================
# 工具函数
# ============================================

# 检查是否设置了 API Key
check_api_key() {
    if [ -z "$MOWEN_API_KEY" ]; then
        echo -e "${RED}错误: 未设置 MOWEN_API_KEY 环境变量${NC}"
        echo "请先设置: export MOWEN_API_KEY='your_api_key'"
        exit 1
    fi
    
    if [ -z "$DEEPSEEK_API_KEY" ]; then
        echo -e "${RED}错误: 未设置 DEEPSEEK_API_KEY 环境变量${NC}"
        echo "请先设置: export DEEPSEEK_API_KEY='your_deepseek_api_key'"
        exit 1
    fi
}

# 计算一周前的时间戳（秒）
get_week_ago_timestamp() {
    # 获取当前时间戳，减去 7 天的秒数
    python3 -c "
import time
from datetime import datetime, timedelta

# 获取当前时间
now = datetime.now()
# 减去 7 天
week_ago = now - timedelta(days=7)
# 转换为时间戳（秒）
timestamp = int(week_ago.timestamp())
print(timestamp)
"
}

# 解析时间字符串为时间戳
# 参数：$1 = 时间字符串（例如："2025/03/01 20:25:00" 或 "3月1日"）
parse_time_to_timestamp() {
    local time_str="$1"
    python3 -c "
import sys
from datetime import datetime
import re

time_str = '''$time_str'''.strip()

try:
    # 尝试解析格式：2025/03/01 20:25:00
    if '/' in time_str and ':' in time_str:
        dt = datetime.strptime(time_str, '%Y/%m/%d %H:%M:%S')
        print(int(dt.timestamp()))
        sys.exit(0)
    
    # 尝试解析格式：3月1日 或 03月01日
    match = re.search(r'(\d{1,2})月(\d{1,2})日', time_str)
    if match:
        month = int(match.group(1))
        day = int(match.group(2))
        from datetime import datetime
        now = datetime.now()
        # 假设是今年
        dt = datetime(now.year, month, day)
        # 如果日期在未来，说明是去年
        if dt > now:
            dt = datetime(now.year - 1, month, day)
        print(int(dt.timestamp()))
        sys.exit(0)
    
    # 尝试解析相对时间：今天、昨天、X天前
    if '今天' in time_str or '刚刚' in time_str:
        from datetime import datetime
        print(int(datetime.now().timestamp()))
        sys.exit(0)
    
    if '昨天' in time_str:
        from datetime import datetime, timedelta
        yesterday = datetime.now() - timedelta(days=1)
        print(int(yesterday.timestamp()))
        sys.exit(0)
    
    match = re.search(r'(\d+)天前', time_str)
    if match:
        days_ago = int(match.group(1))
        from datetime import datetime, timedelta
        ago = datetime.now() - timedelta(days=days_ago)
        print(int(ago.timestamp()))
        sys.exit(0)
    
    # 如果都解析不了，返回 0（表示无法解析）
    print(0)
    sys.exit(1)
except Exception as e:
    print(0)
    sys.exit(1)
"
}

# 在 Safari 中打开笔记列表页面
open_notes_list_page() {
    echo -e "${BLUE}正在打开笔记列表页面...${NC}"
    
    osascript <<APPLESCRIPT
tell application "System Events"
    set frontApp to name of first application process whose frontmost is true
end tell

-- 在 Safari 中打开链接
tell application "Safari"
    if not (it is running) then
        launch
        delay 2
    end if
    
    try
        if (count of windows) = 0 then
            make new document with properties {URL:"$NOTES_LIST_URL"}
        else
            set newTab to make new tab at end of tabs of front window with properties {URL:"$NOTES_LIST_URL"}
        end if
    on error
        if (count of windows) = 0 then
            make new document
        end if
        set URL of front document to "$NOTES_LIST_URL"
    end try
end tell

-- 恢复之前的应用
delay 0.3
tell application frontApp
    activate
end tell
APPLESCRIPT
    
    echo -e "${GREEN}✓ 页面已打开${NC}"
    # 等待页面加载
    sleep 3
}

# 查找一周内的笔记并返回笔记项元素信息
find_weekly_notes() {
    echo -e "${BLUE}正在查找一周内的笔记...${NC}"
    
    local week_ago_ts=$(get_week_ago_timestamp)
    
    # 先滚动页面加载内容
    echo -e "${YELLOW}正在滚动页面加载更多内容...${NC}"
    for i in {1..5}; do
        osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "Safari"
    if it is running then
        try
            set targetTab to null
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set tabURL to URL of t
                        if tabURL contains "/my/notes" then
                            set targetTab to t
                            exit repeat
                        end if
                    on error
                    end try
                end repeat
                if targetTab is not null then exit repeat
            end repeat
            
            if targetTab is not null then
                tell targetTab
                    do JavaScript "window.scrollTo(0, document.body.scrollHeight);"
                end tell
            end if
        on error
        end try
    end if
end tell
APPLESCRIPT
        sleep 1
    done
    
    sleep 2
    
    # 在 Safari 中执行 JavaScript 查找笔记
    local result=$(osascript <<APPLESCRIPT
tell application "Safari"
    if it is running then
        try
            set targetTab to null
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set tabURL to URL of t
                        if tabURL contains "/my/notes" then
                            set targetTab to t
                            exit repeat
                        end if
                    on error
                    end try
                end repeat
                if targetTab is not null then exit repeat
            end repeat
            
            if targetTab is not null then
                tell targetTab
                    set jsResult to do JavaScript "
                    (function() {
                        const weekAgoTimestamp = $week_ago_ts;
                        const notes = [];
                        
                        // 查找所有时间节点
                        const timeElements = document.querySelectorAll('.create-time');
                        
                        // 查找所有笔记项
                        const noteItems = document.querySelectorAll('.note-item-my-notes');
                        
                        // 遍历时间元素，找到一周内的笔记
                        for (let i = 0; i < timeElements.length; i++) {
                            const timeEl = timeElements[i];
                            const timeText = timeEl.textContent.trim();
                            
                            // 解析时间
                            let timestamp = 0;
                            
                            // 尝试解析时间字符串
                            if (timeText.includes('/') && timeText.includes(':')) {
                                // 格式：2025/03/01 20:25:00
                                const parts = timeText.split(' ');
                                if (parts.length === 2) {
                                    const dateParts = parts[0].split('/');
                                    const timeParts = parts[1].split(':');
                                    if (dateParts.length === 3 && timeParts.length === 3) {
                                        const year = parseInt(dateParts[0]);
                                        const month = parseInt(dateParts[1]);
                                        const day = parseInt(dateParts[2]);
                                        const hour = parseInt(timeParts[0]);
                                        const minute = parseInt(timeParts[1]);
                                        const second = parseInt(timeParts[2]);
                                        const date = new Date(year, month - 1, day, hour, minute, second);
                                        timestamp = Math.floor(date.getTime() / 1000);
                                    }
                                }
                            } else if (timeText.includes('月') && timeText.includes('日')) {
                                // 格式：3月1日 或 03月01日
                                const match = timeText.match(/(\\d{1,2})月(\\d{1,2})日/);
                                if (match) {
                                    const month = parseInt(match[1]);
                                    const day = parseInt(match[2]);
                                    const now = new Date();
                                    let year = now.getFullYear();
                                    const date = new Date(year, month - 1, day);
                                    if (date > now) {
                                        year = year - 1;
                                        date.setFullYear(year);
                                    }
                                    timestamp = Math.floor(date.getTime() / 1000);
                                }
                            } else if (timeText.includes('今天') || timeText.includes('刚刚')) {
                                timestamp = Math.floor(Date.now() / 1000);
                            } else if (timeText.includes('昨天')) {
                                const yesterday = new Date();
                                yesterday.setDate(yesterday.getDate() - 1);
                                timestamp = Math.floor(yesterday.getTime() / 1000);
                            } else {
                                const match = timeText.match(/(\\d+)天前/);
                                if (match) {
                                    const daysAgo = parseInt(match[1]);
                                    const ago = new Date();
                                    ago.setDate(ago.getDate() - daysAgo);
                                    timestamp = Math.floor(ago.getTime() / 1000);
                                }
                            }
                            
                            // 检查是否在一周内
                            if (timestamp > 0 && timestamp >= weekAgoTimestamp) {
                                // 找到对应的笔记项（父父节点）
                                let noteItem = timeEl.parentElement;
                                if (noteItem) {
                                    noteItem = noteItem.parentElement;
                                }
                                
                                // 验证是否是笔记项
                                if (noteItem && noteItem.classList.contains('note-item-my-notes')) {
                                    // 获取笔记标题（尝试多种选择器）
                                    let title = '';
                                    const titleEl = noteItem.querySelector('.note-title, .title, h3, h4');
                                    if (titleEl) {
                                        title = titleEl.textContent.trim();
                                    }
                                    
                                    // 尝试从笔记项中提取链接获取 noteId
                                    let noteId = '';
                                    const linkEl = noteItem.querySelector('a[href*=\"/detail/\"]');
                                    if (linkEl) {
                                        const href = linkEl.getAttribute('href');
                                        const match = href.match(/\\/detail\\/([^\\/]+)/);
                                        if (match) {
                                            noteId = match[1];
                                        }
                                    }
                                    
                                    notes.push({
                                        index: i,
                                        timeText: timeText,
                                        timestamp: timestamp,
                                        noteItemIndex: Array.from(noteItems).indexOf(noteItem),
                                        title: title,
                                        noteId: noteId
                                    });
                                }
                            } else if (timestamp > 0 && timestamp < weekAgoTimestamp) {
                                // 如果时间已经超过一周，后面的不用再找了
                                break;
                            }
                        }
                        
                        return JSON.stringify(notes);
                    })();"
                end tell
                return jsResult
            else
                return 'ERROR: 未找到笔记列表标签页'
            end if
        on error errMsg
            return 'ERROR: ' & errMsg
        end try
    end if
end tell
APPLESCRIPT
    )
    
    echo "$result"
}

# 在新标签中打开笔记并提取内容
open_note_and_extract_content() {
    local note_item_index="$1"
    local note_id="$2"
    
    echo -e "${BLUE}正在打开笔记 $note_item_index (ID: $note_id)...${NC}"
    
    # 如果已经有 noteId，直接打开
    if [ -n "$note_id" ] && [ "$note_id" != "null" ] && [ "$note_id" != "" ]; then
        local note_url="https://note.mowen.cn/detail/$note_id"
        
        # 在新标签中打开
        osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "Safari"
    if it is running then
        try
            if (count of windows) = 0 then
                make new document with properties {URL:"$note_url"}
            else
                make new tab at end of tabs of front window with properties {URL:"$note_url"}
            end if
        on error
        end try
    end if
end tell
APPLESCRIPT
        
        sleep 3
    else
        # 如果没有 noteId，尝试右键点击打开
        osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "Safari"
    if it is running then
        try
            set targetTab to null
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set tabURL to URL of t
                        if tabURL contains "/my/notes" then
                            set targetTab to t
                            exit repeat
                        end if
                    on error
                    end try
                end repeat
                if targetTab is not null then exit repeat
            end repeat
            
            if targetTab is not null then
                tell targetTab
                    do JavaScript "
                    (function() {
                        const noteItems = document.querySelectorAll('.note-item-my-notes');
                        const noteItem = noteItems[$note_item_index];
                        
                        if (!noteItem) {
                            return;
                        }
                        
                        // 查找链接
                        const linkEl = noteItem.querySelector('a[href*=\"/detail/\"]');
                        if (linkEl) {
                            const href = linkEl.getAttribute('href');
                            if (href) {
                                window.open(href, '_blank');
                            }
                        }
                    })();"
                end tell
            end if
        on error
        end try
    end if
end tell
APPLESCRIPT
        
        sleep 3
    fi
    
    # 提取笔记内容（查找最新的详情页标签）
    local content=$(osascript <<APPLESCRIPT
tell application "Safari"
    if it is running then
        try
            -- 查找包含 /detail/ 的最新标签页
            set latestTab to null
            set latestUrl to ""
            
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set tabURL to URL of t
                        if tabURL contains "/detail/" then
                            if latestTab is null or tabURL > latestUrl then
                                set latestTab to t
                                set latestUrl to tabURL
                            end if
                        end if
                    on error
                    end try
                end repeat
            end repeat
            
            if latestTab is not null then
                tell latestTab
                    -- 等待页面加载
                    delay 2
                    
                    set jsResult to do JavaScript "
                    (function() {
                        // 提取笔记 ID（从 URL）
                        const noteId = window.location.pathname.split('/detail/')[1] || '';
                        
                        // 提取标题
                        let title = '';
                        const titleEl = document.querySelector('h1, .note-title, .title, [class*=\"title\"]');
                        if (titleEl) {
                            title = titleEl.textContent.trim();
                        }
                        
                        // 提取内容（查找笔记正文）
                        let content = '';
                        const contentEl = document.querySelector('.note-content, .content, article, .markdown-body, [class*=\"content\"]');
                        if (contentEl) {
                            // 获取纯文本内容
                            content = contentEl.innerText || contentEl.textContent || '';
                            content = content.trim();
                        }
                        
                        return JSON.stringify({
                            noteId: noteId,
                            title: title,
                            content: content
                        });
                    })();"
                end tell
                return jsResult
            else
                return 'ERROR: 未找到笔记详情标签页'
            end if
        on error errMsg
            return 'ERROR: ' & errMsg
        end try
    end if
end tell
APPLESCRIPT
    )
    
    echo "$content"
}

# 使用 DeepSeek AI 总结笔记
summarize_notes_with_ai() {
    local notes_data="$1"
    
    echo -e "${BLUE}🤖 正在使用 DeepSeek AI 总结笔记...${NC}"
    
    # 构建请求体
    local request_body=$(python3 -c "
import json
import sys

notes_data = '''$notes_data'''

system_prompt = '''你是一个专业的笔记总结助手。请对以下笔记进行总结，每篇笔记的总结不超过100字，尽量简短。

要求：
1. 提取每篇笔记的核心内容
2. 总结要简洁明了，突出重点
3. 每篇笔记的总结独立成段
4. 保持原文的主要观点和关键信息
5. 只返回总结内容，不要有其他说明'''

user_prompt = f'请总结以下笔记：\n\n{notes_data}'

data = {
    'model': 'deepseek-chat',
    'messages': [
        {'role': 'system', 'content': system_prompt},
        {'role': 'user', 'content': user_prompt}
    ],
    'temperature': 0.3,
    'max_tokens': 5000,
    'stream': False
}

print(json.dumps(data, ensure_ascii=False))
")
    
    # 调用 DeepSeek API
    local response=$(curl -s -X POST "$DEEPSEEK_API_ENDPOINT" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer $DEEPSEEK_API_KEY" \
        -d "$request_body" 2>/dev/null)
    
    # 解析响应，提取总结内容
    local summary=$(echo "$response" | python3 -c "
import json
import sys
try:
    data = json.load(sys.stdin)
    if 'choices' in data and len(data['choices']) > 0:
        content = data['choices'][0].get('message', {}).get('content', '')
        if content:
            print(content)
            sys.exit(0)
except:
    pass
sys.exit(1)
" 2>/dev/null)
    
    if [ $? -eq 0 ] && [ -n "$summary" ]; then
        echo -e "${GREEN}✓ AI 总结完成${NC}"
        echo "$summary"
        return 0
    else
        echo -e "${RED}✗ AI 总结失败${NC}"
        return 1
    fi
}

# 构建包含内链笔记的笔记内容 JSON
build_summary_note_json() {
    local notes_json="$1"
    local summaries_text="$2"
    local output_file="$3"
    
    python3 - "$notes_json" "$summaries_text" "$output_file" <<'PYTHON_SCRIPT'
import json
import sys

try:
    notes_json = sys.argv[1]
    summaries_text = sys.argv[2]
    output_file = sys.argv[3]
    
    # 解析笔记数据
    notes = json.loads(notes_json)
    
    # 解析总结文本（按行分割，每行对应一篇笔记的总结）
    summaries = [s.strip() for s in summaries_text.split('\n') if s.strip()]
    
    # 构建内容节点
    content_nodes = []
    
    # 添加标题段落
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': '一周笔记总结'}]
    })
    
    # 添加空段落
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': ''}]
    })
    
    # 遍历每篇笔记
    for i, note in enumerate(notes):
        # 添加内链笔记节点
        if note.get('noteId'):
            content_nodes.append({
                'type': 'note',
                'attrs': {
                    'uuid': note['noteId']
                }
            })
        
        # 添加总结内容段落
        if i < len(summaries):
            summary = summaries[i]
            # 将总结内容按行分割，每行作为一个段落
            summary_lines = summary.split('\n')
            for line in summary_lines:
                if line.strip():
                    content_nodes.append({
                        'type': 'paragraph',
                        'content': [{'type': 'text', 'text': line.strip()}]
                    })
        
        # 如果不是最后一篇，添加空段落作为间隔
        if i < len(notes) - 1:
            content_nodes.append({
                'type': 'paragraph',
                'content': [{'type': 'text', 'text': ''}]
            })
    
    # 构建 payload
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
    
    # 写入文件
    with open(output_file, 'w', encoding='utf-8') as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)
    
    sys.exit(0)
except Exception as e:
    import traceback
    sys.stderr.write(f"Error: {e}\n")
    sys.stderr.write(traceback.format_exc())
    sys.exit(1)
PYTHON_SCRIPT
}

# 发送 API 请求创建笔记
create_summary_note() {
    local json_file="$1"
    
    echo -e "${BLUE}正在发表总结笔记...${NC}"
    
    # 发送 API 请求
    local response=$(curl -s -X POST "$API_ENDPOINT" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer $MOWEN_API_KEY" \
        --data-binary "@$json_file")
    
    # 检查响应
    if [ $? -ne 0 ]; then
        echo -e "${RED}错误: 无法连接到 API${NC}"
        return 1
    fi
    
    # 解析响应
    local note_id=$(echo "$response" | python3 -c "
import json
import sys
try:
    data = json.load(sys.stdin)
    if 'noteId' in data:
        print(data['noteId'])
        sys.exit(0)
except:
    pass
sys.exit(1)
" 2>/dev/null)
    
    if [ -n "$note_id" ]; then
        echo -e "${GREEN}✅ 总结笔记创建成功!${NC}"
        echo "笔记 ID: $note_id"
        echo "笔记链接: https://note.mowen.cn/detail/$note_id"
        return 0
    else
        echo -e "${RED}✗ 笔记创建失败${NC}"
        echo "$response" | python3 -m json.tool 2>/dev/null || echo "$response"
        return 1
    fi
}

# ============================================
# 主程序
# ============================================

main() {
    # 检查 API Key
    check_api_key
    
    echo -e "${BLUE}================================${NC}"
    echo -e "${BLUE}   墨问笔记一周总结${NC}"
    echo -e "${BLUE}================================${NC}\n"
    
    # 1. 打开笔记列表页面
    open_notes_list_page
    
    # 2. 查找一周内的笔记
    local notes_json=$(find_weekly_notes)
    
    if [[ "$notes_json" == ERROR* ]]; then
        echo -e "${RED}错误: $notes_json${NC}"
        exit 1
    fi
    
    # 解析笔记列表
    local notes_count=$(echo "$notes_json" | python3 -c "
import json
import sys
try:
    notes = json.load(sys.stdin)
    print(len(notes))
except:
    print(0)
" 2>/dev/null)
    
    if [ "$notes_count" -eq 0 ]; then
        echo -e "${YELLOW}未找到一周内的笔记${NC}"
        exit 0
    fi
    
    echo -e "${GREEN}找到 $notes_count 篇一周内的笔记${NC}\n"
    
    # 3. 打开每篇笔记并提取内容
    echo "[]" > "$TEMP_NOTES_FILE"
    
    echo "$notes_json" | python3 -c "
import json
import sys

notes = json.load(sys.stdin)
for note in notes:
    print(json.dumps(note))
" | while read -r note_json; do
        # 解析笔记信息
        local note_index=$(echo "$note_json" | python3 -c "import json, sys; print(json.load(sys.stdin).get('noteItemIndex', ''))" 2>/dev/null)
        local note_id=$(echo "$note_json" | python3 -c "import json, sys; print(json.load(sys.stdin).get('noteId', ''))" 2>/dev/null)
        
        if [ -z "$note_index" ]; then
            continue
        fi
        
        echo -e "${BLUE}处理笔记 $note_index...${NC}"
        
        # 打开笔记并提取内容
        local note_content=$(open_note_and_extract_content "$note_index" "$note_id")
        
        if [[ "$note_content" != ERROR* ]] && [[ -n "$note_content" ]]; then
            # 将笔记数据添加到文件
            python3 -c "
import json
import sys

# 读取现有数据
with open('$TEMP_NOTES_FILE', 'r', encoding='utf-8') as f:
    existing = json.load(f)

# 解析新笔记
try:
    new_note = json.loads('''$note_content''')
    existing.append(new_note)
    
    # 写回文件
    with open('$TEMP_NOTES_FILE', 'w', encoding='utf-8') as f:
        json.dump(existing, f, ensure_ascii=False)
except Exception as e:
    pass
" 2>/dev/null
        fi
        
        # 等待一下再处理下一篇
        sleep 1
    done
    
    # 读取所有笔记数据
    local all_notes_data=$(cat "$TEMP_NOTES_FILE")
    
    # 4. 使用 AI 总结笔记
    local summaries=$(summarize_notes_with_ai "$all_notes_data")
    
    if [ $? -ne 0 ]; then
        echo -e "${RED}AI 总结失败，退出${NC}"
        exit 1
    fi
    
    # 5. 构建总结笔记 JSON
    local temp_json_file=$(mktemp)
    build_summary_note_json "$all_notes_data" "$summaries" "$temp_json_file"
    
    if [ $? -ne 0 ]; then
        echo -e "${RED}构建笔记 JSON 失败${NC}"
        exit 1
    fi
    
    # 6. 发表笔记
    create_summary_note "$temp_json_file"
    
    # 清理临时文件
    rm -f "$temp_json_file" "$TEMP_NOTES_FILE" "$TEMP_SUMMARY_FILE"
    
    echo -e "\n${GREEN}✅ 完成!${NC}"
}

# 启动主程序
main

