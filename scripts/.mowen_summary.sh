#!/bin/bash

# 墨问笔记一周总结脚本
# 功能：自动获取一周内的公开笔记，并发表汇总笔记
# 使用方法: ./mowen_summary.sh [debug_mode]
#   参数1 - debug_mode: 1 = 私有笔记（默认），0 = 公开发表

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

# 笔记列表 API
NOTES_API_URL="${API_BASE_URL}/api/note/entry/v1/note/workbench"

# 调试模式开关（默认启用，1为不公开发表，0为公开发表）
DEBUG_MODE="${1:-1}"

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
    
    # 测试通过标记
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${GREEN}[DEBUG] ✓ check_api_key ok${NC}" >&2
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
    
    # 测试通过标记
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${GREEN}[DEBUG] ✓ get_week_ago_timestamp ok${NC}" >&2
    fi
}

# 在 Safari 中打开笔记页面（如果还没打开）
ensure_safari_open() {
    osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "Safari"
    if not (it is running) then
        launch
        delay 2
    end if
end tell
APPLESCRIPT
    
    # 测试通过标记
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${GREEN}[DEBUG] ✓ ensure_safari_open ok${NC}" >&2
    fi
}

# 调用笔记列表 API 获取笔记（在 Safari 中使用 JavaScript，自动使用 cookie）
# 参数：$1 = hint（分页提示，首次调用为空字符串）
# 返回：API 响应 JSON
# 从 Safari 获取 cookie
# 确保 Safari 中有 note.mowen.cn 的标签页（用于自动附加 cookie）
ensure_note_page_open() {
    osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "Safari"
    if it is running then
        try
            -- 查找是否已有该页面
            set targetTab to null
            set targetURL to "https://note.mowen.cn/my/notes?tab=public"
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set tabURL to URL of t
                        if tabURL contains "note.mowen.cn" then
                            set targetTab to t
                            exit repeat
                        end if
                    on error
                    end try
                end repeat
                if targetTab is not null then exit repeat
            end repeat
            
            -- 如果没有找到，打开新标签页（在后台，不激活）
            if targetTab is null then
                if (count of windows) = 0 then
                    set targetTab to make new document with properties {URL:targetURL}
                else
                    set targetTab to make new tab at end of tabs of front window with properties {URL:targetURL}
                end if
                -- 等待页面加载完成
                delay 5
            end if
        end try
    end if
end tell
APPLESCRIPT
}

fetch_notes_api() {
    local hint="${1:-}"
    
    # 确保 Safari 已打开，并且有 note.mowen.cn 的标签页
    ensure_safari_open
    ensure_note_page_open
    
    # Debug 模式：打印请求信息
    if [[ "$DEBUG_MODE" == "1" ]]; then
        local request_size=20
        if [ -z "$hint" ]; then
            request_size=50  # 第一次请求使用 50
        fi
        echo -e "${YELLOW}[DEBUG] 笔记列表 API 请求体:${NC}" >&2
        python3 -c "import json; print(json.dumps({'paging': {'hint': '$hint', 'size': $request_size}, 'filter': {'benchType': 4}}, indent=2, ensure_ascii=False))" >&2
        echo "" >&2
    fi
    
    # 在 Safari 中使用 JavaScript 发送请求（cookie 会自动附加）
    local response=$(osascript <<APPLESCRIPT
tell application "Safari"
    if it is running then
        try
            -- 查找 note.mowen.cn 的标签页
            set targetTab to null
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set tabURL to URL of t
                        if tabURL contains "note.mowen.cn" then
                            set targetTab to t
                            exit repeat
                        end if
                    on error
                    end try
                end repeat
                if targetTab is not null then exit repeat
            end repeat
            
            if targetTab is null then
                return "ERROR: 未找到 note.mowen.cn 标签页"
            end if
            
            -- 在标签页中执行 JavaScript 发送请求
            tell targetTab
                -- 构建请求体 JSON（在 JavaScript 中构建，避免转义问题）
                set hintValue to "$hint"
                set jsCode to "
                (function() {
                    const hint = '" & hintValue & "';
                    // 第一次请求 size 设为 50，后续请求保持 20
                    const size = (hint === '' || hint === null || hint === undefined) ? 50 : 20;
                    const requestBody = JSON.stringify({
                        paging: {
                            hint: hint,
                            size: size
                        },
                        filter: {
                            benchType: 4
                        }
                    });
                    const apiUrl = 'https://note.mowen.cn/api/note/entry/v1/note/workbench';
                    
                    // 使用 XMLHttpRequest 同步请求（cookie 会自动附加）
                    const xhr = new XMLHttpRequest();
                    xhr.open('POST', apiUrl, false); // false 表示同步
                    xhr.setRequestHeader('Content-Type', 'application/json');
                    xhr.withCredentials = true; // 确保包含 cookie
                    
                    try {
                        xhr.send(requestBody);
                        if (xhr.status === 200) {
                            return xhr.responseText;
                        } else {
                            return JSON.stringify({error: 'HTTP ' + xhr.status + ': ' + xhr.statusText});
                        }
                    } catch (e) {
                        return JSON.stringify({error: e.toString()});
                    }
                })();"
                
                set result to do JavaScript jsCode
                return result
            end tell
        on error errMsg
            return "ERROR: " & errMsg
        end try
    else
        return "ERROR: Safari 未运行"
    end if
end tell
APPLESCRIPT
    )
    
    # 检查是否是错误响应
    if [[ "$response" == ERROR* ]]; then
        echo "$response"
        return
    fi
    
    # Debug 模式：只打印 API 响应长度（不打印完整内容）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${YELLOW}[DEBUG] 笔记列表 API 响应长度: ${#response}${NC}" >&2
    fi
    
    # 测试通过标记（如果返回的不是错误）
    if [[ "$DEBUG_MODE" == "1" ]] && [[ "$response" != ERROR* ]] && ! echo "$response" | python3 -c "import json, sys; data = json.load(sys.stdin); sys.exit(0 if 'error' in data else 1)" 2>/dev/null; then
        echo -e "${GREEN}[DEBUG] ✓ fetch_notes_api ok${NC}" >&2
    fi
    
    # 返回 JSON 响应
    echo "$response"
}

# 从 API 响应中提取一周内的笔记
# 参数：$1 = API 响应 JSON
# 返回：两行输出
#   第一行：一周内的笔记 JSON 数组
#   第二行：是否遇到边界（"boundary_found" 或 "no_boundary"）
extract_weekly_notes() {
    local api_response="$1"
    local week_ago_ts=$(get_week_ago_timestamp)
    
    # Debug 模式：打印一周前的时间戳
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${YELLOW}[DEBUG] 一周前时间戳: $week_ago_ts${NC}" >&2
    fi
    
    # 解析 API 响应，提取一周内的笔记
    # 输出格式：第一行是笔记 JSON，第二行是边界标记
    # 注意：Python 的 stderr 直接输出到终端，只有 stdout 被捕获
    local output=$(echo "$api_response" | python3 -c "
import json
import sys
from datetime import datetime

try:
    # 尝试解析 JSON
    input_text = sys.stdin.read().strip()
    if not input_text:
        print('[]')
        print('no_boundary')
        sys.exit(0)
    
    # 如果输入包含多个 JSON 对象，只解析第一个
    # 查找第一个完整的 JSON 对象
    first_brace = input_text.find('{')
    if first_brace >= 0:
        # 从第一个 { 开始，找到匹配的 }
        brace_count = 0
        end_pos = -1
        for i in range(first_brace, len(input_text)):
            if input_text[i] == '{':
                brace_count += 1
            elif input_text[i] == '}':
                brace_count -= 1
                if brace_count == 0:
                    end_pos = i + 1
                    break
        if end_pos > 0:
            json_str = input_text[first_brace:end_pos]
            try:
                data = json.loads(json_str)
            except:
                # 如果失败，尝试解析整个输入
                data = json.loads(input_text)
        else:
            # 如果找不到匹配的 }，尝试解析整个输入
            data = json.loads(input_text)
    else:
        data = json.loads(input_text)
    
    week_ago_ts = $week_ago_ts
    
    notes = []
    
    # Debug 模式：打印调试信息
    debug_mode = '$DEBUG_MODE'
    if debug_mode == '1':
        sys.stderr.write(f'[DEBUG] 一周前时间戳: {week_ago_ts}\\n')
        sys.stderr.write(f'[DEBUG] API 响应中的键: {list(data.keys())}\\n')
    
    # 检查响应格式：API 返回 notes 对象（以 noteIds 中的 id 作为 key）
    notes_dict = data.get('notes', {})
    note_ids = data.get('noteIds', [])
    
    if debug_mode == '1':
        if notes_dict:
            sys.stderr.write(f'[DEBUG] 找到 notes 对象，包含 {len(notes_dict)} 个笔记\\n')
            if note_ids:
                sys.stderr.write(f'[DEBUG] noteIds 数组包含 {len(note_ids)} 个ID\\n')
        elif note_ids:
            sys.stderr.write(f'[DEBUG] 警告: 只有 noteIds 数组（{len(note_ids)} 个），但没有 notes 对象\\n')
        else:
            sys.stderr.write(f'[DEBUG] 警告: 既没有 notes 对象，也没有 noteIds 数组\\n')
    
    # 使用 notes 对象（key 是 noteIds 中的 id）
    # 按照 noteIds 数组的顺序遍历（API 返回的顺序通常是从新到旧）
    boundary_found = False
    
    if notes_dict and note_ids:
        # 按照 noteIds 的顺序遍历（从新到旧）
        for note_id in note_ids:
            if note_id not in notes_dict:
                continue
                
            note_data = notes_dict[note_id]
            base = note_data.get('base', {})
            created_at = base.get('createdAt', '0')
            
            # 将时间戳字符串转换为整数
            try:
                created_ts = int(created_at)
            except:
                created_ts = 0
            
            if debug_mode == '1':
                title = base.get('title', '无标题')[:30]
                sys.stderr.write(f'[DEBUG] 笔记: {title}, 时间戳: {created_ts}, 一周前: {week_ago_ts}\\n')
            
            # 检查是否在一周内
            if created_ts >= week_ago_ts:
                # 提取笔记信息
                note_info = {
                    'noteId': base.get('uuid', note_id),
                    'title': base.get('title', '无标题'),
                    'digest': base.get('digest', ''),
                    'createdAt': created_at,
                    'publishTime': created_at
                }
                notes.append(note_info)
                if debug_mode == '1':
                    sys.stderr.write(f'[DEBUG] ✓ 添加笔记: {note_info[\"title\"][:30]}\\n')
            else:
                # 遇到时间小于一周前的笔记，停止解析
                boundary_found = True
                if debug_mode == '1':
                    sys.stderr.write(f'[DEBUG] ✗ 遇到边界（时间小于一周前），停止解析\\n')
                break
    elif notes_dict:
        # 如果没有 noteIds，直接遍历 notes_dict（按字典顺序，可能不是时间顺序）
        for note_id, note_data in notes_dict.items():
            base = note_data.get('base', {})
            created_at = base.get('createdAt', '0')
            
            try:
                created_ts = int(created_at)
            except:
                created_ts = 0
            
            if created_ts >= week_ago_ts:
                note_info = {
                    'noteId': base.get('uuid', note_id),
                    'title': base.get('title', '无标题'),
                    'digest': base.get('digest', ''),
                    'createdAt': created_at,
                    'publishTime': created_at
                }
                notes.append(note_info)
            else:
                boundary_found = True
                break
    
    # 按创建时间倒序排序（最新的在前）
    notes.sort(key=lambda x: int(x.get('createdAt', '0')), reverse=True)
    
    if debug_mode == '1':
        sys.stderr.write(f'[DEBUG] 找到一周内的笔记数: {len(notes)}\\n')
        sys.stderr.write(f'[DEBUG] 是否遇到边界: {boundary_found}\\n')
    
    # 输出：第一行是笔记 JSON，第二行是边界标记
    print(json.dumps(notes, ensure_ascii=False))
    print('boundary_found' if boundary_found else 'no_boundary')
except json.JSONDecodeError as e:
    import traceback
    sys.stderr.write(f'JSON 解析错误: {e}\\n')
    if '$DEBUG_MODE' == '1':
        sys.stderr.write(f'输入内容前 500 字符: {input_text[:500] if \"input_text\" in locals() else \"N/A\"}\\n')
        traceback.print_exc()
    print('[]')
    print('no_boundary')
except Exception as e:
    import traceback
    sys.stderr.write(f'Error: {e}\\n')
    if '$DEBUG_MODE' == '1':
        traceback.print_exc()
    print('[]')
    print('no_boundary')
")
    
    # 分离输出：第一行是笔记 JSON，第二行是边界标记
    # 注意：Python 的 print() 输出到 stdout（被捕获），sys.stderr.write() 输出到 stderr（直接显示）
    # 所以 output 只包含两行：第一行是笔记 JSON，第二行是边界状态
    local notes_json=$(echo "$output" | head -n 1)
    local boundary_status=$(echo "$output" | tail -n 1)
    
    # Debug 模式：只打印关键信息（不打印完整内容）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${YELLOW}[DEBUG] notes_json 长度: ${#notes_json}${NC}" >&2
        echo -e "${YELLOW}[DEBUG] boundary_status: $boundary_status${NC}" >&2
    fi
    
    # Debug 模式：验证返回的 notes
    if [[ "$DEBUG_MODE" == "1" ]]; then
        local notes_count=$(echo "$notes_json" | python3 -c "import json, sys; notes = json.load(sys.stdin); print(len(notes))" 2>/dev/null || echo "0")
        echo -e "${YELLOW}[DEBUG] extract_weekly_notes 返回的笔记数: $notes_count${NC}" >&2
        if [ -n "$notes_json" ] && [ "$notes_json" != "[]" ]; then
            echo -e "${GREEN}[DEBUG] ✓ extract_weekly_notes ok (边界状态: $boundary_status)${NC}" >&2
        fi
    fi
    
    # 返回两行：第一行是笔记 JSON，第二行是边界状态
    echo "$notes_json"
    echo "$boundary_status"
}

# 合并笔记数组
# 参数：$1 = 已有笔记 JSON 数组，$2 = 新增笔记 JSON 数组
# 返回：合并后的笔记 JSON 数组（去重，基于 noteId）
merge_notes() {
    local existing_notes="$1"
    local new_notes="$2"
    
    # 注意：Python 的 stderr 直接输出到终端，只有 stdout 被捕获
    local merge_result=$(printf "%s\n%s\n" "$existing_notes" "$new_notes" | python3 -c "
import json
import sys

try:
    existing_line = sys.stdin.readline().strip()
    new_notes_line = sys.stdin.readline().strip()
    
    # Debug 模式：打印输入数据
    debug_mode = '$DEBUG_MODE'
    if debug_mode == '1':
        sys.stderr.write(f'[DEBUG] merge_notes 收到的 existing 长度: {len(existing_line)}\\n')
        sys.stderr.write(f'[DEBUG] merge_notes 收到的 new_notes 长度: {len(new_notes_line)}\\n')
    
    existing = json.loads(existing_line)
    new_notes = json.loads(new_notes_line)
    
    if debug_mode == '1':
        sys.stderr.write(f'[DEBUG] merge_notes 解析后 existing 数量: {len(existing)}\\n')
        sys.stderr.write(f'[DEBUG] merge_notes 解析后 new_notes 数量: {len(new_notes)}\\n')
    
    # 合并并去重（基于 noteId）
    note_ids = {note['noteId'] for note in existing}
    for note in new_notes:
        if note['noteId'] not in note_ids:
            existing.append(note)
            note_ids.add(note['noteId'])
            if debug_mode == '1':
                sys.stderr.write(f'[DEBUG] merge_notes 添加笔记: {note.get(\"title\", \"无标题\")[:30]}\\n')
    
    if debug_mode == '1':
        sys.stderr.write(f'[DEBUG] merge_notes 最终数量: {len(existing)}\\n')
    
    print(json.dumps(existing, ensure_ascii=False))
except Exception as e:
    import traceback
    sys.stderr.write(f'[DEBUG] merge_notes 出错: {e}\\n')
    if debug_mode == '1':
        traceback.print_exc()
    print('[]')
")
    
    # Debug 模式：只打印关键信息（不打印完整内容）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        local merged_count=$(echo "$merge_result" | python3 -c "import json, sys; notes = json.load(sys.stdin); print(len(notes))" 2>/dev/null || echo "0")
        echo -e "${YELLOW}[DEBUG] merge_notes 返回的笔记数: $merged_count${NC}" >&2
    fi
    
    # 返回合并结果
    echo "$merge_result"
}

# 获取所有一周内的笔记（支持分页）
# 返回：一周内的笔记 JSON 数组
get_all_weekly_notes() {
    echo -e "${BLUE}正在获取一周内的笔记...${NC}" >&2
    
    local all_notes="[]"
    local hint=""
    local has_more=true
    local page_count=0
    
    while [ "$has_more" = true ]; do
        page_count=$((page_count + 1))
        echo -e "${YELLOW}正在获取第 $page_count 页...${NC}" >&2
        
        # 调用 API
        echo -e "${BLUE}正在调用 API...${NC}" >&2
        local api_response=$(fetch_notes_api "$hint")
        
        # Debug 模式：打印原始响应（输出到 stderr）
        if [[ "$DEBUG_MODE" == "1" ]]; then
            echo -e "${YELLOW}[DEBUG] API 原始响应长度: ${#api_response}${NC}" >&2
            if [ ${#api_response} -eq 0 ]; then
                echo -e "${YELLOW}[DEBUG] API 响应为空${NC}" >&2
            fi
        fi
        
        if [[ "$api_response" == ERROR* ]] || [ -z "$api_response" ]; then
            echo -e "${RED}错误: 获取笔记列表失败${NC}" >&2
            if [[ "$DEBUG_MODE" == "1" ]]; then
                echo -e "${YELLOW}[DEBUG] API 响应为空或包含错误: $api_response${NC}" >&2
            fi
            break
        fi
        
        # 检查响应是否包含错误信息
        if echo "$api_response" | grep -q '"error"'; then
            echo -e "${RED}错误: API 返回错误信息${NC}" >&2
            if [[ "$DEBUG_MODE" == "1" ]]; then
                # 只提取错误信息，不打印完整响应
                local error_msg=$(echo "$api_response" | python3 -c "import json, sys; data = json.load(sys.stdin); print(data.get('message', data.get('error', '未知错误')))" 2>/dev/null || echo "解析错误信息失败")
                echo -e "${YELLOW}[DEBUG] API 错误: $error_msg${NC}" >&2
            fi
            break
        fi
        
        # Debug 模式：检查 API 响应格式（输出到 stderr）
        if [[ "$DEBUG_MODE" == "1" ]]; then
            local has_notes=$(echo "$api_response" | python3 -c "
import json
import sys
try:
    data = json.load(sys.stdin)
    if 'notes' in data:
        print('true')
    else:
        print('false')
        sys.stderr.write(f'[DEBUG] API 响应中缺少 notes 字段，可用字段: {list(data.keys())}\\n')
except Exception as e:
    sys.stderr.write(f'[DEBUG] JSON 解析失败: {e}\\n')
    print('false')
" 2>&1)
            if [ "$has_notes" != "true" ]; then
                echo -e "${YELLOW}[DEBUG] 警告: API 响应格式可能不正确${NC}" >&2
            fi
        fi
        
        # 提取一周内的笔记（stderr 直接输出，stdout 用于返回 JSON 和边界状态）
        echo -e "${BLUE}正在提取一周内的笔记...${NC}" >&2
        local EXTRACT_BOUNDARY_STATUS=""
        local extract_output=$(extract_weekly_notes "$api_response")
        
    # Debug 模式：只打印 extract_output 的关键信息（不打印完整内容）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${YELLOW}[DEBUG] extract_output 长度: ${#extract_output}${NC}" >&2
    fi
        
        local weekly_notes=$(echo "$extract_output" | head -n 1)
        local boundary_found=$(echo "$extract_output" | tail -n 1)
        
        # Debug 模式：打印提取结果（输出到 stderr）
        if [[ "$DEBUG_MODE" == "1" ]]; then
            local notes_count=$(echo "$weekly_notes" | python3 -c "import json, sys; notes = json.load(sys.stdin); print(len(notes))" 2>/dev/null || echo "0")
            echo -e "${YELLOW}[DEBUG] 提取的笔记数量: $notes_count${NC}" >&2
            echo -e "${YELLOW}[DEBUG] 边界状态: $boundary_found${NC}" >&2
        fi
        
        # 如果遇到边界（找到时间小于一周前的笔记），停止分页
        if [ "$boundary_found" = "boundary_found" ]; then
            if [[ "$DEBUG_MODE" == "1" ]]; then
                echo -e "${YELLOW}[DEBUG] 遇到边界，停止分页${NC}" >&2
            fi
            has_more=false
        fi
        
        # 合并笔记到 all_notes（使用单独的 merge_notes 函数）
        if [[ "$DEBUG_MODE" == "1" ]]; then
            local existing_count=$(echo "$all_notes" | python3 -c "import json, sys; notes = json.load(sys.stdin); print(len(notes))" 2>/dev/null || echo "0")
            local new_count=$(echo "$weekly_notes" | python3 -c "import json, sys; notes = json.load(sys.stdin); print(len(notes))" 2>/dev/null || echo "0")
            echo -e "${YELLOW}[DEBUG] 合并前: 已有 $existing_count 个，新增 $new_count 个${NC}" >&2
        fi
        
        # 调用 merge_notes 函数合并笔记
        all_notes=$(merge_notes "$all_notes" "$weekly_notes")
        
        # Debug 模式：打印合并后的 all_notes
        if [[ "$DEBUG_MODE" == "1" ]]; then
            local merged_count=$(echo "$all_notes" | python3 -c "import json, sys; notes = json.load(sys.stdin); print(len(notes))" 2>/dev/null || echo "0")
            echo -e "${YELLOW}[DEBUG] 合并后 all_notes 数量: $merged_count${NC}" >&2
            echo -e "${YELLOW}[DEBUG] 合并后 all_notes 内容（前500字符）:${NC}" >&2
            echo "$all_notes" | head -c 500 >&2
            echo "" >&2
        fi
        
        # 如果没有遇到边界，需要继续分页，获取下一页的 hint
        if [ "$boundary_found" != "boundary_found" ]; then
            # 获取下一页的 hint
            hint=$(echo "$api_response" | python3 -c "
import json
import sys
try:
    data = json.load(sys.stdin)
    paging = data.get('paging', {})
    next_hint = paging.get('next', '')
    print(next_hint)
except:
    print('')
" 2>/dev/null)
            
            # 如果 hint 为空，说明没有更多数据了
            if [ -z "$hint" ]; then
                has_more=false
                if [[ "$DEBUG_MODE" == "1" ]]; then
                    echo -e "${YELLOW}[DEBUG] 没有更多数据（hint 为空），停止分页${NC}" >&2
                fi
            else
                if [[ "$DEBUG_MODE" == "1" ]]; then
                    echo -e "${YELLOW}[DEBUG] 继续分页，下一页 hint: $hint${NC}" >&2
                fi
            fi
        fi
    done
    
    # Debug 模式：打印最终结果
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${YELLOW}[DEBUG] get_all_weekly_notes 最终 all_notes 长度: ${#all_notes}${NC}" >&2
        echo -e "${YELLOW}[DEBUG] get_all_weekly_notes 最终 all_notes 内容（前500字符）:${NC}" >&2
        echo "$all_notes" | head -c 500 >&2
        echo "" >&2
        local final_count=$(echo "$all_notes" | python3 -c "import json, sys; print(len(json.load(sys.stdin)))" 2>/dev/null || echo "0")
        echo -e "${YELLOW}[DEBUG] get_all_weekly_notes 最终返回的笔记数: $final_count${NC}" >&2
    fi
    
    # 返回 JSON 数据（只输出到 stdout，确保是纯净的 JSON）
    # 验证返回的是有效的 JSON
    if ! echo "$all_notes" | python3 -c "import json, sys; json.load(sys.stdin)" 2>/dev/null; then
        # 如果不是有效的 JSON，返回空数组
        if [[ "$DEBUG_MODE" == "1" ]]; then
            echo -e "${RED}[DEBUG] 警告: all_notes 不是有效的 JSON，返回空数组${NC}" >&2
        fi
        echo "[]"
    else
        # 测试通过标记
        if [[ "$DEBUG_MODE" == "1" ]]; then
            echo -e "${GREEN}[DEBUG] ✓ get_all_weekly_notes ok${NC}" >&2
        fi
        echo "$all_notes"
    fi
}

# 已删除：Safari 和 DeepSeek AI 相关函数（不再使用，已改用 API 直接获取数据）

# 构建包含内链笔记的笔记内容 JSON
build_summary_note_json() {
    local notes_json="$1"
    local output_file="$2"
    local debug_mode="${3:-1}"
    
    python3 - "$notes_json" "$output_file" "$debug_mode" <<'PYTHON_SCRIPT'
import json
import sys
from datetime import datetime

try:
    notes_json = sys.argv[1]
    output_file = sys.argv[2]
    debug_mode = sys.argv[3] if len(sys.argv) > 3 else '1'
    
    # 清理输入：如果包含调试信息，提取 JSON 部分
    input_text = notes_json.strip()
    if not input_text:
        sys.stderr.write("[DEBUG] 输入为空\n")
        sys.exit(1)
    
    # 如果包含 [DEBUG]，尝试提取 JSON 数组
    if '[DEBUG]' in input_text:
        last_bracket = input_text.rfind('[')
        if last_bracket >= 0:
            json_candidate = input_text[last_bracket:]
            bracket_count = 0
            end_pos = -1
            for i, char in enumerate(json_candidate):
                if char == '[':
                    bracket_count += 1
                elif char == ']':
                    bracket_count -= 1
                    if bracket_count == 0:
                        end_pos = i + 1
                        break
            if end_pos > 0:
                input_text = json_candidate[:end_pos]
    
    # Debug 模式：打印输入数据
    if debug_mode == '1':
        sys.stderr.write("[DEBUG] 输入文本长度: {}\n".format(len(input_text)))
    
    # 解析笔记数据
    try:
        notes = json.loads(input_text)
    except json.JSONDecodeError as e:
        sys.stderr.write("[DEBUG] JSON 解析错误: {}\n".format(e))
        raise
    
    if debug_mode == '1':
        sys.stderr.write("[DEBUG] 输入笔记数量: {}\n".format(len(notes)))
    
    # 计算一周的时间跨度（从今天往前推7天）
    from datetime import timedelta
    today = datetime.now()
    week_ago = today - timedelta(days=7)
    
    # 格式化日期范围：11/29-12/6
    start_date_str = week_ago.strftime('%m/%d')
    end_date_str = today.strftime('%m/%d')
    # 标题后面加上笔记数量
    notes_count = len(notes)
    title = f'{start_date_str}-{end_date_str} 一周笔记总结（{notes_count} 篇）'
    
    # 构建内容节点
    content_nodes = []
    
    # 添加标题段落
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': title}]
    })
    
    # 添加空段落
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': ''}]
    })
    
    # 添加开场话
    opening_text = f'本周主业之外，业余我一共撰写了 {notes_count} 篇公开笔记。'
    
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': opening_text}]
    })
    
    # 添加空段落
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': ''}]
    })
    
    # 添加项目符号
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': '-'}]
    })
    
    # 添加空段落
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': ''}]
    })
    
    # 添加总结段落（留白，让用户自己填写）
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': '对本周进展我非常满意。'}]
    })
    
    # 添加空段落
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': ''}]
    })
    
    # 添加空段落
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': ''}]
    })
    
    # 邀请链接 URL
    invite_link_url = 'https://note.mowen.cn/note/vip?inviteCode=V-ODWSX6COJR'
    
    # 遍历每篇笔记
    for i, note in enumerate(notes):
        note_id = note.get('noteId', '')
        digest = note.get('digest', '')
        created_at = note.get('createdAt', '0')
        
        # 添加内链笔记节点
        if note_id:
            content_nodes.append({
                'type': 'note',
                'attrs': {
                    'uuid': note_id
                }
            })
        
        # 格式化发布时间（只显示日期）
        publish_date_str = ''
        try:
            created_ts = int(created_at)
            dt = datetime.fromtimestamp(created_ts)
            publish_date_str = dt.strftime('%Y-%m-%d')
        except:
            publish_date_str = created_at
        
        # 处理摘要内容（截取最长80字，后面加…）
        digest_clean = ''
        if digest:
            # 移除换行，合并为单行
            digest_clean = ' '.join(digest.split())
            # 截取80字
            if len(digest_clean) > 80:
                digest_clean = digest_clean[:80] + '…'
        
        # 将日期和摘要合并到一个段落（日期后加"："，然后直接跟摘要）
        if publish_date_str:
            if digest_clean:
                # 日期 + "：" + 摘要
                content_nodes.append({
                    'type': 'paragraph',
                    'content': [{'type': 'text', 'text': f'{publish_date_str}：{digest_clean}'}]
                })
            else:
                # 只有日期，后面加"："
                content_nodes.append({
                    'type': 'paragraph',
                    'content': [{'type': 'text', 'text': f'{publish_date_str}：'}]
                })
        elif digest_clean:
            # 只有摘要，没有日期
            content_nodes.append({
                'type': 'paragraph',
                'content': [{'type': 'text', 'text': digest_clean}]
            })
        else:
            # 既没有日期也没有摘要，添加一个空段落
            content_nodes.append({
                'type': 'paragraph',
                'content': [{'type': 'text', 'text': ''}]
            })
        
        # 如果不是最后一篇，添加空段落作为间隔
        if i < len(notes) - 1:
            content_nodes.append({
                'type': 'paragraph',
                'content': [{'type': 'text', 'text': ''}]
            })
    
    # 添加空段落（与前面内容之间有一个空行）
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': ''}]
    })
    
    # 添加分隔线
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': '---'}]
    })
    
    # 添加空段落
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': ''}]
    })
    
    # 添加日期（中文格式，去除前导零）
    year = today.year
    month = today.month
    day = today.day
    current_date = f'{year}年{month}月{day}日'
    
    week_day = today.strftime('%u')
    week_names = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日']
    week_name = week_names[int(week_day)] if week_day.isdigit() and int(week_day) < len(week_names) else ''
    
    content_nodes.append({
        'type': 'paragraph',
        'content': [{'type': 'text', 'text': f'📅 {current_date}{week_name}'}]
    })
    
    # 添加广告（带链接）
    ad_text = '💡 该篇写于终端，欢迎使用LINK_START我的邀请码LINK_END购买会员。'
    
    # 处理链接标记
    if 'LINK_START' in ad_text and 'LINK_END' in ad_text:
        try:
            parts = ad_text.split('LINK_START', 1)
            before_link = parts[0] if parts else ''
            
            if len(parts) > 1 and parts[1]:
                link_parts = parts[1].split('LINK_END', 1)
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
                
                content_nodes.append({
                    'type': 'paragraph',
                    'content': text_nodes
                })
            else:
                # 格式错误，直接添加原始文本
                content_nodes.append({
                    'type': 'paragraph',
                    'content': [{'type': 'text', 'text': ad_text}]
                })
        except Exception as e:
            # 处理链接时出错，直接添加原始文本
            content_nodes.append({
                'type': 'paragraph',
                'content': [{'type': 'text', 'text': ad_text}]
            })
    else:
        # 没有链接标记，直接添加文本
        content_nodes.append({
            'type': 'paragraph',
            'content': [{'type': 'text', 'text': ad_text}]
        })
    
    # 根据 debug 模式设置 autoPublish
    auto_publish = False if debug_mode == '1' else True
    
    if debug_mode == '1':
        sys.stderr.write("[DEBUG] autoPublish 设置为: {}\n".format(auto_publish))
        sys.stderr.write("[DEBUG] 内容节点数量: {}\n".format(len(content_nodes)))
    
    # 构建 payload
    payload = {
        'body': {
            'type': 'doc',
            'content': content_nodes
        },
        'settings': {
            'autoPublish': auto_publish,
            'tags': []
        }
    }
    
    # 写入文件
    with open(output_file, 'w', encoding='utf-8') as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)
    
    if debug_mode == '1':
        sys.stderr.write("[DEBUG] ✓ build_summary_note_json ok ({} 个内容节点)\n".format(len(content_nodes)))
    
    sys.exit(0)
except Exception as e:
    import traceback
    sys.stderr.write(f"Error: {e}\n")
    sys.stderr.write(traceback.format_exc())
    sys.exit(1)
PYTHON_SCRIPT
}

# 已删除：Safari 和 DeepSeek AI 相关函数（不再使用，已改用 API 直接获取数据）

# 发送 API 请求创建笔记
create_summary_note() {
    local json_file="$1"
    
    echo -e "${BLUE}正在发表总结笔记...${NC}"
    
    # Debug 模式：打印 API 端点
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${YELLOW}[DEBUG] API 端点: $API_ENDPOINT${NC}"
    fi
    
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
    
    # Debug 模式：只打印关键信息（不打印完整响应）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${YELLOW}[DEBUG] API 响应长度: ${#response}${NC}" >&2
        # 只提取关键信息：noteId 或错误信息
        local note_id_check=$(echo "$response" | python3 -c "import json, sys; data = json.load(sys.stdin); print(data.get('noteId', data.get('message', '无 noteId')))" 2>/dev/null || echo "解析失败")
        echo -e "${YELLOW}[DEBUG] API 响应关键信息: $note_id_check${NC}" >&2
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
        if [[ "$DEBUG_MODE" == "1" ]]; then
            echo -e "${YELLOW}📝 调试模式：笔记已创建为私有（只有你可见）${NC}"
        fi
        return 0
    else
        echo -e "${RED}✗ 笔记创建失败${NC}"
        if [[ "$DEBUG_MODE" != "1" ]]; then
            echo "$response" | python3 -m json.tool 2>/dev/null || echo "$response"
        else
            # Debug 模式：只提取错误信息
            local error_msg=$(echo "$response" | python3 -c "import json, sys; data = json.load(sys.stdin); print(data.get('message', data.get('error', '未知错误')))" 2>/dev/null || echo "解析错误信息失败")
            echo -e "${YELLOW}[DEBUG] 错误信息: $error_msg${NC}" >&2
        fi
        return 1
    fi
    
    # 测试通过标记
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${GREEN}[DEBUG] ✓ create_summary_note ok${NC}" >&2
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
    echo -e "${BLUE}================================${NC}"
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${YELLOW}调试模式：笔记将创建为私有（不公开发表）${NC}"
    else
        echo -e "${YELLOW}正常模式：笔记将公开发表${NC}"
    fi
    echo ""
    
    # 1. 获取一周内的笔记（通过 API）
    echo -e "${BLUE}开始获取笔记...${NC}" >&2
    # 使用临时文件分离 stdout 和 stderr
    local notes_temp_file=$(mktemp)
    local notes_stderr_file=$(mktemp)
    get_all_weekly_notes > "$notes_temp_file" 2> "$notes_stderr_file"
    # 显示 stderr 中的调试信息
    if [[ "$DEBUG_MODE" == "1" ]]; then
        cat "$notes_stderr_file" >&2
    fi
    local all_notes_data=$(cat "$notes_temp_file" 2>/dev/null)
    rm -f "$notes_temp_file" "$notes_stderr_file"
    
    # Debug 模式：打印返回的数据（输出到 stderr）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        local data_count=$(echo "$all_notes_data" | python3 -c "import json, sys; notes = json.load(sys.stdin); print(len(notes))" 2>/dev/null || echo "0")
        echo -e "${YELLOW}[DEBUG] get_all_weekly_notes 返回的笔记数: $data_count${NC}" >&2
    fi
    
    # 清理返回的数据：只保留最后一个 JSON 数组
    # 如果包含调试信息，提取最后一个 []
    if echo "$all_notes_data" | grep -q "\[DEBUG\]"; then
        all_notes_data=$(echo "$all_notes_data" | python3 -c "
import json
import sys
import re

text = sys.stdin.read()
# 查找最后一个 JSON 数组
last_bracket = text.rfind('[')
if last_bracket >= 0:
    json_candidate = text[last_bracket:]
    # 找到匹配的 ]
    bracket_count = 0
    end_pos = -1
    for i, char in enumerate(json_candidate):
        if char == '[':
            bracket_count += 1
        elif char == ']':
            bracket_count -= 1
            if bracket_count == 0:
                end_pos = i + 1
                break
    if end_pos > 0:
        try:
            json_str = json_candidate[:end_pos]
            json.loads(json_str)  # 验证
            print(json_str)
        except:
            print('[]')
    else:
        print('[]')
else:
    print('[]')
" 2>/dev/null || echo "[]")
    fi
    
    # 解析笔记列表
    local notes_count=$(echo "$all_notes_data" | python3 -c "
import json
import sys
try:
    input_text = sys.stdin.read().strip()
    if not input_text:
        print(0)
        sys.exit(0)
    notes = json.loads(input_text)
    print(len(notes))
except Exception as e:
    sys.stderr.write(f'Error parsing notes: {e}\\n')
    print(0)
" 2>&1)
    
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${YELLOW}[DEBUG] 解析后的笔记数量: $notes_count${NC}"
    fi
    
    if [ "$notes_count" -eq 0 ]; then
        echo -e "${YELLOW}未找到一周内的笔记${NC}"
        if [[ "$DEBUG_MODE" == "1" ]]; then
            echo -e "${YELLOW}[DEBUG] all_notes_data 内容: $all_notes_data${NC}"
        fi
        exit 0
    fi
    
    echo -e "${GREEN}找到 $notes_count 篇一周内的笔记${NC}\n"
    
    # Debug 模式：打印所有收集的笔记数据
    if [[ "$DEBUG_MODE" == "1" ]]; then
        local total_count=$(echo "$all_notes_data" | python3 -c "import json, sys; notes = json.load(sys.stdin); print(len(notes))" 2>/dev/null || echo "0")
        echo -e "${YELLOW}[DEBUG] 收集到的笔记总数: $total_count${NC}" >&2
    fi
    
    # 2. 构建总结笔记 JSON（直接使用 digest，不需要 AI 总结）
    local temp_json_file=$(mktemp)
    build_summary_note_json "$all_notes_data" "$temp_json_file" "$DEBUG_MODE"
    
    if [ $? -ne 0 ]; then
        echo -e "${RED}构建笔记 JSON 失败${NC}"
        exit 1
    fi
    
    # Debug 模式：只打印关键信息（不打印完整 JSON）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        local json_size=$(stat -f%z "$temp_json_file" 2>/dev/null || stat -c%s "$temp_json_file" 2>/dev/null || echo "0")
        echo -e "${YELLOW}[DEBUG] 构建的笔记 JSON 文件大小: ${json_size} 字节${NC}" >&2
    fi
    
    # 3. 发表笔记
    create_summary_note "$temp_json_file"
    
    # 清理临时文件
    rm -f "$temp_json_file" "$TEMP_NOTES_FILE" "$TEMP_SUMMARY_FILE"
    
    # 测试通过标记
    if [[ "$DEBUG_MODE" == "1" ]]; then
        echo -e "${GREEN}[DEBUG] ✓ main ok${NC}" >&2
    fi
    
    echo -e "\n${GREEN}✅ 完成!${NC}"
}

# 启动主程序
main

