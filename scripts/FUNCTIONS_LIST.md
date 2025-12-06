# 脚本函数列表

脚本 `.mowen_summary.sh` 共有 **10 个函数**，按执行顺序排列：

## 函数列表

1. **`check_api_key()`** (第38行)
   - 功能：检查是否设置了 MOWEN_API_KEY 环境变量
   - 状态：⏳ 待测试

2. **`get_week_ago_timestamp()`** (第47行)
   - 功能：计算一周前的时间戳（秒）
   - 状态：⏳ 待测试

3. **`ensure_safari_open()`** (第64行)
   - 功能：确保 Safari 浏览器已打开
   - 状态：⏳ 待测试

4. **`ensure_note_page_open()`** (第95行)
   - 功能：确保 Safari 中有 note.mowen.cn 的标签页（用于自动附加 cookie）
   - 状态：⏳ 待测试

5. **`fetch_notes_api()`** (第133行)
   - 功能：在 Safari 中使用 JavaScript 调用 API 获取笔记列表（cookie 自动附加）
   - 状态：⏳ 待测试

6. **`extract_weekly_notes()`** (第233行)
   - 功能：从 API 响应中提取一周内的笔记
   - 状态：⏳ 待测试

7. **`get_all_weekly_notes()`** (第378行)
   - 功能：获取所有一周内的笔记（支持分页）
   - 状态：⏳ 待测试

8. **`build_summary_note_json()`** (第578行)
   - 功能：构建总结笔记的 JSON
   - 状态：⏳ 待测试

9. **`create_summary_note()`** (第740行)
   - 功能：创建并发布总结笔记
   - 状态：⏳ 待测试

10. **`main()`** (第816行)
    - 功能：主程序，协调所有函数
    - 状态：⏳ 待测试

## 测试说明

每个函数测试通过后，会在 debug mode 下打印 `[DEBUG] ✓ 函数名 ok`。

## 技术说明

- **Cookie 处理**：不再手动获取 cookie，而是在 Safari 中使用 JavaScript 发送请求，cookie 会自动附加（包括 HttpOnly cookie）
- **API 调用**：使用 AppleScript 在 Safari 中执行 JavaScript，通过 XMLHttpRequest 同步发送 POST 请求
