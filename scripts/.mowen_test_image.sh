#!/bin/bash

# 墨问图片上传测试脚本
# 专门用于测试图片上传功能，不发表笔记

# 颜色定义
GREEN='\033[0;32m'
BLUE='\033[0;34m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# API 配置
API_BASE_URL="https://open.mowen.cn"
UPLOAD_AUTH_ENDPOINT="${API_BASE_URL}/api/open/api/v1/upload/prepare"

echo -e "${BLUE}================================${NC}"
echo -e "${BLUE}   墨问图片上传测试工具${NC}"
echo -e "${BLUE}================================${NC}\n"

# 检查 API Key
if [ -z "$MOWEN_API_KEY" ]; then
    echo -e "${RED}错误: 未设置 MOWEN_API_KEY 环境变量${NC}"
    echo "请先设置: export MOWEN_API_KEY='your_api_key'"
    exit 1
fi

echo -e "${GREEN}✓ API Key 已设置${NC}\n"

# 步骤1: 检查剪贴板是否有图片
echo -e "${BLUE}步骤1: 检查剪贴板中是否有图片...${NC}"
temp_image="/tmp/mowen_test_$(date +%s).png"

# 尝试使用 pngpaste（macOS 推荐工具）
if command -v pngpaste >/dev/null 2>&1; then
    echo -e "${YELLOW}使用 pngpaste 工具${NC}"
    if pngpaste "$temp_image" 2>/dev/null; then
        echo -e "${GREEN}✓ 检测到剪贴板图片${NC}"
    else
        echo -e "${RED}✗ 剪贴板中没有图片${NC}"
        exit 1
    fi
# 尝试使用 osascript（macOS 系统自带）
elif [[ "$OSTYPE" == "darwin"* ]]; then
    echo -e "${YELLOW}使用 osascript 工具${NC}"
    if osascript -e 'try' -e 'set theImage to the clipboard as «class PNGf»' -e 'return true' -e 'on error' -e 'return false' -e 'end try' 2>/dev/null | grep -q "true"; then
        osascript <<EOF 2>/dev/null
            set theImage to the clipboard as «class PNGf»
            set theFile to open for access POSIX file "$temp_image" with write permission
            write theImage to theFile
            close access theFile
EOF
        if [ -f "$temp_image" ]; then
            echo -e "${GREEN}✓ 检测到剪贴板图片${NC}"
        else
            echo -e "${RED}✗ 保存图片失败${NC}"
            exit 1
        fi
    else
        echo -e "${RED}✗ 剪贴板中没有图片${NC}"
        exit 1
    fi
# Linux 系统
elif command -v xclip >/dev/null 2>&1; then
    echo -e "${YELLOW}使用 xclip 工具${NC}"
    if xclip -selection clipboard -t image/png -o > "$temp_image" 2>/dev/null; then
        if [ -s "$temp_image" ]; then
            echo -e "${GREEN}✓ 检测到剪贴板图片${NC}"
        else
            echo -e "${RED}✗ 剪贴板中没有图片${NC}"
            rm -f "$temp_image"
            exit 1
        fi
    else
        echo -e "${RED}✗ 剪贴板中没有图片${NC}"
        rm -f "$temp_image"
        exit 1
    fi
else
    echo -e "${RED}✗ 未找到可用的剪贴板工具${NC}"
    echo "macOS: brew install pngpaste"
    echo "Linux: sudo apt-get install xclip"
    exit 1
fi

# 显示图片信息
file_size=$(stat -f%z "$temp_image" 2>/dev/null || stat -c%s "$temp_image" 2>/dev/null)
echo -e "${YELLOW}图片路径: $temp_image${NC}"
echo -e "${YELLOW}原始大小: $file_size 字节${NC}\n"

# 步骤2: 压缩图片
echo -e "${BLUE}步骤2: 压缩图片（quality=80）...${NC}"
compressed_image="/tmp/mowen_test_compressed_$(date +%s).jpg"

python3 -c "
import sys
try:
    import imageio.v3 as iio
    image = iio.imread('$temp_image')
    iio.imwrite('$compressed_image', image, quality=80)
    sys.exit(0)
except ImportError:
    sys.stderr.write('警告: imageio 未安装，将使用原始图片\n')
    sys.stderr.write('安装方法: pip3 install imageio\n')
    sys.exit(1)
except Exception as e:
    sys.stderr.write(f'压缩失败: {e}\n')
    sys.exit(1)
" 2>/dev/null

if [ $? -eq 0 ] && [ -f "$compressed_image" ]; then
    compressed_size=$(stat -f%z "$compressed_image" 2>/dev/null || stat -c%s "$compressed_image" 2>/dev/null)
    reduction=$((100 - compressed_size * 100 / file_size))
    echo -e "${GREEN}✓ 图片压缩成功${NC}"
    echo -e "${YELLOW}  原始: $file_size 字节${NC}"
    echo -e "${YELLOW}  压缩后: $compressed_size 字节${NC}"
    echo -e "${YELLOW}  压缩率: ${reduction}%${NC}\n"
    
    # 删除原始图片，使用压缩后的
    rm -f "$temp_image"
    temp_image="$compressed_image"
    file_size="$compressed_size"
else
    echo -e "${YELLOW}⚠️  压缩失败或 imageio 未安装，使用原始图片${NC}"
    echo -e "${YELLOW}  安装: pip3 install imageio${NC}\n"
fi

# 步骤3: 构建上传凭证请求
echo -e "${BLUE}步骤3: 获取上传凭证...${NC}"

# 生成文件名（使用压缩后的扩展名）
if [[ -f "$compressed_image" ]]; then
    file_name="clipboard_$(date +%s).jpg"
else
    file_name="clipboard_$(date +%s).png"
fi

echo -e "${YELLOW}文件名: $file_name${NC}"

# 根据 API 文档构建请求体
# fileType: 1 = 图片, 2 = 音频, 3 = PDF
# fileName: 可选，文件名
request_body=$(python3 -c "
import json
data = {
    'fileType': 1,
    'fileName': '$file_name'
}
print(json.dumps(data, indent=2))
")

echo -e "${YELLOW}请求体:${NC}"
echo "$request_body"
echo ""

# 步骤4: 发送请求获取上传凭证
echo -e "${BLUE}步骤4: 调用 API 获取上传凭证...${NC}"
echo -e "${YELLOW}API 端点: $UPLOAD_AUTH_ENDPOINT${NC}"

response=$(curl -s -w "\n%{http_code}" -X POST "$UPLOAD_AUTH_ENDPOINT" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $MOWEN_API_KEY" \
    -d "$request_body")

# 分离响应体和状态码
http_code=$(echo "$response" | tail -n1)
response_body=$(echo "$response" | sed '$d')

echo -e "${YELLOW}HTTP 状态码: $http_code${NC}"
echo -e "${YELLOW}响应体:${NC}"
echo "$response_body" | python3 -m json.tool 2>/dev/null || echo "$response_body"
echo ""

if [[ "$http_code" != "200" ]]; then
    echo -e "${RED}✗ 获取上传凭证失败，HTTP 状态码: $http_code${NC}"
    rm -f "$temp_image"
    exit 1
fi

# 步骤5: 解析响应（解析 form 表单字段）
echo -e "${BLUE}步骤5: 解析上传表单参数...${NC}"

# 使用 Python 解析所有表单字段
form_data=$(echo "$response_body" | python3 -c "
import json, sys
try:
    data = json.load(sys.stdin)
    form = data.get('form', {})
    # 输出为 key=value 格式，每行一个
    for key, value in form.items():
        print(f'{key}={value}')
except Exception as e:
    sys.stderr.write(f'Error: {e}\n')
    pass
" 2>/dev/null)

if [ -z "$form_data" ]; then
    echo -e "${RED}✗ 未找到 form 字段${NC}"
    rm -f "$temp_image"
    exit 1
fi

# 解析各个字段
endpoint=$(echo "$form_data" | grep '^endpoint=' | cut -d'=' -f2-)
key=$(echo "$form_data" | grep '^key=' | cut -d'=' -f2-)
policy=$(echo "$form_data" | grep '^policy=' | cut -d'=' -f2-)
callback=$(echo "$form_data" | grep '^callback=' | cut -d'=' -f2-)
success_action_status=$(echo "$form_data" | grep '^success_action_status=' | cut -d'=' -f2-)
x_oss_signature_version=$(echo "$form_data" | grep '^x-oss-signature-version=' | cut -d'=' -f2-)
x_oss_credential=$(echo "$form_data" | grep '^x-oss-credential=' | cut -d'=' -f2-)
x_oss_date=$(echo "$form_data" | grep '^x-oss-date=' | cut -d'=' -f2-)
x_oss_signature=$(echo "$form_data" | grep '^x-oss-signature=' | cut -d'=' -f2-)
x_oss_meta_mo_uid=$(echo "$form_data" | grep '^x-oss-meta-mo-uid=' | cut -d'=' -f2-)
x_file_name=$(echo "$form_data" | grep '^x:file_name=' | cut -d'=' -f2-)
x_file_id=$(echo "$form_data" | grep '^x:file_id=' | cut -d'=' -f2-)
x_file_uid=$(echo "$form_data" | grep '^x:file_uid=' | cut -d'=' -f2-)

echo -e "${GREEN}✓ Endpoint: $endpoint${NC}"
echo -e "${GREEN}✓ Key: $key${NC}"
echo -e "${GREEN}✓ File ID: $x_file_id${NC}\n"

# 步骤6: 上传图片到 OSS（使用 multipart/form-data）
echo -e "${BLUE}步骤6: 上传图片到 OSS...${NC}"
echo -e "${YELLOW}正在上传 $file_size 字节到 $endpoint${NC}"

# 检测文件类型
file_extension="${temp_image##*.}"
content_type="image/jpeg"
if [[ "$file_extension" == "png" ]]; then
    content_type="image/png"
fi
echo -e "${YELLOW}Content-Type: $content_type${NC}"

# 使用 multipart/form-data POST 请求
upload_response=$(curl -s -w "\n%{http_code}" -X POST "$endpoint" \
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
    -F "file=@$temp_image;type=$content_type")

upload_http_code=$(echo "$upload_response" | tail -n1)
upload_response_body=$(echo "$upload_response" | sed '$d')

echo -e "${YELLOW}上传 HTTP 状态码: $upload_http_code${NC}"

if [ -n "$upload_response_body" ]; then
    echo -e "${YELLOW}上传响应体:${NC}"
    echo "$upload_response_body" | python3 -m json.tool 2>/dev/null || echo "$upload_response_body"
fi

if [[ "$upload_http_code" == "200" ]]; then
    echo -e "${GREEN}✓ 图片上传成功!${NC}\n"
else
    echo -e "${RED}✗ 图片上传失败，HTTP 状态码: $upload_http_code${NC}\n"
    rm -f "$temp_image"
    exit 1
fi

# 步骤7: 验证上传
echo -e "${BLUE}步骤7: 测试总结${NC}"
echo -e "${GREEN}================================${NC}"
echo -e "${GREEN}✓ 所有步骤完成！${NC}"
echo -e "${GREEN}✓ 图片 ID: $x_file_id${NC}"
echo -e "${GREEN}================================${NC}\n"

echo -e "${YELLOW}在创建笔记时，使用以下 JSON 结构插入图片:${NC}"
cat <<EOF
{
  "type": "image",
  "attrs": {
    "uuid": "$x_file_id",
    "align": "left"
  }
}
EOF

echo ""

# 清理临时文件
rm -f "$temp_image"

echo -e "${BLUE}测试完成！${NC}"

