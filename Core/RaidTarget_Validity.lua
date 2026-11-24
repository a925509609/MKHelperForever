-- ============================================================
-- RaidTarget_Validity.lua
-- 功能：判断团队中每个成员的目标是否有效（可攻击、在战斗中、非黑名单等）
--       结果存储在全局变量 raidmubiao[i] 中
-- ============================================================

for i = 1, 25 do
    _G["raidmubiao" .. i] = false
end

-- ★ 性能优化（团本）：缓存每个成员目标的昂贵判定结果，避免每 tick 全量扫描光环
--   memberState[i] = { guid=上次目标GUID, skip=上次 ShouldSkipTarget 结果, lastScan=上次光环扫描时间 }
--   原实现每 0.1s 对 25 个成员各做一次 ShouldSkipTarget（最多 40×3 次 UnitBuff/UnitDebuff 扫描），
--   在 25 人团本下约等于 3 万次/秒的 Unit API 调用。改为：便宜字段每 tick 算，
--   昂贵的光环/黑名单扫描仅在「目标 GUID 变化」或「每隔 AURA_RESCAN_INTERVAL 秒」时执行。
local memberState = {}
for i = 1, 25 do
    memberState[i] = { guid = nil, skip = false, lastScan = 0 }
end

-- 重新扫描光环/黑名单的最大间隔（秒）。光环不会每帧变化，0.5s 对目标选择足够。
local AURA_RESCAN_INTERVAL = 0.5

-- ★ 黑名单（完全排除的目标）
local EXCLUDED_MOBS = {
    ["维扎克斯将军"] = true,
    ["萨隆邪铁畸体"] = true,
    ["坍缩星"] = true,
    ["萨隆邪铁蒸汽"] = true,
    ["有生命的星座"] = true,
    ["暗物质"] = true,
    ["小软泥怪"] = true,
    ["大软泥怪"] = true,
    ["动力炸弹"] = true,
    ["黑暗之核"] = true,
    ["寒冰之墓"] = true,
    ["食尸鬼苦工"] = true,
    ["蹒跚的血僵尸"] = true,
    ["弗蕾亚"] = true,
    ["黑暗邪使艾蒂丝"] = true,
    ["光明邪使菲奥拉"] = true,
    ["瓦拉纳王子"] = true,
    ["塔达拉姆王子"] = true,
    ["凯雷塞斯王子"] = true,
    ["卑劣的灵魂"] = true,
    ["达尔纳文"] = true,
    ["巫妖王"] = true,
}

-- ★ 目标带有这些buff时跳过
local SKIP_IF_HAS_BUFF = {
    ["玄秘遮蔽"] = true,
    ["暗影屏障"] = true,
}

-- ★ 目标带有这些debuff时跳过
local SKIP_IF_HAS_DEBUFF = {
    ["统御心灵"] = true,
}

-- ★ secret 安全读取：12.x 受限内容里 UnitName/UnitGUID/UnitBuff 返回值可能是
--   secret string，直接做表键索引会抛 "attempt to index a table that cannot be
--   indexed with secret keys"，直接比较也可能抛 "attempt to compare secret
--   string"。这里统一降级为 nil，调用方按「读不到」保守处理。
local function IsSecretValue(v)
    if type(WR_IsSecretValue) == "function" then
        local ok, secret = pcall(WR_IsSecretValue, v)
        return ok and secret == true
    end
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, v)
        return ok and secret == true
    end
    return false
end

local function SafeUnitName(unit)
    if type(WR_SafeUnitName) == "function" then
        local ok, name = pcall(WR_SafeUnitName, unit)
        if ok and type(name) == "string" then return name end
        return nil
    end
    local ok, name = pcall(UnitName, unit)
    if not ok or IsSecretValue(name) then return nil end
    if type(name) ~= "string" then return nil end
    return name
end

local function SafeUnitGUID(unit)
    if type(WR_SafeUnitGUID) == "function" then
        local ok, guid = pcall(WR_SafeUnitGUID, unit)
        if ok and type(guid) == "string" then return guid end
        return nil
    end
    local ok, guid = pcall(UnitGUID, unit)
    if not ok or IsSecretValue(guid) then return nil end
    if type(guid) ~= "string" then return nil end
    return guid
end

local function SafeBool(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or IsSecretValue(v) then return nil end
    if type(v) ~= "boolean" then return nil end
    return v
end

local function SafeAuraName(v)
    if IsSecretValue(v) then return nil end
    if type(v) ~= "string" then return nil end
    return v
end

-- ★ 检查目标是否带有指定buff
local function HasBuff(unit, buffName)
    for i = 1, 40 do
        local raw = UnitBuff(unit, i)
        if IsSecretValue(raw) then
            -- 名字读不到时不能拿它做比较；按「未知」处理，不据此跳过目标。
            return false
        end
        if raw == nil then break end
        local name = SafeAuraName(raw)
        if name == buffName then return true end
    end
    return false
end

-- ★ 检查目标是否带有指定debuff
local function HasDebuff(unit, debuffName)
    for i = 1, 40 do
        local raw = UnitDebuff(unit, i)
        if IsSecretValue(raw) then
            return false
        end
        if raw == nil then break end
        local name = SafeAuraName(raw)
        if name == debuffName then return true end
    end
    return false
end

-- ★ 判断是否应跳过该目标（昂贵：含最多 40×N 次光环扫描）
local function ShouldSkipTarget(unit)
    local targetName = SafeUnitName(unit)

    -- 黑名单（名字是 secret 时跳过此层，继续用血量等可读条件判断）
    if targetName ~= nil and EXCLUDED_MOBS[targetName] then
        return true
    end

    -- 检查buff
    for buffName, _ in pairs(SKIP_IF_HAS_BUFF) do
        if HasBuff(unit, buffName) then
            return true
        end
    end

    -- 检查debuff
    for debuffName, _ in pairs(SKIP_IF_HAS_DEBUFF) do
        if HasDebuff(unit, debuffName) then
            return true
        end
    end

    -- 瓦格里暗影戒卫者：血量低于50%时跳过（名字 secret 时不做这条）
    if targetName == "瓦格里暗影戒卫者" then
        local currentHP = WR_SafeNumber(UnitHealth(unit), WR_SafeNumber(UnitHealthMax(unit), 1))
        local maxHP = WR_SafeNumber(UnitHealthMax(unit), 1)
        if maxHP > 0 and (currentHP / maxHP * 100) < 50 then
            return true
        end
    end

    -- 血量低于25%时跳过（防止抢击杀）
    do
        local currentHP = WR_SafeNumber(UnitHealth(unit), WR_SafeNumber(UnitHealthMax(unit), 1))
        local maxHP = WR_SafeNumber(UnitHealthMax(unit), 1)
        if maxHP > 0 and (currentHP / maxHP * 100) < 25 then
            return true
        end
    end

    -- 血量少于80000时跳过
    if WR_SafeNumber(UnitHealth(unit), WR_SafeNumber(UnitHealthMax(unit), 1)) < 80000 then
        return true
    end

    return false
end

-- ★ 更新所有团队目标的有效性
local function UpdateRaidTargets()
    local now = GetTime()
    local inRaid = SafeBool(IsInRaid)
    local n = 0
    if inRaid == true then
        n = WR_SafeNumber(GetNumGroupMembers(), 0)
        if type(n) ~= "number" then n = 0 end
        if n > 25 then n = 25 end
    end
    for i = 1, n do
        local targetUnit = "raid" .. i .. "target"
        local st = memberState[i]
        if SafeBool(UnitExists, targetUnit) == true then
            -- 便宜字段：每 tick 都算，开销可忽略（约 3 次 Unit 调用/成员）。
            -- secret 布尔一律当「未知」→ 不标记有效，避免误选目标。
            local canAttack = SafeBool(UnitCanAttack, "player", targetUnit)
            local isEnemy = SafeBool(UnitIsEnemy, "player", targetUnit)
            local inCombat = SafeBool(UnitAffectingCombat, targetUnit)
            local baseValid = canAttack == true and isEnemy == true and inCombat == true
            if not baseValid then
                _G["raidmubiao" .. i] = false
                st.guid = SafeUnitGUID(targetUnit)   -- 记录以便检测目标变化
            else
                -- 基础有效，需做昂贵的黑名单/光环检查（仅在目标变化或达到重扫间隔时）
                local guid = SafeUnitGUID(targetUnit)
                local guidChanged = guid ~= nil and st.guid ~= nil and guid ~= st.guid
                if guidChanged or (now - st.lastScan >= AURA_RESCAN_INTERVAL) then
                    st.skip = ShouldSkipTarget(targetUnit)
                    st.guid = guid
                    st.lastScan = now
                end
                _G["raidmubiao" .. i] = not st.skip
            end
        else
            if st.guid ~= nil then
                st.guid = nil
                st.lastScan = 0
            end
            _G["raidmubiao" .. i] = false
        end
    end
end

-- ★ 定时更新（每0.2秒，原0.1秒；目标选择无需 10Hz，半频即可明显降低团本开销）
local frame = CreateFrame("Frame")
frame.timer = 0
frame:SetScript("OnUpdate", function(self, elapsed)
    self.timer = self.timer + elapsed
    if self.timer >= 0.2 then
        UpdateRaidTargets()
        self.timer = 0
    end
end)
