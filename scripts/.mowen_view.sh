#!/bin/bash

# 打开墨问笔记链接并自动触发小墨 AI 总结（使用 Safari）
# 使用方法: mmview <笔记ID> 或 mmview（交互式输入）

# 颜色定义
GREEN='\033[0;32m'
BLUE='\033[0;34m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# 获取笔记 ID
if [ -n "$1" ]; then
    # 从命令行参数获取
    note_id="$1"
else
    # 交互式输入
    echo -e "${BLUE}请输入笔记 ID:${NC} "
    read -r note_id
fi

# 验证笔记 ID
if [ -z "$note_id" ]; then
    echo -e "${RED}错误: 笔记 ID 不能为空${NC}"
    exit 1
fi

# 拼接公开笔记链接
note_url="https://note.mowen.cn/detail/$note_id"
echo -e "${GREEN}笔记链接:${NC} $note_url"

# 使用 Safari 在后台打开链接
echo -e "${BLUE}正在使用 Safari 静默打开链接...${NC}\n"

# 保存当前活动应用并在 Safari 中打开链接
osascript <<APPLESCRIPT
tell application "System Events"
    set frontApp to name of first application process whose frontmost is true
end tell

-- 在 Safari 中打开链接（后台打开，不激活窗口）
tell application "Safari"
    -- 只启动 Safari，不激活窗口
    if not (it is running) then
        launch
        delay 1.5
    end if
    
    -- 创建新标签页或使用现有窗口（不激活）
    try
        if (count of windows) = 0 then
            make new document with properties {URL:"$note_url"}
        else
            set newTab to make new tab at end of tabs of front window with properties {URL:"$note_url"}
        end if
    on error
        -- 如果出错，直接设置 URL
        if (count of windows) = 0 then
            make new document
        end if
        set URL of front document to "$note_url"
    end try
end tell

-- 恢复之前的应用（保持在后台，不激活 Safari）
delay 0.3
tell application frontApp
    activate
end tell
APPLESCRIPT

# 等待页面加载后点击按钮
echo -e "${YELLOW}等待页面加载并尝试点击小墨 AI 按钮...${NC}\n"

(
    # 等待 Safari 完全打开标签页
    sleep 2
    
    osascript <<APPLESCRIPT
tell application "Safari"
    if it is running then
        try
            -- 找到包含笔记链接的标签页（重试查找，确保标签页已完全加载）
            set targetTab to null
            set targetURL to "$note_url"
            set maxRetries to 10
            set retryCount to 0
            
            -- 重试查找标签页，最多重试 10 次
            repeat while targetTab is null and retryCount < maxRetries
                delay 0.5
                set retryCount to retryCount + 1
                
                -- 先尝试精确匹配
                repeat with w in windows
                    repeat with t in tabs of w
                        try
                            set tabURL to URL of t
                            if tabURL = targetURL or tabURL contains "/detail/" then
                                set targetTab to t
                                exit repeat
                            end if
                        on error
                            -- 标签页可能还在加载中，继续尝试
                        end try
                    end repeat
                    if targetTab is not null then exit repeat
                end repeat
                
                -- 如果还没找到，使用最新打开的标签页
                if targetTab is null then
                    repeat with w in windows
                        if (count of tabs of w) > 0 then
                            try
                                set targetTab to last tab of w
                                set tabURL to URL of targetTab
                                -- 验证一下是否是正确的标签页
                                if tabURL contains "/detail/" then
                                    exit repeat
                                else
                                    set targetTab to null
                                end if
                            on error
                                set targetTab to null
                            end try
                        end if
                    end repeat
                end if
            end repeat
            
            if targetTab is not null then
                -- 在目标标签页执行 JavaScript
                tell targetTab
                    do JavaScript "
                    (function() {
                        console.log('[mmview] === 脚本开始执行 ===');
                        console.log('当前 URL:', window.location.href);
                        
                        // 第一步：等待 favor 图标出现（表示页面加载完成）
                        function waitForFavorIcon(maxAttempts, attempt) {
                            attempt = attempt || 0;
                            if (attempt >= maxAttempts) {
                                console.log('❌ 等待 favor 图标超时（' + maxAttempts + ' 次尝试），但仍尝试查找小墨按钮');
                                clickMoBotButton();
                                // 如果超时，设置完成标记避免无限等待
                                setTimeout(() => {
                                    if (typeof window.__mmview_done === 'undefined') {
                                        window.__mmview_done = true;
                                    }
                                }, 5000);
                                return;
                            }
                            
                            // 查找 favor 图标（通过 class='favor' 或包含 favor 的元素）
                            const favorIcon = document.querySelector('.favor');
                            if (favorIcon) {
                                console.log('✅ favor 图标已出现，页面加载完成！(尝试 ' + (attempt + 1) + ' 次)');
                                // 找到后立即查找并点击小墨按钮，不需要额外等待
                                clickMoBotButton();
                                return;
                            }
                            
                            // 每 500ms 检查一次，提高响应速度
                            if (attempt % 4 === 0) {
                                console.log('等待 favor 图标出现... (' + Math.floor(attempt / 4 + 1) + ' 秒)');
                            }
                            setTimeout(() => waitForFavorIcon(maxAttempts, attempt + 1), 500);
                        }
                        
                        // 第二步：点击收藏和点赞按钮
                        function clickFavorAndCollect() {
                            console.log('=== 开始查找收藏和点赞按钮 ===');
                            
                            // 等待一下，确保页面元素已加载
                            setTimeout(() => {
                                try {
                                    const buttons = document.querySelectorAll('.lottie-favor-and-collect');
                                    console.log('找到的按钮数量:', buttons.length);
                                    
                                    if (buttons.length >= 2) {
                                        // 第一个是收藏按钮
                                        const collectBtn = buttons[0];
                                        // 第二个是点赞按钮
                                        const favorBtn = buttons[1];
                                        
                                        console.log('收藏按钮:', collectBtn);
                                        console.log('点赞按钮:', favorBtn);
                                        
                                        // 点击收藏按钮
                                        try {
                                            collectBtn.click();
                                            console.log('✅ 收藏按钮已点击！');
                                        } catch (e) {
                                            console.log('❌ 点击收藏按钮失败:', e);
                                        }
                                        
                                        // 等待一下再点击点赞按钮
                                        setTimeout(() => {
                                            try {
                                                favorBtn.click();
                                                console.log('✅ 点赞按钮已点击！');
                                                // 设置完成标记
                                                window.__mmview_done = true;
                                            } catch (e) {
                                                console.log('❌ 点击点赞按钮失败:', e);
                                                window.__mmview_done = true;
                                            }
                                        }, 200);
                                    } else {
                                        console.log('⚠️  找到的按钮数量不足（需要2个，实际找到' + buttons.length + '个）');
                                        window.__mmview_done = true;
                                    }
                                } catch (e) {
                                    console.log('❌ 查找收藏和点赞按钮时出错:', e);
                                    window.__mmview_done = true;
                                }
                            }, 500);
                        }
                        
                        // 第三步：查找并点击小墨按钮
                        function clickMoBotButton() {
                            console.log('=== 开始查找小墨 AI 按钮 ===');
                            
                            // 方法1: 精确选择器
                            let btn = document.querySelector('.button.button-secondary.call-mo-bot');
                            if (!btn) btn = document.querySelector('button.call-mo-bot');
                            if (!btn) btn = document.querySelector('.call-mo-bot');
                            
                            if (btn) {
                                console.log('✅ 找到小墨按钮！', btn);
                                console.log('按钮信息:', {
                                    tagName: btn.tagName,
                                    className: btn.className,
                                    text: btn.textContent,
                                    id: btn.id
                                });
                                
                                try {
                                    // 检查按钮是否可见和可点击
                                    const style = window.getComputedStyle(btn);
                                    const rect = btn.getBoundingClientRect();
                                    console.log('按钮状态:', {
                                        display: style.display,
                                        visibility: style.visibility,
                                        position: style.position,
                                        rect: {top: rect.top, left: rect.left, width: rect.width, height: rect.height}
                                    });
                                    
                                    if (style.display !== 'none' && style.visibility !== 'hidden' && rect.width > 0 && rect.height > 0) {
                                        btn.click();
                                        console.log('✅ 小墨按钮已点击！');
                                        // 标记按钮已点击
                                        window.__mmview_clicked = true;
                                        // 点击收藏和点赞按钮
                                        clickFavorAndCollect();
                                    } else {
                                        console.log('⚠️ 按钮不可见，尝试强制点击');
                                        btn.click();
                                        window.__mmview_clicked = true;
                                        // 点击收藏和点赞按钮
                                        clickFavorAndCollect();
                                    }
                                } catch (e) {
                                    console.log('点击失败，尝试其他方式:', e);
                                    // 尝试其他方式触发点击
                                    try {
                                        if (btn.onclick) btn.onclick();
                                        window.__mmview_clicked = true;
                                        clickFavorAndCollect();
                                    } catch (e2) {}
                                    try {
                                        const evt = new MouseEvent('click', {bubbles: true, cancelable: true, view: window});
                                        btn.dispatchEvent(evt);
                                        window.__mmview_clicked = true;
                                        clickFavorAndCollect();
                                    } catch (e3) {}
                                }
                                return;
                            }
                            
                            // 方法2: 查找包含 call-mo-bot 的所有元素
                            const allWithClass = document.querySelectorAll('[class*=\"call-mo-bot\"]');
                            if (allWithClass.length > 0) {
                                console.log('✅ 找到包含 call-mo-bot 的元素:', allWithClass.length);
                                allWithClass[0].click();
                                console.log('✅ 小墨按钮已点击！');
                                // 标记按钮已点击
                                window.__mmview_clicked = true;
                                // 点击收藏和点赞按钮
                                clickFavorAndCollect();
                                return;
                            }
                            
                            console.log('❌ 未找到小墨 AI 按钮');
                            // 未找到按钮时也设置完成标记
                            window.__mmview_done = true;
                            // 列出所有可能的按钮供调试
                            const allButtons = Array.from(document.querySelectorAll('button, a, [role=\"button\"], .button'));
                            console.log('页面上的按钮元素:', allButtons.slice(0, 10).map(b => ({
                                tag: b.tagName,
                                classes: b.className,
                                text: (b.textContent || '').substring(0, 50)
                            })));
                        }
                        
                        // 第一步：开始等待 favor 图标（每 500ms 检查一次，最多等待 30 秒 = 60 次尝试）
                        waitForFavorIcon(60);
                    })();"
                end tell
            else
                log "错误: 未找到包含笔记链接的标签页（已重试 " & maxRetries & " 次）"
            end if
        on error errMsg
            log "Safari 执行错误: " & errMsg
        end try
    end if
end tell
APPLESCRIPT
    
    # 等待按钮点击完成后关闭标签页（轮询检查是否已完成）
    echo -e "${YELLOW}等待按钮点击完成...${NC}"
    
    max_wait=60  # 最多等待 60 秒
    waited=0
    done=false
    
    # 轮询检查按钮是否已点击
    while [ $waited -lt $max_wait ] && [ "$done" = false ]; do
        sleep 2
        waited=$((waited + 2))
        
        # 检查 JavaScript 是否设置了完成标记
        result=$(osascript <<APPLESCRIPT 2>/dev/null
tell application "Safari"
    if it is running then
        try
            set targetURL to "$note_url"
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set tabURL to URL of t
                        if tabURL = targetURL or tabURL contains "/detail/" then
                            tell t
                                set jsResult to do JavaScript "typeof window.__mmview_done !== 'undefined' ? window.__mmview_done : false"
                            end tell
                            if jsResult is true then
                                return "done"
                            end if
                            exit repeat
                        end if
                    end try
                end repeat
            end repeat
            return "waiting"
        on error
            return "waiting"
        end try
    end if
end tell
APPLESCRIPT
        )
        
        if echo "$result" | grep -q "done"; then
            done=true
            echo -e "${GREEN}✅ 按钮已点击！等待 3 秒后关闭标签页...${NC}"
            sleep 3  # 等待一下确保点击操作完成
            break
        fi
    done
    
    # 如果超时，也关闭标签页
    if [ "$done" = false ]; then
        echo -e "${YELLOW}⚠️  等待超时（${max_wait}秒），关闭标签页${NC}"
    fi
    
    # 关闭打开的标签页
    osascript <<APPLESCRIPT 2>/dev/null || true
tell application "Safari"
    if it is running then
        try
            set targetURL to "$note_url"
            repeat with w in windows
                repeat with t in tabs of w
                    try
                    set tabURL to URL of t
                    if tabURL = targetURL or tabURL contains "/detail/" then
                        close t
                        log "标签页已关闭: " & tabURL
                        exit repeat
                    end if
                    end try
                end repeat
            end repeat
        on error errMsg
            log "关闭标签页错误: " & errMsg
        end try
    end if
end tell
APPLESCRIPT
    
    echo -e "${GREEN}✅ 标签页已关闭${NC}"
) &

echo -e "${BLUE}脚本已在后台运行...${NC}\n"
