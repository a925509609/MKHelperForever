-- ============================================================
-- UI_Config.lua - MKHelperForever 配置界面
-- 兼容怀旧服，所有跟随操作通过宏执行
-- ============================================================

--[[
    本文件负责创建 MKHelperForever 插件的图形配置界面（GUI）。
    它包含了：
      - 主框架（可拖拽、缩放、调整透明度）
      - 每个天赋（如惩戒、防护、神圣等）独立的面板
      - 复选框（图标+开关）用于启用/禁用功能
      - 下拉菜单用于选择选项（如祝福等）
      - 滑块用于调节数值（如阈值、缩放等）
      - 自动跟随功能（通过宏实现）
    所有配置保存在全局表 PigSet 中。
--]]

local _, playerClass = UnitClass("player")   -- 获取玩家职业
PIG_UI_PANEL_TITLE = "|cff808080MKHelperForever|r"            -- 界面标题颜色（蓝绿色）
PIG_RtUiCaptionHash = 0x2392466B              -- 用于防篡改的哈希值
PIG_RtUiCaptionSeal = 0x6252CB38              -- 另一个哈希值

local classColor = RAID_CLASS_COLORS[playerClass] or { r = 1, g = 0.82, b = 0 } -- 职业颜色

-- ============================================================
-- ★ 界面尺寸与字体相关参数（可调常量）
-- ★ 2026-08-21：对齐 ZZHELPER 单面板紧凑式呈现（图标34px/列距39/行距64/复选框24px/深色面板）
-- ============================================================
local CB_CELL_W = 74           -- 每个复选框单元格宽度（★ 2026-08-21：再翻倍，图标34+空隙40；原 54 空隙20）
local CB_CELL_H = 62           -- 每个复选框单元格高度（图标 34 + 间距 + 复选框 24 ≈ 62，ZZHELPER 行距 64）
local CB_ICON_CB_GAP = 4       -- 图标与下方复选框之间的垂直间距（ZZHELPER 勾选标记 BOTTOM(0,3) 取 4）
local CB_SIDE_PAD = 8          -- 左右两侧内边距
local ICON_BASE_SIZE = 34      -- 图标基础大小（ZZHELPER：34×34）
local CB_BASE_SIZE = 24        -- 复选框基础大小（ZZHELPER：24×24）
local ICON_LABEL_SCALE = 1.0   -- 图标标签文字缩放
local DEFAULT_ICON_COLS = 4    -- 默认每行图标数量
local MENU_DROPDOWN_W = 150    -- 下拉菜单默认宽度（右区会根据可用空间动态压缩）
local MENU_ROW_H = 25          -- 下拉菜单/滑块每行高度（ZZHELPER：行高 25）
local MENU_TOP_PAD = 2         -- 菜单区第一行顶部留白（紧凑：原6→2）
local MENU_LABEL_W = 60        -- 右区下拉/滑块标签固定宽度（紧凑：原 100→60，2~4 字标签留少量内边距即可，不再撑满右半区）
local talentFrameSeq = 0       -- 天赋面板编号计数器

-- ★ 左右分区布局相关常量（左全局区 / 右职业区）
local GLOBAL_REGION_W = 190    -- 左侧全局区固定宽度
local GLOBAL_OUTER_PAD = 6     -- 左区外侧左边距
local DIV_GAP = 8              -- 左右区分隔间距
local RIGHT_OUTER_PAD = 6      -- 右区外侧右边距
local TOP_BAR_H = 42           -- 顶栏高度（★ 2026-08-21 v3：36→42，让图标 24px 锚 (8,-12) 后距顶部 1px 横线 12px、距深色条底边 6px，完全避开"全局上面那根横线切断图标"）
local BOTTOM_BAR_H = 0         -- 底栏高度（图标缩放/窗口透明度滑块已迁入左侧全局区，右区不再预留底栏）
local GLOBAL_ROW_H = 20        -- 左区每行控件高度（紧凑：复选框/滑块统一 20px 行高，消除 20/24/32 混用造成的节奏错乱）
local GLOBAL_INNER_PAD = 6     -- 左区内部左边距
local MIN_RIGHT_COLS = 2       -- 右职业区至少显示的图标列数
-- ★ 2026-08-21：右区宽度缩到约为左区 2 倍（左 190 + 右 ≈380）
local MIN_TOTAL_WIDTH = 495    -- 主面板最小总宽度（★ 2026-08-21 v2：580→495，右区=285=1.5×左区190；原 580 右区 370≈2×左区）
local DEFAULT_FRAME_WIDTH = 495 -- 主面板默认宽度（★ 2026-08-21 v2：与最小宽度一致，右区=1.5×左区）
local DEFAULT_FRAME_HEIGHT = 460 -- 主面板默认高度（兜底：实际高度由 WR_LayoutConfigFrame 按内容收敛，远低于此值）
local MAX_FRAME_HEIGHT = 1000  -- 主面板最大默认高度（放宽：原 680→1000，让超高职业的 6+ section 完整显示，
                                    --   不再被 45% 压缩把"插入"section 挤到主面板外；超出 1000 的极端情况由 ScrollFrame 滚动处理）
local MENU_TITLE_H = 22        -- 右区天赋标题高度
local MENU_BOTTOM_PAD = 0      -- 右区下拉菜单区底部留白（收紧与图标区的距离）
local ICON_REGION_TOP_PAD = 6  -- 图标区顶部留白（菜单区最后一行下拉框 ↔ 第一个 section header 之间留 6px 空气，避免视觉贴脸）
local ICON_REGION_BOTTOM_PAD = 0 -- 图标区底部留白（紧贴主面板底，零空白）
local ICON_REGION_MIN_H = 40   -- 图标区最小高度（与 cellH 兜底一致）
local SECTION_HEADER_H = 22    -- 分类标题条高度（如「爆发」）
local SECTION_HEADER_GAP = 10  -- 分类标题条上下留白（10：与复选框图标-文字间距 5px 略宽，留视觉呼吸；原 0 太贴脸）

-- ★ 2026-11-11：可折叠分类标题条。键 = 分类名，值 = PigSet 持久化字段。
--   用户口径：「单独弄一个圣印专区，此专区在爆发区下，可以折叠」；
--   后续追加：「维持buff的功能按钮，设置审判buff专区并且可以折叠，位置放在圣印上面」；
--   再追加：「将圣印区的折叠方案，同步到其他区中」→ 所有分区统一可折叠。
--   每个分区独立保存展开/收起状态，重载后保持。
local SECTION_COLLAPSE_KEYS = {
    ["自动"] = "FH_AUTO_SECTION_COLLAPSED",
    ["爆发"] = "FH_BURST_SECTION_COLLAPSED",
    ["审判buff"] = "FH_JUDGEMENT_BUFF_SECTION_COLLAPSED",
    ["圣印"] = "FH_SEAL_SECTION_COLLAPSED",
    ["功能"] = "FH_FUNC_SECTION_COLLAPSED",
    ["插入"] = "FH_INSERT_SECTION_COLLAPSED",
    -- ★★ 2026-11-27：防骑「彼岸花」移植专区（单独一行、可独立折叠，不跟「自动」混排）
    ["彼岸花"] = "FH_BH_SECTION_COLLAPSED",
    -- ★ 2026-11-13：主面板左右两个顶层分区也支持折叠
    --   用户口径：「目前全局，设置无法折叠，全局折叠向右」→ 标题条右侧显示折叠符，点击折叠/展开。
    ["全局"] = "UI_GLOBAL_SECTION_COLLAPSED",
    ["设置"] = "UI_SETTINGS_SECTION_COLLAPSED",
}

-- ★ 宏索引缓存（避免重复查找）
local FOLLOW_MACRO_INDEX = nil
local FOCUS_MACRO_INDEX = nil

-- ★ 切换提示信息输出（统一供下拉菜单/复选框切换调用，与6冰触提示方式一致）
--    ChatNoticeMode：0=关闭 1=默认窗口 2=所有可见窗口
local function PrintToVisible(msg)
    -- ★★ 2026-11-11：屏幕文字提示总闸（默认关闭）。关闭时聊天框切换提示也不输出。
    -- 兼容：总闸函数未定义时按「关闭」处理，避免加载顺序异常导致报错。
    if type(WR_ScreenTextNoticeEnabled) ~= "function"
        or not WR_ScreenTextNoticeEnabled() then return end
    local mode = PigSet["ChatNoticeMode"]
    if mode == 0 then return end
    if mode == 1 then print(msg); return end
    for i = 1, NUM_CHAT_WINDOWS do
        local cf = _G["ChatFrame" .. i]
        if cf and cf:IsVisible() then
            cf:AddMessage(msg)
        end
    end
end

-- ★ 全局包装：供 UI_Config 之外的模块（如 MainLoop 焦点跟随提示）调用，
--   行为与 PrintToVisible 完全一致（尊重 ChatNoticeMode：0关/1默认窗口/2所有可见窗口）
function WR_PrintToVisible(msg)
    PrintToVisible(msg)
end

-- ============================================================
-- ★ 确保跟随宏存在（在插件加载时执行）
-- 创建两个宏：/follow focus 和 /focus
-- ============================================================
local function EnsureFollowMacros()
    -- 创建跟随宏（内容：/follow focus）
    local followName = "WR_FOLLOW"
    if not GetMacroInfo(followName) then
        CreateMacro(followName, "跟随", nil, "/follow focus")
    end
    FOLLOW_MACRO_INDEX = GetMacroIndexByName(followName)

    -- 创建焦点宏（内容：/focus）
    local focusName = "WR_FOCUS"
    if not GetMacroInfo(focusName) then
        CreateMacro(focusName, "焦点", nil, "/focus")
    end
    FOCUS_MACRO_INDEX = GetMacroIndexByName(focusName)
end

EnsureFollowMacros()

-- ============================================================
-- 工具函数（用于操作下拉菜单和图标布局）
-- ============================================================

-- 调整下拉菜单的宽度
local function ResizeDropdownBox(dropdown, boxW)
    UIDropDownMenu_SetWidth(dropdown, boxW)
    dropdown:SetWidth(boxW)
    local left = _G[dropdown:GetName() .. "Left"]
    local middle = _G[dropdown:GetName() .. "Middle"]
    local right = _G[dropdown:GetName() .. "Right"]
    if left and middle and right then
        middle:SetWidth(math.max(20, boxW - left:GetWidth() - right:GetWidth()))
    end
    -- ★ 2026-08-21：强制锁死紧凑高度（兜底，确保不被原生 UIDropDownMenu_SetWidth 重建覆盖）
    if dropdown.SetHeight then dropdown:SetHeight(WR_DROPDOWN_H) end
end

-- （已移除 HideDropdownNativeText：现直接复用原生下拉文字显示选中值，无需隐藏）

-- 应用显示文字到下拉菜单（直接复用原生下拉文字，杜绝与原生 Text 叠加成双层重影）
local function ApplyDropdownDisplayText(dropdown, text, boxW)
    boxW = boxW or (dropdown.config and (dropdown.config.width or MENU_DROPDOWN_W)) or MENU_DROPDOWN_W
    ResizeDropdownBox(dropdown, boxW)
    -- 直接复用 UIDropDownMenu 的原生文字对象(Name.."Text")显示选中值，
    -- 关掉它自带的黑色阴影、把字号设为 18、染成职业色。
    -- 不再创建自定义 displayText，避免两个文字对象叠在一起形成重影。
    local nativeText = _G[dropdown:GetName() .. "Text"]
    local nativeBtn = _G[dropdown:GetName() .. "Button"]
    if nativeText then
        nativeText:ClearAllPoints()
        -- ★ 2026-08-21：外框已取消，文字直接左对齐在下拉框内；有箭头时让出箭头宽度
        nativeText:SetPoint("LEFT", dropdown, "LEFT", 4, 0)
        nativeText:SetPoint("RIGHT", nativeBtn or dropdown, nativeBtn and "LEFT" or "RIGHT", nativeBtn and -2 or 0, 0)
        nativeText:SetJustifyH("LEFT")
        nativeText:SetText(text)
        -- 使用 STANDARD_TEXT_FONT 彻底避免 UIDropDownMenuTemplate 原生阴影
        nativeText:SetFont(STANDARD_TEXT_FONT, 13, "")
        do
            local pal_nativeText = WR_UI_P()
            nativeText:SetTextColor(pal_nativeText.text[1], pal_nativeText.text[2], pal_nativeText.text[3], 1)
        end
        nativeText:SetAlpha(1)
        nativeText:Show()
    end
end

-- 将当前天赋的下拉菜单注册到全局 WR_Dropdown（便于外部调用）
local function WR_SetActiveDropdowns(talentFrame)
    if not talentFrame or not talentFrame.dmDropdowns then return end
    if not WR_Dropdown then WR_Dropdown = {} end
    for key, dropdown in pairs(talentFrame.dmDropdowns) do
        WR_Dropdown[key] = dropdown
    end
end

-- 清除水平调整光标
local function ClearHorizontalResizeCursor(owner)
    if owner then owner:SetScript("OnUpdate", nil) end
    if ResetCursor then ResetCursor() end
end

-- 隐藏图标的高亮/光环效果
local function HideIconGlow(iconFrame, iconTexture)
    if iconFrame.glowFrame then iconFrame.glowFrame:Hide() end
    if iconFrame.glowRotate then iconFrame.glowRotate:Stop() end
    if iconFrame.glowPulse then iconFrame.glowPulse:Stop() end
    if iconFrame.borderGlow then
        for _, tex in ipairs(iconFrame.borderGlow) do tex:Hide() end
    end
    if iconFrame.procGlow then iconFrame.procGlow:Hide() end
    if iconFrame.procShine then iconFrame.procShine:Hide() end
    if iconFrame.procAnim then iconFrame.procAnim:Stop() end
    if iconTexture then iconTexture:SetAlpha(0.3) end
end

-- 更新复选框的高亮/光环（根据是否选中）
-- ★ 2026-11-13 UI 现代化：金色四角光芒 + 旋转星辉 → 扁平 1px 职业色描边框。
--   交互逻辑（勾选/取消/互斥/同步）完全不变，仅视觉表现收敛为静态描边，
--   动画组不再创建（保留 glowFrame 字段名兼容旧引用）。
local function UpdateCheckboxGlow(iconFrame, iconTexture, checkbox)
    local checked = checkbox:GetChecked()
    local iconSize = iconFrame:GetWidth() or ICON_BASE_SIZE
    local pad = math.max(2, iconSize * 0.1)
    local classColor = RAID_CLASS_COLORS[playerClass] or { r = 1, g = 0.82, b = 0 }
    local pal = WR_UI_P()

    if checked then
        if not iconFrame.glowFrame then
            local glowFrame = CreateFrame("Frame", nil, iconFrame)
            glowFrame:SetFrameLevel(iconFrame:GetFrameLevel() + 3)
            iconFrame.glowFrame = glowFrame

            -- 扁平描边：四条 1px 边组成方框（勾选态用职业色，未选中态用弱灰）
            glowFrame.edges = {}
            for i = 1, 4 do
                local t = glowFrame:CreateTexture(nil, "OVERLAY")
                t:SetTexture("Interface\\Buttons\\WHITE8x8")
                glowFrame.edges[i] = t
            end
            local ed = glowFrame.edges
            ed[1]:SetPoint("TOPLEFT", glowFrame, "TOPLEFT", 0, 0)
            ed[1]:SetPoint("TOPRIGHT", glowFrame, "TOPRIGHT", 0, 0)
            ed[1]:SetHeight(1)          -- top
            ed[2]:SetPoint("BOTTOMLEFT", glowFrame, "BOTTOMLEFT", 0, 0)
            ed[2]:SetPoint("BOTTOMRIGHT", glowFrame, "BOTTOMRIGHT", 0, 0)
            ed[2]:SetHeight(1)          -- bottom
            ed[3]:SetPoint("TOPLEFT", glowFrame, "TOPLEFT", 0, 0)
            ed[3]:SetPoint("BOTTOMLEFT", glowFrame, "BOTTOMLEFT", 0, 0)
            ed[3]:SetWidth(1)           -- left
            ed[4]:SetPoint("TOPRIGHT", glowFrame, "TOPRIGHT", 0, 0)
            ed[4]:SetPoint("BOTTOMRIGHT", glowFrame, "BOTTOMRIGHT", 0, 0)
            ed[4]:SetWidth(1)           -- right
            for _, t in ipairs(ed) do t:SetVertexColor(classColor.r, classColor.g, classColor.b, 0.95) end
        end

        -- 设置高亮框架的位置和大小
        iconFrame.glowFrame:ClearAllPoints()
        iconFrame.glowFrame:SetPoint("TOPLEFT", iconFrame, "TOPLEFT", -pad, pad)
        iconFrame.glowFrame:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", pad, -pad)
        iconFrame.glowFrame:Show()

        -- 勾选态：图标保持彩色亮度 + 图标框描边转职业色
        iconTexture:SetAlpha(0.9)
        iconTexture:SetVertexColor(1, 1, 1)
        if iconFrame.SetBackdropBorderColor and iconFrame.WR_hasBackdrop then
            iconFrame:SetBackdropBorderColor(classColor.r, classColor.g, classColor.b, 0.95)
        end
    else
        -- 未选中：隐藏描边框，图标降低透明度（保持彩色不置灰）
        HideIconGlow(iconFrame, iconTexture)
        iconTexture:SetVertexColor(1, 1, 1)
        iconTexture:SetAlpha(0.3)
        if iconFrame.SetBackdropBorderColor and iconFrame.WR_hasBackdrop then
            iconFrame:SetBackdropBorderColor(pal.dim[1], pal.dim[2], pal.dim[3], pal.dim[4])
        end
    end
end

-- ============================================================
-- ★ 2026-11-11：单选按钮组（一个数字变量上只能选一个值）
-- ------------------------------------------------------------
-- 背景：部分配置以前用下拉框选 1..N（如防骑常驻圣印 FH_SEAL），玩家希望
--   改成面板上直接可见、可点击的按钮。做法：CB 配置里写
--   radioVariable = "FH_SEAL", radioValue = 1..6，
--   点击某个按钮 → PigSet[radioVariable] = radioValue，同组其它按钮自动取消勾选。
--   与 exclusiveGroup 的区别：exclusiveGroup 管理「一组布尔开关」；radio 管理
--   「一个数字变量的多个候选值」，因此不带 saveVariable、不生成 /变量 on|off 宏；
--   但 radio 按钮仍可拖到动作条生成「/radio变量 <序号>」宏（见 WR_PickupToggleMacro）。
-- ============================================================
WR_ConfigRadioGroups = WR_ConfigRadioGroups or {}   -- 变量名 → { {value, checkbox, iconFrame, iconTexture}, ... }
WR_ConfigRadioDefaults = WR_ConfigRadioDefaults or {} -- 变量名 → 默认值（无匹配时回退）

-- 登记一个单选按钮（重复登记同一 value 时更新控件引用，避免重建面板后指向旧控件）
function WR_ConfigRadio_Register(variable, value, checkbox, iconFrame, iconTexture, defaultValue)
    if type(variable) ~= "string" or variable == "" or value == nil then return end
    if defaultValue ~= nil then
        WR_ConfigRadioDefaults[variable] = defaultValue
    end
    local members = WR_ConfigRadioGroups[variable]
    if not members then
        members = {}
        WR_ConfigRadioGroups[variable] = members
    end
    for i = 1, #members do
        if members[i].value == value then
            members[i].checkbox = checkbox
            members[i].iconFrame = iconFrame
            members[i].iconTexture = iconTexture
            return
        end
    end
    table.insert(members, {
        value = value,
        checkbox = checkbox,
        iconFrame = iconFrame,
        iconTexture = iconTexture,
    })
end

-- 按 PigSet 当前值刷新同组所有按钮的勾选状态与高亮
function WR_ConfigRadio_Refresh(variable)
    local members = WR_ConfigRadioGroups[variable]
    if not members then return end
    local current = tonumber(PigSet[variable])
    -- 存档值越界/损坏时回退默认值（默认通常为 3=愤怒圣印），避免一个都没选中
    local matched = false
    for i = 1, #members do
        if current == tonumber(members[i].value) then matched = true; break end
    end
    if not matched then
        local fallback = WR_ConfigRadioDefaults[variable]
        local fallbackMember = nil
        for i = 1, #members do
            if fallback ~= nil and tonumber(members[i].value) == tonumber(fallback) then
                fallbackMember = members[i]
                break
            end
        end
        fallbackMember = fallbackMember or members[1]
        if fallbackMember then
            PigSet[variable] = fallbackMember.value
            current = tonumber(fallbackMember.value)
        end
    end
    for i = 1, #members do
        local m = members[i]
        local want = (current == tonumber(m.value))
        if m.checkbox then
            if m.checkbox:GetChecked() ~= want then
                m.checkbox:SetChecked(want)
            end
            if UpdateCheckboxGlow and m.iconFrame and m.iconTexture then
                UpdateCheckboxGlow(m.iconFrame, m.iconTexture, m.checkbox)
            end
        end
    end
end

-- ============================================================
-- 图标缩放相关
-- ============================================================

-- 获取当前图标缩放比例（存储为百分比，默认100）
local function WR_GetIconScale()
    if PigSet["IconScale"] == nil then PigSet["IconScale"] = 100 end
    return PigSet["IconScale"] / 100
end

-- 根据缩放获取布局尺寸（单元格宽/高、图标大小、复选框大小）
-- 注：cellW 不在此函数内死锁，改为在 WR_ComputeGridLayout 里按 slotW 算，
--     避免"slotW >> cellW"时图标在格内居中、视觉上"1 个孤悬"的问题。
local function WR_GetLayoutMetrics()
    local scale = WR_GetIconScale()
    local iconSize = ICON_BASE_SIZE * scale
    local cbSize = CB_BASE_SIZE * scale
    local cellH = math.max(CB_CELL_H * scale, math.ceil(iconSize + CB_ICON_CB_GAP * scale + cbSize))
    return cellH, iconSize, cbSize
end

-- 计算网格布局（列数、行数、每个槽位宽度等）
-- cellW 跟 slotW 联动：让 cellW = ceil(slotW)，cellH 仍由图标+复选框决定，
-- 这样 slotW >> cellW 时 cellW 自动撑大、图标铺满格子不再"1 个孤悬居中"
local function WR_ComputeGridLayout(frameWidth, iconCount)
    local sidePad = CB_SIDE_PAD
    local scale = WR_GetIconScale()
    local iconSize = ICON_BASE_SIZE * scale
    local cbSize = CB_BASE_SIZE * scale
    local availW = math.max(iconSize, frameWidth - sidePad * 2)
    -- 最小槽宽使用缩放后的图标尺寸，并保留随缩放变化的基础间隙，
    -- 避免放大图标时 slotW < iconSize 导致图标之间无间距。
    -- ★ 2026-08-21：间距翻倍（2 → 4），图标之间的水平间距变大
    local minSlotW = iconSize + 8 * scale
    local cols = math.max(1, math.min(iconCount, math.floor(availW / minSlotW)))
    local slotW = availW / cols
    local cellH = math.max(CB_CELL_H * scale, math.ceil(iconSize + CB_ICON_CB_GAP * scale + cbSize))
    local cellW = math.max(math.ceil(CB_CELL_W * scale), math.ceil(slotW))
    local rows = math.ceil(iconCount / cols)
    return cols, cellH, cellW, slotW, sidePad, rows, iconSize, iconCount
end

-- 更新图标布局锚点（锚定在右职业区底部的图标区）
local function WR_UpdateIconLayoutAnchor(talentFrame, sidePad)
    if not WR_ConfigFrame or not WR_ConfigFrame.iconLayoutAnchor then return end
    local anchor = WR_ConfigFrame.iconLayoutAnchor
    local region = WR_ClassIconRegion or WR_ClassRegion or WR_ConfigFrame
    anchor:ClearAllPoints()
    anchor:SetPoint("TOP", region, "TOP", 0, -ICON_REGION_TOP_PAD)
    anchor:SetPoint("LEFT", region, "LEFT", sidePad, 0)
    anchor:SetPoint("RIGHT", region, "RIGHT", -sidePad, 0)
    anchor:SetHeight(1)
end

-- 应用缩放到一个图标项（更新尺寸和复选框位置）
-- ★ 2026-08-21 修复（v2）：新增 live 模式 —— 拖动中只整体 SetScale 轻量视觉缩放，
--   绝不改 SetSize / 锚点 / 触发重排，避免与每 tick 的 WR_LayoutConfigFrame 重排相互冲突导致滑块跳变。
local function WR_ApplyIconScaleToItem(item, iconSize, cbSize, live)
    if live then
        local s = WR_GetIconScale()
        item.iconFrame:SetScale(s)
        item.checkbox:SetScale(s)
        if item.labelText then item.labelText:SetScale(s) end
        return
    end
    item.iconFrame:SetSize(iconSize, iconSize)
    item.checkbox:SetSize(cbSize, cbSize)
    item.iconFrame:SetScale(1)
    item.checkbox:SetScale(1)
    if item.labelText then
        -- ★ 2026-08-21：文字随图标一起缩放（原固定 ICON_LABEL_SCALE=1.0，图标放大时文字不放大）
        item.labelText:SetScale(WR_GetIconScale())
    end
    if item.iconTexture and item.checkbox then
        item.checkbox:ClearAllPoints()
        item.checkbox:SetPoint("TOP", item.iconTexture, "BOTTOM", 0, -CB_ICON_CB_GAP * WR_GetIconScale())
        if item.checkbox:GetChecked() then
            UpdateCheckboxGlow(item.iconFrame, item.iconTexture, item.checkbox)
        end
    end
end

-- ============================================================
-- ★ 2026-11-08：把 PigSet 里的开关状态同步回面板勾选框
-- ------------------------------------------------------------
-- 背景：勾选框只在「创建时」用 SetChecked(PigSet[var]) 同步一次。
--   对于「一次性插入」类开关（指向保护 FH_ZZBH、插入智慧圣印 FH_CRZHSY 等），
--   代码在施放成功后会直接写 PigSet[var] = false 自动关闭，
--   但**界面上的勾选不会跟着取消** → 玩家看到勾还在，以为没生效、
--   或者重新点一次反而又打开，表现为「无法回弹取消」。
-- 做法：遍历所有已建面板的 cbItems，按 PigSet 现状刷新 SetChecked + 光效。
-- 调用时机：一次性插入关闭后、以及面板 OnShow 时（双保险）。
-- ============================================================
function WR_SyncConfigCheckbox(saveVariable)
    if not WR_TalentFrameList then return end
    for i = 1, 4 do
        local talentFrame = WR_TalentFrameList[i]
        if talentFrame and talentFrame.cbItems then
            for _, item in ipairs(talentFrame.cbItems) do
                local cfg = item.config
                local var = cfg and cfg.saveVariable
                local radioVar = cfg and cfg.radioVariable
                local match = false
                if radioVar then
                    match = (saveVariable == nil or saveVariable == radioVar)
                elseif var then
                    match = (saveVariable == nil or var == saveVariable)
                end
                if match then
                    local want
                    if radioVar then
                        want = (tonumber(PigSet[radioVar]) == tonumber(cfg.radioValue))
                    else
                        want = PigSet[var] and true or false
                    end
                    if item.checkbox and item.checkbox:GetChecked() ~= want then
                        item.checkbox:SetChecked(want)
                    end
                    if UpdateCheckboxGlow and item.iconFrame and item.iconTexture then
                        UpdateCheckboxGlow(item.iconFrame, item.iconTexture, item.checkbox)
                    end
                end
            end
        end
    end
end

-- ★ 2026-11-10：只同步「某一个面板」的勾选框（面板还在构建、尚未登记进
--   WR_TalentFrameList 时用；供互斥组在面板创建末尾收敛后刷新界面）
function WR_SyncFrameCheckboxes(talentFrame, saveVariable)
    if not talentFrame or not talentFrame.cbItems then return end
    for _, item in ipairs(talentFrame.cbItems) do
        local cfg = item.config
        local var = cfg and cfg.saveVariable
        local radioVar = cfg and cfg.radioVariable
        local match = false
        if radioVar then
            match = (saveVariable == nil or saveVariable == radioVar)
        elseif var then
            match = (saveVariable == nil or var == saveVariable)
        end
        if match then
            local want
            if radioVar then
                want = (tonumber(PigSet[radioVar]) == tonumber(cfg.radioValue))
            else
                want = PigSet[var] and true or false
            end
            if item.checkbox and item.checkbox:GetChecked() ~= want then
                item.checkbox:SetChecked(want)
            end
            if UpdateCheckboxGlow and item.iconFrame and item.iconTexture then
                UpdateCheckboxGlow(item.iconFrame, item.iconTexture, item.checkbox)
            end
        end
    end
end

-- ============================================================
-- ★ 2026-11-10：开关互斥组（同一组内「只能有一个开关处于开启状态」）
-- ------------------------------------------------------------
-- 背景：面板上有些开关在语义上互斥（例：防骑的「光明圣印」「十字军审判」
--   两个 buff 维持开关只能开一个）。以前两者能同时勾上，玩家很容易
--   配出自相矛盾的状态，也看不出到底哪个在生效。
-- 做法：菜单配置里给开关加 exclusiveGroup = "<组名>"，同组开关自动变成单选：
--   · 面板点开 A → 同组其它开关立刻自动关闭（PigSet 与界面勾选同步刷新）；
--   · 斜杠命令 /A on（以及从图标拖出的切换宏）走同一条互斥逻辑；
--   · 重置按钮、存档里历史遗留的「同组双开」在面板创建时自动收敛；
--   · 组内「后声明者优先」：CB 列表里排在后面的那个保留，前面的自动关闭，
--     并在聊天框明确提示被关掉的是哪个（不静默改玩家状态）。
-- 只影响面板开关状态，不介入任何循环逻辑（循环仍按 PigSet 现值判断）。
-- ============================================================
WR_ConfigExclusiveGroups = WR_ConfigExclusiveGroups or {}    -- 组名 → 成员数组（按声明顺序）{ var, name }
WR_ConfigExclusiveMemberOf = WR_ConfigExclusiveMemberOf or {} -- saveVariable → 组名

-- 去掉 |cffXXXXXX 与 |r 之类染色码，得到干净的开关名（用于提示文案）
local function WR_ConfigExclusive_CleanName(text, fallback)
    local s = tostring(text or "")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return fallback or "" end
    return s
end

-- 登记一个开关到互斥组（重复登记安全，可重入）
function WR_ConfigExclusive_Register(saveVariable, group, displayName)
    if type(saveVariable) ~= "string" or saveVariable == "" then return end
    if type(group) ~= "string" or group == "" then return end
    local members = WR_ConfigExclusiveGroups[group]
    if not members then
        members = {}
        WR_ConfigExclusiveGroups[group] = members
    end
    for i = 1, #members do
        if members[i].var == saveVariable then
            if displayName and displayName ~= "" then
                members[i].name = WR_ConfigExclusive_CleanName(displayName, saveVariable)
            end
            WR_ConfigExclusiveMemberOf[saveVariable] = group
            return
        end
    end
    table.insert(members, {
        var = saveVariable,
        name = WR_ConfigExclusive_CleanName(displayName, saveVariable),
    })
    WR_ConfigExclusiveMemberOf[saveVariable] = group
end

-- 关掉同组其它开关（只改 PigSet + 同步界面，不改循环逻辑）
-- 返回被关闭的开关名数组（供提示文案使用）
function WR_ConfigExclusive_Apply(saveVariable, silent)
    local group = WR_ConfigExclusiveMemberOf[saveVariable]
    if not group then return {} end
    local members = WR_ConfigExclusiveGroups[group]
    if not members then return {} end
    local turnedOff = {}
    for i = 1, #members do
        local m = members[i]
        if m.var ~= saveVariable and PigSet[m.var] then
            PigSet[m.var] = false
            table.insert(turnedOff, m.name or m.var)
            if type(WR_SyncConfigCheckbox) == "function" then
                WR_SyncConfigCheckbox(m.var)
            end
        end
    end
    if #turnedOff > 0 and not silent then
        local selfName = WR_ConfigExclusive_CleanName(nil, saveVariable)
        for i = 1, #members do
            if members[i].var == saveVariable then selfName = members[i].name or saveVariable end
        end
        PrintToVisible(string.format(
            "|cffff0000[互斥]|r 已自动关闭 [%s]（与 [%s] 只能同时开启一个）",
            table.concat(turnedOff, "、"), selfName))
    end
    return turnedOff
end

-- 收敛一个互斥组：历史存档/重置后若出现多个开启，只保留「最后声明」的那个
function WR_ConfigExclusive_EnforceGroup(group, silent)
    local members = WR_ConfigExclusiveGroups[group]
    if not members or #members < 2 then return {} end
    local keepIdx, onCount = nil, 0
    for i = 1, #members do
        if PigSet[members[i].var] then
            onCount = onCount + 1
            keepIdx = i   -- 后声明者优先
        end
    end
    if onCount < 2 or not keepIdx then return {} end
    local turnedOff = {}
    for i = 1, #members do
        local m = members[i]
        if i ~= keepIdx and PigSet[m.var] then
            PigSet[m.var] = false
            table.insert(turnedOff, m.name or m.var)
            if type(WR_SyncConfigCheckbox) == "function" then
                WR_SyncConfigCheckbox(m.var)
            end
        end
    end
    if #turnedOff > 0 and not silent then
        PrintToVisible(string.format(
            "|cffff0000[互斥]|r 同组开关只能开一个，已自动关闭 [%s]（保留 [%s]）",
            table.concat(turnedOff, "、"), members[keepIdx].name or members[keepIdx].var))
    end
    return turnedOff
end

-- 收敛全部互斥组（重置按钮 / 面板创建后兜底调用）
function WR_ConfigExclusive_EnforceAll(silent)
    local total = {}
    for group in pairs(WR_ConfigExclusiveGroups) do
        local off = WR_ConfigExclusive_EnforceGroup(group, silent)
        for i = 1, #off do table.insert(total, off[i]) end
    end
    return total
end

-- 全局应用图标缩放（遍历所有天赋面板）
-- ★ 2026-08-21 修复（v2）：拖动期间（_IconScaleAdjusting=true）只做 live 视觉缩放、跳过 WR_LayoutConfigFrame。
--   这是关键：主循环 OnUpdate 每 tick 都会调 WR_RefreshConfigUI→WR_ApplyIconScale，若拖动中仍重排面板，
--   图标尺寸变化会让网格列数重算、图标位置跳变，与滑块拖动互相干扰（不稳定）。
--   松手后 _IconScaleAdjusting 清除，下一次调用走完整分支（真实 SetSize + 重排定稿）。
function WR_ApplyIconScale()
    local cellH, iconSize, cbSize = WR_GetLayoutMetrics()
    local live = PigSet["_IconScaleAdjusting"]
    if WR_TalentFrameList then
        for i = 1, 4 do
            local talentFrame = WR_TalentFrameList[i]
            if talentFrame and talentFrame.cbItems then
                for _, item in ipairs(talentFrame.cbItems) do
                    WR_ApplyIconScaleToItem(item, iconSize, cbSize, live)
                end
            end
        end
    end
    if not live then
        -- ★ 2026-08-21 修复：图标缩放定稿时标记 _IconScaleCommit，让 WR_LayoutConfigFrame
        --   突破 FrameUserSized 的"只增不减"高度/宽度锁定，使缩小图标时界面也跟随缩小。
        PigSet["_IconScaleCommit"] = true
        WR_LayoutConfigFrame()
        PigSet["_IconScaleCommit"] = nil
    end
end

-- ============================================================
-- ★ 2026-11-13：主面板顶层分区折叠（全局 / 设置）
-- ------------------------------------------------------------
-- 用户口径：「目前全局，设置无法折叠，全局折叠向右」。
-- 「全局」：标题条右侧折叠符可点击，折叠时隐藏左区全部控件（标题保留），
--           左区高度收缩到仅容纳标题条；
-- 「设置」：标题条右侧折叠符可点击，折叠时隐藏右区下拉/滑块/按钮与天赋标题，
--           图标网格紧贴「设置」标题条下方。
-- ============================================================
function WR_LayoutGlobal()
    local region = WR_GlobalRegion
    if not region then return end
    local header = region.header
    if header then header:Show() end
    local collapsed = (PigSet["UI_GLOBAL_SECTION_COLLAPSED"] == true)
    local widgets = region.contentWidgets
    if not widgets then
        widgets = {}
        for _, child in ipairs({region:GetChildren()}) do
            if child ~= header then table.insert(widgets, child) end
        end
        for _, textRegion in ipairs({region:GetRegions()}) do table.insert(widgets, textRegion) end
        region.contentWidgets = widgets
    end
    for _, widget in ipairs(widgets) do
        if collapsed then widget:Hide() else widget:Show() end
    end
end

function WR_ApplySettingsCollapse(shownFrame, collapsed)
    -- ★ 2026-11-13 修复：菜单控件独立容器统一显隐，避免逐个 widget 被旧状态残留、
    --   或随天赋 Frame 的显隐被连带隐藏，导致「设置」区整片空白。
    if shownFrame and shownFrame.menuBox and shownFrame.menuBox ~= shownFrame then
        if collapsed then shownFrame.menuBox:Hide() else shownFrame.menuBox:Show() end
    end
    if shownFrame then
        -- 兼容：menuBox 上线前创建的面板或旧存档，仍按清单逐个恢复
        if not shownFrame.menuWidgets then shownFrame.menuWidgets = {} end
        if #shownFrame.menuWidgets == 0 then
            for _, widget in pairs(shownFrame.dmLabels or {}) do table.insert(shownFrame.menuWidgets, widget) end
            for _, widget in pairs(shownFrame.dmDropdowns or {}) do table.insert(shownFrame.menuWidgets, widget) end
            for _, widget in ipairs(shownFrame.menuButtons or {}) do table.insert(shownFrame.menuWidgets, widget) end
        end
        for _, widget in ipairs(shownFrame.menuWidgets) do
            if collapsed then widget:Hide() else widget:Show() end
        end
    end
    local tianFuText = (WR_ConfigFrame and WR_ConfigFrame.tianFuText) or _G.TianFu_Text
    if tianFuText then
        if collapsed then tianFuText:Hide() else tianFuText:Show() end
    end
end

-- 刷新配置界面（外部调用）
function WR_RefreshConfigUI()
    -- ★ 2026-11-13：先应用「全局」分区折叠（显隐左区全部控件），再重排面板尺寸
    if WR_LayoutGlobal then WR_LayoutGlobal() end
    if WR_ApplyIconScale then
        WR_ApplyIconScale()
    elseif WR_LayoutConfigFrame then
        WR_LayoutConfigFrame()
    end
end

-- 布局某个天赋面板的复选框（计算行列位置）
-- doLayout=false 时只计算并返回像素高度（供外层计算面板高度），不实际摆放
function WR_LayoutTalentCheckboxes(talentFrame, frameWidth, doLayout)
    if not talentFrame or not talentFrame.cbItems or #talentFrame.cbItems == 0 then
        return 0
    end

    -- 按 section 分组：无 section 标签的归入「自动」，确保所有复选框都有明确分类
    local sectionGroups = {}
    local sectionOrder = {}
    for _, item in ipairs(talentFrame.cbItems) do
        local sec = item.config and item.config.section
        if not sec or sec == "" then sec = "自动" end
        if not sectionGroups[sec] then
            sectionGroups[sec] = {}
            table.insert(sectionOrder, sec)
        end
        table.insert(sectionGroups[sec], item)
    end

    -- 固定分组标题条顺序：自动 → 爆发 → 审判buff → 圣印 → 插入（其余未知分组按名称排其后）
    -- ★ 2026-11-11：新增「圣印」专区，按用户要求放在「爆发」区下面；
    --   追加「审判buff」专区放在「圣印」专区上面。
    local sectionPriority = { ["自动"] = 1, ["爆发"] = 2, ["审判buff"] = 3, ["圣印"] = 4, ["插入"] = 5 }
    sectionPriority["功能"] = 4.5   -- 奶骑 2026-11-15 新增「功能」区：排在圣印与插入之间
    sectionPriority["彼岸花"] = 4.7
    table.sort(sectionOrder, function(a, b)
        local pa = sectionPriority[a] or 99
        local pb = sectionPriority[b] or 99
        if pa ~= pb then return pa < pb end
        return a < b
    end)

    local realCount = 0
    for _, sec in ipairs(sectionOrder) do
        realCount = realCount + #sectionGroups[sec]
    end
    if realCount == 0 then return 0 end

    local cols, cellH, cellW, slotW, sidePad, rows, iconSize = WR_ComputeGridLayout(frameWidth, realCount)
    local iconPadX = math.max(0, (slotW - iconSize) / 2)

    local layoutAnchor
    if doLayout then
        WR_UpdateIconLayoutAnchor(talentFrame, sidePad)
        layoutAnchor = WR_ConfigFrame and WR_ConfigFrame.iconLayoutAnchor or talentFrame
    end

    local yCursor = 0
    local col = 0

    local function placeIcon(item)
        if doLayout then
            local xOffset = slotW * col + iconPadX
            item.iconFrame:ClearAllPoints()
            item.iconFrame:SetPoint("TOPLEFT", layoutAnchor, "BOTTOMLEFT", xOffset, yCursor)
        end
        col = col + 1
        if col >= cols then col = 0; yCursor = yCursor - cellH end
    end

    local function placeHeader(sec, collapsed)
        if doLayout then
            local header = talentFrame.sectionHeaders and talentFrame.sectionHeaders[sec]
            if header then
                header:ClearAllPoints()
                header:SetPoint("TOPLEFT", layoutAnchor, "BOTTOMLEFT", 0, yCursor - SECTION_HEADER_GAP)
                header:SetPoint("TOPRIGHT", layoutAnchor, "BOTTOMRIGHT", 0, yCursor - SECTION_HEADER_GAP)
                header:SetHeight(SECTION_HEADER_H)
                if header.RefreshIndicator then header:RefreshIndicator() end
                header:Show()
            end
        end
        yCursor = yCursor - SECTION_HEADER_GAP - SECTION_HEADER_H - SECTION_HEADER_GAP
        col = 0
    end

    -- 各分类（带标题条）按顺序摆放：自动 → 爆发 → 审判buff → 圣印 → 插入；折叠的分类只显示标题，其下图标隐藏且不计入布局高度
    local lastSectionHasVisibleItems = false
    for _, sec in ipairs(sectionOrder) do
        if col > 0 then yCursor = yCursor - cellH; col = 0 end  -- 收尾当前行
        -- ★ 2026-11-11：所有分类均可折叠（只要在 SECTION_COLLAPSE_KEYS 中登记了 collapseKey）
        local header = talentFrame.sectionHeaders and talentFrame.sectionHeaders[sec]
        local collapsed = (header and header.collapseKey and PigSet[header.collapseKey] == true) or false
        placeHeader(sec, collapsed)
        local group = sectionGroups[sec]
        lastSectionHasVisibleItems = (not collapsed) and (#group > 0)
        if collapsed then
            -- 折叠：隐藏该分类下所有图标、复选框与文字标签，不推进布局高度（面板自动收缩）
            -- ★ 修复：复选框是 parentFrame 的独立子控件（非 iconFrame 子级），只 Hide iconFrame 会残留勾选框
            for _, item in ipairs(group) do
                if item.iconFrame then item.iconFrame:Hide() end
                if item.checkbox then item.checkbox:Hide() end
                if item.labelText then item.labelText:Hide() end
            end
        else
            table.sort(group, function(a, b)
                if a.config.row ~= b.config.row then return a.config.row < b.config.row end
                return a.config.column < b.config.column
            end)
            for _, item in ipairs(group) do
                if item.iconFrame then item.iconFrame:Show() end
                if item.checkbox then item.checkbox:Show() end
                if item.labelText then item.labelText:Show() end
                placeIcon(item)
            end
        end
    end

    -- ★ 关键：完整内容像素高度 = 从「起点 cellH 顶」到「终点 cellH 视觉底」的物理距离。
    --    -yCursor 表示从起点 cellH 顶 → 终点 cellH 顶的累加距离（cellH+section header 全在内）。
    --    还要再加：
    --      (1) 起点 cellH 顶到 anchor.bottom 的距离 = 第一个 section header 的视觉占空（10+22+10=42）
    --      (2) 终点 cellH 顶到视觉底（复选框位于图标正下方）= iconSize + 间距 + cbSize
    --    旧算法只算了 (2) 的 28-8+1=21，完全漏算 (1) 的 42，导致"插入"section 复选框整体溢出主面板外 ~140px。
    local FIRST_HEADER_BLOCK = SECTION_HEADER_GAP + SECTION_HEADER_H + SECTION_HEADER_GAP
    local cbSize = CB_BASE_SIZE * WR_GetIconScale()
    local LAST_CELL_VISUAL = iconSize + CB_ICON_CB_GAP * WR_GetIconScale() + cbSize
    -- ★ 2026-11-11：最后一个分区被折叠时，其下方没有图标行，不能再补 LAST_CELL_VISUAL，
    -- 否则折叠最后一个分区时面板高度不会收缩（所有分区均可折叠后必须处理这一点）。
    if lastSectionHasVisibleItems then
        return -yCursor + FIRST_HEADER_BLOCK + LAST_CELL_VISUAL
    end
    return -yCursor + FIRST_HEADER_BLOCK
end

-- 主布局函数：调整整个配置框架的大小并重新排布图标
function WR_LayoutConfigFrame()
    if not WR_ConfigFrame then return end

    local shownFrame = nil
    local iconCount = 0
    local dmCount = 0

    -- 找到当前显示的天赋面板（只显示一个）
    if WR_TalentFrameList then
        for i = 1, 4 do
            local talentFrame = WR_TalentFrameList[i]
            if talentFrame and talentFrame:IsShown() and talentFrame.cbItems and #talentFrame.cbItems > 0 then
                shownFrame = talentFrame
                iconCount = #talentFrame.cbItems
                if talentFrame.dmCount and talentFrame.dmCount > dmCount then
                    dmCount = talentFrame.dmCount
                end
                break
            end
        end
    end

    if not shownFrame then return end

    local scale = WR_GetIconScale()
    local rightW
    local rows
    local cellW, cellH

    -- 右职业区最小宽度（至少 MIN_RIGHT_COLS 列图标，按缩放后的 CB_CELL_W 兜底）
    local minRightW = CB_SIDE_PAD * 2 + MIN_RIGHT_COLS * (CB_CELL_W * scale) + 4
    -- 主面板最小总宽度（保证左右分区不挤）
    local minFrameW = math.max(MIN_TOTAL_WIDTH, GLOBAL_OUTER_PAD + GLOBAL_REGION_W + DIV_GAP + minRightW + RIGHT_OUTER_PAD)

    -- 自动宽度：按图标数计算右职业区宽度；手动宽度：取当前右区宽度
    -- ★ 2026-08-21：图标缩放时（_IconScaleAdjusting 或 _IconScaleCommit）宽度也按内容重算（不锁定旧宽度），跟随缩放
    if PigSet["FrameUserSized"] and not PigSet["_IconScaleAdjusting"] and not PigSet["_IconScaleCommit"] then
        local totalW = math.max(minFrameW, WR_ConfigFrame:GetWidth())
        rightW = totalW - GLOBAL_OUTER_PAD - GLOBAL_REGION_W - DIV_GAP - RIGHT_OUTER_PAD
        -- 保证右区不窄于最小宽度（总宽度随之扩展）
        if rightW < minRightW then
            rightW = minRightW
            totalW = minFrameW
        end
        _, cellH, cellW, _, _, rows = WR_ComputeGridLayout(rightW, iconCount)
        WR_ConfigFrame:SetWidth(totalW)
    else
        local cols = math.min(DEFAULT_ICON_COLS, math.max(MIN_RIGHT_COLS, iconCount))
        -- ★ 修复：rightW 必须既满足 cols 视觉需求，也填满 MIN_TOTAL_WIDTH 给出的右区空间；
        --    这样下拉框（boxW=dmMaxW=rightW-78）、复选框网格、图标铺满全用上 classRegion 实际宽度。
        local colsRightW = CB_SIDE_PAD * 2 + cols * (CB_CELL_W * scale) + 4
        local frameRightW = MIN_TOTAL_WIDTH - GLOBAL_OUTER_PAD - GLOBAL_REGION_W - DIV_GAP - RIGHT_OUTER_PAD
        rightW = math.max(colsRightW, frameRightW)
        _, cellH, cellW, _, _, rows = WR_ComputeGridLayout(rightW, iconCount)
        rows = math.ceil(iconCount / cols)
    end

    -- 右区内部高度拆分：菜单区（标题+WCL模式行+职业下拉） + 图标区
    -- 底栏滑块已迁入左侧全局区，右区不再保留底栏；WCL 模式占用菜单区第一行（dmCount +1）
    -- ★ 2026-08-20 WCL 与职业下拉间距修复：职业 Frame 顶改为 -2*MENU_ROW_H（紧贴 WCL 行底 -66），
    --   菜单区内容实际占用 = 标题行(顶部-4~-26) + WCL 行(-34~-66) + 职业下拉 dmCount*32 = 66 + dmCount*32，
    --   公式同步改为 MENU_TOP_PAD + (dmCount+2)*MENU_ROW_H（=66 + dmCount*32），
    --   （旧公式 MENU_TITLE_H+(dmCount+1)*MENU_ROW_H = 54+dmCount*32，低估 12px）
    -- 先按「网格 + 分节标题」测算图标区像素高度（doLayout=false 仅测量）
    local iconPixelH = WR_LayoutTalentCheckboxes(shownFrame, rightW, false)
    -- ★ 2026-11-13：右区「设置」分区折叠（用户口径：设置无法折叠）
    --   折叠时菜单区高度归零，下拉/滑块全部隐藏，图标区紧贴「设置」标题条下方。
    local settingsCollapsed = (PigSet["UI_SETTINGS_SECTION_COLLAPSED"] == true)
    local menuRegionH = 0
    if not settingsCollapsed then
        menuRegionH = MENU_TOP_PAD + (math.max(0, dmCount) + 2) * MENU_ROW_H + MENU_BOTTOM_PAD
    end
    local iconRegionH = math.max(ICON_REGION_MIN_H, iconPixelH + ICON_REGION_TOP_PAD + ICON_REGION_BOTTOM_PAD)
    -- 右区内容高度：始终为 settings 标题条预留 SECTION_HEADER_H
    local rightContentH = (menuRegionH + iconRegionH) + SECTION_HEADER_H

    -- 左区内容高度（下限）：由左侧控件链实际深度决定。
    -- ★ 2026-11-11：删除全局区 AOE 分类后，整条控件链上移约 86px；
    -- ★ 2026-11-12：又删除「倒数偷药」复选框，链再上移约 26px。
    --   实测链（globalRegion 顶向下）：调试模式→自动救人→偷药时间滑块→
    --   启用怪物屏蔽→职业屏蔽标题→近战/远程/坦克屏蔽→开关提示→图标缩放滑块→窗口透明度滑块
    --   →自动跟随复选框→跟随目标下拉（最深控件）。真实深度≈594px，仍取 660（余量约 66px）。
    -- ★ 2026-11-13：「全局」分区折叠时左区只剩标题条，高度同步收缩。
    local globalCollapsed = (PigSet["UI_GLOBAL_SECTION_COLLAPSED"] == true)
    local leftContentH = globalCollapsed and SECTION_HEADER_H or 660
    local frameHeight = TOP_BAR_H + math.max(leftContentH, rightContentH)
    -- 限制最大默认高度，防止超高职业撑爆屏幕
    if not PigSet["FrameUserSized"] then
        if frameHeight > MAX_FRAME_HEIGHT then
            frameHeight = MAX_FRAME_HEIGHT
            -- 超过屏幕时：优先保证图标区可见，菜单区按需压缩（80% 留图标，20% 留菜单；原 45% 太激进导致"插入"section 溢出）
            local maxRightContentH = MAX_FRAME_HEIGHT - TOP_BAR_H
            local availableForMenuIcon = math.max(MENU_TITLE_H + ICON_REGION_MIN_H, maxRightContentH)
            iconRegionH = math.max(ICON_REGION_MIN_H, math.min(iconRegionH, availableForMenuIcon * 0.80))
            -- ★ 2026-11-13 修复：设置已折叠时不能再把 menuRegionH 抬回正数（否则菜单区留一大片空白）
            if settingsCollapsed then
                menuRegionH = 0
            else
                menuRegionH = availableForMenuIcon - iconRegionH
            end
            rightContentH = menuRegionH + iconRegionH
        end
    end

    -- 总宽度 = 左区 + 分隔 + 右区 + 两侧边距
    local frameWidth = math.max(minFrameW, GLOBAL_OUTER_PAD + GLOBAL_REGION_W + DIV_GAP + rightW + RIGHT_OUTER_PAD)
    FrameWide = frameWidth
    PigSet["FrameWide"] = frameWidth

    -- ★ 2026-11-13：顶层「全局/设置」折叠属于用户主动收缩，应突破 FrameUserSized 的"只增不减"锁定。
    local forceShrink = PigSet["_IconScaleCommit"] or settingsCollapsed or globalCollapsed
    if PigSet["FrameUserSized"] and not forceShrink then
        -- ★ 2026-08-21：用户手动拖拽改过窗口尺寸时，默认"只增不减"锁定高度，
        --   防止切换专精（图标变少）时把用户拉大的窗口自动压回去。
        --   但图标缩放定稿（_IconScaleCommit=true）属于用户主动的尺寸变化，应突破锁定、自由跟随缩小/放大。
        local fh = math.max(frameHeight, WR_ConfigFrame:GetHeight())
        PigSet["FrameHigh"] = fh
        WR_ConfigFrame:SetHeight(fh)
    else
        -- 自动尺寸 / 图标缩放定稿：无条件按内容尺寸（frameWidth×frameHeight）设置，缩小时界面跟随缩小
        PigSet["FrameHigh"] = frameHeight
        WR_ConfigFrame:SetSize(frameWidth, frameHeight)
    end

    -- ★ 2026-08-21：取消全部折叠功能，右区菜单区（下拉框/滑块）始终显示
    -- ★ 2026-08-21 修复：图标区由「贴右框架底边」改为「紧贴菜单区下方」，
    --   避免右框架高度被左区撑高时，整块「自动/爆发/插入」复选框被甩到右框架最底沿（中间留大段空档、像脱离框架/被底边切掉）。
    --   空档统一留到右框架底部，复选框紧跟下拉框，定位更直观也远离屏幕底边。
    if WR_ClassMenuRegion then
        WR_ClassMenuRegion:Show()
        WR_ClassMenuRegion:SetHeight(menuRegionH)
    end
    -- ★ 2026-11-13：「设置」折叠时隐藏菜单控件与天赋标题；图标区锚在菜单区下方，自然上移。
    WR_ApplySettingsCollapse(shownFrame, settingsCollapsed)
    if WR_ClassIconRegion then
        WR_ClassIconRegion:ClearAllPoints()
        WR_ClassIconRegion:SetPoint("TOPLEFT", WR_ClassMenuRegion, "BOTTOMLEFT", 0, 0)
        WR_ClassIconRegion:SetPoint("TOPRIGHT", WR_ClassMenuRegion, "BOTTOMRIGHT", 0, 0)
        WR_ClassIconRegion:SetHeight(iconRegionH)
    end
    if WR_ClassMenuRegion then
        WR_ClassMenuRegion:SetHeight(menuRegionH)
    end

    -- 右区下拉框宽度自适应：标签固定宽度 + 两侧边距，保证与阈值条右边缘对齐
    local dmMaxW = math.max(80, rightW - MENU_LABEL_W - GLOBAL_INNER_PAD * 3)
    if shownFrame and shownFrame.dmDropdowns then
        for _, dropdown in pairs(shownFrame.dmDropdowns) do
            if dropdown and dropdown.SetDisplayWidth then
                dropdown.SetDisplayWidth(dmMaxW)
            end
        end
    end

    WR_LayoutTalentCheckboxes(shownFrame, rightW, true)

    if shownFrame.dmList then
        WR_SetActiveDropdowns(shownFrame)
    end
end

-- ============================================================
-- 创建下拉菜单
-- 输入：config表格（包含 text, row, saveVariable, menuItems, defaultID等）
-- 返回：textFrame（标签）、dropdown（下拉菜单对象）
-- ============================================================
local function CreateDropdownMenu(config)
    local row = config.row or 1
    local yOffset = -MENU_TOP_PAD - MENU_ROW_H * (row - 1)
    local boxW = config.width or MENU_DROPDOWN_W

    -- 创建标签文字（使用 STANDARD_TEXT_FONT 避免模板自带阴影导致重影）
    local textFrame = config.parentFrame:CreateFontString(nil, "ARTWORK")
    textFrame:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local palL = WR_UI_P()
        textFrame:SetTextColor(palL.text[1], palL.text[2], palL.text[3], 1)
    end
    textFrame:SetText(config.text)

    -- 创建下拉菜单对象
    local dropdown = CreateFrame("Frame", config.dropdownName, config.parentFrame, "UIDropDownMenuTemplate")

    -- ★ 2026-08-21：取消下拉框外框边缘，改用扁平背景+简洁箭头，并对齐标签
    if type(WR_StyleDropdownFlat) == "function" then
        WR_StyleDropdownFlat(dropdown)
    end

    -- 根据对齐方式放置标签和下拉框
    if config.align == "left" then
        -- 左对齐：标签固定宽度左对齐，下拉框左接标签、右对齐父框右侧
        local labelX = config.x or GLOBAL_INNER_PAD
        textFrame:SetPoint("TOPLEFT", config.parentFrame, "TOPLEFT", labelX, yOffset)
        -- 用 SetSize 锁死标签尺寸，避免 FontString 因文本长度自动伸缩导致跨行控件左缘错位
        textFrame:SetSize(MENU_LABEL_W, 16)
        textFrame:SetJustifyH("LEFT")
        -- 下拉框左边缘接标签右边缘；标签高16、下拉框高 WR_DROPDOWN_H(16)，两者等高，
        -- 顶边同高即中心对齐，故 y 偏移为 0（不再用旧的 +5，否则框会偏上）
        dropdown:SetPoint("TOPLEFT", textFrame, "TOPRIGHT", 4, 0)
        dropdown:SetPoint("TOPRIGHT", config.parentFrame, "TOPRIGHT", -labelX, yOffset)
    else
        -- 默认右对齐：标签在父框右侧，下拉框向左展开（兼容 1x1 锚点）
        textFrame:SetPoint("TOPRIGHT", config.parentFrame, "TOPRIGHT", 0, yOffset)
        dropdown:SetPoint("RIGHT", textFrame, "LEFT", -10, -2)
    end

    dropdown.config = config
    dropdown.menuItems = config.menuItems
    ResizeDropdownBox(dropdown, boxW)

    -- 覆盖一个透明按钮来捕获点击（因为原生下拉菜单的点击区域可能太小）
    local overlayBtn = CreateFrame("Button", nil, dropdown)
    -- ★ 2026-08-21：外框已取消，点击区直接占满整个下拉框，无需再避让边框
    overlayBtn:SetPoint("TOPLEFT", dropdown, "TOPLEFT", 0, 0)
    overlayBtn:SetPoint("BOTTOMRIGHT", dropdown, "BOTTOMRIGHT", 0, 0)
    local btn = _G[dropdown:GetName() .. "Button"]
    overlayBtn:SetScript("OnClick", function()
        -- 先关闭其他已打开的下拉，避免同时展开多个菜单
        CloseDropDownMenus()
        if btn then btn:Click() end
    end)

    -- 下拉菜单打开时由 UIDropDownMenu 调用的初始化函数
    -- 注意：只在菜单实际展开时执行，创建阶段不调用，避免污染全局 DropDownList
    local function InitializeDropdown(self, level)
        level = level or 1
        local currentDefaultID = config.defaultID or 1
        if currentDefaultID < 1 then currentDefaultID = 1 end
        -- ★ 2026-08-21 防御：menuItems 缺失（如误把复选框/占位项放进 DM）时跳过，避免 ipairs(nil) 崩溃
        if not (dropdown.menuItems and type(dropdown.menuItems) == "table" and #dropdown.menuItems > 0) then
            return
        end
        for i, item in ipairs(dropdown.menuItems) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = item.text
            info.checked = ((PigSet[config.saveVariable] or currentDefaultID) == i)
            info.minWidth = (config.width or MENU_DROPDOWN_W)
            info.font = "GameFontNormal"
            info.fontSize = 16
            info.func = function()
                UIDropDownMenu_SetSelectedID(dropdown, i)
                ApplyDropdownDisplayText(dropdown, item.text, boxW)
                if config.saveVariable then
                    PigSet[config.saveVariable] = i
                    PrintToVisible(string.format("|cff00ff00%s|r 已设置为：|cffffd700%s|r", config.text, item.text))
                end
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end

    -- 仅注册初始化函数，不立即执行 UIDropDownMenu_Initialize，防止创建时向当前打开的下拉列表追加按钮
    dropdown.initialize = InitializeDropdown
    UIDropDownMenu_Initialize(dropdown, InitializeDropdown)
    UIDropDownMenu_JustifyText(dropdown, "LEFT")

    -- 设置下拉菜单的弹出位置（锚定在下拉框自身左下角）
    -- 菜单从下拉框底部中央向下弹出（水平居中，避免偏出窗口右侧，与焦点下拉框体验一致）
    dropdown.point = "TOP"
    dropdown.relativeTo = dropdown
    dropdown.relativePoint = "BOTTOM"
    dropdown.xOffset = 0
    dropdown.yOffset = 0

    -- 覆盖按钮的高亮和提示
    overlayBtn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    overlayBtn:SetScript("OnEnter", function(self)
        do
            local palH1 = WR_UI_P()
            textFrame:SetTextColor(palH1.accent[1], palH1.accent[2], palH1.accent[3], 1)
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(config.tooltipText .. "\n宏/" .. config.saveVariable .. " 这个是切换宏\n宏/" .. config.saveVariable .. "空格+数字，可以调到你填的数字那项")
        GameTooltip:Show()
    end)
    overlayBtn:SetScript("OnLeave", function(self)
        do
            local palH2 = WR_UI_P()
            textFrame:SetTextColor(palH2.text[1], palH2.text[2], palH2.text[3], 1)
        end
        GameTooltip:Hide()
    end)

    -- 刷新显示文本与选中状态（不展开下拉列表）
    local function RefreshDisplay()
        -- ★ 2026-08-22 防御：menuItems 缺失（如误把开关项当作下拉框、或未配置菜单项）时跳过刷新，避免 #config.menuItems / config.menuItems[id] 对 nil 取长度/索引崩溃
        if not (config.menuItems and type(config.menuItems) == "table" and #config.menuItems > 0) then
            if config.saveVariable then
                PrintToVisible(string.format("|cffff0000警告|r: 下拉项 [%s] 缺少 menuItems 配置，已跳过显示刷新（请检查该项的菜单配置）", config.saveVariable))
            end
            return
        end
        local defaultID = config.defaultID or 1
        if defaultID < 1 then defaultID = 1 end
        if PigSet[config.saveVariable] == nil or type(PigSet[config.saveVariable]) ~= "number" or PigSet[config.saveVariable] < 1 or PigSet[config.saveVariable] > #config.menuItems then
            PigSet[config.saveVariable] = defaultID
        end
        local selectedID = PigSet[config.saveVariable]
        UIDropDownMenu_SetSelectedID(dropdown, selectedID)
        local menuItem = config.menuItems[selectedID]
        local displayText = menuItem and menuItem.text or ""
        ApplyDropdownDisplayText(dropdown, displayText, boxW)
    end
    RefreshDisplay()

    -- 注册斜杠命令：/saveVariable 或 /saveVariable 数字
    if config.saveVariable then
        local function SetDropdownSelection(selection)
            local id = tonumber(selection)
            if id == nil then
                id = PigSet[config.saveVariable] + 1
                if id > #config.menuItems then id = 1 end
            end
            if id and id >= 1 and id <= #config.menuItems then
                UIDropDownMenu_SetSelectedID(dropdown, id)
                ApplyDropdownDisplayText(dropdown, config.menuItems[id].text, boxW)
                if config.saveVariable then
                    PigSet[config.saveVariable] = id
                end
                PrintToVisible(string.format("|cff00ff00%s|r 已设置为：|cffffd700%s|r", config.text, config.menuItems[id].text))
            else
                PrintToVisible(string.format("|cffff0000错误|r: 无效选项 ID (1-%d)", #config.menuItems))
            end
        end
        _G["SLASH_" .. config.saveVariable .. "1"] = "/" .. config.saveVariable
        SlashCmdList[config.saveVariable] = function(msg) SetDropdownSelection(msg) end
    end

    -- 外部接口：更新菜单项
    function dropdown.UpdateMenuItems(newItems)
        dropdown.menuItems = newItems
        RefreshDisplay()
    end

    -- 外部接口：更新单个菜单项的文字
    function dropdown.UpdateMenuItem(index, newText)
        if not dropdown.menuItems then return end
        if index >= 1 and index <= #dropdown.menuItems then
            dropdown.menuItems[index].text = newText
            RefreshDisplay()
        end
    end

    -- 外部接口：设置显示宽度
    function dropdown.SetDisplayWidth(w)
        config.width = w
        dropdown.config.width = w
        boxW = w
        RefreshDisplay()
        local selectedID = PigSet[config.saveVariable] or config.defaultID
        if dropdown.menuItems[selectedID] then
            ApplyDropdownDisplayText(dropdown, dropdown.menuItems[selectedID].text, w)
        end
    end

    return textFrame, dropdown
end

-- ============================================================
-- ★ 2026-08-26：图标可拖到动作条 —— 切换宏生成器（PigToGo 同款能力移植）
-- 在 CreateCheckbox 的 iconFrame 上注册拖拽入口，调用本函数生成
--   #showtooltip <技能名或FileID>
--   /<saveVariable>
-- 形式的开关宏，并 PickupMacro 挂到光标上。战斗中拒绝拖出。
-- ★ 2026-11-11：单选按钮（radioVariable/radioValue，如「圣印」专区）同样支持拖出：
--   生成「#showtooltip <圣印名> + /FH_SEAL <序号>」的宏（不含 /cast），便于把六个圣印放到动作条。
-- 设计要点：
--   1) 优先使用 config.showSpell（真实技能中文名，最稳）；nil 时回退到 IconID
--      作为 #showtooltip 参数（FileID 也可工作，能正确显示冷却）
--   2) SPELL_ALIAS 简称映射（手套/饰品/药水类）+ GetInventoryItemLink 兜底
--   3) FindMacroByCommand 复用同名开关宏，避免每次拖动占一个新宏位
--   4) MakeUniqueMacroName 重名自动加 2/3...；超 16 字截断（WoW 宏名硬约束）
--   5) 战斗中拒绝拖出（InCombatLockdown 红字提示）
-- ============================================================
local function WR_PickupToggleMacro(config, iconFrame)
    if not config then return false end
    local isRadio = (config.radioVariable ~= nil and config.radioValue ~= nil)
    local varName = config.saveVariable
    if not varName and isRadio then varName = config.radioVariable end
    if not varName then return false end
    -- 单选按钮的命令必须带序号（/FH_SEAL 3），否则宏只能「循环下一项」
    local cmd
    if type(config.macroCommand) == "string" and config.macroCommand ~= "" then
        cmd = config.macroCommand
    elseif isRadio then
        cmd = "/" .. tostring(config.radioVariable) .. " " .. tostring(config.radioValue)
    else
        cmd = "/" .. tostring(varName)
    end
    if InCombatLockdown and InCombatLockdown() then
        WR_PrintToVisible("|cffff0000战斗中无法拖出宏|r")
        return false
    end

    -- 绕过可能被其他插件/库 patch 的 string.sub：按字节安全取子串
    local function SafeSub(s, startPos, endPos)
        s = tostring(s or "")
        local len = #s
        if len == 0 then return "" end
        startPos = startPos or 1
        endPos = endPos or len
        if startPos < 1 then startPos = 1 end
        if endPos > len then endPos = len end
        if startPos > endPos then return "" end
        local bytes = {}
        for i = startPos, endPos do
            bytes[#bytes + 1] = string.char(string.byte(s, i))
        end
        return table.concat(bytes)
    end

    -- 按完整 UTF-8 字符截断（返回前 maxChars 个完整字符的字节），避免截出损坏尾字节
    local function SafeSubUtf8(s, maxChars)
        s = tostring(s or "")
        if maxChars <= 0 or s == "" then return "" end
        local n = 0
        local endPos = 0
        local i = 1
        local len = #s
        while i <= len and n < maxChars do
            local b = string.byte(s, i)
            local charLen = 1
            if b >= 0xF0 then
                charLen = 4
            elseif b >= 0xE0 then
                charLen = 3
            elseif b >= 0xC0 then
                charLen = 2
            end
            n = n + 1
            endPos = i + charLen - 1
            i = i + charLen
        end
        if endPos > len then endPos = len end
        return SafeSub(s, 1, endPos)
    end

    -- 去除宏名/字符串中的 WoW 颜色转义与图标 inline（|cffRRGGBB、|r、|T...|t）
    local function StripMacroName(s)
        s = tostring(s or "")
        s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
        s = s:gsub("|r", "")
        s = s:gsub("|T.-|t", "")
        return s
    end
    local function TrimMacroBody(s)
        s = tostring(s or "")
        s = s:gsub("^%s+", ""):gsub("%s+$", "")
        return s
    end

    -- 简称 → 真实技能/物品名映射（PigToGo 同款精简版）
    local SPELL_ALIAS = {
        ["手套"]       = "工程手套",
        ["工程手套"]   = "工程手套",
        ["饰品"]       = "饰品",
        ["种族"]       = "种族",
        ["速度药水"]   = "速度药水",
        ["狂野魔法"]   = "狂野魔法药水",
        ["不灭"]       = "不灭药水",
        ["不灭药水"]   = "不灭药水",
        ["法力宝石"]   = "法力宝石",
        ["法力红宝石"] = "法力红宝石",
        ["冰箱"]       = "寒冰屏障",
        ["冰箱术"]     = "寒冰屏障",
        ["闪现"]       = "闪现术",
        ["燃烧"]       = "燃烧",
        ["素质5连"]    = "炎爆术",
        ["渊"]         = "暗影恶魔",
    }

    local function IsValidTipTarget(name)
        if not name or name == "" then return false end
        if GetSpellInfo and GetSpellInfo(name) then return true end
        if GetItemInfo and GetItemInfo(name) then return true end
        return false
    end

    local function NormalizeTipName(raw)
        local name = tostring(raw or ""):gsub("%s+", "")
        if name == "" or name == "种族" or name == "布鲁塔卢斯" or name == "燃烧" or name == "素质5连" then
            return nil
        end
        if SPELL_ALIAS[name] then name = SPELL_ALIAS[name] end
        -- 手套：从 InventorySlot 10 解析真实手套物品
        if name == "工程手套" or name == "手套" then
            local link = GetInventoryItemLink and GetInventoryItemLink("player", 10)
            return link and link:match("%[(.-)%]") or nil
        end
        -- 饰品：优先槽 13（上位饰品），回退槽 14
        if name == "饰品" then
            for _, slot in ipairs({ 13, 14 }) do
                local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
                local itemName = link and link:match("%[(.-)%]")
                if itemName then return itemName end
            end
            return nil
        end
        if IsValidTipTarget(name) then return name end
        if not name:find("药水", 1, true) then
            local potion = name .. "药水"
            if IsValidTipTarget(potion) then return potion end
        end
        return nil
    end

    -- 从 tooltipText 推导真实技能/物品名（着色段优先；否则取"插入/使用 X"纯文本）
    -- 这样全职业所有插入类开关（_CR / CR<技能> / section=插入）无需逐条补 showSpell 也能正确显示冷却
    -- 信任配置写死的名称：优先 NormalizeTipName（别名/手套/饰品特例），
    -- GetSpellInfo 校验失败时不再回退 IconID，直接用配置里的名字作为 #showtooltip 名
    local function TrustTipName(raw)
        local n = NormalizeTipName(raw)
        if n then return n end
        local name = tostring(raw or ""):gsub("%s+", "")
        if name == "" or name == "种族" or name == "燃烧" or name == "素质5连" or name == "布鲁塔卢斯" then
            return nil
        end
        if SPELL_ALIAS[name] then name = SPELL_ALIAS[name] end
        return name
    end

    local function ExtractTipSpellName(rawTip)
        local tip = tostring(rawTip or "")
        -- 1) 着色段优先（tooltip 中的 |cff00adf0真实名|r）
        local colored = tip:match("|c%x%x%x%x%x%x%x%x(.-)|r")
        if colored and colored ~= "" then
            return TrustTipName(colored)
        end
        -- 2) 纯文本：去掉颜色代码，取首行，按字面前缀"插入/使用/自动使用"截取名字
        local plain = tip:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
        plain = plain:match("^[^\r\n]+") or plain
        local prefixes = {"插入", "使用", "自动使用"}
        local name
        for _, p in ipairs(prefixes) do
            local pos = plain:find(p, 1, true)
            if pos then
                -- 用 SafeSub 绕过 string.sub 可能被 patch 的问题
                name = SafeSub(plain, pos + #p)
                break
            end
        end
        if not name then name = plain end
        name = name:gsub("^%s+", ""):gsub("%s+$", "")
        name = name:gsub("%[.+%]", "")
        -- 全角括号：用完整 UTF-8 字面量当边界，避免拆字节误伤中文
        name = name:gsub("（.-）", "")
        -- 只清理 ASCII 标点后续，避免全角标点 UTF-8 字节误伤中文字符
        name = name:gsub("[,%.;:%|/].*$", "")
        name = name:gsub("^%s+", ""):gsub("%s+$", "")
        if name == "" then return nil end
        return TrustTipName(name)
    end

    -- 解析 #showtooltip 用的真实技能/物品名（FileID 也可作为参数）
    local function ResolveShowTooltipName()
        -- 1) 显式 showSpell 优先（真实中文技能/物品名，最稳）
        if type(config.showSpell) == "string" and config.showSpell ~= "" then
            local n = NormalizeTipName(config.showSpell)
            if n then return n end
        end
        -- 2) 从 tooltipText 自动推导（覆盖所有未显式标注的插入类开关）
        local derived = ExtractTipSpellName(config.tooltipText)
        if derived then return derived end
        -- 3) 回退 IconID（FileID，至少图标正确；无着色/无合法技能名时的兜底）
        if type(config.IconID) == "number" or (type(config.IconID) == "string" and config.IconID ~= "") then
            return config.IconID
        end
        return nil
    end

    -- 解析宏名（中文技能名优先；失败回退到 stripped text）
    local function ResolveMacroDisplayName()
        -- 1) 显式 showSpell（经 NormalizeTipName，手套/饰品拿到真实物品名）
        if type(config.showSpell) == "string" and config.showSpell ~= "" then
            local n = NormalizeTipName(config.showSpell)
            if n then return n end
        end
        -- 2) 从 tooltip 推导（着色段/纯文本，含手套/饰品/药水/种族特例）
        local derived = ExtractTipSpellName(config.tooltipText)
        if derived then return derived end
        -- 3) 旧逻辑兜底（处理无合法技能名的奇例）
        local tip = tostring(config.tooltipText or "")
        local candidates = {}
        for colored in tip:gmatch("|c%x%x%x%x%x%x%x%x(.-)|r") do
            local n = tostring(colored):gsub("%s+", "")
            if n ~= "" and n ~= "种族" and n ~= "燃烧" and n ~= "素质5连" then
                candidates[#candidates + 1] = n
            end
        end
        for i = #candidates, 1, -1 do
            local n = candidates[i]
            if SPELL_ALIAS[n] then n = SPELL_ALIAS[n] end
            if n ~= "" then return n end
        end
        local plain = tip:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
        plain = plain:match("^[^\r\n]+") or plain
        plain = plain:gsub("^%s+", ""):gsub("%s+$", "")
        local after = plain:match("插入%s*(.+)$") or plain:match("使用%s*(.+)$") or plain:match("自动使用%s*(.+)$")
        if after then
            after = after:gsub("^自动", "")
            after = after:gsub("[（(].*$", "")
            after = after:gsub("[，,。．%.；;：:、|/].*$", "")
            after = after:gsub("%s+", "")
            if SPELL_ALIAS[after] then after = SPELL_ALIAS[after] end
            if after ~= "" and after ~= "种族" then return after end
        end
        local label = StripMacroName(config.text)
        if label ~= "" and label ~= "插入" and label ~= "自动" and label ~= "使用" then
            return label
        end
        return nil
    end

    -- 查找已存在的同 body / 同 cmd 宏（用于复用而不是新建）
    local function FindMacroByCommand(cmd, exactBody)
        if not GetMacroInfo then return 0 end
        local maxMacros = (MAX_ACCOUNT_MACROS or 120) + (MAX_CHARACTER_MACROS or 18)
        local cmdEsc = cmd:gsub("(%W)", "%%%1")
        for i = 1, maxMacros do
            local name, _, macroBody = GetMacroInfo(i)
            if name and macroBody then
                if TrimMacroBody(macroBody) == exactBody then return i, name end
                for line in tostring(macroBody):gmatch("[^\r\n]+") do
                    local t = TrimMacroBody(line)
                    if t == cmd or t:match("^" .. cmdEsc .. "%s") then return i, name end
                end
            end
        end
        return 0
    end

    -- 唯一化宏名（同名加 2/3/4...；超 16 字节截断；WoW 宏名硬约束）
    local function MakeUniqueMacroName(baseName, body)
        local name = baseName
        if name == "" or not name then name = varName or "开关" end
        -- 截断到最多 16 字节；中文按完整 UTF-8 字符截断，避免截出损坏尾字节
        if #name > 16 then
            name = SafeSubUtf8(name, 5)
        end
        local exist = GetMacroIndexByName and GetMacroIndexByName(name) or 0
        if exist == 0 then return name end
        local _, _, existBody = GetMacroInfo(exist)
        if TrimMacroBody(existBody) == body then return name end
        if existBody and tostring(existBody):find(cmd, 1, true) then return name end
        for i = 2, 99 do
            local suffix = tostring(i)
            local candidate = SafeSubUtf8(baseName, math.max(1, 5 - #suffix)) .. suffix
            exist = GetMacroIndexByName and GetMacroIndexByName(candidate) or 0
            if exist == 0 then return candidate end
            _, _, existBody = GetMacroInfo(exist)
            if TrimMacroBody(existBody) == body then return candidate end
            if existBody and tostring(existBody):find(cmd, 1, true) then return candidate end
        end
        return "插入技"
    end

    -- 解析宏图标（优先 IconID；失败回退到问号图标）
    local function ResolveMacroIcon()
        local id = config.IconID
        if type(id) == "number" or (type(id) == "string" and id ~= "") then return id end
        return "INV_MISC_QUESTIONMARK"
    end

    local tipName = ResolveShowTooltipName()
    -- ★ 2026-08-31：组合宏 —— 当开关图标能推导出真实可施放技能/物品名时，
    --   拖出宏在切换命令前追加 /cast 行，使一个动作条按键「既施放又切开关」。
    --   仅对"插入型/施放型"开关生效（tipName 为真实技能名且非纯数字），
    --   无对应技能的开关（自动跟随等回退到 FileID 的）维持纯切换宏。
    local castLine = ""
    -- ★ 2026-11-11：单选按钮（圣印专区）不生成 /cast 行 —— 用户口径「创建的宏删除 /cast 技能」；
    --   宏只保留 #showtooltip + /FH_SEAL <序号>，圣印施放交给循环/AHK 色块链路。
    if not isRadio and type(tipName) == "string" and tipName ~= ""
        and not tipName:match("^%d+$") and IsValidTipTarget(tipName) then
        castLine = "/cast " .. tipName .. "\n"
    end
    local body = cmd
    if tipName and tipName ~= "" then
        body = "#showtooltip " .. tostring(tipName) .. "\n" .. castLine .. cmd
    end
    local icon = ResolveMacroIcon()
    -- 宏名优先用 tipName；当 tipName 是数字/含图标 inline 时回退到中文技能名解析；最后兜底 saveVariable（保证非空 ASCII）
    local baseName
    if type(tipName) == "string" and tipName ~= "" and not tipName:find("^%d+$") then
        baseName = tipName
    else
        baseName = ResolveMacroDisplayName()
    end
    if not baseName or baseName == "" or baseName == "插入" or baseName == "自动" or baseName == "使用" then
        baseName = ResolveMacroDisplayName() or StripMacroName(config.text) or varName or "开关"
    end
    local idx = FindMacroByCommand(cmd, body)
    local macroName
    local ok, result
    if idx and idx > 0 then
        macroName = MakeUniqueMacroName(baseName, body)
        ok = pcall(EditMacro, idx, macroName, icon, body)
        if not ok then ok = pcall(EditMacro, idx, macroName, "INV_MISC_QUESTIONMARK", body) end
    else
        macroName = MakeUniqueMacroName(baseName, body)
        ok, result = pcall(CreateMacro, macroName, icon, body, 1)
        if not ok or not result or result == 0 then
            ok, result = pcall(CreateMacro, macroName, "INV_MISC_QUESTIONMARK", body, 1)
        end
        if type(result) == "number" and result > 0 then
            idx = result
        else
            idx = FindMacroByCommand(cmd, body)
        end
    end

    if idx and idx > 0 and PickupMacro then
        PickupMacro(idx)
        return true
    end
    WR_PrintToVisible("|cffff0000创建宏失败（宏可能已满）|r")
    return false
end

-- ============================================================
-- 创建复选框（图标+勾选框）
-- 输入：config表格（包含 IconID, text, saveVariable, defaultState, tooltipText, showSpell）
-- 返回：iconFrame（图标按钮）、checkbox（复选框）、iconTexture（图标纹理）、text（标签文字）
-- ★ 2026-08-26：showSpell（可选）指定拖出宏的 #showtooltip 技能名；nil 时回退 IconID 兜底
-- ★ 2026-11-10：exclusiveGroup（可选）互斥组名 —— 同组开关只能开一个，开一个自动关其它
-- ============================================================
local function CreateCheckbox(config)
    -- ★ 2026-11-11：radioVariable/radioValue = 单选按钮模式（一个数字变量多选一，如圣印）
    local isRadio = (config.radioVariable ~= nil and config.radioValue ~= nil)
    -- ★ 2026-11-10：登记互斥组成员（供点击/斜杠命令/重置/存档收敛统一使用）
    if config.exclusiveGroup and config.saveVariable then
        WR_ConfigExclusive_Register(config.saveVariable, config.exclusiveGroup, config.text)
    end
    -- ★ 2026-11-13：加 BackdropTemplate（扁平描边依赖 SetBackdrop/SetBackdropBorderColor）
    local iconFrame = CreateFrame("Button", nil, config.parentFrame, "BackdropTemplate")
    iconFrame:SetSize(ICON_BASE_SIZE, ICON_BASE_SIZE)
    iconFrame:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    -- 图标纹理（ZZHELPER：alpha 0.8）
    local iconTexture = iconFrame:CreateTexture(nil, "ARTWORK")
    iconTexture:SetAllPoints(iconFrame)
    iconTexture:SetAlpha(0.8)
    iconTexture:SetTexture(config.IconID)

    -- ★ 2026-11-13 UI 现代化：UI-Quickslot2 金属外框 → 扁平 1px 描边（BackdropTemplate）
    --   描边颜色随勾选态切换（职业色亮 / 弱灰暗），由 UpdateCheckboxGlow 统一驱动
    iconFrame.WR_hasBackdrop = true
    iconFrame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
        tile = false,
        insets = { left = 0, right = 0, top = 0, bottom = 0 },
    })
    do
        local palB = WR_UI_P()
        iconFrame:SetBackdropColor(0, 0, 0, 0.35)
        iconFrame:SetBackdropBorderColor(palB.dim[1], palB.dim[2], palB.dim[3], palB.dim[4])
    end

    -- 图标上的文字标签（先 SetFont 再 SetText，必须显式关阴影，否则出现重影）
    -- ★ 2026-08-21：对齐 ZZHELPER —— GameFontNormalSmall 字体 + OUTLINE + 职业色 + CENTER
    local text = iconFrame:CreateFontString(nil, "OVERLAY")
    local smallFontPath = GameFontNormalSmall and GameFontNormalSmall:GetFont() or STANDARD_TEXT_FONT
    text:SetFont(smallFontPath, 12 * (1 / ICON_LABEL_SCALE), "OUTLINE")
    text:SetPoint("CENTER", iconFrame, "CENTER", 0, 0)
    text:SetShadowOffset(0, 0)
    text:SetShadowColor(0, 0, 0, 0)
    text:SetTextColor(classColor.r, classColor.g, classColor.b, 1)
    text:SetText(config.text or "")
    -- ★ 2026-08-21：文字初始缩放跟随当前图标缩放（原固定 ICON_LABEL_SCALE=1.0）
    text:SetScale(WR_GetIconScale())

    -- 创建复选框（置于图标正下方、水平居中，与图标形成上下视觉关联，单独占一格）
    local checkbox = CreateFrame("CheckButton", config.checkboxName, config.parentFrame, "UICheckButtonTemplate")
    checkbox:SetSize(CB_BASE_SIZE, CB_BASE_SIZE)
    -- 复选框放置在图标正下方（水平居中对齐），形成明确的"图标在上、勾选框在下"视觉关联
    -- 乘以当前图标缩放，使复选框与图标的相对间距随缩放保持一致。
    checkbox:SetPoint("TOP", iconTexture, "BOTTOM", 0, -CB_ICON_CB_GAP * WR_GetIconScale())
    checkbox:SetAlpha(0.95)

    -- 从PigSet读取状态，若不存在则使用默认值
    if isRadio then
        if PigSet[config.radioVariable] == nil then
            PigSet[config.radioVariable] = config.radioDefault or config.radioValue
        end
        checkbox:SetChecked(tonumber(PigSet[config.radioVariable]) == tonumber(config.radioValue))
    else
        if PigSet[config.saveVariable] == nil then
            PigSet[config.saveVariable] = config.defaultState
        end
        checkbox:SetChecked(PigSet[config.saveVariable])
        -- ★ 2026-11-17：子选项（「目标为我」/「精英」）勾选时同步父总开关；
        --   旧存档可能只勾了子项、父总开关没开，从此不再表现为「功能失效」。
        if config.requiresVariable and PigSet[config.saveVariable] == true then
            PigSet[config.requiresVariable] = true
            if type(WR_SyncConfigCheckbox) == "function" then
                WR_SyncConfigCheckbox(config.requiresVariable)
            end
        end
    end
    UpdateCheckboxGlow(iconFrame, iconTexture, checkbox)
    if isRadio then
        WR_ConfigRadio_Register(config.radioVariable, config.radioValue, checkbox, iconFrame, iconTexture, config.radioDefault)
    end
    iconFrame:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    -- 显示提示信息
    local function ShowTooltip(self)
        iconTexture:SetAlpha(1)
        checkbox:SetAlpha(1)
        iconFrame:LockHighlight()
        -- ★★★ 2026-11-22 面板审计修复⑤：以下两处原来直接做字符串拼接
        --   （tipText .. "\n宏/..."、config.tooltipText .. exclusiveTip .. usageTip），
        --   开关项一旦漏写 tooltipText 就会 "attempt to concatenate a nil value" 崩溃，
        --   而且是在悬停时才炸（面板看着正常、鼠标一放上去就报错）。统一先归一成字符串。
        local baseTip = type(config.tooltipText) == "string" and config.tooltipText or ""
        if baseTip ~= "" then
            -- ★ 2026-11-10：互斥组开关在提示里明确写清「与谁互斥」，避免玩家以为还能双开
            local exclusiveTip = ""
            if config.exclusiveGroup then
                local peers = {}
                local members = WR_ConfigExclusiveGroups[config.exclusiveGroup]
                if members then
                    for i = 1, #members do
                        if members[i].var ~= config.saveVariable then
                            table.insert(peers, members[i].name or members[i].var)
                        end
                    end
                end
                if #peers > 0 then
                    exclusiveTip = "\n|cffff5040【互斥】与 [" .. table.concat(peers, "、") ..
                        "] 只能同时开启一个，开这个会自动关掉另一个。|r"
                end
            end
            local usageTip
            if isRadio then
                usageTip = "\n|cff00adf0点击选择该圣印（单选按钮，同一时间只能选一个）|r"
                    .. "\n|cff00adf0按住图标拖到动作条可生成该圣印的切换宏（点击即设为常驻）|r"
            else
                usageTip = "\n宏/" .. config.saveVariable .. "切换开和关" ..
                    "\n宏/" .. config.saveVariable .. "空格on 打开开关" ..
                    "\n宏/" .. config.saveVariable .. "空格off 关闭开关" ..
                    "\n|cff00adf0按住图标拖到动作条可生成切换宏（带技能冷却）|r"
            end
            if type(config.onRightClick) == "function" then
                usageTip = usageTip .. "\n|cff00adf0右键：打开额外条件设置|r"
            end
            GameTooltip:SetOwner(self, config.tooltipAnchor or "ANCHOR_RIGHT")
            GameTooltip:SetText(baseTip .. exclusiveTip .. usageTip)
            GameTooltip:Show()
        end
    end

    local function HideTooltip(self)
        UpdateCheckboxGlow(iconFrame, iconTexture, checkbox)
        checkbox:SetAlpha(0.8)
        iconFrame:UnlockHighlight()
        GameTooltip:Hide()
    end

    checkbox:SetScript("OnEnter", ShowTooltip)
    checkbox:SetScript("OnLeave", HideTooltip)
    iconFrame:SetScript("OnEnter", ShowTooltip)
    iconFrame:SetScript("OnLeave", HideTooltip)

    -- 点击切换函数（PrintToVisible 为文件级函数，见文件顶部）
    -- ★ 2026-08-26：draggedMacro 防误触 —— 拖拽成功后本次 OnMouseUp 不再切状态
    local draggedMacro = false
    local function OnToggleClick(self, button)
        if draggedMacro then
            draggedMacro = false
            return
        end
        -- ★ 2026-11-15：右键 = 打开该功能的「额外条件」小窗（PigToGo/彼岸花 同款交互）。
        --   左键仍然是开关切换；右键不再误触发开关。
        if button == "RightButton" then
            if type(config.onRightClick) == "function" then
                pcall(config.onRightClick)
            end
            return
        end
        if isRadio then
            local current = tonumber(PigSet[config.radioVariable])
            local value = tonumber(config.radioValue)
            if current == value then
                -- 单选按钮不可取消：点击已选项时保持选中（CheckButton 默认会反勾，这里纠正回来）
                checkbox:SetChecked(true)
                UpdateCheckboxGlow(iconFrame, iconTexture, checkbox)
                return
            end
            PigSet[config.radioVariable] = config.radioValue
            WR_ConfigRadio_Refresh(config.radioVariable)
            PrintToVisible(string.format("|cff00ff00已选择 [%s]|r",
                WR_ConfigExclusive_CleanName(config.text, config.radioVariable)))
            return
        end
        local newState = not PigSet[config.saveVariable]
        PigSet[config.saveVariable] = newState
        -- ★ 2026-11-17：子选项打开时同步父总开关（「目标为我」→「神圣之盾」，「精英」→「愤怒之锤」）
        if newState and config.requiresVariable then
            PigSet[config.requiresVariable] = true
            if type(WR_SyncConfigCheckbox) == "function" then
                WR_SyncConfigCheckbox(config.requiresVariable)
            end
        end
        checkbox:SetChecked(newState)
        UpdateCheckboxGlow(iconFrame, iconTexture, checkbox)
        -- ★ 2026-11-10：互斥组 —— 打开本开关时自动关掉同组其它开关（关掉时不动别人）
        if newState and config.exclusiveGroup then
            WR_ConfigExclusive_Apply(config.saveVariable)
        end
        local statusText = newState and "|cff00ff00开启|r" or "|cffff0000关闭|r"
        PrintToVisible(string.format(statusText .. " [%s]", config.tooltipText or config.checkboxName))
    end

    checkbox:RegisterForClicks("AnyUp")
    checkbox:SetScript("OnClick", OnToggleClick)
    checkbox:SetScript("OnMouseUp", nil)
    iconFrame:SetScript("OnClick", OnToggleClick)
    iconFrame:SetScript("OnMouseUp", nil)

    -- ★ 2026-08-26：图标可拖到动作条（PigToGo 同款）—— 调用 WR_PickupToggleMacro
    -- 创建/复用 #showtooltip 宏并 PickupMacro 挂到光标；战斗中函数内拦截并红字提示
    -- ★ 2026-11-11：单选按钮（radioVariable/radioValue）同样可拖出，生成带序号的圣印宏
    if config.saveVariable or isRadio then
        iconFrame:RegisterForDrag("LeftButton")
        iconFrame:SetScript("OnDragStart", function()
            draggedMacro = WR_PickupToggleMacro(config, iconFrame)
            if GameTooltip then GameTooltip:Hide() end
        end)
    end

    -- 注册斜杠命令：/saveVariable [on/off/toggle]
    if config.saveVariable then
        local function HandleCommand(msg)
            msg = strlower(msg or "")
            if msg == "on" then
                PigSet[config.saveVariable] = true
                if config.requiresVariable then
                    PigSet[config.requiresVariable] = true
                    if type(WR_SyncConfigCheckbox) == "function" then
                        WR_SyncConfigCheckbox(config.requiresVariable)
                    end
                end
                checkbox:SetChecked(true)
                UpdateCheckboxGlow(iconFrame, iconTexture, checkbox)
                -- ★ 2026-11-10：互斥组（斜杠命令 / 拖出的切换宏走同一条逻辑）
                if config.exclusiveGroup then
                    WR_ConfigExclusive_Apply(config.saveVariable)
                end
                PrintToVisible(string.format("|cff00ff00已启用 [%s]|r", config.tooltipText or config.checkboxName))
            elseif msg == "off" then
                PigSet[config.saveVariable] = false
                checkbox:SetChecked(false)
                UpdateCheckboxGlow(iconFrame, iconTexture, checkbox)
                PrintToVisible(string.format("|cffff0000已关闭 [%s]|r", config.tooltipText or config.checkboxName))
            elseif msg == "" or msg == "toggle" then
                local newState = not PigSet[config.saveVariable]
                PigSet[config.saveVariable] = newState
                if newState and config.requiresVariable then
                    PigSet[config.requiresVariable] = true
                    if type(WR_SyncConfigCheckbox) == "function" then
                        WR_SyncConfigCheckbox(config.requiresVariable)
                    end
                end
                checkbox:SetChecked(newState)
                UpdateCheckboxGlow(iconFrame, iconTexture, checkbox)
                -- ★ 2026-11-10：互斥组（toggle 到「开」才互斥，关的时候不影响别人）
                if newState and config.exclusiveGroup then
                    WR_ConfigExclusive_Apply(config.saveVariable)
                end
                local statusText = newState and "|cff00ff00开启|r" or "|cffff0000关闭|r"
                PrintToVisible(string.format(statusText .. " [%s]", config.tooltipText or config.checkboxName))
            end
        end
        _G["SLASH_" .. config.saveVariable .. "1"] = "/" .. config.saveVariable
        SlashCmdList[config.saveVariable] = HandleCommand
    end

    return iconFrame, checkbox, iconTexture, text
end

-- ============================================================
-- 创建分类标题条（如「爆发」）
-- 横跨图标区宽度，把同类开关归到一组，方便查找
-- ============================================================
local function CreateSectionHeader(parentFrame, text, collapseKey)
    -- 可点击折叠的分类标题条；collapseKey 为 PigSet 持久化键（nil 表示静态标题，不可折叠）
    -- ★ 2026-11-13 UI 现代化：金色大字 → 白字 + 左侧 2px 职业色强调竖条 + 弱分隔线
    local f = CreateFrame("Frame", nil, parentFrame)
    f:SetSize(10, SECTION_HEADER_H)
    if collapseKey then f:EnableMouse(true) end
    local pal = WR_UI_P()
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", f, "LEFT", 10, 0)
    title:SetFont(STANDARD_TEXT_FONT, 13, "")
    title:SetShadowOffset(0, 0)
    title:SetShadowColor(0, 0, 0, 0)
    title:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1)
    title:SetText(text)
    -- 左侧 2px 职业色竖条（分区层次标记，扁平）
    local accentBar = f:CreateTexture(nil, "BACKGROUND")
    accentBar:SetTexture("Interface\\Buttons\\WHITE8X8")
    accentBar:SetVertexColor(classColor.r, classColor.g, classColor.b, 0.9)
    accentBar:SetPoint("LEFT", f, "LEFT", 0, 0)
    accentBar:SetSize(2, SECTION_HEADER_H - 8)
    -- 1px 分隔线（主题弱分隔色，位于标题条底部）
    local divider = f:CreateTexture(nil, "BACKGROUND")
    divider:SetTexture("Interface\\Buttons\\WHITE8X8")
    divider:SetVertexColor(pal.divider[1], pal.divider[2], pal.divider[3], 1)
    divider:Show()
    divider:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    divider:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    divider:SetHeight(1)
    f.divider = divider
    f.collapseKey = collapseKey
    if collapseKey then
        local indicator = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        indicator:SetPoint("RIGHT", f, "RIGHT", -6, 0)
        indicator:SetFont(STANDARD_TEXT_FONT, 13, "")
        indicator:SetTextColor(pal.textDim[1], pal.textDim[2], pal.textDim[3], 1)
        f.indicator = indicator
        f.RefreshIndicator = function(self)
            local collapsed = (PigSet[collapseKey] == true)
            self.collapsed = collapsed
            if self.indicator then self.indicator:SetText(collapsed and "+" or "-") end
        end
        f:RefreshIndicator()
        f:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("点击" .. (self.collapsed and "展开" or "折叠") .. "【" .. text .. "】分类")
            GameTooltip:Show()
        end)
        f:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f:SetScript("OnMouseDown", function(self)
            PigSet[collapseKey] = not (PigSet[collapseKey] == true)
            self:RefreshIndicator()
            if WR_RefreshConfigUI then WR_RefreshConfigUI() end
        end)
    end
    f:Hide()
    return f
end

-- ============================================================
-- 创建滑块（Slider）
-- 输入：config表格（含 text, row, saveVariable, minValue, maxValue, valueStep, defaultVal, tooltipText）
-- 返回：textFrame（标签），slider（滑块对象）
-- ============================================================
local function CreateMenuSlider(config)
    local yOffset = -MENU_TOP_PAD - MENU_ROW_H * (config.row - 1)

    -- 标签文字（使用 STANDARD_TEXT_FONT 避免模板自带阴影）
    local textFrame = config.parentFrame:CreateFontString(nil, "ARTWORK")
    textFrame:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local palL = WR_UI_P()
        textFrame:SetTextColor(palL.text[1], palL.text[2], palL.text[3], 1)
    end
    textFrame:SetText(config.text)
    local labelX = config.x or GLOBAL_INNER_PAD
    textFrame:SetPoint("TOPLEFT", config.parentFrame, "TOPLEFT", labelX, yOffset)
    -- 用 SetSize 锁死标签尺寸，避免 FontString 因文本长度自动伸缩导致跨行控件左缘错位
    textFrame:SetSize(config.labelWidth or MENU_LABEL_W, 16)
    textFrame:SetJustifyH("LEFT")

    -- 创建滑块：左接标签，右端留出百分比文字宽度，整体与下拉框等长
    local slider = CreateFrame("Slider", config.saveVariable .. "_Slider", config.parentFrame)
    slider:SetOrientation("HORIZONTAL")
    slider:SetHeight(10)
    local VAL_TEXT_W = 40           -- 百分比文字固定宽度（容纳 "100%"）
    local VAL_GAP = 6               -- 滑块与百分比文字间距
    -- 滑块与下拉框同处行顶（-2），保证两类控件视觉水平一致；不再垂直居中
    slider:SetPoint("LEFT", textFrame, "RIGHT", 4, -2)
    slider:SetPoint("RIGHT", config.parentFrame, "RIGHT", -(labelX + VAL_TEXT_W + VAL_GAP), 0)
    slider:SetMinMaxValues(config.minValue or 0, config.maxValue or 100)
    slider:SetValueStep(config.valueStep or 1)
    slider:SetObeyStepOnDrag(true)

    -- ★ 滑块最小宽度保护：容器过窄时（用户拖窄面板），滑块左右锚点会交叉导致负宽度/溢出右边界。
    --    此处检测实际宽度，若低于 MIN_SLIDER_W 则把右锚点向内推，保证滑块始终在容器内且不被裁剪。
    local MIN_SLIDER_W = 60
    local actualW = slider:GetWidth()
    if actualW < MIN_SLIDER_W then
        local deficit = MIN_SLIDER_W - actualW
        slider:SetPoint("RIGHT", config.parentFrame, "RIGHT", -(labelX + VAL_TEXT_W + VAL_GAP) - deficit, 0)
    end

    -- 背景轨道（与左侧全局区滑块统一：深灰底）
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetTexture("Interface\\Buttons\\WHITE8x8")
    do
        local palT = WR_UI_P()
        track:SetVertexColor(palT.track[1], palT.track[2], palT.track[3], 1)
    end
    track:SetAllPoints()

    -- 边框
    local border = slider:CreateTexture(nil, "BACKGROUND", nil, -1)
    border:SetTexture("Interface\\Buttons\\WHITE8x8")
    do
        local palB2 = WR_UI_P()
        border:SetVertexColor(palB2.borderDim[1], palB2.borderDim[2], palB2.borderDim[3], 1)
    end
    border:SetPoint("TOPLEFT", slider, "TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", slider, "BOTTOMRIGHT", 1, -1)

    -- 填充条（显示进度）
    local fill = slider:CreateTexture(nil, "ARTWORK")
    fill:SetTexture("Interface\\Buttons\\WHITE8x8")
    fill:SetVertexColor(classColor.r, classColor.g, classColor.b, 0.9)
    fill:SetPoint("TOPLEFT", slider, "TOPLEFT", 0, 0)
    fill:SetPoint("BOTTOMLEFT", slider, "BOTTOMLEFT", 0, 0)

    -- 可见拖动手柄（浅灰小方块，与左侧滑块风格一致）
    slider:SetThumbTexture("Interface\\Buttons\\WHITE8x8")
    local thumb = slider:GetThumbTexture()
    if thumb then
        thumb:SetSize(6, 14)
        do
            local palTh = WR_UI_P()
            thumb:SetVertexColor(palTh.thumb[1], palTh.thumb[2], palTh.thumb[3], 1)
        end
    end

    -- 显示当前数值的文字（放在滑块右侧，右端与下拉框右端对齐）
    local valText = slider:CreateFontString(nil, "ARTWORK")
    valText:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local palV = WR_UI_P()
        valText:SetTextColor(palV.textDim[1], palV.textDim[2], palV.textDim[3], 1)
    end
    valText:SetPoint("LEFT", slider, "RIGHT", VAL_GAP, 0)
    valText:SetWidth(VAL_TEXT_W)
    valText:SetJustifyH("RIGHT")

    -- 更新数值显示和填充条
    local function UpdateValText(val)
        if config.formatFunc then
            valText:SetText(config.formatFunc(val))
        elseif config.menuItems and config.menuItems[val] then
            valText:SetText(config.menuItems[val].text)
        else
            if val == 0 then
                valText:SetText("|cffff5040关闭|r")
            else
                if config.isPercent == false then
                    valText:SetText(val)
                else
                    valText:SetText(val .. "%")
                end
            end
        end

        local min, max = slider:GetMinMaxValues()
        local pct = (max > min) and ((val - min) / (max - min)) or 0
        if pct < 0 then pct = 0 end
        if pct > 1 then pct = 1 end
        local w = slider:GetWidth() * pct
        if w == 0 then w = 0.001 end
        fill:SetWidth(w)
    end

    -- ★ 修复金色 thumb 位置错乱：slider 宽度变化时（parentFrame 从 510 扩到 720 后）fill 必须同步扩。
    --    之前只在创建时调用 UpdateValText 锁死 fill 宽度，slider 自动扩后 fill 仍停在旧宽度，
    --    导致 thumb（slider 内部 widget）位置与 fill 不一致（金色 thumb 偏离数值）。
    --    加 OnSizeChanged hook，slider 每次宽度变化重算 fill。
    slider:HookScript("OnSizeChanged", function(self)
        local v = self:GetValue()
        UpdateValText(v)
    end)

    local minV = config.minValue or 0
    local maxV = config.maxValue or 100

    -- 兼容旧版本存储的数值（例如从百分比到实际数值的转换）
    local function MigrateLegacySliderValue(saveVariable, val)
        if type(val) ~= "number" then
            if type(val) == "boolean" then
                return val and (config.defaultVal or maxV) or 0
            end
            return nil
        end
        if saveVariable == "SS_SGS" or saveVariable == "SS_SGSX" or saveVariable == "SS_SLS" or
           saveVariable == "SS_SDS" or saveVariable == "SS_XSZS" or saveVariable == "SS_BHZS" or
           saveVariable == "SS_HF" then
            if val >= 19 then return val end
            if val <= 0 then return 0 end
            if val <= 9 then return val * 10 end
            return 90 + (val - 9)
        end
        if saveVariable == "HF_ZRXJ" and (val == 0 or val == 1) then
            return val == 1 and (config.defaultVal or 40) or 0
        end
        if saveVariable == "HF_YXGL" and val <= 10 then
            return val * 10
        end
        return val
    end

    local stored = PigSet[config.saveVariable]
    local migrated = MigrateLegacySliderValue(config.saveVariable, stored)
    if migrated == nil or type(migrated) ~= "number" then
        migrated = config.defaultVal or 80
    end
    if migrated < minV then migrated = minV end
    if migrated > maxV then migrated = maxV end
    PigSet[config.saveVariable] = migrated
    slider:SetValue(migrated)
    UpdateValText(migrated)

    -- 滑块值改变时的处理
    slider:SetScript("OnValueChanged", function(self, value)
        local val = math.floor(value + 0.5)
        PigSet[config.saveVariable] = val
        UpdateValText(val)
    end)

    -- 高亮和提示
    local highlight = slider:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    highlight:SetBlendMode("ADD")
    highlight:SetAllPoints(slider)
    highlight:Hide()

    slider:SetScript("OnEnter", function(self)
        highlight:Show()
        do
            local palH3 = WR_UI_P()
            textFrame:SetTextColor(palH3.accent[1], palH3.accent[2], palH3.accent[3], 1)
        end
        -- ★ 2026-11-22 面板审计修复⑤（滑块侧）：tooltipText 缺失时同样不能裸拼接
        local sliderTip = type(config.tooltipText) == "string" and config.tooltipText or ""
        if sliderTip ~= "" then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local tipText = sliderTip
            if config.saveVariable then
                tipText = tipText .. "\n宏/" .. config.saveVariable .. " 空格<数值> 快速设置"
            end
            GameTooltip:SetText(tipText)
            GameTooltip:Show()
        end
    end)

    slider:SetScript("OnLeave", function(self)
        highlight:Hide()
        do
            local palH4 = WR_UI_P()
            textFrame:SetTextColor(palH4.text[1], palH4.text[2], palH4.text[3], 1)
        end
        if config.tooltipText then
            GameTooltip:Hide()
        end
    end)

    -- 注册斜杠命令：/saveVariable <数值>
    if config.saveVariable then
        local function HandleCommand(msg)
            msg = strtrim(msg or "")
            local val = tonumber(msg)
            if val then
                local min, max = slider:GetMinMaxValues()
                if val < min then val = min end
                if val > max then val = max end
                if config.valueStep and config.valueStep > 0 then
                    val = math.floor((val - min) / config.valueStep + 0.5) * config.valueStep + min
                end
                slider:SetValue(val)
                print(string.format("|cff00ff00已将 [%s] 设置为:|r %s", config.text or config.saveVariable, tostring(val)))
            else
                local min, max = slider:GetMinMaxValues()
                print(string.format("|cffff0000命令用法:|r /%s <数值> (当前: %s, 范围: %s-%s)",
                    config.saveVariable, tostring(PigSet[config.saveVariable]), tostring(min), tostring(max)))
            end
        end
        _G["SLASH_" .. config.saveVariable .. "1"] = "/" .. config.saveVariable
        SlashCmdList[config.saveVariable] = HandleCommand
    end

    return textFrame, slider
end

-- ============================================================
-- 框架大小调整（拖拽）
-- ============================================================

-- 在拖拽过程中应用新尺寸（内部函数）
local function ApplyConfigFrameUserSizeDuringResize(configFrame, newW, newH)
    if newW < MIN_TOTAL_WIDTH then newW = MIN_TOTAL_WIDTH end
    if newH < 300 then newH = 300 end
    configFrame:SetSize(newW, newH)
    FrameWide = newW
    PigSet["FrameWide"] = newW
    PigSet["FrameHigh"] = newH
    PigSet["FrameUserSized"] = true
    if WR_LayoutConfigFrame then WR_LayoutConfigFrame() end
end

-- 拖拽结束后应用尺寸
local function ApplyConfigFrameUserSize(configFrame, newW, newH)
    ApplyConfigFrameUserSizeDuringResize(configFrame, newW, newH)
    WR_RefreshConfigUI()
end

-- 结束拖拽调整
local function EndConfigFrameResize(configFrame, resizeButton)
    configFrame:SetScript("OnUpdate", nil)
    configFrame.resizeState = nil
    if resizeButton then resizeButton:SetScript("OnUpdate", nil) end
    ClearHorizontalResizeCursor(resizeButton)
    PigSet["FrameWide"] = configFrame:GetWidth()
    PigSet["FrameHigh"] = configFrame:GetHeight()
    PigSet["FrameUserSized"] = true
    WR_RefreshConfigUI()
end

-- 开始拖拽调整
local function BeginConfigFrameResize(configFrame, resizeButton, widthOnly)
    local startX, startY = GetCursorPosition()
    local uiScale = UIParent:GetEffectiveScale()
    local startW = configFrame:GetWidth()
    local startH = configFrame:GetHeight()

    configFrame.resizeState = {
        widthOnly = widthOnly,
        startX = startX,
        startY = startY,
        startW = startW,
        startH = startH,
        uiScale = uiScale,
        button = resizeButton,
    }

    configFrame:SetScript("OnUpdate", function(self)
        local state = self.resizeState
        if not state then return end
        if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
            EndConfigFrameResize(self, state.button)
            return
        end
        local currentX, currentY = GetCursorPosition()
        local newW = state.startW + (currentX - state.startX) / state.uiScale
        local newH = state.startH + (state.startY - currentY) / state.uiScale
        if state.widthOnly then newH = state.startH end
        ApplyConfigFrameUserSizeDuringResize(self, newW, newH)
    end)
end

-- ============================================================
-- 创建天赋框架（每个天赋独立面板）
-- 输入：DM_List（下拉菜单/滑块配置列表），CB_List（复选框配置列表）
-- 返回：Frame（面板对象）
-- ============================================================
local function CreateTalentFrame(DM_List, CB_List, specName)
    talentFrameSeq = talentFrameSeq + 1
    local frameId = talentFrameSeq
    local Frame = CreateFrame("Frame", nil, WR_ClassMenuRegion or WR_ClassRegion or WR_ConfigFrame)
    Frame:SetSize(1, 1)
    Frame.frameId = frameId
    Frame.specName = specName or "NA"
    Frame.cbItems = {}
    Frame.sectionHeaders = {}
    Frame.dmCount = DM_List and #DM_List or 0
    Frame.dmList = DM_List
    Frame.dmDropdowns = {}
    Frame.dmLabels = {}
    Frame.menuButtons = {}
    Frame.menuWidgets = {}
    Frame.menuAnchor = nil
    -- ★ 2026-11-13：菜单控件独立容器（挂在 WR_ClassMenuRegion 下，不跟随天赋 Frame 显隐）。
    --   修复：天赋 Frame 被 Show/Hide 或高度收缩时，下拉框/滑块/按钮被连带隐藏，右区菜单整片空白。
    local MenuBox
    if WR_ClassMenuRegion then
        MenuBox = CreateFrame("Frame", nil, WR_ClassMenuRegion)
        MenuBox:SetPoint("TOPLEFT", WR_ClassMenuRegion, "TOPLEFT", 0, -1 * MENU_ROW_H)
        MenuBox:SetPoint("BOTTOMRIGHT", WR_ClassMenuRegion, "BOTTOMRIGHT", 0, 0)
    else
        MenuBox = Frame
    end
    Frame.menuBox = MenuBox
    if WR_ClassMenuRegion then
        -- 右职业区菜单区：填满菜单区，给下拉菜单/滑块提供真实宽度参考
        -- 顶部偏移 -1*MENU_ROW_H：原 WCL 模式下拉（row=2）已移除，职业下拉上移一行紧贴天赋标题下方，
        -- 避免原 WCL 行位置留出空行。
        Frame:SetPoint("TOPLEFT", WR_ClassMenuRegion, "TOPLEFT", 0, -1 * MENU_ROW_H)
        Frame:SetPoint("BOTTOMRIGHT", WR_ClassMenuRegion, "BOTTOMRIGHT", 0, 0)
    elseif WR_ClassRegion then
        Frame:SetPoint("TOPLEFT", WR_ClassRegion, "TOPLEFT", 0, -22)
        Frame:SetPoint("BOTTOMRIGHT", WR_ClassRegion, "BOTTOMRIGHT", 0, 0)
    else
        Frame:SetPoint("TOP", MKHelperForeverIcon, "BOTTOM", 50, -10 - MENU_ROW_H)
    end

    if DM_List then
        if not WR_Dropdown then WR_Dropdown = {} end
        local DM_Text
        local row = 1
        for i, config in ipairs(DM_List) do
            if config.isSlider then
                -- 创建滑块
                DM_Text, WR_Dropdown[config.saveVariable] = CreateMenuSlider({
                    parentFrame = MenuBox,
                    row = row,
                    text = config.text,
                    saveVariable = config.saveVariable,
                    tooltipText = config.tooltipText,
                    minValue = config.minValue,
                    maxValue = config.maxValue,
                    valueStep = config.valueStep,
                    defaultVal = config.defaultVal,
                    formatFunc = config.formatFunc
                })
                Frame.dmDropdowns[config.saveVariable] = WR_Dropdown[config.saveVariable]
            elseif config.isCheckBox then
                -- ★ 2026-08-21：支持 DM 列表内的复选框行（ZZ 移植条目，如愈合坦模式/荆棘术）
                --   布局与滑块一致：标签 TOPLEFT + 复选框在标签右侧
                local yOffset = -MENU_TOP_PAD - MENU_ROW_H * (row - 1)
                local label = MenuBox:CreateFontString(nil, "ARTWORK")
                label:SetFont(STANDARD_TEXT_FONT, 13, "")
                do
                    local pal_label = WR_UI_P()
                    label:SetTextColor(pal_label.text[1], pal_label.text[2], pal_label.text[3], 1)
                end
                label:SetText(config.text)
                local labelX = config.x or GLOBAL_INNER_PAD
                label:SetPoint("TOPLEFT", MenuBox, "TOPLEFT", labelX, yOffset)
                label:SetSize(config.labelWidth or MENU_LABEL_W, 16)
                label:SetJustifyH("LEFT")

                local chk = CreateFrame("CheckButton", (config.saveVariable or "WR_DM_CB") .. "_F" .. frameId, MenuBox, "UICheckButtonTemplate")
                chk:SetSize(CB_BASE_SIZE, CB_BASE_SIZE)
                chk:SetPoint("LEFT", label, "RIGHT", 4, -2)
                chk:SetAlpha(0.95)
                if PigSet[config.saveVariable] == nil then
                    PigSet[config.saveVariable] = (config.defaultState == true)
                end
                chk:SetChecked(PigSet[config.saveVariable] == true)
                chk:SetScript("OnClick", function(self)
                    PigSet[config.saveVariable] = self:GetChecked()
                    local statusText = self:GetChecked() and "|cff00ff00开启|r" or "|cffff0000关闭|r"
                    PrintToVisible(string.format(statusText .. " [%s]", config.tooltipText or config.text))
                end)
                if config.tooltipText and config.tooltipText ~= "" then
                    chk:SetScript("OnEnter", function(self)
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:SetText(config.tooltipText)
                        GameTooltip:Show()
                    end)
                    chk:SetScript("OnLeave", function() GameTooltip:Hide() end)
                end
                DM_Text = label
                Frame.dmLabels[config.saveVariable] = label
                Frame.dmDropdowns[config.saveVariable] = chk  -- 供重置逻辑读取
            elseif config.isButton then
                -- ★ 2026-11-11：支持 DM 列表内的「按钮行」（骑士「祝福设置」等）。
                --   布局与滑块/DM复选框一致：标签 TOPLEFT + 按钮在标签右侧。
                --   按钮行不带 saveVariable，故不写入 dmDropdowns（nil 键会报错），
                --   也不会被「重置」逻辑处理（那里用 if config.saveVariable 跳过）。
                local yOffset = -MENU_TOP_PAD - MENU_ROW_H * (row - 1)
                local label = MenuBox:CreateFontString(nil, "ARTWORK")
                label:SetFont(STANDARD_TEXT_FONT, 13, "")
                do
                    local pal_label = WR_UI_P()
                    label:SetTextColor(pal_label.text[1], pal_label.text[2], pal_label.text[3], 1)
                end
                label:SetText(config.text)
                local labelX = config.x or GLOBAL_INNER_PAD
                label:SetPoint("TOPLEFT", MenuBox, "TOPLEFT", labelX, yOffset)
                label:SetSize(config.labelWidth or MENU_LABEL_W, 16)
                label:SetJustifyH("LEFT")

                local btn = CreateFrame("Button", nil, MenuBox, "UIPanelButtonTemplate")
                btn:SetSize(config.buttonWidth or 110, 20)
                btn:SetPoint("LEFT", label, "RIGHT", 8, 0)
                btn:SetText(config.buttonText or config.text)
                btn:SetScript("OnClick", function()
                    local fn = config.onClick and _G[config.onClick]
                    if type(fn) == "function" then fn() end
                end)
                if config.tooltipText and config.tooltipText ~= "" then
                    btn:SetScript("OnEnter", function(self)
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:SetText(config.tooltipText)
                        GameTooltip:Show()
                    end)
                    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
                end
                DM_Text = label
                Frame.dmLabels[config.buttonName or ("btn" .. row)] = label
                table.insert(Frame.menuButtons, btn)
            else
                -- 创建下拉菜单
                DM_Text, WR_Dropdown[config.saveVariable] = CreateDropdownMenu({
                    parentFrame = MenuBox,
                    row = row,
                    text = config.text,
                    dropdownName = config.saveVariable .. "_DM_F" .. frameId,
                    menuItems = config.menuItems,
                    tooltipText = config.tooltipText,
                    saveVariable = config.saveVariable,
                    defaultID = config.defaultID,
                    width = config.width or MENU_DROPDOWN_W,
                    align = "left"
                })
                Frame.dmDropdowns[config.saveVariable] = WR_Dropdown[config.saveVariable]
                Frame.dmLabels[config.saveVariable] = DM_Text
            end
            row = row + 1
        end
        Frame.dmCount = #DM_List
        Frame.menuAnchor = DM_Text
        -- ★ 2026-11-13：收集「设置」菜单区所有控件（下拉/滑块/复选框/按钮 + 标签），
        --   供「设置」分区折叠时统一显隐；图标/复选框网格不在此列。
        for _, widget in pairs(Frame.dmLabels) do table.insert(Frame.menuWidgets, widget) end
        for _, widget in pairs(Frame.dmDropdowns) do table.insert(Frame.menuWidgets, widget) end
        for _, widget in ipairs(Frame.menuButtons) do table.insert(Frame.menuWidgets, widget) end

        -- 如果有复选框配置，则创建复选框
        if CB_List then
            for _, config in ipairs(CB_List) do
                -- ★★★ 2026-11-22 面板审计修复①：CB 列表里的按钮项（isButton）。
                --   此前只有 DM 列表支持 isButton；战士防护的「爆发全开 / 全关 / 切换」
                --   三个按钮写在 CB 里 → 被当成图标项走 CreateCheckbox：
                --     · IconID=nil → iconTexture:SetTexture(nil)
                --     · row/column=nil → 进入 WR_LayoutTalentCheckboxes 的 table.sort 时
                --       触发 "attempt to compare nil with number" → 整块面板构建中断。
                --   现在与 DM 的按钮行同口径：渲染到「设置」菜单区（标签 + 按钮），不占图标格。
                local skipItem = false
                if config.isButton then
                    local btnRow = (Frame.dmCount or 0) + (Frame.cbButtonRow or 0) + 1
                    Frame.cbButtonRow = (Frame.cbButtonRow or 0) + 1
                    local yOffset = -MENU_TOP_PAD - MENU_ROW_H * (btnRow - 1)
                    local label = MenuBox:CreateFontString(nil, "ARTWORK")
                    label:SetFont(STANDARD_TEXT_FONT, 13, "")
                    do
                        local palBtn = WR_UI_P()
                        label:SetTextColor(palBtn.text[1], palBtn.text[2], palBtn.text[3], 1)
                    end
                    label:SetText(config.text or "")
                    local labelX = config.x or GLOBAL_INNER_PAD
                    label:SetPoint("TOPLEFT", MenuBox, "TOPLEFT", labelX, yOffset)
                    label:SetSize(config.labelWidth or MENU_LABEL_W, 16)
                    label:SetJustifyH("LEFT")
                    local btn = CreateFrame("Button", nil, MenuBox, "UIPanelButtonTemplate")
                    btn:SetSize(config.buttonWidth or 110, 20)
                    btn:SetPoint("LEFT", label, "RIGHT", 8, 0)
                    btn:SetText(config.buttonText or config.text or "")
                    btn:SetScript("OnClick", function()
                        local fn = config.onClick and _G[config.onClick]
                        if type(fn) == "function" then fn() end
                    end)
                    if config.tooltipText and config.tooltipText ~= "" then
                        btn:SetScript("OnEnter", function(self)
                            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                            GameTooltip:SetText(config.tooltipText)
                            GameTooltip:Show()
                        end)
                        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
                    end
                    Frame.dmLabels[config.buttonName or ("cbbtn" .. btnRow)] = label
                    table.insert(Frame.menuButtons, btn)
                    -- ★★★ 2026-11-22 面板审计修复④：记下这两个控件，稍后并入 menuWidgets，
                    --   让「设置」分区折叠时它们也跟着隐藏。
                    if not Frame.cbMenuWidgets then Frame.cbMenuWidgets = {} end
                    table.insert(Frame.cbMenuWidgets, label)
                    table.insert(Frame.cbMenuWidgets, btn)
                    skipItem = true
                elseif not (config.row and config.column) then
                    -- ★★★ 2026-11-22 面板审计修复②：缺 row/column 的开关项会让
                    --   WR_LayoutTalentCheckboxes 里的 table.sort 直接抛错（nil 与 number 比较），
                    --   整块面板（含菜单区）都建不出来。这里提前拦掉并只告警一次。
                    if not Frame.warnedBadCB then Frame.warnedBadCB = {} end
                    local badKey = tostring(config.saveVariable or config.text or "?")
                    if not Frame.warnedBadCB[badKey] then
                        Frame.warnedBadCB[badKey] = true
                        PrintToVisible(string.format("|cffff0000警告|r: 开关项 [%s] 缺少 row/column，已跳过（请检查菜单配置）", badKey))
                    end
                    skipItem = true
                end
                if not skipItem then
                -- 惰性创建对应分类标题条：无 section 的开关归入「自动」；自动/爆发/审判buff/圣印/插入 均显示
                local cbSection = config.section or "自动"
                if not Frame.sectionHeaders[cbSection] then
                    -- ★ 2026-11-11：所有分区标题条统一可折叠（collapseKey 持久化展开/收起状态）
                    local collapseKey = SECTION_COLLAPSE_KEYS[cbSection]
                    Frame.sectionHeaders[cbSection] = CreateSectionHeader(Frame, cbSection, collapseKey)
                end
                local iconFrame, checkbox, iconTexture, labelText = CreateCheckbox({
                    parentFrame = Frame,
                    row = config.row,
                    column = config.column,
                    IconID = config.IconID,
                    text = config.text,
                    checkboxName = config.saveVariable and (config.saveVariable .. "_CB")
                        or (config.radioVariable and (config.radioVariable .. "_CB_" .. tostring(config.radioValue)) or nil),
                    tooltipText = config.tooltipText,
                    saveVariable = config.saveVariable,
                    defaultState = config.defaultState,
                    exclusiveGroup = config.exclusiveGroup,
                    radioVariable = config.radioVariable,
                    radioValue = config.radioValue,
                    radioDefault = config.radioDefault,
                    -- ★★★ 2026-11-22 面板审计修复③：这两个字段以前没透传 →
                    --   CB 列表里写 onRightClick（右键打开额外条件）的开关全部失效；
                    --   requiresVariable（子项勾选自动开父总开关）也只在 DM 生效。
                    onRightClick = config.onRightClick,
                    requiresVariable = config.requiresVariable,
                })
                table.insert(Frame.cbItems, {
                    iconFrame = iconFrame,
                    checkbox = checkbox,
                    iconTexture = iconTexture,
                    labelText = labelText,
                    config = config,
                    anchorTo = DM_Text,
                })
                end
            end
            -- ★ 2026-11-11：所有单选按钮登记完毕后统一刷新一次，保证初始勾选与 PigSet 一致
            for _, config in ipairs(CB_List) do
                if config.radioVariable then
                    WR_ConfigRadio_Refresh(config.radioVariable)
                end
            end
            -- ★★★ 2026-11-22 面板审计修复④（续）：CB 里的按钮行要计入菜单区行数。
            --   WR_LayoutConfigFrame 用 Frame.dmCount 算 menuRegionH；不加上这几行的话
            --   按钮会落在菜单区之外，被下面的图标区盖住（点了也没反应）。
            if (Frame.cbButtonRow or 0) > 0 then
                Frame.dmCount = (Frame.dmCount or 0) + Frame.cbButtonRow
                if Frame.cbMenuWidgets then
                    for _, widget in ipairs(Frame.cbMenuWidgets) do
                        table.insert(Frame.menuWidgets, widget)
                    end
                end
            end
        end
    end

    -- 重置按钮（恢复所有选项为默认值）
    local resetBtn = CreateFrame("Button", nil, Frame, "UIPanelButtonTemplate")
    resetBtn:SetSize(65, 22)
    resetBtn:SetPoint("TOPRIGHT", WR_ConfigFrame, "TOPRIGHT", -34, -3)
    resetBtn:SetText("重置")
    resetBtn:SetFrameLevel(Frame:GetFrameLevel() + 5)
    resetBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("点击重置【当前天赋】的所有开关选项为默认值")
        GameTooltip:Show()
    end)
    resetBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    resetBtn:SetScript("OnClick", function()
        -- 重置下拉菜单/滑块
        if DM_List then
            for _, config in ipairs(DM_List) do
                if config.saveVariable then
                    if config.isSlider then
                        local def = config.defaultVal or 0
                        PigSet[config.saveVariable] = def
                        local slider = WR_Dropdown[config.saveVariable]
                        if slider and slider.SetValue then slider:SetValue(def) end
                    elseif config.isCheckBox then
                        -- ★ 2026-08-21：DM 内复选框行重置
                        local def = (config.defaultState ~= nil) and config.defaultState or false
                        PigSet[config.saveVariable] = def
                        local chk = Frame.dmDropdowns and Frame.dmDropdowns[config.saveVariable]
                        if chk and chk.SetChecked then chk:SetChecked(def) end
                    else
                        local def = config.defaultID or 1
                        PigSet[config.saveVariable] = def
                        local dropdown = Frame.dmDropdowns and Frame.dmDropdowns[config.saveVariable]
                        if dropdown then
                            UIDropDownMenu_SetSelectedID(dropdown, def)
                            if config.menuItems and config.menuItems[def] then
                                local w = (dropdown.config and dropdown.config.width) or MENU_DROPDOWN_W
                                ApplyDropdownDisplayText(dropdown, config.menuItems[def].text, w)
                            end
                        end
                    end
                end
            end
        end

        -- 重置复选框
        if CB_List then
            for _, config in ipairs(CB_List) do
                if config.radioVariable then
                    -- ★ 2026-11-11：单选按钮组恢复默认值（同一个变量只写一次也无妨，重复写同值）
                    local def = config.radioDefault or config.radioValue
                    PigSet[config.radioVariable] = def
                    if type(WR_ConfigRadio_Refresh) == "function" then
                        WR_ConfigRadio_Refresh(config.radioVariable)
                    end
                elseif config.saveVariable then
                    local def = config.defaultState ~= nil and config.defaultState or false
                    PigSet[config.saveVariable] = def
                    local cb = _G[config.saveVariable .. "_CB"]
                    if cb and cb.SetChecked then cb:SetChecked(def) end
                end
            end
        end
        -- ★ 2026-11-10：重置后收敛互斥组（默认值若出现同组多开，只保留后声明者）
        if WR_ConfigExclusive_EnforceAll then WR_ConfigExclusive_EnforceAll(false) end
        print("|cff00ff00[MKHelperForever]|r 当前天赋的设置已恢复默认值！")
    end)

    -- 主界面更新公告等按钮已迁移至功能设置面板
    -- 使用底部"功能设置"按钮统一进入

    Frame:Hide()
    if Frame.menuBox and Frame.menuBox ~= Frame then Frame.menuBox:Hide() end

    -- 应用当前图标缩放
    if Frame.cbItems and #Frame.cbItems > 0 then
        local cellH, iconSize, cbSize = WR_GetLayoutMetrics()
        for _, item in ipairs(Frame.cbItems) do
            WR_ApplyIconScaleToItem(item, iconSize, cbSize)
        end
    end

    -- ★ 2026-11-10：本面板的开关全部建好（= 互斥组成员已登记齐全）后收敛一次。
    --   历史存档里可能残留「同组双开」（例如旧版把「正义圣印」和「单体」同时勾上），
    --   这里按「后声明者优先」自动关掉多余的那个，并在聊天框说明关了哪个，
    --   避免玩家带着自相矛盾的配置进本、却看不出哪个在生效。
    if type(WR_ConfigExclusive_EnforceAll) == "function" then
        WR_ConfigExclusive_EnforceAll(false)
        -- 此刻本面板还没登记进 WR_TalentFrameList（由 WR_TalentFrame 稍后写入），
        -- WR_SyncConfigCheckbox 遍历不到它 → 单独同步本面板，保证界面勾选与 PigSet 一致。
        if type(WR_SyncFrameCheckboxes) == "function" then
            WR_SyncFrameCheckboxes(Frame)
        end
    end

    return Frame
end

-- ============================================================
-- 主配置框架
-- 创建整个配置界面的根框架，包含所有控件
-- ============================================================
local function ConfigFrame()
    if WR_ConfigIsOK ~= nil then return end

    -- 第一次加载时强制丢弃旧版单栏尺寸（必须在读取 FrameWide 之前执行）
    -- ★ 2026-08-18 二次重置：上一轮标记已置位，用户的 FrameUserSized 一直保留，
    --    导致 WR_LayoutConfigFrame 中 math.max(frameHeight, GetHeight()) 吞掉所有紧凑化改动，
    --    面板始终停在拖高过的高度（蓝框下方大段空白）。换新标记强制重新贴合内容高度。
    -- ★ 2026-08-19 三次重置（撤销后恢复）：用户左区仍溢出 → PigSet.FrameHigh 缓存旧值（如 366/486）仍在生效，
    --   主窗口创建时用缓存值（1361 行），OnShow 走 ApplyIconScale 不重算 frameHeight（355-360 行互斥），
    --   导致 leftContentH=20 行新长度不生效。清缓存强制用 DEFAULT_FRAME_HEIGHT + OnShow LayoutConfigFrame 重算。
    -- ★ 2026-08-21 四次重置（右区缩到 2×左区）：新默认宽度 580 需要覆盖旧 FrameWide（720/800），
    --   否则 FrameUserSized/FrameWide 缓存会吞掉新宽度。清缓存强制用新 DEFAULT_FRAME_WIDTH。
    -- ★ 2026-08-21 v2 五次重置（右区 2×→1.5×左区）：新默认宽度 495 覆盖旧 FrameWide（580）。
    if not PigSet["_UI_Config_Resized_2026_08_21_v2"] then
        PigSet["FrameUserSized"] = nil
        PigSet["FrameWide"] = nil
        PigSet["FrameHigh"] = nil
        PigSet["_UI_Config_Resized_2026_08_21_v2"] = true
    end
    if not PigSet["_UI_Config_Resized_2026_08_21"] then
        PigSet["FrameUserSized"] = nil
        PigSet["FrameWide"] = nil
        PigSet["FrameHigh"] = nil
        PigSet["_UI_Config_Resized_2026_08_21"] = true
    end
    if not PigSet["_UI_Config_Resized_2026_08_19"] then
        PigSet["FrameUserSized"] = nil
        PigSet["FrameWide"] = nil
        PigSet["FrameHigh"] = nil
        PigSet["_UI_Config_Resized_2026_08_19"] = true
        -- 清理旧标记
        PigSet["_UI_Config_Resized"] = nil
        PigSet["_UI_Config_Resized_2026_08_16"] = nil
        PigSet["_UI_Config_Resized_2026_08_16_02"] = nil
        PigSet["_UI_Config_Resized_2026_08_18_02"] = nil
    end
    if not PigSet["_UI_Config_Resized_2026_08_18_02"] then
        PigSet["FrameUserSized"] = nil
        PigSet["FrameWide"] = nil
        PigSet["FrameHigh"] = nil
        PigSet["_UI_Config_Resized_2026_08_18_02"] = true
        -- 清理旧标记
        PigSet["_UI_Config_Resized"] = nil
        PigSet["_UI_Config_Resized_2026_08_16"] = nil
        PigSet["_UI_Config_Resized_2026_08_16_02"] = nil
    end

    -- 初始化尺寸（左右分区后默认更宽更高）
    FrameWide = DEFAULT_FRAME_WIDTH
    WR_FRAME_BASE_HEIGHT = 112
    local FrameHigh = PigSet["FrameHigh"] or DEFAULT_FRAME_HEIGHT
    local initWide = PigSet["FrameWide"] or FrameWide

    -- 创建主框架（使用暴雪的对话框模板）
    -- ★ 2026-08-21：去掉 UIPanelDialogTemplate（其自带外框体边框线条），仅用 BackdropTemplate 画深色底、无边框
    local configFrame = CreateFrame("Frame", "WR_ConfigFrame", UIParent, "BackdropTemplate")
    configFrame:SetSize(initWide, FrameHigh)
    FrameWide = initWide
    -- ★ 2026-08-22：窗口位置记忆。优先恢复上次关闭前保存的位置（PigSet 是 per-character 存档），
    --   首次使用或尚无记录时回退到屏幕顶部水平居中。
    local savedPoint = PigSet["_MKH_ConfigFrame_Point"]
    if savedPoint then
        configFrame:ClearAllPoints()
        configFrame:SetPoint(
            savedPoint.point or "TOPLEFT",
            UIParent,
            savedPoint.relPoint or "TOPLEFT",
            savedPoint.xOfs or 0,
            savedPoint.yOfs or 0
        )
    else
        -- ★ 2026-08-22：首次打开（无存档）默认屏幕左侧垂直居中，左侧留 16px 边距
        configFrame:SetPoint("LEFT", UIParent, "LEFT", 16, 0)
    end
    -- 仅背景色，无外框边线（用户要求去掉外框体线条）
    -- ★ 2026-11-13 UI 现代化：花纹底 → 纯色扁平底 + 1px 描边（色板见 Core/UI_Theme.lua）
    if configFrame.SetBackdrop then
        configFrame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            tile = false,
            insets = { left = 0, right = 0, top = 0, bottom = 0 },
        })
        local pal = WR_UI_P()
        configFrame:SetBackdropColor(pal.bg[1], pal.bg[2], pal.bg[3], pal.bg[4])
        configFrame:SetBackdropBorderColor(pal.border[1], pal.border[2], pal.border[3], pal.border[4])
    else
        -- 回退：手工绘制深色底（无边框）
        local darkBg = configFrame:CreateTexture(nil, "BACKGROUND")
        darkBg:SetTexture("Interface\\Buttons\\WHITE8X8")
        local pal = WR_UI_P()
        darkBg:SetVertexColor(pal.bg[1], pal.bg[2], pal.bg[3], pal.bg[4])
        darkBg:SetAllPoints(configFrame)
    end

    -- 可拖拽移动
    configFrame:SetMovable(true)
    configFrame:EnableMouse(true)
    configFrame:RegisterForDrag("LeftButton")
    configFrame:SetScript("OnDragStart", configFrame.StartMoving)
    configFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- ★ 2026-08-22：拖拽结束后保存窗口位置到 per-character 存档，下次打开恢复
        local point, _, relPoint, xOfs, yOfs = self:GetPoint(1)
        if point then
            PigSet["_MKH_ConfigFrame_Point"] = {
                point = point,
                relPoint = relPoint,
                xOfs = xOfs,
                yOfs = yOfs,
            }
        end
    end)
    configFrame:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" and self.resizeState then
            EndConfigFrameResize(self, self.resizeState.button)
        end
    end)
    configFrame:SetFrameStrata("FULLSCREEN")
    configFrame:Hide()

    -- 显示时刷新布局
    configFrame:SetScript("OnShow", function()
        PigSet["IconScale"] = PigSet["IconScale"] or 100
        if WR_IconScaleSlider then WR_IconScaleSlider:SetValue(PigSet["IconScale"]) end
        WR_RefreshConfigUI()
        -- ★ 2026-08-19：第一次登录时 slider 跑出界面（"圣光闪现"等治疗职业滑块 thumb 超出范围）。
        --  根因：OnShow 首次跑 LayoutConfigFrame 时 TalentFrame 的 cbItems 数量尚未稳定，layoutAnchor 位置用 0,0 默认值，
        --  slider 的 SetPoint RIGHT configFrame 用了错的宽度，导致 thumb 跑出 slider 范围。
        --  修复：延迟 1 帧再跑一次 LayoutConfigFrame，确保所有元素就位后重新计算 layout。
        if C_Timer and C_Timer.After and WR_LayoutConfigFrame then
            C_Timer.After(0, function()
                if configFrame:IsShown() and WR_LayoutConfigFrame then
                    WR_LayoutConfigFrame()
                end
            end)
        end
    end)

    -- ★ 2026-08-22：面板隐藏（关闭/Esc/切换）时保存当前位置，配合 OnDragStop
    --   与初始化读取，实现「记住上次窗口位置」，不再每次固定弹出。
    configFrame:SetScript("OnHide", function(self)
        local point, _, relPoint, xOfs, yOfs = self:GetPoint(1)
        if point then
            PigSet["_MKH_ConfigFrame_Point"] = {
                point = point,
                relPoint = relPoint,
                xOfs = xOfs,
                yOfs = yOfs,
            }
        end
    end)

    -- ★ 2026-08-21：用户要求不要标题底色 —— 不再绘制顶栏深色条，
    --   仅保留 TOP_BAR_H 顶部留白高度（标题与内容分区仍按此留白对齐，避免文字重叠）。

    configFrame.title = configFrame:CreateFontString(nil, "OVERLAY")
    -- ★ 2026-08-21 v7：MKH 标题放左上角，并在顶栏深色条内垂直居中
    configFrame.title:SetPoint("LEFT", configFrame, "TOPLEFT", 10, -TOP_BAR_H / 2)
    configFrame.title:SetFont(STANDARD_TEXT_FONT, 14, "")
    configFrame.title:SetText("MKH")  -- ★ 用户要求：标题简化为 "MKH"
    do
        local pal = WR_UI_P()
        configFrame.title:SetTextColor(pal.accent[1], pal.accent[2], pal.accent[3], 1)
    end

    -- 关闭按钮（自定义：WR_ConfigFrame 用的是 BackdropTemplate，无自带关闭按钮，需自建）
    local closeBtn = CreateFrame("Button", "WR_ConfigCloseBtn", configFrame)
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("TOPRIGHT", configFrame, "TOPRIGHT", -2, -2)
    closeBtn:SetFrameLevel(configFrame:GetFrameLevel() + 8)
    closeBtn:SetNormalFontObject(GameFontNormalSmall)
    closeBtn:SetText("✕")  -- 叉号
    closeBtn:GetFontString():SetTextColor(0.9, 0.9, 0.9, 1)
    -- 背景：扁平暗色方块，常态微暗，悬停变红
    local palC = WR_UI_P()
    local closeBg = closeBtn:CreateTexture(nil, "BACKGROUND")
    closeBg:SetAllPoints()
    closeBg:SetTexture("Interface\\Buttons\\WHITE8x8")
    closeBg:SetVertexColor(0.16, 0.18, 0.21, 0.90)
    local closeBorder = closeBtn:CreateTexture(nil, "BORDER")
    closeBorder:SetAllPoints()
    closeBorder:SetTexture("Interface\\Buttons\\WHITE8x8")
    closeBorder:SetVertexColor(palC.border[1], palC.border[2], palC.border[3], 0.9)
    -- 内缩 1px 形成描边效果
    closeBg:ClearAllPoints()
    closeBg:SetPoint("TOPLEFT", closeBtn, "TOPLEFT", 1, -1)
    closeBg:SetPoint("BOTTOMRIGHT", closeBtn, "BOTTOMRIGHT", -1, 1)
    closeBtn:SetScript("OnEnter", function(self)
        closeBg:SetVertexColor(palC.danger[1], palC.danger[2], palC.danger[3], palC.danger[4])
        self:GetFontString():SetTextColor(1, 1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("关闭界面")
        GameTooltip:Show()
    end)
    closeBtn:SetScript("OnLeave", function(self)
        closeBg:SetVertexColor(0.16, 0.18, 0.21, 0.90)
        self:GetFontString():SetTextColor(0.9, 0.9, 0.9, 1)
        GameTooltip:Hide()
    end)
    closeBtn:SetScript("OnClick", function() configFrame:Hide() end)

    -- ============================================================
    -- ★ 左右分区：左侧全局区 / 右侧职业区
    -- ============================================================
    -- 左侧全局区（固定宽，承载跨职业通用开关，仅构建一次）
    local globalRegion = CreateFrame("Frame", "WR_GlobalRegion", configFrame, "BackdropTemplate")
    globalRegion:SetPoint("TOPLEFT", configFrame, "TOPLEFT", GLOBAL_OUTER_PAD, -TOP_BAR_H)
    globalRegion:SetPoint("BOTTOMLEFT", configFrame, "BOTTOMLEFT", GLOBAL_OUTER_PAD, BOTTOM_BAR_H)
    globalRegion:SetWidth(GLOBAL_REGION_W)
    globalRegion:EnableMouse(true)
    WR_GlobalRegion = globalRegion

    -- ★ 2026-11-13：「全局」标题条恢复可折叠（用户口径：全局无法折叠，全局折叠向右）
    --   折叠符固定在标题条右侧；图标在标题左侧，"全局"文字右对齐并留出折叠符宽度
    --   标题条从 globalRegion 顶边开始（y=0 偏移），与右侧「设置」标题条顶部对齐、底部横线同高
    local globalHeader = CreateSectionHeader(globalRegion, "全局", SECTION_COLLAPSE_KEYS["全局"])
    globalHeader:ClearAllPoints()
    globalHeader:SetPoint("TOPLEFT", globalRegion, "TOPLEFT", GLOBAL_INNER_PAD, 0)
    globalHeader:SetPoint("TOPRIGHT", globalRegion, "TOPRIGHT", -GLOBAL_INNER_PAD, 0)
    globalHeader:SetHeight(SECTION_HEADER_H)
    globalHeader:Show()
    -- 将「全局」标题文字改为右对齐（图标占据左侧；右侧预留折叠符位置）
    for _, region in ipairs({globalHeader:GetRegions()}) do
        if region.GetText and region:GetText() == "全局" then
            region:ClearAllPoints()
            region:SetPoint("RIGHT", globalHeader, "RIGHT", -22, 0)
            region:SetJustifyH("RIGHT")
        end
    end
    globalRegion.header = globalHeader

    -- 左右分隔线
    local divider = configFrame:CreateTexture("WR_Divider", "ARTWORK")
    do
        local palD = WR_UI_P()
        divider:SetColorTexture(palD.divider[1], palD.divider[2], palD.divider[3], 1)
    end
    divider:SetPoint("TOPLEFT", globalRegion, "TOPRIGHT", 0, 0)
    divider:SetPoint("BOTTOMLEFT", globalRegion, "BOTTOMRIGHT", 0, 0)
    divider:SetWidth(1)
    WR_Divider = divider

    -- 右侧职业区（自适应宽，承载当前专精天赋面板）
    local classRegion = CreateFrame("Frame", "WR_ClassRegion", configFrame, "BackdropTemplate")
    classRegion:SetPoint("TOPLEFT", globalRegion, "TOPRIGHT", DIV_GAP, 0)
    classRegion:SetPoint("BOTTOMRIGHT", configFrame, "BOTTOMRIGHT", -RIGHT_OUTER_PAD, BOTTOM_BAR_H)
    classRegion:EnableMouse(true)
    WR_ClassRegion = classRegion

    -- ★ 2026-11-13 UI 现代化：左右区块各自带一层浅底 + 1px 弱描边（层次感，扁平）
    if globalRegion.SetBackdrop then
        WR_UI_ApplyBackdrop(globalRegion, "region")
    end
    if classRegion.SetBackdrop then
        WR_UI_ApplyBackdrop(classRegion, "region")
    end

    -- 右区顶部菜单区（下拉菜单/滑块）
    local classMenuRegion = CreateFrame("Frame", "WR_ClassMenuRegion", classRegion)
    -- ★ 2026-08-21：菜单区下移一个标题条高度，给右区「设置」折叠标题条让位（标题条固定在 classRegion 顶部）
    classMenuRegion:SetPoint("TOPLEFT", classRegion, "TOPLEFT", 0, -SECTION_HEADER_H)
    classMenuRegion:SetPoint("TOPRIGHT", classRegion, "TOPRIGHT", 0, -SECTION_HEADER_H)
    classMenuRegion:SetHeight(120)
    WR_ClassMenuRegion = classMenuRegion

    -- 右区底部图标区（职业图标网格）
    local classIconRegion = CreateFrame("Frame", "WR_ClassIconRegion", classRegion)
    classIconRegion:SetPoint("BOTTOMLEFT", classRegion, "BOTTOMLEFT", 0, 0)
    classIconRegion:SetPoint("BOTTOMRIGHT", classRegion, "BOTTOMRIGHT", 0, 0)
    classIconRegion:SetHeight(ICON_REGION_MIN_H)
    WR_ClassIconRegion = classIconRegion

    -- ★ 2026-11-13：「设置」标题条支持折叠（用户口径：设置无法折叠）
    local settingsHeader = CreateSectionHeader(classRegion, "设置", SECTION_COLLAPSE_KEYS["设置"])
    settingsHeader:ClearAllPoints()
    settingsHeader:SetPoint("TOPLEFT", classRegion, "TOPLEFT", 0, 0)
    settingsHeader:SetPoint("TOPRIGHT", classRegion, "TOPRIGHT", 0, 0)
    settingsHeader:SetHeight(SECTION_HEADER_H)
    settingsHeader:Show()

    -- 图标布局锚点（挂在右职业区底部的图标区）
    configFrame.iconLayoutAnchor = CreateFrame("Frame", "WR_IconLayoutAnchor", classIconRegion)
    configFrame.iconLayoutAnchor:SetSize(1, 1)

    -- 插件图标（★ 2026-11-13 v6：修复被左区背景遮挡成黑块 + 分隔线切底）
    --   根因：图标纹理原先挂在 configFrame 上，绘制层级低于子框架 WR_GlobalRegion
    --   的 region 底色（alpha 0.90），整块图标被左区背景压暗；且 22px 图标与 22px
    --   标题条等高，底边正好被标题条底部1px分隔线切过。
    --   修复：改挂 globalHeader（标题条自身）的 OVERLAY 层，绘制层级高于左区底色；
    --   尺寸缩到 18×18 并在标题条内垂直居中，四周留 2px，图标完整可见。
    local iconTexture = globalHeader:CreateTexture("MKHelperForeverIcon", "OVERLAY")
    iconTexture:SetSize(18, 18)
    iconTexture:SetPoint("LEFT", globalHeader, "LEFT", 4, 0)
    iconTexture:SetTexture("Interface\\AddOns\\MKHelperForever\\MKHelperForever.tga")

    -- ★ 2026-11-11：删除左侧全局区的 AOE 分类与两个 AOE 开关
    --   （用户口径：「删除全局区下的，AOE功能和选项」）。
    --   AOE 判定逻辑 Core/SmartAOE.lua（WR_ShouldUseAOE 等）同步删除；
    --   旧存档的两个全局 AOE 开关字段由 ZZ_Features_Migration 清理。

    -- ★ 2026-08-21：取消全部折叠功能，WR_CollapseAllCategories / 折叠全部·展开全部按钮 已移除


    -- 调试模式复选框（迁入左侧全局区，位于标题下方）
    local checkbox = CreateFrame("CheckButton", "WR_TestCheckbox", globalRegion, "UICheckButtonTemplate")
    checkbox:SetSize(20, 20)
    checkbox:SetPoint("TOPLEFT", globalRegion, "TOPLEFT", GLOBAL_INNER_PAD, -36)
    -- ★ 2026-11-06：调试模式改为「可持久化 + 默认关闭」。
    --   原实现硬编码 SetChecked(true)：每次 /reload 后自动进入调试模式，
    --   MainLoop 每帧走 WR_MaxColorFrame()，把所有已创建的色块放大到 42×42
    --   并显示技能名文字（正常游玩应为 WR_MinColorFrame 的 5×5 小点），
    --   于是屏幕左上角会成片出现彩色方块 —— 这是误开的调试显示，不是功能异常。
    checkbox:SetChecked(PigSet["DEBUG_MODE"] == true)
    checkbox:SetScript("OnClick", function(self)
        PigSet["DEBUG_MODE"] = self:GetChecked() and true or false
    end)
    globalRegion.debugCheckbox = checkbox
    checkbox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("如果卡技能，请勾选此选项。\n可以查出卡在什么技能或功能上了。")
        GameTooltip:Show()
    end)
    checkbox:SetScript("OnLeave", function(self) GameTooltip:Hide() end)

    -- ★ 2026-08-21：文本标签改为 globalRegion 子级，确保全局折叠时随左区一起隐藏
    local TSMS_Text = globalRegion:CreateFontString("TSMS_Text", "ARTWORK")
    TSMS_Text:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_TSMS_Text = WR_UI_P()
        TSMS_Text:SetTextColor(pal_TSMS_Text.text[1], pal_TSMS_Text.text[2], pal_TSMS_Text.text[3], 1)
    end
    TSMS_Text:SetText("调试模式")
    TSMS_Text:SetPoint("LEFT", checkbox, "RIGHT", 0, 0)

    -- ★ 2026-08-21：技能提示图标开关（与调试模式同行靠右）
    --   控制屏幕角落技能提示框是否叠加显示技能图标；图标位置可在游戏内直接拖动
    local iconChk = CreateFrame("CheckButton", "WR_SkillIconShowChk", globalRegion, "UICheckButtonTemplate")
    iconChk:SetSize(20, 20)
    iconChk:SetPoint("TOPLEFT", globalRegion, "TOPLEFT", 120, -36)
    -- ★ 2026-08-21：技能图标默认不勾选（仅当用户显式开启 SkillIconShow=true 才勾选）
    iconChk:SetChecked(PigSet["SkillIconShow"] == true)
    iconChk:SetScript("OnClick", function(self)
        PigSet["SkillIconShow"] = self:GetChecked()
        -- ★ 取消勾选时立即隐藏整个技能图标框体（含底色与边框），勾选时恢复常驻
        if WR_SkillIconFrame then
            if self:GetChecked() then
                WR_SkillIconFrame:Show()
            else
                WR_SkillIconFrame:Hide()
            end
        end
    end)
    iconChk:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("技能提示图标：开启后，屏幕角落的技能提示框会叠加显示当前技能的图标。\n位置可在游戏内用鼠标左键直接拖动。")
        GameTooltip:Show()
    end)
    iconChk:SetScript("OnLeave", function(self) GameTooltip:Hide() end)
    local iconChkText = globalRegion:CreateFontString("WR_SkillIconShowText", "ARTWORK")
    iconChkText:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_iconChkText = WR_UI_P()
        iconChkText:SetTextColor(pal_iconChkText.text[1], pal_iconChkText.text[2], pal_iconChkText.text[3], 1)
    end
    iconChkText:SetText("技能图标")
    iconChkText:SetPoint("LEFT", iconChk, "RIGHT", 0, 0)
    globalRegion.skillIconCheckbox = iconChk

    -- ★ 2026-08-19 顶栏重构：删除原"功能设置"单一按钮，改为独立按钮（怪物屏蔽/爆发/更新）
    -- ★ 2026-11-11：删除「命令清单」功能与顶栏「命令」按钮，现只保留 3 个按钮
    -- 按钮位置（相对 configFrame TOPRIGHT）：重置按钮左边界 -99；三个按钮右边界依次 -103 / -171 / -239
    --   调 ZZ_OpenMonsterBlockSection(1/2/3) 显示弹窗并跳到对应 tab
    --   （1=怪物屏蔽 / 2=爆发列表 / 3=更新公告）

    local function CreateTopBarButton(text, tooltip, sectionIdx, width)
        -- ★ 2026-11-13 UI 现代化：UIPanelButtonTemplate → 自绘扁平按钮
        --   （纯色底 + 1px 描边，悬停提亮；OnClick/tooltip 交互不变）
        local palBtn = WR_UI_P()
        local btn = CreateFrame("Button", nil, configFrame, "BackdropTemplate")
        btn:SetSize(width or 65, 22)
        btn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            tile = false,
            insets = { left = 0, right = 0, top = 0, bottom = 0 },
        })
        btn:SetBackdropColor(palBtn.inset[1], palBtn.inset[2], palBtn.inset[3], 1)
        btn:SetBackdropBorderColor(palBtn.border[1], palBtn.border[2], palBtn.border[3], 1)
        btn:SetNormalFontObject(GameFontHighlightSmall)
        btn:SetText(text)
        do
            local fs = btn:GetFontString()
            if fs then
                fs:SetFont(STANDARD_TEXT_FONT, 12, "")
                fs:SetTextColor(palBtn.text[1], palBtn.text[2], palBtn.text[3], 1)
            end
        end
        btn:SetHighlightTexture("Interface\\Buttons\\WHITE8x8", "ADD")
        local hl = btn:GetHighlightTexture()
        if hl then hl:SetVertexColor(1, 1, 1, 0.06) end
        btn:SetScript("OnEnter", function(self)
            self:SetBackdropColor(palBtn.hover[1], palBtn.hover[2], palBtn.hover[3], 1)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(tooltip)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function(self)
            self:SetBackdropColor(palBtn.inset[1], palBtn.inset[2], palBtn.inset[3], 1)
            GameTooltip:Hide()
        end)
        btn:SetScript("OnClick", function()
            ZZ_OpenMonsterBlockSection(sectionIdx)
        end)
        return btn
    end

    -- 三个按钮按"由右到左"排（最右的"爆发"最靠近重置按钮）
    -- 重置按钮：TOPRIGHT -34, -3，宽 65，左边界 = -34-65 = -99
    -- "爆发" -103；"屏蔽" -171；"更新" -239
    local burstListBtn = CreateTopBarButton("爆发",
        "|cffffd100爆发列表|r\n按副本阶段配置允许触发自动爆发的团本目标（BOSS/小怪勾选）\n\n勾选=允许爆发；取消=爆发循环跳过该目标", 2, 65)
    burstListBtn:SetPoint("TOPRIGHT", WR_ConfigFrame, "TOPRIGHT", -103, -3)

    local monsterBlockBtn = CreateTopBarButton("屏蔽",
        "|cffffd100怪物屏蔽|r\n打开分副本阶段配置首类/单体/AOE 屏蔽名单\n\n命令 |cff00adf0/monster [on|off|toggle]|r 直接切换总开关", 1, 65)
    monsterBlockBtn:SetPoint("TOPRIGHT", WR_ConfigFrame, "TOPRIGHT", -171, -3)

    local updateLogBtn = CreateTopBarButton("更新",
        "|cffffd100更新公告|r\n打开插件历史更新日志", 3, 65)
    updateLogBtn:SetPoint("TOPRIGHT", WR_ConfigFrame, "TOPRIGHT", -239, -3)

    -- ★ 2026-08-21：取消全部折叠功能，「折叠全部 / 展开全部」按钮已移除

    -- 天赋标题文本（占位，由外部设置）
    -- ★ 2026-08-21 v3：加大到 16 号 + OUTLINE + 加阴影 + 提升绘制层级（防止被菜单区下拉框覆盖）
    --   TianFu_Text 父级是 configFrame 而非 classMenuRegion，且锚在 classMenuRegion 顶部上方，
    --   原 14 号 + ARTWORK 层会被 classMenuRegion 内的下拉框覆盖（看起来"显示不正常"）。
    --   修复：FontString 无 SetFrameStrata（那是 Frame 方法），改用 SetDrawLayer("OVERLAY", 7)
    --   + 16 号 OUTLINE + 黑色阴影，确保始终在所有控件之上可见。
    local TianFu_Text = configFrame:CreateFontString("TianFu_Text", "OVERLAY")
    -- ★ 2026-11-13 UI 现代化：16 号 OUTLINE+阴影 → 14 号净字（保留 OVERLAY 层级防下拉覆盖）
    TianFu_Text:SetFont(STANDARD_TEXT_FONT, 14, "")
    do
        local palTF = WR_UI_P()
        TianFu_Text:SetTextColor(palTF.text[1], palTF.text[2], palTF.text[3], 1)
    end
    TianFu_Text:SetDrawLayer("OVERLAY", 7)
    TianFu_Text:SetText("")
    TianFu_Text:SetPoint("TOP", classMenuRegion, "TOP", 0, -4)
    TianFu_Text:SetJustifyH("CENTER")
    configFrame.tianFuText = TianFu_Text

    -- ============================================================
    -- ★ 底部区域重新布局（自下而上），垂直间距22像素
    -- 布局: 跟随 → 图标缩放 → 透明度 → 开关提示（屏蔽开关已移至功能设置面板）
    -- ============================================================

    -- ★ 1. 自动跟随（迁入左侧全局区，位于调试模式下方）
    local followCheckbox = CreateFrame("CheckButton", "WR_FollowCheckbox", globalRegion, "UICheckButtonTemplate")
    followCheckbox:SetSize(20, 20)
    followCheckbox:SetPoint("TOPLEFT", checkbox, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    followCheckbox:SetChecked(PigSet.AUTO_FOLLOW_ENABLED or false)
    followCheckbox:SetScript("OnClick", function(self)
        PigSet.AUTO_FOLLOW_ENABLED = self:GetChecked()
        -- 重置状态变量
        currentFollowPhase = "idle"
        currentFollowGUID = nil
        currentFollowUnit = nil
        lastFollowAttempt = 0
        -- ★ 2026-11-09：复选框是主要开关入口，同样要重注册 /focus 宏
        if type(WR_ReapplyFocusMacros) == "function" then WR_ReapplyFocusMacros() end
        local status = self:GetChecked() and "|cff00ff00开启|r" or "|cffff0000关闭|r"
        PrintToVisible(string.format("|cff00adf0[跟随]|r 自动跟随: %s", status))
    end)
    followCheckbox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("自动跟随\n开启后自动跟随指定目标移动。\n\n|cff00adf0开启跟随：/mkaf on|r\n|cff00adf0关闭跟随：/mkaf off|r\n|cff00adf0切换跟随：/mkaf|r\n\n可选择跟随：焦点/目标/队伍成员")
        GameTooltip:Show()
    end)
    followCheckbox:SetScript("OnLeave", function(self) GameTooltip:Hide() end)

    -- ★ 2026-08-21：文本标签改为 globalRegion 子级，确保全局折叠时随左区一起隐藏
    local followLabel = globalRegion:CreateFontString(nil, "ARTWORK")
    followLabel:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_followLabel = WR_UI_P()
        followLabel:SetTextColor(pal_followLabel.text[1], pal_followLabel.text[2], pal_followLabel.text[3], 1)
    end
    followLabel:SetText("跟随")
    followLabel:SetPoint("LEFT", followCheckbox, "RIGHT", 5, 0)

    -- ★ 动态下拉菜单：实时显示队友名字（带职业颜色，迁入左侧全局区）
    -- 与「跟随」复选框同一行，右侧并列
    local followDropdown = CreateFrame("Frame", "WR_FollowDropdown", globalRegion, "UIDropDownMenuTemplate")
    -- ★ 2026-08-21：取消下拉框外框边缘
    if type(WR_StyleDropdownFlat) == "function" then
        WR_StyleDropdownFlat(followDropdown)
    end
    -- 跟随下拉框：置于「跟随」复选框下方独占一行（左缘对齐「跟随」文字，避免与左区焦点窗口重叠）
    -- ★ 之前改到「跟随」标签右侧同行导致与左区焦点控件水平重叠，现恢复为下方独占行布局。
    --   左缘锚 followCheckbox 的 BOTTOMLEFT（即与「跟随」文字左缘对齐），下方留 GLOBAL_ROW_H 行距。
    followDropdown:SetPoint("TOPLEFT", followCheckbox, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    -- ★ 2026-08-21：左区下拉框宽度锁定为左区内可用宽（GLOBAL_REGION_W - 2*内边距 = 178），
    --   不再用 UIDropDownMenu_SetWidth（其会隐式 +25px 导致框宽超出左区边界）。
    --   ResizeDropdownBox 末尾用 dropdown:SetWidth 覆盖，最终 frame 宽严格 = 178。
    ResizeDropdownBox(followDropdown, GLOBAL_REGION_W - GLOBAL_INNER_PAD * 2)
    followDropdown:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("跟随目标\n选择自动跟随的目标。\n支持：焦点/目标/队伍成员\n\n|cff00adf0开启跟随：/mkaf on|r\n|cff00adf0关闭跟随：/mkaf off|r\n|cff00adf0切换跟随：/mkaf|r")
        GameTooltip:Show()
    end)
    followDropdown:SetScript("OnLeave", function(self) GameTooltip:Hide() end)

    -- ★ 2026-08-21：与原右区 CreateDropdownMenu 一致，覆盖一个透明按钮占满整个下拉框，
    --   捕获点击并展开菜单。原因：WR_StyleDropdownFlat 把原生箭头 Button 缩到 12×12 并移到右上角，
    --   原生点击区过小且不可靠，仅靠它无法稳定展开菜单。覆盖整框后点击任意位置都能打开。
    local followBtn = _G[followDropdown:GetName() .. "Button"]
    local followOverlay = CreateFrame("Button", nil, followDropdown)
    followOverlay:SetPoint("TOPLEFT", followDropdown, "TOPLEFT", 0, 0)
    followOverlay:SetPoint("BOTTOMRIGHT", followDropdown, "BOTTOMRIGHT", 0, 0)
    followOverlay:SetScript("OnClick", function()
        CloseDropDownMenus()
        if followBtn then followBtn:Click() end
    end)
    -- tooltip 跟随覆盖层，避免 overlay 拦截鼠标导致提示不显示
    followOverlay:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("跟随目标\n选择自动跟随的目标。\n支持：焦点/目标/队伍成员\n\n|cff00adf0开启跟随：/mkaf on|r\n|cff00adf0关闭跟随：/mkaf off|r\n|cff00adf0切换跟随：/mkaf|r")
        GameTooltip:Show()
    end)
    followOverlay:SetScript("OnLeave", function(self) GameTooltip:Hide() end)

    -- ★ 2026-08-21：补全与右区 CreateDropdownMenu 一致的菜单弹出锚点。
    --   缺失 point/relativeTo/relativePoint 时，ToggleDropDownMenu 因无法确定弹出位置而完全不弹菜单
    --   （这正是"跟随下拉点击无反应"的根因之一）。
    followDropdown.point = "TOP"
    followDropdown.relativeTo = followDropdown
    followDropdown.relativePoint = "BOTTOM"
    followDropdown.xOffset = 0
    followDropdown.yOffset = 0
    UIDropDownMenu_JustifyText(followDropdown, "LEFT")

    -- ★ 2026-08-21：overlay 点击兜底——若原生 Button 不可靠则直接 ToggleDropDownMenu，
    --   避免 followBtn 为 nil 或 Click 不触发 OnClick 时菜单打不开。
    followOverlay:SetScript("OnClick", function()
        CloseDropDownMenus()
        if followBtn and followBtn:IsShown() then
            followBtn:Click()
        else
            ToggleDropDownMenu(1, nil, followDropdown, "WR_FollowDropdown", 0, 0)
        end
    end)

    -- 辅助函数：获取带职业颜色的玩家名字
    local function GetColoredPlayerName(unit)
        local name = UnitName(unit)
        if not name then return nil end
        local _, class = UnitClass(unit)
        if class then
            local color = RAID_CLASS_COLORS[class]
            if color then
                return string.format("|cff%02x%02x%02x%s|r", color.r * 255, color.g * 255, color.b * 255, name)
            end
        end
        return name
    end

    -- ★ 2026-11-05：跟随目标下拉改为 GUID 锚定（移植自 WotLK 时光服 MKHelper）。
    --   选中即把跟随对象的 GUID 存进 PigSet.AUTO_FOLLOW_GUID（稳定锚点，小队重排/改名/跨服不丢人），
    --   彻底不占用游戏焦点槽（奶职业用焦点做治疗焦点不冲突）。
    local function InitFollowDropdown()
        -- 固定选项：当前焦点 / 当前目标 / 清除跟随目标
        local fixedItems = {
            { text = "当前焦点", capture = "focus" },
            { text = "当前目标", capture = "target" },
            { text = "清除跟随目标", clear = true },
        }
        for i, item in ipairs(fixedItems) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = item.text
            info.notCheckable = true
            info.func = function()
                UIDropDownMenu_SetText(followDropdown, item.text)
                if item.clear then
                    PigSet.AUTO_FOLLOW_GUID = nil
                    PigSet.AUTO_FOLLOW_NAME = ""
                    if WR_ResetAutoFollow then WR_ResetAutoFollow() end
                    if WR_HideFollowColorFrames then WR_HideFollowColorFrames() end
                    PrintToVisible("|cff00ff00已清除跟随目标|r")
                else
                    local u = item.capture
                    if UnitExists(u) and UnitIsPlayer(u) and not UnitIsUnit(u, "player") then
                        PigSet.AUTO_FOLLOW_GUID = UnitGUID(u)
                        PigSet.AUTO_FOLLOW_NAME = UnitName(u) or ""
                        if WR_ResetAutoFollow then WR_ResetAutoFollow() end
                        PrintToVisible(string.format("|cff00ff00已设为跟随目标(存GUID): %s|r", PigSet.AUTO_FOLLOW_NAME))
                    else
                        PrintToVisible("|cffff0000当前" .. item.text .. "无效（不存在/非玩家/是自己）|r")
                    end
                end
            end
            UIDropDownMenu_AddButton(info)
        end

        -- 分隔线
        local sep = UIDropDownMenu_CreateInfo()
        sep.text = "队伍/团队成员"
        sep.isTitle = true
        sep.notCheckable = true
        UIDropDownMenu_AddButton(sep)

        -- 遍历成员：点击即存其 GUID 作为主跟随目标（与游戏焦点槽完全解耦）
        local numGroup = GetNumGroupMembers() or 0
        if numGroup == 0 then return end
        local isRaid = IsInRaid()
        local maxMembers = isRaid and 40 or 4
        local prefix = isRaid and "raid" or "party"
        for i = 1, maxMembers do
            local unit = prefix .. i
            local name = UnitName(unit)
            if name and not UnitIsUnit(unit, "player") then
                local coloredName = GetColoredPlayerName(unit) or name
                local guid = UnitGUID(unit)
                local info = UIDropDownMenu_CreateInfo()
                info.text = coloredName
                info.checked = (PigSet.AUTO_FOLLOW_GUID == guid)
                info.func = function()
                    UIDropDownMenu_SetText(followDropdown, coloredName)
                    PigSet.AUTO_FOLLOW_GUID = guid
                    PigSet.AUTO_FOLLOW_NAME = name
                    if WR_ResetAutoFollow then WR_ResetAutoFollow() end
                    PrintToVisible(string.format("|cff00ff00已设为跟随目标(存GUID): %s|r", name))
                end
                UIDropDownMenu_AddButton(info)
            end
        end
    end

    UIDropDownMenu_Initialize(followDropdown, InitFollowDropdown)

    -- ★ 2026-08-21 v5：焦点下拉框下方加「界面缩放(%)」输入框
    --   用户可手动填写 50~200，Enter 后应用 configFrame:SetScale()，
    --   写入 PigSet["FrameScale"] 与右下角 scaleGrabber 拖拽缩放共享同一缩放值
    --   标签与输入框水平同行（标签在左，输入框紧贴右侧）
    local uiScaleLabel = globalRegion:CreateFontString(nil, "ARTWORK")
    uiScaleLabel:SetFont(STANDARD_TEXT_FONT, 12, "")
    do
        local pal_uiScaleLabel = WR_UI_P()
        uiScaleLabel:SetTextColor(pal_uiScaleLabel.textDim[1], pal_uiScaleLabel.textDim[2], pal_uiScaleLabel.textDim[3], 1)
    end
    -- ★ 按左区标准行距 GLOBAL_ROW_H 排布：跟随下拉框已回到「跟随」复选框下方独占行，
    --   界面缩放行锚在跟随下拉框底下方 GLOBAL_ROW_H（即「跟随」+下拉框两行之后）
    uiScaleLabel:SetPoint("TOPLEFT", followDropdown, "BOTTOMLEFT", 16, -GLOBAL_ROW_H)
    uiScaleLabel:SetText("界面缩放(%):")

    -- ★ 2026-11-13 UI 现代化：InputBoxTemplate → 自绘扁平输入框
    local uiScaleEdit = CreateFrame("EditBox", "WR_UIScaleEdit", globalRegion, "BackdropTemplate")
    uiScaleEdit:SetSize(42, 20)
    if uiScaleEdit.SetBackdrop then
        WR_UI_ApplyBackdrop(uiScaleEdit, "inset")
    end
    uiScaleEdit:SetFont(STANDARD_TEXT_FONT, 12, "")
    do
        local palE = WR_UI_P()
        uiScaleEdit:SetTextColor(palE.text[1], palE.text[2], palE.text[3], 1)
    end
    uiScaleEdit:SetTextInsets(4, 4, 0, 0)
    uiScaleEdit:SetPoint("LEFT", uiScaleLabel, "RIGHT", 6, 0)
    -- 默认值：从 PigSet["FrameScale"] 反推百分比
    local defaultScale = PigSet["FrameScale"] or 1
    uiScaleEdit:SetText(string.format("%.0f", defaultScale * 100))
    uiScaleEdit:SetAutoFocus(false)
    uiScaleEdit:SetNumeric(true)
    uiScaleEdit:SetMaxLetters(3)
    local function ApplyUIScale(self)
        local txt = self:GetText() or ""
        local num = tonumber(txt)
        if not num then num = 100 end
        if num < 50 then num = 50 end
        if num > 200 then num = 200 end
        local scale = num / 100
        configFrame:SetScale(scale)
        PigSet["FrameScale"] = scale
        self:SetText(string.format("%.0f", num))
    end
    uiScaleEdit:SetScript("OnEnterPressed", function(self)
        ApplyUIScale(self)
        self:ClearFocus()
    end)
    uiScaleEdit:SetScript("OnEditFocusLost", function(self)
        ApplyUIScale(self)
    end)
    uiScaleEdit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("界面缩放(%)\n填写 50~200 调整整个配置面板的显示比例。\n\n|cff00adf0窗口右下角也可拖拽缩放。|r")
        GameTooltip:Show()
    end)
    uiScaleEdit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    WR_UIScaleEdit = uiScaleEdit

    -- ★ 2026-11-05：默认显示文字取跟随目标名（GUID 主目标）
    local function GetFollowDisplayText()
        if not PigSet.AUTO_FOLLOW_GUID or PigSet.AUTO_FOLLOW_NAME == "" then
            return "无"
        end
        return PigSet.AUTO_FOLLOW_NAME
    end
    ApplyDropdownDisplayText(followDropdown, GetFollowDisplayText(), GLOBAL_REGION_W - GLOBAL_INNER_PAD * 2)

    -- ★ 监听队伍变化事件，自动刷新下拉菜单与显示文字
    local function OnGroupRosterUpdate()
        if followDropdown and followDropdown.Initialize then
            UIDropDownMenu_Initialize(followDropdown, InitFollowDropdown)
            ApplyDropdownDisplayText(followDropdown, GetFollowDisplayText(), GLOBAL_REGION_W - GLOBAL_INNER_PAD * 2)
        end
    end

    -- 注册队伍变化事件（仅注册一次）
    if not WR_FollowGroupEventRegistered then
        local groupEventFrame = CreateFrame("Frame")
        groupEventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
        groupEventFrame:SetScript("OnEvent", function()
            OnGroupRosterUpdate()
        end)
        WR_FollowGroupEventRegistered = true
    end

    -- ★ 自动跟随部分结束 ★
    -- ★ 左侧全局区：跨职业通用开关（仅构建一次）
    -- ============================================================


    -- ★ 自动跟随部分结束 ★

    -- ============================================================
    -- ★ 左侧全局区：跨职业通用开关（仅构建一次）
    -- ============================================================
    -- ★ 自动救人（治疗职业通用，统一在左区管理）
    if PigSet["ZL_ZDJS"] == nil then PigSet["ZL_ZDJS"] = true end
    local rescueCheckbox = CreateFrame("CheckButton", "WR_RescueCheckbox", globalRegion, "UICheckButtonTemplate")
    rescueCheckbox:SetSize(20, 20)
    -- 与「跟随」复选框左对齐（而非其右侧的下拉框），保持左区所有复选框纵向对齐
    -- 跟随已移至左区最底部，自动救人接在调试模式下方
    rescueCheckbox:SetPoint("TOPLEFT", checkbox, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    rescueCheckbox:SetChecked(PigSet["ZL_ZDJS"])
    rescueCheckbox:SetScript("OnClick", function(self)
        PigSet["ZL_ZDJS"] = self:GetChecked()
        local status = self:GetChecked() and "|cff00ff00开启|r" or "|cffff0000关闭|r"
        PrintToVisible(string.format("|cff00adf0[救人]|r 自动救人: %s", status))
    end)
    rescueCheckbox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("自动救人\n开启后治疗职业自动对倒地的队友使用救人技能。\n所有治疗专精统一生效。")
        GameTooltip:Show()
    end)
    rescueCheckbox:SetScript("OnLeave", function(self) GameTooltip:Hide() end)
    local rescueLabel = globalRegion:CreateFontString(nil, "ARTWORK")
    rescueLabel:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_rescueLabel = WR_UI_P()
        rescueLabel:SetTextColor(pal_rescueLabel.text[1], pal_rescueLabel.text[2], pal_rescueLabel.text[3], 1)
    end
    rescueLabel:SetText("自动救人")
    rescueLabel:SetPoint("LEFT", rescueCheckbox, "RIGHT", -2, 1)

    -- ★ 偷药时间（全局滑块，单位：秒）
    -- ★★ 2026-11-12：上方「倒数偷药」开关已按用户要求从全局功能区删除。
    --   本滑块原锚在已删除的「倒数偷药」复选框上，现改锚到自动救人复选框，
    --   保证左区链式布局不断裂。
    --   注意：TOUYAO_TIME 仍被全职业 WR_PrepullInWindow() 用作「爆发预开窗口」，
    --   与已删除的 DBM_PREPULL_POTION 总闸不是一回事，故滑块与底层逻辑均保留。
    if PigSet["TOUYAO_TIME"] == nil then PigSet["TOUYAO_TIME"] = 3 end
    local touyaoSlider = CreateFrame("Slider", "WR_TouyaoSlider", globalRegion)
    touyaoSlider:SetOrientation("HORIZONTAL")
    touyaoSlider:SetWidth(GLOBAL_REGION_W - GLOBAL_INNER_PAD * 2 - 30)
    touyaoSlider:SetHeight(10)
    touyaoSlider:SetPoint("TOPLEFT", rescueCheckbox, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    touyaoSlider:SetMinMaxValues(0, 10)
    touyaoSlider:SetValueStep(1)
    touyaoSlider:SetObeyStepOnDrag(true)
    local touyaoTrack = touyaoSlider:CreateTexture(nil, "BACKGROUND")
    touyaoTrack:SetTexture("Interface\\Buttons\\WHITE8x8")
    do
        local palTk = WR_UI_P()
        touyaoTrack:SetVertexColor(palTk.track[1], palTk.track[2], palTk.track[3], 1)
    end
    touyaoTrack:SetAllPoints()
    local touyaoFill = touyaoSlider:CreateTexture(nil, "ARTWORK")
    touyaoFill:SetTexture("Interface\\Buttons\\WHITE8x8")
    touyaoFill:SetVertexColor(classColor.r, classColor.g, classColor.b, 0.9)
    touyaoFill:SetPoint("TOPLEFT", touyaoSlider, "TOPLEFT", 0, 0)
    touyaoFill:SetPoint("BOTTOMLEFT", touyaoSlider, "BOTTOMLEFT", 0, 0)
    touyaoSlider:SetThumbTexture("Interface\\Buttons\\WHITE8x8")
    -- ★ 显式设置拇指尺寸，使其与滑动条等高（否则用默认缩略图尺寸，会比 10px 滑块高）
    local touyaoThumb = touyaoSlider:GetThumbTexture()
    if touyaoThumb then
        do
            local palTh2 = WR_UI_P()
            touyaoThumb:SetVertexColor(palTh2.thumb[1], palTh2.thumb[2], palTh2.thumb[3], 1)
        end
        touyaoThumb:SetSize(6, touyaoSlider:GetHeight() + 4)
    end
    touyaoSlider:SetValue(PigSet["TOUYAO_TIME"])
    local function UpdateTouyaoFill(val)
        local min, max = touyaoSlider:GetMinMaxValues()
        local pct = (max > min) and ((val - min) / (max - min)) or 0
        touyaoFill:SetWidth(math.max(0.001, touyaoSlider:GetWidth() * pct))
    end
    UpdateTouyaoFill(PigSet["TOUYAO_TIME"])
    local touyaoText = touyaoSlider:CreateFontString(nil, "ARTWORK")
    touyaoText:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_touyaoText = WR_UI_P()
        touyaoText:SetTextColor(pal_touyaoText.textDim[1], pal_touyaoText.textDim[2], pal_touyaoText.textDim[3], 1)
    end
    touyaoText:SetPoint("LEFT", touyaoSlider, "RIGHT", 4, 0)
    touyaoText:SetText(PigSet["TOUYAO_TIME"] .. "s")
    local touyaoLabel = globalRegion:CreateFontString(nil, "ARTWORK")
    touyaoLabel:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_touyaoLabel = WR_UI_P()
        touyaoLabel:SetTextColor(pal_touyaoLabel.text[1], pal_touyaoLabel.text[2], pal_touyaoLabel.text[3], 1)
    end
    touyaoLabel:SetPoint("BOTTOMLEFT", touyaoSlider, "TOPLEFT", 0, 2)
    touyaoLabel:SetText("偷药时间")
    touyaoSlider:SetScript("OnValueChanged", function(self, value)
        local val = math.floor(value + 0.5)
        PigSet["TOUYAO_TIME"] = val
        touyaoText:SetText(val .. "s")
        UpdateTouyaoFill(val)
    end)

    -- ★ 怪物屏蔽总开关 / 职业屏蔽（从功能设置面板迁至左侧全局面板，位于偷药时间滑块下方）
    -- 普通复选框形态，与「开关提示」一致；功能逻辑、状态存储、原有行为完全不变
    -- 启用怪物屏蔽：仍走 ZZ_SetMonsterBlock（写入 MONSTER_BLOCK_ENABLED + 打印 + 同步主控框）；/monster 命令亦同步本框
    if PigSet["MONSTER_BLOCK_ENABLED"] == nil then PigSet["MONSTER_BLOCK_ENABLED"] = false end
    local monsterChk = CreateFrame("CheckButton", "WR_MonsterBlockChk", globalRegion, "UICheckButtonTemplate")
    monsterChk:SetSize(20, 20)
    monsterChk:SetPoint("TOPLEFT", touyaoSlider, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    monsterChk:SetChecked(PigSet["MONSTER_BLOCK_ENABLED"])
    monsterChk:SetScript("OnClick", function(self)
        ZZ_SetMonsterBlock(self:GetChecked())
    end)
    monsterChk:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("启用怪物屏蔽\n勾选后按规则屏蔽指定怪物的目标选择。\n关闭总开关则全部不屏蔽。\n可用 /monster [on|off|toggle] 直接切换。")
        GameTooltip:Show()
    end)
    monsterChk:SetScript("OnLeave", function(self) GameTooltip:Hide() end)
    local monsterLabel = globalRegion:CreateFontString(nil, "ARTWORK")
    monsterLabel:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_monsterLabel = WR_UI_P()
        monsterLabel:SetTextColor(pal_monsterLabel.text[1], pal_monsterLabel.text[2], pal_monsterLabel.text[3], 1)
    end
    monsterLabel:SetText("启用怪物屏蔽")
    monsterLabel:SetPoint("LEFT", monsterChk, "RIGHT", -2, 1)
    ZZ_MonsterBlockMasterChk = monsterChk   -- 供 ZZ_SetMonsterBlock / /monster 命令同步勾选态（ZZ_Features_Migration.lua 引用，已改为全局）

    -- 职业屏蔽（近战AOE / 远程多线 / 坦克 三个独立子开关，保持各自控制，行为不变）
    if PigSet["MELEE_AOE_BLACKLIST"] == nil then PigSet["MELEE_AOE_BLACKLIST"] = true end
    if PigSet["RANGED_MULTILINE_BLACKLIST"] == nil then PigSet["RANGED_MULTILINE_BLACKLIST"] = true end
    if PigSet["TANK_BLACKLIST"] == nil then PigSet["TANK_BLACKLIST"] = false end

    local blTitle = globalRegion:CreateFontString(nil, "ARTWORK")
    blTitle:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_blTitle = WR_UI_P()
        blTitle:SetTextColor(pal_blTitle.accent[1], pal_blTitle.accent[2], pal_blTitle.accent[3], 1)
    end
    blTitle:SetText("|cffffd700职业屏蔽|r")
    blTitle:SetPoint("TOPLEFT", monsterChk, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)

    local function MakeBLToggle(var, label)
        local chk = CreateFrame("CheckButton", nil, globalRegion, "UICheckButtonTemplate")
        chk:SetSize(20, 20)
        chk:SetChecked(PigSet[var])
        chk:SetScript("OnClick", function(self)
            PigSet[var] = self:GetChecked()
            local status = self:GetChecked() and "|cff00ff00开启|r" or "|cffff0000关闭|r"
            print(string.format("|cff00adf0[黑名单]|r %s: %s", label, status))
        end)
        chk:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(label .. "\n勾选后，对应类型的单位将屏蔽名单内怪物。")
            GameTooltip:Show()
        end)
        chk:SetScript("OnLeave", function(self) GameTooltip:Hide() end)
        local lbl = globalRegion:CreateFontString(nil, "ARTWORK")
        lbl:SetFont(STANDARD_TEXT_FONT, 13, "")
        do
            local pal_lbl = WR_UI_P()
            lbl:SetTextColor(pal_lbl.text[1], pal_lbl.text[2], pal_lbl.text[3], 1)
        end
        lbl:SetText(label)
        lbl:SetPoint("LEFT", chk, "RIGHT", -2, 1)
        return chk
    end

    local meleeBlChk = MakeBLToggle("MELEE_AOE_BLACKLIST", "近战AOE屏蔽")
    meleeBlChk:SetPoint("TOPLEFT", blTitle, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    local rangedBlChk = MakeBLToggle("RANGED_MULTILINE_BLACKLIST", "远程多线屏蔽")
    rangedBlChk:SetPoint("TOPLEFT", meleeBlChk, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    local tankBlChk = MakeBLToggle("TANK_BLACKLIST", "坦克屏蔽")
    tankBlChk:SetPoint("TOPLEFT", rangedBlChk, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)

    -- ★ 4. 屏幕文字提示总闸（迁入左侧全局区，位于职业屏蔽子项下方）
    --    2026-11-11 用户口径：「把插件中屏幕文字提示都关闭了」→ 默认关闭。
    --    一个开关覆盖：PigAlert 屏幕中央大字、色块/技能图标上的技能名文字、
    --    聊天框开关提示、WR_MessageWindows 弹窗、调试 HUD 文字。
    --    色块颜色本身不受影响，AHK 取色照常工作。
    local noticeCheckbox = CreateFrame("CheckButton", nil, globalRegion, "UICheckButtonTemplate")
    noticeCheckbox:SetSize(20, 20)
    noticeCheckbox:SetPoint("TOPLEFT", tankBlChk, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)

    local noticeLabel = noticeCheckbox:CreateFontString(nil, "ARTWORK")
    noticeLabel:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_noticeLabel = WR_UI_P()
        noticeLabel:SetTextColor(pal_noticeLabel.text[1], pal_noticeLabel.text[2], pal_noticeLabel.text[3], 1)
    end
    noticeLabel:SetText("屏幕文字提示")
    noticeLabel:SetPoint("LEFT", noticeCheckbox, "RIGHT", -2, 1)

    if PigSet["ScreenTextNotice"] == nil then PigSet["ScreenTextNotice"] = false end
    noticeCheckbox:SetChecked(PigSet["ScreenTextNotice"] == true)
    -- 供 /screentip 在面板已打开时同步勾选态（定义于 Core/TIP.lua）
    WR_RefreshScreenTextCheckbox = function()
        if noticeCheckbox and noticeCheckbox.SetChecked then
            noticeCheckbox:SetChecked(WR_ScreenTextNoticeEnabled())
        end
    end
    noticeCheckbox:SetScript("OnClick", function(self)
        local isChecked = self:GetChecked() and true or false
        PigSet["ScreenTextNotice"] = isChecked
        local statusText = isChecked and "|cff00ff00开启|r" or "|cffff0000关闭|r"
        print(string.format("|cff00ff00[MKHelperForever]|r 屏幕文字提示已%s。", statusText))
    end)
    noticeCheckbox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("开启或关闭插件的所有屏幕文字提示（屏幕中央大字、色块技能名、聊天框开关提示、提示弹窗）。\n"
            .. "|cffaaffaa默认关闭|r；色块颜色本身不受影响，AHK 取色照常工作。\n"
            .. "高级：/screentip on|off|status 控制本开关，/pigchat 0|1|2 控制聊天框提示窗口。")
        GameTooltip:Show()
    end)
    noticeCheckbox:SetScript("OnLeave", function(self) GameTooltip:Hide() end)

    -- ★ 2. 图标大小缩放滑块（迁入左侧全局区，位于「开关提示」复选框下方）
    local iconScaleSlider = CreateFrame("Slider", "WR_IconScaleSlider", globalRegion)
    iconScaleSlider:SetOrientation("HORIZONTAL")
    iconScaleSlider:SetWidth(GLOBAL_REGION_W - GLOBAL_INNER_PAD * 2 - 44)
    iconScaleSlider:SetHeight(10)
    -- 开关提示与图标大小缩放之间采用统一行高（GLOBAL_ROW_H），与其它控件保持一致的紧凑节奏
    iconScaleSlider:SetPoint("TOPLEFT", noticeCheckbox, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    iconScaleSlider:SetMinMaxValues(50, 200)
    iconScaleSlider:SetValueStep(1)
    iconScaleSlider:SetObeyStepOnDrag(true)

    -- 滑块组件（轨道、填充条、拇指）
    local iconTrack = iconScaleSlider:CreateTexture(nil, "BACKGROUND")
    iconTrack:SetTexture("Interface\\Buttons\\WHITE8x8")
    do
        local palTk2 = WR_UI_P()
        iconTrack:SetVertexColor(palTk2.track[1], palTk2.track[2], palTk2.track[3], 1)
    end
    iconTrack:SetAllPoints()

    local iconBorder = iconScaleSlider:CreateTexture(nil, "BACKGROUND", nil, -1)
    iconBorder:SetTexture("Interface\\Buttons\\WHITE8x8")
    do
        local palBd = WR_UI_P()
        iconBorder:SetVertexColor(palBd.borderDim[1], palBd.borderDim[2], palBd.borderDim[3], 1)
    end
    iconBorder:SetPoint("TOPLEFT", iconScaleSlider, "TOPLEFT", -1, 1)
    iconBorder:SetPoint("BOTTOMRIGHT", iconScaleSlider, "BOTTOMRIGHT", 1, -1)

    local iconFill = iconScaleSlider:CreateTexture(nil, "ARTWORK")
    iconFill:SetTexture("Interface\\Buttons\\WHITE8x8")
    iconFill:SetVertexColor(classColor.r, classColor.g, classColor.b, 0.9)
    iconFill:SetPoint("TOPLEFT", iconScaleSlider, "TOPLEFT", 0, 0)
    iconFill:SetPoint("BOTTOMLEFT", iconScaleSlider, "BOTTOMLEFT", 0, 0)

    iconScaleSlider:SetThumbTexture("Interface\\Buttons\\WHITE8x8")
    local iconThumb = iconScaleSlider:GetThumbTexture()
    if iconThumb then
        do
            local palTh3 = WR_UI_P()
            iconThumb:SetVertexColor(palTh3.thumb[1], palTh3.thumb[2], palTh3.thumb[3], 1)
            iconThumb:SetAlpha(1)
        end
        iconThumb:SetSize(6, iconScaleSlider:GetHeight() + 4)
    end

    -- 更新填充条
    local function UpdateIconScaleFill(val)
        local min, max = iconScaleSlider:GetMinMaxValues()
        local pct = (max > min) and ((val - min) / (max - min)) or 0
        if pct < 0 then pct = 0 end
        if pct > 1 then pct = 1 end
        local w = iconScaleSlider:GetWidth() * pct
        if w == 0 then w = 0.001 end
        iconFill:SetWidth(w)
    end

    if PigSet["IconScale"] == nil then PigSet["IconScale"] = 100 end
    iconScaleSlider:SetValue(PigSet["IconScale"])
    UpdateIconScaleFill(PigSet["IconScale"])

    -- 显示数值的文字
    local iconScaleText = iconScaleSlider:CreateFontString(nil, "ARTWORK")
    iconScaleText:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_iconScaleText = WR_UI_P()
        iconScaleText:SetTextColor(pal_iconScaleText.textDim[1], pal_iconScaleText.textDim[2], pal_iconScaleText.textDim[3], 1)
    end
    iconScaleText:SetPoint("LEFT", iconScaleSlider, "RIGHT", 8, 0)
    iconScaleText:SetText(PigSet["IconScale"] .. "%")

    local iconScaleLabel = iconScaleSlider:CreateFontString(nil, "ARTWORK")
    iconScaleLabel:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_iconScaleLabel = WR_UI_P()
        iconScaleLabel:SetTextColor(pal_iconScaleLabel.text[1], pal_iconScaleLabel.text[2], pal_iconScaleLabel.text[3], 1)
    end
    iconScaleLabel:SetPoint("BOTTOM", iconScaleSlider, "TOP", 0, 5)
    iconScaleLabel:SetText("图标大小缩放")

    -- 高亮和提示
    local iconScaleHighlight = iconScaleSlider:CreateTexture(nil, "HIGHLIGHT")
    iconScaleHighlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    iconScaleHighlight:SetBlendMode("ADD")
    iconScaleHighlight:SetAllPoints(iconScaleSlider)
    iconScaleHighlight:Hide()

    iconScaleSlider:SetScript("OnEnter", function(self)
        iconScaleHighlight:Show()
        do
            local palH5 = WR_UI_P()
            iconScaleLabel:SetTextColor(palH5.accent[1], palH5.accent[2], palH5.accent[3], 1)
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("图标大小缩放\n调整技能图标显示大小。\n范围：50% - 200%\n\n|cff00adf0快捷命令：/run PigSet.IconScale=数值|r")
        GameTooltip:Show()
    end)
    iconScaleSlider:SetScript("OnLeave", function(self)
        iconScaleHighlight:Hide()
        do
            local palH6 = WR_UI_P()
            iconScaleLabel:SetTextColor(palH6.text[1], palH6.text[2], palH6.text[3], 1)
        end
        GameTooltip:Hide()
    end)

    -- 应用缩放值并刷新UI
    -- ★ 2026-08-21 修复（v2）：拖动期间只更新数值 + 轻量视觉缩放（整体 SetScale），绝不重排面板。
    --   真正稳定化的关键点：WR_ApplyIconScale 检测到 _IconScaleAdjusting 时会跳过 WR_LayoutConfigFrame，
    --   因此主循环每 tick 的重排不会在拖动中发生，滑块映射不再被打乱（与窗口透明度滑块一样稳定）。
    local isIconScaleDragging = false
    local function ApplyIconScaleSlider(val, fullRefresh)
        PigSet["IconScale"] = val
        iconScaleText:SetText(val .. "%")
        UpdateIconScaleFill(val)
        if fullRefresh then
            -- 完整重排（面板尺寸稳定时调用：初始化 / 拖动结束 / 外部 SetValue）
            WR_RefreshConfigUI()
        else
            -- 拖动中：仅轻量视觉缩放（WR_ApplyIconScale 检测到 _IconScaleAdjusting 走 live，不重排）
            if WR_ApplyIconScale then WR_ApplyIconScale() end
        end
    end

    iconScaleSlider:SetScript("OnValueChanged", function(self, value)
        -- 拖动中 isIconScaleDragging=true → 轻量刷新；否则（SetValue/初始化）→ 完整刷新
        ApplyIconScaleSlider(math.floor(value + 0.5), not isIconScaleDragging)
    end)
    iconScaleSlider:SetScript("OnMouseDown", function(self)
        isIconScaleDragging = true
        -- 标记拖动中：让主循环每 tick 的 WR_ApplyIconScale 走 live 分支（只缩放不重排），滑块映射稳定
        PigSet["_IconScaleAdjusting"] = true
        self:SetScript("OnUpdate", function(slider)
            local val = math.floor(slider:GetValue() + 0.5)
            if val ~= PigSet["IconScale"] then
                ApplyIconScaleSlider(val, false)
            end
        end)
    end)
    iconScaleSlider:SetScript("OnMouseUp", function(self)
        self:SetScript("OnUpdate", nil)
        isIconScaleDragging = false
        PigSet["_IconScaleAdjusting"] = nil
        -- 松手时统一做一次完整面板重排（此时尺寸稳定，不会再跳）
        ApplyIconScaleSlider(math.floor(self:GetValue() + 0.5), true)
    end)

    -- ★ 2026-08-21：图标缩放「数值填入框」—— 输入数值后实时更新图标大小。
    --   设计：输入期间只轻量视觉缩放（live，不重排面板，与窗口透明度滑块一样稳定），
    --   回车 / 失焦时把滑块值同步过去并做一次完整重排定稿；同时反向联动滑块与百分比文字。
    local function ClampIconScale(v)
        if type(v) ~= "number" then v = tonumber(v) end
        if not v or v ~= v then v = 100 end  -- NaN 兜底
        if v < 50 then v = 50 end
        if v > 200 then v = 200 end
        return math.floor(v + 0.5)
    end

    local iconScaleEdit = CreateFrame("EditBox", "WR_IconScaleEdit", globalRegion, "InputBoxTemplate")
    iconScaleEdit:SetSize(56, 22)
    iconScaleEdit:SetPoint("TOPLEFT", iconScaleSlider, "BOTTOMLEFT", 0, -GLOBAL_ROW_H + 2)
    iconScaleEdit:SetAutoFocus(false)
    iconScaleEdit:SetNumeric(true)
    iconScaleEdit:SetMaxLetters(3)
    iconScaleEdit:SetFont(STANDARD_TEXT_FONT, 14, "")
    iconScaleEdit:SetText(PigSet["IconScale"] or 100)
    iconScaleEdit:SetCursorPosition(0)

    local iconScaleEditLabel = iconScaleEdit:CreateFontString(nil, "ARTWORK")
    iconScaleEditLabel:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_iconScaleEditLabel = WR_UI_P()
        iconScaleEditLabel:SetTextColor(pal_iconScaleEditLabel.text[1], pal_iconScaleEditLabel.text[2], pal_iconScaleEditLabel.text[3], 1)
    end
    iconScaleEditLabel:SetPoint("LEFT", iconScaleEdit, "RIGHT", 8, 0)
    iconScaleEditLabel:SetText("%（直接输入数值）")

    -- 输入框旁的「应用」提示文字已由 label 说明，不再额外按钮，回车即实时应用
    local function SetIconScaleFromEdit(commit)
        local raw = iconScaleEdit:GetText()
        local v = ClampIconScale(raw)
        iconScaleEdit:SetText(v)  -- 归一化显示（去掉非法字符/越界夹紧）
        -- 联动滑块与百分比文字
        if math.floor(iconScaleSlider:GetValue() + 0.5) ~= v then
            iconScaleSlider:SetValue(v)  -- 触发 OnValueChanged：拖动标记 false → 完整刷新
        end
        iconScaleText:SetText(v .. "%")
        UpdateIconScaleFill(v)
        PigSet["IconScale"] = v
        -- 实时视觉缩放（live，不重排），保证手感与窗口透明度一致
        PigSet["_IconScaleAdjusting"] = true
        if WR_ApplyIconScale then WR_ApplyIconScale() end
        PigSet["_IconScaleAdjusting"] = nil
        if commit then
            -- 回车 / 失焦：完整重排定稿（尺寸稳定，不跳）
            WR_RefreshConfigUI()
        end
    end

    iconScaleEdit:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        SetIconScaleFromEdit(true)
    end)
    iconScaleEdit:SetScript("OnEscapePressed", function(self)
        -- 取消：恢复为当前 PigSet 值
        self:SetText(PigSet["IconScale"] or 100)
        self:ClearFocus()
    end)
    iconScaleEdit:SetScript("OnEditFocusLost", function(self)
        SetIconScaleFromEdit(true)
    end)
    iconScaleEdit:SetScript("OnEditFocusGained", function(self)
        self:HighlightText()
    end)
    -- 输入过程中实时联动（每字符变化即轻量更新，不做完整重排，避免抖动）
    iconScaleEdit:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end
        local raw = self:GetText()
        local v = tonumber(raw)
        if not v or v ~= v then return end
        v = ClampIconScale(v)
        iconScaleText:SetText(v .. "%")
        UpdateIconScaleFill(v)
        PigSet["IconScale"] = v
        PigSet["_IconScaleAdjusting"] = true
        if WR_ApplyIconScale then WR_ApplyIconScale() end
        PigSet["_IconScaleAdjusting"] = nil
    end)

    -- ★ 3. 窗口透明度滑块（迁入左侧全局区，位于图标缩放下方）
    local alphaSlider = CreateFrame("Slider", "WR_AlphaSlider", globalRegion)
    alphaSlider:SetOrientation("HORIZONTAL")
    alphaSlider:SetWidth(GLOBAL_REGION_W - GLOBAL_INNER_PAD * 2 - 44)
    alphaSlider:SetHeight(10)
    -- ★ 2026-08-21 修复：填入框（iconScaleEdit）占据图标缩放滑块下方一行，
    --   窗口透明度滑块改为锚定填入框底部，使其及下方所有内容整体下移，避免重叠。
    alphaSlider:SetPoint("TOPLEFT", iconScaleEdit, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    alphaSlider:SetMinMaxValues(10, 100)
    alphaSlider:SetValueStep(1)
    alphaSlider:SetObeyStepOnDrag(true)

    -- 组件
    local track = alphaSlider:CreateTexture(nil, "BACKGROUND")
    track:SetTexture("Interface\\Buttons\\WHITE8x8")
    do
        local palTk3 = WR_UI_P()
        track:SetVertexColor(palTk3.track[1], palTk3.track[2], palTk3.track[3], 1)
    end
    track:SetAllPoints()

    local border = alphaSlider:CreateTexture(nil, "BACKGROUND", nil, -1)
    border:SetTexture("Interface\\Buttons\\WHITE8x8")
    do
        local palBd3 = WR_UI_P()
        border:SetVertexColor(palBd3.borderDim[1], palBd3.borderDim[2], palBd3.borderDim[3], 1)
    end
    border:SetPoint("TOPLEFT", alphaSlider, "TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", alphaSlider, "BOTTOMRIGHT", 1, -1)

    local fill = alphaSlider:CreateTexture(nil, "ARTWORK")
    fill:SetTexture("Interface\\Buttons\\WHITE8x8")
    fill:SetVertexColor(classColor.r, classColor.g, classColor.b, 0.9)
    fill:SetPoint("TOPLEFT", alphaSlider, "TOPLEFT", 0, 0)
    fill:SetPoint("BOTTOMLEFT", alphaSlider, "BOTTOMLEFT", 0, 0)

    alphaSlider:SetThumbTexture("Interface\\Buttons\\WHITE8x8")
    local thumb = alphaSlider:GetThumbTexture()
    if thumb then
        do
            local palTh4 = WR_UI_P()
            thumb:SetVertexColor(palTh4.thumb[1], palTh4.thumb[2], palTh4.thumb[3], 1)
            thumb:SetAlpha(1)
        end
        thumb:SetSize(6, alphaSlider:GetHeight() + 4)
    end

    -- 更新填充条
    local function UpdateAlphaFill(val)
        local min, max = alphaSlider:GetMinMaxValues()
        local pct = (max > min) and ((val - min) / (max - min)) or 0
        if pct < 0 then pct = 0 end
        if pct > 1 then pct = 1 end
        local w = alphaSlider:GetWidth() * pct
        if w == 0 then w = 0.001 end
        fill:SetWidth(w)
    end

    -- 设置窗口背景透明度（只对背景层）
    local function UpdateBgAlpha(alphaValue)
        local alpha = alphaValue / 100
        for _, region in ipairs({ configFrame:GetRegions() }) do
            if region:GetObjectType() == "Texture" and region:GetDrawLayer() == "BACKGROUND" then
                region:SetAlpha(alpha)
            end
        end
    end

    if PigSet["FrameAlpha"] == nil then PigSet["FrameAlpha"] = 100 end
    alphaSlider:SetValue(PigSet["FrameAlpha"])
    UpdateBgAlpha(PigSet["FrameAlpha"])
    UpdateAlphaFill(PigSet["FrameAlpha"])

    local alphaText = alphaSlider:CreateFontString(nil, "ARTWORK")
    alphaText:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_alphaText = WR_UI_P()
        alphaText:SetTextColor(pal_alphaText.textDim[1], pal_alphaText.textDim[2], pal_alphaText.textDim[3], 1)
    end
    alphaText:SetPoint("LEFT", alphaSlider, "RIGHT", 8, 0)
    alphaText:SetText(PigSet["FrameAlpha"] .. "%")

    local alphaLabel = alphaSlider:CreateFontString(nil, "ARTWORK")
    alphaLabel:SetFont(STANDARD_TEXT_FONT, 13, "")
    do
        local pal_alphaLabel = WR_UI_P()
        alphaLabel:SetTextColor(pal_alphaLabel.text[1], pal_alphaLabel.text[2], pal_alphaLabel.text[3], 1)
    end
    alphaLabel:SetPoint("BOTTOM", alphaSlider, "TOP", 0, 5)
    alphaLabel:SetText("窗口透明度")

    local alphaHighlight = alphaSlider:CreateTexture(nil, "HIGHLIGHT")
    alphaHighlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    alphaHighlight:SetBlendMode("ADD")
    alphaHighlight:SetAllPoints(alphaSlider)
    alphaHighlight:Hide()

    alphaSlider:SetScript("OnEnter", function(self)
        alphaHighlight:Show()
        do
            local palH7 = WR_UI_P()
            alphaLabel:SetTextColor(palH7.accent[1], palH7.accent[2], palH7.accent[3], 1)
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("窗口透明度\n调整配置窗口背景透明度。\n范围：10% - 100%\n\n|cff00adf0快捷命令：/run PigSet.FrameAlpha=数值|r")
        GameTooltip:Show()
    end)
    alphaSlider:SetScript("OnLeave", function(self)
        alphaHighlight:Hide()
        do
            local palH8 = WR_UI_P()
            alphaLabel:SetTextColor(palH8.text[1], palH8.text[2], palH8.text[3], 1)
        end
        GameTooltip:Hide()
    end)

    alphaSlider:SetScript("OnValueChanged", function(self, value)
        local val = math.floor(value + 0.5)
        PigSet["FrameAlpha"] = val
        UpdateBgAlpha(val)
        alphaText:SetText(val .. "%")
        UpdateAlphaFill(val)
    end)

    -- 将「自动跟随」整体移到左区最底部（窗口透明度滑块下方），跟随下拉框置于跟随复选框下方
    followCheckbox:ClearAllPoints()
    followCheckbox:SetPoint("TOPLEFT", alphaSlider, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    followDropdown:ClearAllPoints()
    -- ★ 跟随下拉框与「跟随」复选框左侧严格对齐，下方留 GLOBAL_ROW_H 标准行距（与创建处一致，避免被此处重新布局覆盖回旧值）
    followDropdown:SetPoint("TOPLEFT", followCheckbox, "BOTTOMLEFT", 0, -GLOBAL_ROW_H)
    -- ★ 强制锁死紧凑高度（兜底，确保最终布局后左区下拉框高度 = WR_DROPDOWN_H，不被原生重建覆盖）
    followDropdown:SetHeight(WR_DROPDOWN_H)
    -- 同步把「界面缩放」行锚点也重新固定一遍，确保它严格位于下拉框下方 GLOBAL_ROW_H 处，不被旧锚点拖偏
    if uiScaleLabel then
        uiScaleLabel:ClearAllPoints()
        uiScaleLabel:SetPoint("TOPLEFT", followDropdown, "BOTTOMLEFT", 16, -GLOBAL_ROW_H)
    end

    -- 建立左区全局折叠控件清单并应用初始化状态（此前的控件已全部创建完毕）
    globalRegion.contentWidgets = nil
    if WR_LayoutGlobal then WR_LayoutGlobal() end

    -- 右下角整体缩放手柄（等比缩放整个框架，含文字与控件一起放大/缩小）
    local scaleGrabber = CreateFrame("Button", nil, configFrame)
    scaleGrabber:SetSize(18, 18)
    scaleGrabber:SetPoint("BOTTOMRIGHT", configFrame, "BOTTOMRIGHT", -1, 1)
    scaleGrabber:SetFrameLevel(configFrame:GetFrameLevel() + 10)
    -- ★ 2026-11-13 UI 现代化：旋转光环贴图 → 三点式缩放把手（扁平）
    local grabDots = scaleGrabber:CreateFontString(nil, "OVERLAY")
    grabDots:SetPoint("CENTER", scaleGrabber, "CENTER", 0, 0)
    do
        local palG = WR_UI_P()
        grabDots:SetFont(STANDARD_TEXT_FONT, 12, "")
        grabDots:SetTextColor(palG.textDim[1], palG.textDim[2], palG.textDim[3], 1)
        grabDots:SetText("◢")
    end
    scaleGrabber:SetScript("OnEnter", function(self)
        if grabDots then
            do
                local palGH = WR_UI_P()
                grabDots:SetTextColor(palGH.text[1], palGH.text[2], palGH.text[3], 1)
            end
        end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("拖动等比缩放整个窗口（含文字与控件一起放大/缩小，0.5x~2x）")
        GameTooltip:Show()
    end)
    scaleGrabber:SetScript("OnLeave", function()
        if grabDots then
            do
                local palGL = WR_UI_P()
                grabDots:SetTextColor(palGL.textDim[1], palGL.textDim[2], palGL.textDim[3], 1)
            end
        end
        GameTooltip:Hide()
    end)
    scaleGrabber:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        local startX, startY = GetCursorPosition()
        local uiScale = UIParent:GetEffectiveScale()
        local startScale = configFrame:GetScale()
        local baseW = configFrame:GetWidth() / startScale
        local baseH = configFrame:GetHeight() / startScale
        local avgBase = (baseW + baseH) / 2
        if avgBase < 1 then avgBase = 1 end
        self.scaleState = { startX = startX, startY = startY, startScale = startScale, uiScale = uiScale, avgBase = avgBase }
        configFrame:SetScript("OnUpdate", function()
            local st = self.scaleState
            if not st then return end
            if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
                self:GetScript("OnMouseUp")(self, "LeftButton")
                return
            end
            local curX, curY = GetCursorPosition()
            -- 屏幕像素增量换算为布局像素（除以当前 scale * uiScale）
            local dx = (curX - st.startX) / (st.uiScale * st.startScale)
            local dy = (curY - st.startY) / (st.uiScale * st.startScale)
            -- 右下角向外拖（dx>0, dy<0）放大；向内拖缩小
            local delta = (dx - dy) / 2
            local newScale = st.startScale * (st.avgBase + delta) / st.avgBase
            if newScale < 0.5 then newScale = 0.5 end
            if newScale > 2.0 then newScale = 2.0 end
            configFrame:SetScale(newScale)
            PigSet["FrameScale"] = newScale
        end)
    end)
    scaleGrabber:SetScript("OnMouseUp", function(self, button)
        if button ~= "LeftButton" then return end
        configFrame:SetScript("OnUpdate", nil)
        self.scaleState = nil
    end)

    -- 右侧拖拽调整宽度（仅水平）
    local rightSizer = CreateFrame("Frame", nil, configFrame)
    rightSizer:EnableMouse(true)
    rightSizer:SetWidth(12)
    rightSizer:SetPoint("TOPRIGHT", configFrame, "TOPRIGHT", 0, -22)
    rightSizer:SetPoint("BOTTOMRIGHT", configFrame, "BOTTOMRIGHT", 0, 18)

    local rightSizerEdge = rightSizer:CreateTexture(nil, "ARTWORK")
    rightSizerEdge:SetColorTexture(1, 1, 1, 0)
    rightSizerEdge:SetPoint("TOP", rightSizer, "TOP", 0, 0)
    rightSizerEdge:SetPoint("BOTTOM", rightSizer, "BOTTOM", 0, 0)
    rightSizerEdge:SetPoint("RIGHT", rightSizer, "RIGHT", 0, 0)
    rightSizerEdge:SetWidth(2)

    rightSizer:SetScript("OnEnter", function()
        rightSizerEdge:SetColorTexture(1, 1, 1, 0.2)
        GameTooltip:SetOwner(rightSizer, "ANCHOR_LEFT")
        GameTooltip:SetText("拖动调整宽度")
        GameTooltip:Show()
    end)
    rightSizer:SetScript("OnLeave", function()
        if configFrame.resizeState then return end
        rightSizerEdge:SetColorTexture(1, 1, 1, 0)
        GameTooltip:Hide()
        ClearHorizontalResizeCursor(rightSizer)
    end)
    rightSizer:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" then BeginConfigFrameResize(configFrame, self, true) end
    end)
    rightSizer:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" then EndConfigFrameResize(configFrame, self) end
    end)


    -- 左下角切换按钮（显示/隐藏配置界面）
    local frame = CreateFrame("Button", "WR_ClickFrame", UIParent, "UIPanelButtonTemplate")
    frame:SetSize(25, 25)
    frame:SetPoint("BOTTOMLEFT", 0, 0)
    frame:SetFrameStrata("TOOLTIP")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

    local texture = frame:CreateTexture(nil, "OVERLAY")
    texture:SetAllPoints(frame)
    texture:SetTexture("Interface\\AddOns\\MKHelperForever\\MKHelperForever.tga")

    frame:SetScript("OnClick", function(self, button, down)
        if configFrame:IsShown() then
            configFrame:Hide()
        else
            configFrame:Show()
            WR_RefreshConfigUI()
        end
    end)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("MKHelperForever\n点击打开/关闭配置面板\n\n|cff00adf0快捷命令：/pigconfig 或 /pigcfg|r\n|cff00adf0重新加载：/reload|r")
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function(self) GameTooltip:Hide() end)
    frame:Show()

    _G.PIG_RtLibTitleOk = true
    if type(PIG_RtUiCaptionHash) == "number" and PIG_RtUiCaptionHash ~= 0 then
        _G.PIG_RtLiveCaptionStamp = PIG_RtUiCaptionHash
    end

    -- 定时器确保标题不被篡改（每1秒检查）
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(1, function()
            if WR_ConfigFrame == nil or WR_ConfigFrame.title == nil or WR_ConfigFrame.title.GetText == nil then
                return
            end
            if WR_ConfigFrame.title:GetText() ~= PIG_UI_PANEL_TITLE then
                WR_ConfigFrame.title:SetText(PIG_UI_PANEL_TITLE)
            end
            if type(PIG_HashUiCaption) == "function" and type(PIG_GetUiCaptionPlain) == "function" then
                local liveHash = PIG_HashUiCaption(PIG_GetUiCaptionPlain())
                if liveHash ~= 0 then
                    _G.PIG_RtLiveCaptionStamp = liveHash
                end
            end
        end)
    end

    WR_DK = 1
    WR_ConfigIsOK = true

    -- ★ 2026-08-21：/reload 时自动应用保存的界面缩放
    configFrame:SetScale(PigSet["FrameScale"] or 1)
end

-- ============================================================
-- 对外接口
-- ============================================================
function WR_CreateConfigFrame()
    ConfigFrame()
    return WR_ConfigFrame
end

function WR_CreateTalentFrame(DM_List, CB_List, specName)
    return CreateTalentFrame(DM_List, CB_List, specName)
end

function WR_SetActiveTalentDropdowns(talentFrame)
    WR_SetActiveDropdowns(talentFrame)
end

-- 聊天提示模式切换（斜杠命令 /pigchat）
SLASH_PIGCHAT1 = "/pigchat"
SlashCmdList["PIGCHAT"] = function(msg)
    msg = strtrim(strlower(msg or ""))
    -- ★ 2026-11-11：除「关闭」外，设置聊天提示模式时顺带打开屏幕文字提示总闸，
    -- 避免总闸关闭导致 /pigchat 设了模式却看不到任何提示。
    if type(PigSet) == "table" and msg ~= "0" and msg ~= "off" then
        PigSet["ScreenTextNotice"] = true
        if type(WR_RefreshScreenTextCheckbox) == "function" then WR_RefreshScreenTextCheckbox() end
    end
    if msg == "0" or msg == "off" then
        PigSet["ChatNoticeMode"] = 0
        print("|cff00ff00[MKHelperForever]|r 开关提示已完全|cffff0000关闭|r。")
    elseif msg == "1" then
        PigSet["ChatNoticeMode"] = 1
        print("|cff00ff00[MKHelperForever]|r 开关提示现在只显示在|cffffd700默认聊天框|r。")
    elseif msg == "2" or msg == "on" then
        PigSet["ChatNoticeMode"] = 2
        print("|cff00ff00[MKHelperForever]|r 开关提示现在显示在|cff00ff00所有可见的聊天框|r。")
    else
        local current = PigSet["ChatNoticeMode"]
        if current == nil then current = 2 end
        if current == 2 then
            PigSet["ChatNoticeMode"] = 1
            print("|cff00ff00[MKHelperForever]|r 开关提示现在只显示在|cffffd700默认聊天框|r。")
        elseif current == 1 then
            PigSet["ChatNoticeMode"] = 0
            print("|cff00ff00[MKHelperForever]|r 开关提示已完全|cffff0000关闭|r。")
        else
            PigSet["ChatNoticeMode"] = 2
            print("|cff00ff00[MKHelperForever]|r 开关提示现在显示在|cff00ff00所有可见的聊天框|r。")
        end
        print("可用命令: /pigchat 0(关闭), /pigchat 1(默认窗口), /pigchat 2(全部可见窗口)")
    end
end
