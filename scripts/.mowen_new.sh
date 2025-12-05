#!/bin/bash

# MOWEN API 交互式 Shell
# 使用方法: ./mowen_new.sh [enable_mmview] [enable_image_upload] [enable_ai_check] [debug_mode] [content]
#   参数1 - enable_mmview: 1 = 调用 mmview（默认），0 = 不调用 mmview
#   参数2 - enable_image_upload: 1 = 上传剪贴板图片（默认），0 = 不上传
#   参数3 - enable_ai_check: 1 = AI 错别字检查（默认），0 = 不检查
#   参数4 - debug_mode: 1 = 调试模式（打印详细信息，不自动发布），0 = 正常模式（默认）
#   参数5 - content: 可选，如果提供则直接使用该内容发表笔记，跳过交互式输入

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

# mmview 开关（默认启用）
ENABLE_MMVIEW="${1:-1}"

# 图片上传开关（默认启用）
ENABLE_IMAGE_UPLOAD="${2:-1}"

# AI 错别字检查开关（默认启用）
ENABLE_AI_CHECK="${3:-1}"

# 调试模式开关（默认禁用，1为启用）
DEBUG_MODE="${4:-0}"

# 直接提供的文本内容（可选，如果提供则跳过交互式输入）
# 使用 "${@:5}" 获取第5个参数及之后的所有参数，支持包含空格的内容
DIRECT_CONTENT="${*:5}"

# 上传图片相关的 API
UPLOAD_AUTH_ENDPOINT="${API_BASE_URL}/api/open/api/v1/upload/prepare"
IMAGE_ID=""  # 全局变量，存储上传后的图片ID

# ============================================
# 工具函数
# ============================================

# 压缩图片
# 参数：$1 = 输入图片路径，$2 = 输出图片路径，$3 = 质量(1-100)
# 返回：0 = 成功，1 = 失败
compress_image() {
    local input_path="$1"
    local output_path="$2"
    local quality="${3:-80}"
    
    # 使用 Python + imageio 压缩图片
    python3 -c "
import sys
try:
    import imageio.v3 as iio
    
    # 读取图片
    image = iio.imread('$input_path')
    
    # 压缩保存为 JPEG（quality=80）
    iio.imwrite('$output_path', image, quality=$quality)
    
    sys.exit(0)
except ImportError:
    sys.stderr.write('警告: imageio 未安装，将跳过压缩\\n')
    sys.stderr.write('安装方法: pip3 install imageio\\n')
    sys.exit(1)
except Exception as e:
    sys.stderr.write(f'压缩失败: {e}\\n')
    sys.exit(1)
" 2>/dev/null
    
    return $?
}

# 检查剪贴板是否有图片，如果有则保存为临时文件
# 返回：0 = 有图片并保存成功，1 = 没有图片或保存失败
check_and_save_clipboard_image() {
    local temp_image="/tmp/mowen_clipboard_$(date +%s).png"
    
    # 尝试使用 pngpaste（macOS 推荐工具）
    if command -v pngpaste >/dev/null 2>&1; then
        if pngpaste "$temp_image" 2>/dev/null; then
            echo "$temp_image"
            return 0
        fi
    fi
    
    # 尝试使用 osascript（macOS 系统自带）
    if [[ "$OSTYPE" == "darwin"* ]]; then
        if osascript -e 'try' -e 'set theImage to the clipboard as «class PNGf»' -e 'return true' -e 'on error' -e 'return false' -e 'end try' 2>/dev/null | grep -q "true"; then
            # 使用 osascript 保存图片
            osascript <<EOF 2>/dev/null
                set theImage to the clipboard as «class PNGf»
                set theFile to open for access POSIX file "$temp_image" with write permission
                write theImage to theFile
                close access theFile
EOF
            if [ -f "$temp_image" ]; then
                echo "$temp_image"
                return 0
            fi
        fi
    fi
    
    # Linux 系统尝试使用 xclip
    if command -v xclip >/dev/null 2>&1; then
        if xclip -selection clipboard -t image/png -o > "$temp_image" 2>/dev/null; then
            if [ -s "$temp_image" ]; then
                echo "$temp_image"
                return 0
            fi
        fi
        rm -f "$temp_image"
    fi
    
    return 1
}

# 获取文件上传凭证（接口一）
# 返回：通过全局变量返回上传信息
get_upload_credentials() {
    local file_path="$1"
    local file_name=$(basename "$file_path")
    local file_size=$(stat -f%z "$file_path" 2>/dev/null || stat -c%s "$file_path" 2>/dev/null)
    
    # 构建请求体（根据 API 文档：fileType: 1=图片, 2=音频, 3=PDF，fileName: 可选）
    local request_body=$(python3 -c "
import json
data = {
    'fileType': 1,
    'fileName': '$file_name'
}
print(json.dumps(data))
")
    
    # 调用 API 获取上传凭证
    local response=$(curl -s -X POST "$UPLOAD_AUTH_ENDPOINT" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer $MOWEN_API_KEY" \
        -d "$request_body")
    
    # Debug 模式：打印请求体和响应（输出到 stderr）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        >&2 echo -e "${YELLOW}[DEBUG] 上传凭证请求体:${NC}"
        >&2 echo "$request_body" | python3 -m json.tool 2>/dev/null || >&2 echo "$request_body"
        >&2 echo -e "${YELLOW}[DEBUG] 上传凭证响应:${NC}"
        >&2 echo "$response" | python3 -m json.tool 2>/dev/null || >&2 echo "$response"
    fi
    
    # 检查是否成功
    if ! command -v python3 >/dev/null 2>&1; then
        echo -e "${RED}错误: 需要 Python 3 来解析响应${NC}"
        return 1
    fi
    
    # 解析响应（解析 form 表单字段）- 使用测试脚本验证的方法
    local form_data=$(echo "$response" | python3 -c "
import json, sys
try:
    data = json.load(sys.stdin)
    form = data.get('form', {})
    # 输出为 key=value 格式，每行一个（与测试脚本相同）
    for key, value in form.items():
        print(f'{key}={value}')
except Exception as e:
    sys.stderr.write(f'Error: {e}\n')
    pass
" 2>/dev/null)
    
    if [ -z "$form_data" ]; then
        echo -e "${RED}获取上传凭证失败${NC}"
        echo "$response" | python3 -m json.tool 2>/dev/null || echo "$response"
        return 1
    fi
    
    # Debug 模式：打印表单数据（输出到 stderr）
    if [[ "$DEBUG_MODE" == "true" ]]; then
        >&2 echo -e "${YELLOW}[DEBUG] 表单数据已获取（key=value格式）${NC}"
        >&2 echo -e "${YELLOW}[DEBUG] 表单字段数量: $(echo "$form_data" | wc -l)${NC}"
    fi
    
    # 通过 echo 返回整个表单数据
    echo "$form_data"
    return 0
}

# 上传图片到 OSS（接口二）
# 参数：$1 = 图片文件路径，$2 = 表单数据
upload_image_to_oss() {
    local file_path="$1"
    local form_data="$2"
    
    # 解析表单字段（使用测试脚本验证的方法：key=value 格式）
    local endpoint=$(echo "$form_data" | grep '^endpoint=' | cut -d'=' -f2-)
    local key=$(echo "$form_data" | grep '^key=' | cut -d'=' -f2-)
    local policy=$(echo "$form_data" | grep '^policy=' | cut -d'=' -f2-)
    local callback=$(echo "$form_data" | grep '^callback=' | cut -d'=' -f2-)
    local success_action_status=$(echo "$form_data" | grep '^success_action_status=' | cut -d'=' -f2-)
    local x_oss_signature_version=$(echo "$form_data" | grep '^x-oss-signature-version=' | cut -d'=' -f2-)
    local x_oss_credential=$(echo "$form_data" | grep '^x-oss-credential=' | cut -d'=' -f2-)
    local x_oss_date=$(echo "$form_data" | grep '^x-oss-date=' | cut -d'=' -f2-)
    local x_oss_signature=$(echo "$form_data" | grep '^x-oss-signature=' | cut -d'=' -f2-)
    local x_oss_meta_mo_uid=$(echo "$form_data" | grep '^x-oss-meta-mo-uid=' | cut -d'=' -f2-)
    local x_file_name=$(echo "$form_data" | grep '^x:file_name=' | cut -d'=' -f2-)
    local x_file_id=$(echo "$form_data" | grep '^x:file_id=' | cut -d'=' -f2-)
    local x_file_uid=$(echo "$form_data" | grep '^x:file_uid=' | cut -d'=' -f2-)
    
    # Debug 模式：打印上传信息和解析的字段（输出到 stderr，避免混入返回值）
    if [[ "$DEBUG_MODE" == "true" ]]; then
        >&2 echo -e "${YELLOW}[DEBUG] ========== OSS 上传参数 ==========${NC}"
        >&2 echo -e "${YELLOW}[DEBUG] Endpoint: $endpoint${NC}"
        >&2 echo -e "${YELLOW}[DEBUG] Key: $key${NC}"
        >&2 echo -e "${YELLOW}[DEBUG] File ID (x:file_id): $x_file_id${NC}"
        >&2 echo -e "${YELLOW}[DEBUG] File UID (x:file_uid): $x_file_uid${NC}"
        >&2 echo -e "${YELLOW}[DEBUG] File Name (x:file_name): $x_file_name${NC}"
        >&2 echo -e "${YELLOW}[DEBUG] Success Action Status: $success_action_status${NC}"
        >&2 echo -e "${YELLOW}[DEBUG] 图片文件路径: $file_path${NC}"
        >&2 echo -e "${YELLOW}[DEBUG] ======================================${NC}"
    fi
    
    # 检测文件类型（根据扩展名）
    local file_extension="${file_path##*.}"
    local content_type="image/jpeg"
    if [[ "$file_extension" == "png" ]]; then
        content_type="image/png"
    fi
    
    # 使用 multipart/form-data POST 请求
    local http_code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$endpoint" \
        -F "key=$key" \
        -F "policy=$policy" \
        -F "callback=$callback" \
        -F "success_action_status=$success_action_status" \
        -F "x-oss-signature-version=$x_oss_signature_version" \
        -F "x-oss-credential=$x_oss_credential" \
        -F "x-oss-date=$x_oss_date" \
        -F "x-oss-signature=$x_oss_signature" \
        -F "x-oss-meta-mo-uid=$x_oss_meta_mo_uid" \
        -F "x:file_name=$x_file_name" \
        -F "x:file_id=$x_file_id" \
        -F "x:file_uid=$x_file_uid" \
        -F "file=@$file_path;type=$content_type")
    
    # Debug 模式：打印HTTP状态码（输出到 stderr）
    if [[ "$DEBUG_MODE" == "true" ]]; then
        >&2 echo -e "${YELLOW}[DEBUG] 上传 HTTP 状态码: $http_code${NC}"
    fi
    
    if [[ "$http_code" == "200" ]]; then
        # 返回 file_id
        echo "$x_file_id"
        return 0
    else
        echo -e "${RED}图片上传失败，HTTP 状态码: $http_code${NC}"
        return 1
    fi
}

# 处理剪贴板图片上传流程
# 返回：0 = 成功，1 = 失败或没有图片
process_clipboard_image() {
    echo -e "${BLUE}检查剪贴板中是否有图片...${NC}"
    
    local temp_image
    temp_image=$(check_and_save_clipboard_image)
    
    if [ $? -ne 0 ] || [ -z "$temp_image" ]; then
        echo -e "${YELLOW}剪贴板中没有图片${NC}"
        return 1
    fi
    
    echo -e "${GREEN}✓ 检测到剪贴板图片，已保存到: $temp_image${NC}"
    
    # 获取原始文件大小
    local original_size=$(stat -f%z "$temp_image" 2>/dev/null || stat -c%s "$temp_image" 2>/dev/null)
    
    # 压缩图片
    echo -e "${BLUE}正在压缩图片（quality=80）...${NC}"
    local compressed_image="/tmp/mowen_compressed_$(date +%s).jpg"
    
    if compress_image "$temp_image" "$compressed_image" 80; then
        local compressed_size=$(stat -f%z "$compressed_image" 2>/dev/null || stat -c%s "$compressed_image" 2>/dev/null)
        local reduction=$((100 - compressed_size * 100 / original_size))
        echo -e "${GREEN}✓ 图片压缩成功${NC}"
        echo -e "${YELLOW}  原始大小: $original_size 字节${NC}"
        echo -e "${YELLOW}  压缩后: $compressed_size 字节${NC}"
        echo -e "${YELLOW}  压缩率: ${reduction}%${NC}"
        
        # 删除原始图片，使用压缩后的图片
        rm -f "$temp_image"
        temp_image="$compressed_image"
    else
        echo -e "${YELLOW}⚠️  图片压缩失败或 imageio 未安装，使用原始图片${NC}"
        echo -e "${YELLOW}  安装 imageio: pip3 install imageio${NC}"
    fi
    
    echo -e "${BLUE}正在获取上传凭证...${NC}"
    
    # 获取上传凭证（表单数据）
    local form_data
    form_data=$(get_upload_credentials "$temp_image")
    
    if [ $? -ne 0 ] || [ -z "$form_data" ]; then
        rm -f "$temp_image"
        return 1
    fi
    
    echo -e "${GREEN}✓ 获取上传凭证成功${NC}"
    echo -e "${BLUE}正在上传图片...${NC}"
    
    # 上传图片
    local uploaded_file_id
    uploaded_file_id=$(upload_image_to_oss "$temp_image" "$form_data")
    
    if [ $? -eq 0 ] && [ -n "$uploaded_file_id" ]; then
        echo -e "${GREEN}✓ 图片上传成功! 图片 ID: $uploaded_file_id${NC}"
        IMAGE_ID="$uploaded_file_id"
        
        # Debug 模式：打印图片 ID（输出到 stderr）
        if [[ "$DEBUG_MODE" == "1" ]]; then
            >&2 echo -e "${YELLOW}[DEBUG] 设置全局变量 IMAGE_ID = $IMAGE_ID${NC}"
        fi
        
        rm -f "$temp_image"
        return 0
    else
        rm -f "$temp_image"
        return 1
    fi
}

# 检查是否设置了 API Key
check_api_key() {
    if [ -z "$MOWEN_API_KEY" ]; then
        echo -e "${RED}错误: 未设置 MOWEN_API_KEY 环境变量${NC}"
        echo "请先设置: export MOWEN_API_KEY='your_api_key'"
        exit 1
    fi
}

# 打印欢迎信息
print_welcome() {
    local mmview_status="已启用"
    if [[ "$ENABLE_MMVIEW" == "0" ]]; then
        mmview_status="已禁用"
    fi
    
    local image_upload_status="已禁用"
    if [[ "$ENABLE_IMAGE_UPLOAD" == "1" ]]; then
        image_upload_status="已启用"
    fi
    
    local debug_status="已禁用"
    if [[ "$DEBUG_MODE" == "1" ]]; then
        debug_status="已启用（笔记会提交但不自动发布，仅作者可见）"
    fi
    
    local ai_check_status="已禁用"
    if [[ "$ENABLE_AI_CHECK" == "1" ]] && [ -n "$DEEPSEEK_API_KEY" ]; then
        ai_check_status="已启用"
    fi
    
    echo -e "${BLUE}================================${NC}"
    echo -e "${BLUE}   MOWEN API 交互式 Shell${NC}"
    echo -e "${BLUE}================================${NC}"
    echo -e "${YELLOW}输入你的消息,可以多行输入${NC}"
    echo -e "${YELLOW}输入 'ok' 后按回车提交${NC}"
    echo -e "${YELLOW}输入 'quit' 或 'exit' 退出${NC}"
    echo -e "${BLUE}--------------------------------${NC}"
    echo -e "${BLUE}mmview 自动打开: ${mmview_status}${NC}"
    echo -e "${BLUE}剪贴板图片上传: ${image_upload_status}${NC}"
    echo -e "${BLUE}AI 错别字检查: ${ai_check_status}${NC}"
    echo -e "${BLUE}调试模式: ${debug_status}${NC}"
    echo -e "${BLUE}================================${NC}\n"
}

# 读取用户多行输入
# 返回：用户输入的内容（通过 echo 返回）
read_user_input() {
    # 将提示符输出到 stderr，避免混入用户输入
    >&2 echo -e "${GREEN}你 >${NC} "
    
    local user_input=""
    local should_submit=false
    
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
    
    # 如果输入为空且没有标记提交,返回空
    if [ -z "$user_input" ] && [ "$should_submit" = false ]; then
        echo ""
        return 1
    fi
    
    # 如果标记了提交但内容为空，也返回空
    if [ -z "$user_input" ] && [ "$should_submit" = true ]; then
        echo ""
        return 1
    fi
    
    echo "$user_input"
    return 0
}

# 使用 DeepSeek AI 检查并修正错别字
# 参数：$1 = 原始内容
# 返回：修正后的内容（如果 API 失败则返回原内容）
check_and_correct_text() {
    local content="$1"
    
    # 检查是否启用了 AI 检查
    if [[ "$ENABLE_AI_CHECK" != "1" ]]; then
        if [[ "$DEBUG_MODE" == "1" ]]; then
            >&2 echo -e "${YELLOW}[DEBUG] AI 检查已禁用，跳过 AI 检查${NC}"
        fi
        echo "$content"
        return 0
    fi
    
    # 检查是否设置了 DeepSeek API Key
    if [ -z "$DEEPSEEK_API_KEY" ]; then
        if [[ "$DEBUG_MODE" == "1" ]]; then
            >&2 echo -e "${YELLOW}[DEBUG] 未设置 DEEPSEEK_API_KEY，跳过 AI 检查${NC}"
        fi
        echo "$content"
        return 0
    fi
    
    >&2 echo -e "${BLUE}🤖 正在使用 DeepSeek AI 检查错别字...${NC}"
    
    # 构建请求体
    local request_body=$(python3 -c "
import json
import sys

content = '''$content'''

system_prompt = '''你是一个专业的文本编辑助手。请检查文章中的错别字、语法错误和语句不通顺之处，进行最小程度的修改，保持原意不变。

要求：
1. 只修正明显的错别字和语法错误
2. 对于不通顺的语句进行最小调整
3. 保持原文的语气和风格
4. 不要添加、删除或大幅改写内容
5. 只返回修正后的完整文本，不要有其他说明

如果文本没有错误，原样返回即可。'''

user_prompt = f'请检查并修正以下文本：\n\n{content}'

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
    
    # Debug 模式：打印响应
    if [[ "$DEBUG_MODE" == "1" ]]; then
        >&2 echo -e "${YELLOW}[DEBUG] DeepSeek API 响应:${NC}"
        >&2 echo "$response" | python3 -m json.tool 2>/dev/null || >&2 echo "$response"
    fi
    
    # 解析响应，提取修正后的内容
    local corrected=$(echo "$response" | python3 -c "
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
    
    if [ $? -eq 0 ] && [ -n "$corrected" ]; then
        >&2 echo -e "${GREEN}✓ AI 检查完成${NC}"
        echo "$corrected"
        return 0
    else
        >&2 echo -e "${YELLOW}⚠️  AI 检查失败，使用原始内容${NC}"
        echo "$content"
        return 0
    fi
}

# 在内容底部添加日期和广告
# 参数：$1 = 用户输入内容
# 返回：添加了日期和广告的完整内容
append_date_and_ad() {
    local content="$1"
    
    # 获取当前日期（中文格式）
    local current_date=$(date '+%Y年%-m月%-d日')
    local week_day=$(date '+%u')
    local week_name=""
    
    case $week_day in
        1) week_name="周一" ;;
        2) week_name="周二" ;;
        3) week_name="周三" ;;
        4) week_name="周四" ;;
        5) week_name="周五" ;;
        6) week_name="周六" ;;
        7) week_name="周日" ;;
    esac
    
    # 在内容底部添加日期和广告
    echo "$content"$'\n'$'\n'"---"$'\n'$'\n'"📅 ${current_date}${week_name}"$'\n'"💡 此篇系用终端脚本撰写，欢迎使用LINK_START我的邀请码LINK_END购买会员。"
}

# 使用 Python 构建 JSON 请求体（使用临时文件处理长文本）
# 参数：$1 = 输入文件，$2 = 输出文件，$3 = 图片ID（可选），$4 = debug模式（可选）
build_json_payload() {
    local input_file="$1"
    local output_file="$2"
    local image_id="${3:-}"
    local debug_mode="${4:-false}"
    
    python3 - "$input_file" "$output_file" "$image_id" "$debug_mode" <<'PYTHON_SCRIPT'
import json
import sys

try:
    # 检查参数
    if len(sys.argv) < 3:
        sys.stderr.write("Error: Missing arguments\n")
        sys.exit(1)
    
    input_file = sys.argv[1]
    output_file = sys.argv[2]
    image_id = sys.argv[3] if len(sys.argv) > 3 else None
    debug_mode = sys.argv[4] if len(sys.argv) > 4 and sys.argv[4] == '1' else False
    
    # 从文件读取文本（避免命令行参数长度限制）
    with open(input_file, 'r', encoding='utf-8') as f:
        text = f.read()
    
    # 将文本按行分割，保留所有换行
    lines = text.split('\n')
    # 移除最后一个空行（如果有）
    if lines and lines[-1] == '':
        lines = lines[:-1]
    
    # 检测代码块：识别被 ``` 包围的内容
    # 标记每一行是否在代码块内
    in_code_block = False
    code_block_lines = set()
    code_block_start_idx = None
    
    for idx, line in enumerate(lines):
        stripped = line.strip()
        # 检测代码块开始标记（三个反引号）
        if stripped == '```':
            if not in_code_block:
                # 代码块开始
                in_code_block = True
                code_block_start_idx = idx
            else:
                # 代码块结束
                in_code_block = False
                # 标记从开始到结束（包括边界）的所有行为代码块
                if code_block_start_idx is not None:
                    for i in range(code_block_start_idx, idx + 1):
                        code_block_lines.add(i)
                    code_block_start_idx = None
    
    # 如果最后还在代码块内（没有结束标记），也标记为代码块
    if in_code_block and code_block_start_idx is not None:
        for i in range(code_block_start_idx, len(lines)):
            code_block_lines.add(i)
    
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
        stripped = line.strip()
        
        # 如果这一行只是代码块分隔符（```），添加一个空段落作为间距，但不添加 ``` 本身
        if stripped == '```':
            content_nodes.append({
                'type': 'paragraph',
                'content': [{'type': 'text', 'text': ''}]
            })
            continue
        
        # 检查当前行是否在代码块内
        is_in_code_block = idx in code_block_lines
        # 检查前一行是否在代码块内
        prev_in_code_block = (idx - 1) in code_block_lines if idx > 0 else False
        # 检查下一行是否在代码块内
        next_in_code_block = (idx + 1) in code_block_lines if idx + 1 < total_paras else False
        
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
        # 但是代码块内的行不添加空段落，代码块前后也不添加空段落
        if idx < total_paras - 1 and not is_empty:
            # 检查下一个段落是否为空
            next_line = paragraphs[idx + 1][0] if idx + 1 < total_paras and paragraphs[idx + 1] else ''
            next_is_empty = not next_line.strip() if next_line else True
            
            # 检查是否是日期段落（包含📅）和广告段落（包含💡）相邻的情况
            # 如果日期和广告相邻，不添加空段落，让它们紧凑在一起
            is_date_line = '📅' in line
            is_adv_line = '💡' in (next_line if next_line else '')
            
            # 代码块相关检查：
            # 1. 当前行在代码块内，不添加空段落
            # 2. 下一行在代码块内，不添加空段落（代码块前不隔行）
            # 由于已经跳过了 ``` 行，代码块后的处理由 is_in_code_block 和 next_in_code_block 控制
            
            # 只有当下一个段落不是空段落，且不是日期和广告相邻的情况，且不在代码块内/前后时，才添加空段落
            if (not next_is_empty and 
                not (is_date_line and is_adv_line) and
                not is_in_code_block and
                not next_in_code_block):
                content_nodes.append({
                    'type': 'paragraph',
                    'content': [{'type': 'text', 'text': ''}]
                })
    
    # 如果有图片 ID，在最后添加图片节点
    if image_id and image_id.strip():
        # 添加一个空段落作为间隔
        content_nodes.append({
            'type': 'paragraph',
            'content': [{'type': 'text', 'text': ''}]
        })
        
        # 添加图片节点
        content_nodes.append({
            'type': 'image',
            'attrs': {
                'uuid': image_id.strip(),
                'align': 'left'
            }
        })
    
    # 根据 debug 模式设置 autoPublish
    auto_publish = False if debug_mode else True
    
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
    
    # Debug 模式：打印图片 ID 和 payload
    if debug_mode:
        sys.stderr.write(f"\n[DEBUG] Python - image_id 参数: {image_id}\n")
        sys.stderr.write(f"[DEBUG] Python - autoPublish 设置为: {auto_publish}\n")
        if not auto_publish:
            sys.stderr.write(f"[DEBUG] Python - 笔记将提交但不自动发布（只有作者可见）\n")
        sys.stderr.write(f"[DEBUG] Python - 内容节点数量: {len(content_nodes)}\n")
        if image_id:
            sys.stderr.write(f"[DEBUG] Python - 图片节点已添加（align: left）\n")
    
    # 将 JSON 写入输出文件
    with open(output_file, 'w', encoding='utf-8') as f:
        json.dump(payload, f, ensure_ascii=False, indent=2 if debug_mode else None)
except Exception as e:
    import traceback
    sys.stderr.write(f"Error: {e}\n")
    sys.stderr.write(traceback.format_exc())
    sys.exit(1)
PYTHON_SCRIPT
}

# 发送 API 请求
# 参数：$1 = 内容，$2 = 图片ID（可选）
# 返回：API 响应（通过 echo 返回）
send_api_request() {
    local content="$1"
    local image_id="${2:-}"
    
    # 输出到 stderr，避免混入返回值
    >&2 echo -e "\n${BLUE}正在发送请求...${NC}\n"
    
    # 创建临时文件存储输入文本和 JSON（避免长文本导致的问题）
    local temp_input_file=$(mktemp)
    local temp_json_file=$(mktemp)
    
    # 设置临时文件权限（确保可读写）
    chmod 600 "$temp_input_file"
    chmod 600 "$temp_json_file"
    
    # 将用户输入写入临时文件
    printf '%s' "$content" > "$temp_input_file"
    
    # Debug 模式：打印将要传递的图片 ID（输出到 stderr）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        >&2 echo -e "${YELLOW}[DEBUG] 传递给 build_json_payload 的图片 ID: '$image_id'${NC}"
    fi
    
    # 构建 JSON 请求体（按照 API 文档格式）
    if ! build_json_payload "$temp_input_file" "$temp_json_file" "$image_id" "$DEBUG_MODE"; then
        >&2 echo -e "${RED}错误: 无法构建 JSON 请求体，请确保已安装 Python 3${NC}\n"
        rm -f "$temp_input_file" "$temp_json_file"
        return 1
    fi
    
    # 检查 JSON 文件是否生成
    if [ ! -s "$temp_json_file" ]; then
        >&2 echo -e "${RED}错误: JSON 请求体为空${NC}\n"
        rm -f "$temp_input_file" "$temp_json_file"
        return 1
    fi
    
    # Debug 模式：打印完整的 JSON 请求体（输出到 stderr）
    if [[ "$DEBUG_MODE" == "1" ]]; then
        >&2 echo -e "${YELLOW}[DEBUG] ==================== JSON 请求体 ====================${NC}"
        >&2 cat "$temp_json_file" | python3 -m json.tool 2>/dev/null || >&2 cat "$temp_json_file"
        >&2 echo -e "${YELLOW}[DEBUG] ====================================================${NC}"
        >&2 echo -e "${BLUE}[DEBUG] 正在提交笔记到服务器（autoPublish=false，不自动发布）...${NC}"
    fi
    
    # 发送 API 请求（从文件读取 JSON，避免命令行长度限制）
    local response=$(curl -s -X POST "$API_ENDPOINT" \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer $MOWEN_API_KEY" \
        --data-binary "@$temp_json_file")
    
    # 清理临时文件
    rm -f "$temp_input_file" "$temp_json_file"
    
    # 检查 curl 是否成功
    if [ $? -ne 0 ]; then
        >&2 echo -e "${RED}错误: 无法连接到 API${NC}\n"
        return 1
    fi
    
    # 只输出纯 JSON 响应到 stdout
    echo "$response"
    return 0
}

# 处理 API 响应
# 参数：$1 = API 响应 JSON
# 返回：0 = 成功，1 = 失败
handle_response() {
    local response="$1"
    
    echo -e "${GREEN}MOWEN >${NC}"
    
    # 检查是否有 Python
    if ! command -v python3 >/dev/null 2>&1; then
        echo "$response"
        return 1
    fi
    
    # 解析错误信息和原因
    local error_info=$(echo "$response" | python3 -c "
import json
import sys
try:
    data = json.load(sys.stdin)
    result = {}
    if 'message' in data:
        result['message'] = data['message']
    if 'reason' in data:
        result['reason'] = data['reason']
    if 'code' in data:
        result['code'] = data['code']
    if result:
        print(json.dumps(result))
except:
    pass
" 2>/dev/null)
    
    if [ -n "$error_info" ]; then
        # 有错误信息
        local reason=$(echo "$error_info" | python3 -c "import json, sys; data = json.load(sys.stdin); print(data.get('reason', ''))" 2>/dev/null)
        local message=$(echo "$error_info" | python3 -c "import json, sys; data = json.load(sys.stdin); print(data.get('message', ''))" 2>/dev/null)
        local code=$(echo "$error_info" | python3 -c "import json, sys; data = json.load(sys.stdin); print(data.get('code', ''))" 2>/dev/null)
        
        # 特殊处理 RISKY 错误
        if [[ "$reason" == "RISKY" ]]; then
            echo -e "${RED}❌ 检测到敏感信息，笔记无法发布${NC}"
            echo -e "${YELLOW}💡 建议：您可以使用截图方式发表内容${NC}"
            echo -e "\n${RED}错误详情: $message${NC}"
        else
            echo -e "${RED}错误: $message${NC}"
        fi
        
        echo "$response" | python3 -m json.tool 2>/dev/null || echo "$response"
        return 1
    fi
    
    # 尝试获取 note ID（成功的响应）
    local note_id=$(echo "$response" | python3 -c "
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
        local note_url="https://note.mowen.cn/detail/$note_id"
        echo "笔记链接: $note_url"
        
        # Debug 模式提示
        if [[ "$DEBUG_MODE" == "1" ]]; then
            echo -e "${YELLOW}📝 Debug 模式：笔记已创建但未自动发布，只有你可见${NC}"
            echo -e "${YELLOW}   你可以在线上查看调试结果${NC}"
        fi
        
        # 根据参数决定是否调用 mmview 脚本
        if [[ "$ENABLE_MMVIEW" == "1" ]]; then
            # 调用 mmview 脚本打开链接并触发小墨 AI 总结
            echo -e "${BLUE}正在打开链接并触发小墨 AI 总结...${NC}"
            echo -e "${YELLOW}[DEBUG] ENABLE_MMVIEW = '$ENABLE_MMVIEW'${NC}"
            echo -e "${YELLOW}[DEBUG] 检查脚本: $HOME/.mowen_view.sh${NC}"
            
            # 调用 mmview 脚本（在后台运行，不阻塞）
            if [ -f "$HOME/.mowen_view.sh" ]; then
                echo -e "${YELLOW}[DEBUG] 脚本存在，正在启动...${NC}"
                "$HOME/.mowen_view.sh" "$note_id" &
                local mmview_pid=$!
                echo -e "${GREEN}✅ 已启动 mmview 脚本，PID: $mmview_pid${NC}"
                echo -e "${BLUE}   后台进程正在打开 Safari 并执行自动化操作...${NC}"
            else
                echo -e "${RED}✗ 未找到 mmview 脚本: $HOME/.mowen_view.sh${NC}"
                echo -e "${YELLOW}警告: 请运行 ./setup.sh 重新安装${NC}"
                echo -e "${BLUE}手动打开链接: $note_url${NC}"
            fi
        else
            echo -e "${YELLOW}提示: mmview 已禁用（ENABLE_MMVIEW='$ENABLE_MMVIEW'）${NC}"
            echo -e "${BLUE}手动打开链接: $note_url${NC}"
        fi
        
        # 提交成功后退出脚本
        exit 0
    else
        # 无法解析响应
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
    
    # 如果提供了直接内容，直接处理并退出
    if [ -n "$DIRECT_CONTENT" ]; then
        # 重置图片 ID
        IMAGE_ID=""
        
        # 根据参数决定是否处理剪贴板图片
        if [[ "$ENABLE_IMAGE_UPLOAD" == "1" ]]; then
            process_clipboard_image
        fi
        
        # 使用 AI 检查并修正错别字（如果启用了 AI 检查且设置了 DEEPSEEK_API_KEY）
        local corrected_input
        corrected_input=$(check_and_correct_text "$DIRECT_CONTENT")
        
        # 添加日期和广告
        local full_content=$(append_date_and_ad "$corrected_input")
        
        # 发送 API 请求（传递图片 ID）
        local response
        response=$(send_api_request "$full_content" "$IMAGE_ID")
        
        if [ $? -eq 0 ]; then
            # 处理响应
            handle_response "$response"
        fi
        
        # 直接退出（无论成功或失败）
        exit $?
    fi
    
    # 如果没有提供直接内容，进入交互式模式
    # 打印欢迎信息
    print_welcome
    
    # 主循环
    while true; do
        # 重置图片 ID
        IMAGE_ID=""
        
        # 读取用户输入
        local user_input
        user_input=$(read_user_input)
        
        # 如果输入为空，提示并继续下一轮
        if [ $? -ne 0 ] || [ -z "$user_input" ]; then
            if [ -n "$user_input" ] || [ $? -eq 0 ]; then
                echo -e "${YELLOW}提示: 内容为空，跳过提交${NC}\n"
            fi
            continue
        fi
        
        # 根据参数决定是否处理剪贴板图片
        if [[ "$ENABLE_IMAGE_UPLOAD" == "1" ]]; then
            process_clipboard_image
        fi
        
        # 使用 AI 检查并修正错别字（如果启用了 AI 检查且设置了 DEEPSEEK_API_KEY）
        local corrected_input
        corrected_input=$(check_and_correct_text "$user_input")
        
        # 添加日期和广告
        local full_content=$(append_date_and_ad "$corrected_input")
        
        # 发送 API 请求（传递图片 ID）
        local response
        response=$(send_api_request "$full_content" "$IMAGE_ID")
        
        if [ $? -ne 0 ]; then
            continue
        fi
        
        # 处理响应
        handle_response "$response"
        
        # 如果有错误，继续循环；如果成功，handle_response 会 exit 0
        echo -e "\n${BLUE}--------------------------------${NC}\n"
    done
}

# 启动主程序
main
