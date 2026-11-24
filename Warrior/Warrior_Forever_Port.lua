-- ============================================================
-- Warrior_Forever_Port.lua  MMauto 战士专精移植层（仅 WARRIOR）
-- ------------------------------------------------------------
-- 只做四件事：
--   1. 距离三态：melee（5 码内）/ ranged（8~30 码）/ none，供三系共用；
--   2. 80 级技能本地 CD 记账（无限战斗中客户端 CD 是 secret）；
--   3. 光环确认窗：撕裂 / 破甲 / 毁灭打击 提示后 1.25 秒内不重复点亮；
--   4. 触发判定：猝死 / 血之气息 / 复仇！ / 盾牌格挡 / 姿态 / 怒气。
--
-- 不写 Core，不改其他职业，不注册任何 ZZ_TBC_* 全局。
-- 所有外部读取都走 pcall + Secret 检查；读不到按「未知」保守处理。
-- ============================================================

if WR_PlayerClass ~= "WARRIOR" then return end

WR_WarriorPort = WR_WarriorPort or {}
local P = WR_WarriorPort

local SPEC_PREFIX = {
    ["武器"] = "WQZ",
    ["狂怒"] = "KN",
    ["防护"] = "FZ",
}

local rangeCacheUnit, rangeCacheAt, rangeCacheMode = nil, 0, nil
local pendingAura = {}
local castSeen, failSeen = 0, 0

-- ============================================================
-- 80 级技能本地 CD（秒）
-- ------------------------------------------------------------
-- 只登记有 CD、且循环需要判断的技能；无 CD 填充技能不进表。
-- 本服读不到客户端 CD 时，靠 UNIT_SPELLCAST_SUCCEEDED 记账兜底。
-- ============================================================
P.CD = {
    ["利刃风暴"] = 90,
    ["碎裂投掷"] = 300,
    ["英勇投掷"] = 30,
    ["震荡波"] = 30,
    ["狂怒回复"] = 180,
    ["缴械"] = 60,
}

-- 施放失败后的静默秒数（默认 15）。碎裂投掷对无盾目标必失败，
-- 拉长到 60 秒，避免 5 分钟 CD 里反复尝试刷屏。
P.FAIL_SILENCE = {
    ["碎裂投掷"] = 60,
}

-- ============================================================
-- 安全读取
-- ============================================================

local function IsSecret(v)
    if type(WR_IsSecretValue) ~= "function" then return false end
    local ok, res = pcall(WR_IsSecretValue, v)
    return ok and res == true
end

local function SafeString(v)
    if type(v) ~= "string" or IsSecret(v) or v == "" then return nil end
    return v
end

local function Num(v, d)
    if IsSecret(v) then return d end
    local n = tonumber(v)
    if type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge then
        return n
    end
    return d
end

function P.Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return nil end
    if IsSecret(a) then return nil end
    return a, b, c
end

-- ============================================================
-- 单位状态
-- ============================================================

function P.GUID(unit)
    return SafeString(P.Safe(UnitGUID, unit or "target"))
end

function P.Exists(unit)
    return P.Safe(UnitExists, unit) == true
end

function P.Dead(unit)
    if type(UnitIsDeadOrGhost) == "function" then
        if P.Safe(UnitIsDeadOrGhost, unit) == true then return true end
    end
    if type(UnitIsDead) == "function" then
        if P.Safe(UnitIsDead, unit) == true then return true end
    end
    return false
end

function P.CanAttack(unit)
    return P.Safe(UnitCanAttack, "player", unit) == true
end

function P.TargetValid(unit)
    unit = unit or "target"
    if not P.Exists(unit) then return false end
    if not P.CanAttack(unit) then return false end
    if P.Dead(unit) then return false end
    return true
end

function P.InCombat(unit)
    return P.Safe(UnitAffectingCombat, unit or "player") == true
end

function P.Moving()
    return P.Safe(WR_PlayerMove) == true
end

function P.Mounted()
    if type(IsMounted) == "function" and P.Safe(IsMounted) == true then return true end
    if type(UnitInVehicle) == "function" and P.Safe(UnitInVehicle, "player") == true then return true end
    return false
end

function P.HpPct(unit)
    if type(WR_GetUnitHP) == "function" then
        local v = P.Safe(WR_GetUnitHP, unit or "player")
        if type(v) == "number" then return v end
    end
    if type(UnitHealth) == "function" and type(UnitHealthMax) == "function" then
        local hp = P.Safe(UnitHealth, unit or "player")
        local max = P.Safe(UnitHealthMax, unit or "player")
        if type(hp) == "number" and type(max) == "number" and max > 0 then return hp / max end
    end
    return nil
end

-- 战士资源是怒气（power type 1）
function P.Rage()
    local v = P.Safe(UnitPower, "player", 1)
    return Num(v, 0)
end

-- 姿态：1 战斗 / 2 防御 / 3 狂暴 / 0 未知
function P.Stance()
    if type(GetShapeshiftForm) == "function" then
        local ok, form = pcall(GetShapeshiftForm)
        if ok and type(form) == "number" and form > 0 then
            if type(GetShapeshiftFormInfo) == "function" then
                local ok2, _, _, _, spellID = pcall(GetShapeshiftFormInfo, form)
                if ok2 and spellID then
                    local ok3, name = pcall(GetSpellInfo, spellID)
                    if ok3 and type(name) == "string" then
                        if name == "战斗姿态" then return 1 end
                        if name == "防御姿态" then return 2 end
                        if name == "狂暴姿态" then return 3 end
                    end
                end
            end
            return form
        end
    end
    if type(WR_GetUnitBuffTime) == "function" then
        if Num(P.Safe(WR_GetUnitBuffTime, "player", "防御姿态"), 0) > 0 then return 2 end
        if Num(P.Safe(WR_GetUnitBuffTime, "player", "战斗姿态"), 0) > 0 then return 1 end
        if Num(P.Safe(WR_GetUnitBuffTime, "player", "狂暴姿态"), 0) > 0 then return 3 end
    end
    return 0
end

-- ============================================================
-- 光环读取
-- ============================================================

function P.BuffLeft(name, unit)
    if type(WR_GetUnitBuffTime) ~= "function" then return 0 end
    return Num(P.Safe(WR_GetUnitBuffTime, unit or "player", name), 0)
end

function P.DebuffLeft(name, unit)
    if type(WR_GetUnitDebuffTime) ~= "function" then return 0 end
    return Num(P.Safe(WR_GetUnitDebuffTime, unit or "target", name), 0)
end

function P.BuffAny(list, unit)
    if type(list) ~= "table" then return false end
    for i = 1, #list do
        if P.BuffLeft(list[i], unit) > 0 then return true end
    end
    return false
end

function P.DebuffAny(list, unit)
    if type(list) ~= "table" then return false end
    for i = 1, #list do
        if P.DebuffLeft(list[i], unit) > 0 then return true end
    end
    return false
end

-- 80 级 / 天赋触发 buff（中英双名）
P.SUDDEN_DEATH_BUFFS = { "猝死", "Sudden Death" }
P.BLOODSURGE_BUFFS = { "血之气息", "Bloodsurge" }
P.REVENGE_BUFFS = { "复仇！", "复仇!", "Revenge!" }
P.SHIELD_BLOCK_BUFFS = { "盾牌格挡", "Shield Block" }
P.REND_DEBUFFS = { "撕裂", "Rend" }
P.SUNDER_DEBUFFS = { "破甲攻击", "破甲", "Sunder Armor" }

function P.HasSuddenDeath()
    return P.BuffAny(P.SUDDEN_DEATH_BUFFS, "player")
end

function P.HasBloodsurge()
    return P.BuffAny(P.BLOODSURGE_BUFFS, "player")
end

function P.HasRevengeProc()
    return P.BuffAny(P.REVENGE_BUFFS, "player")
end

function P.HasShieldBlock()
    return P.BuffAny(P.SHIELD_BLOCK_BUFFS, "player")
end

function P.RendOn(unit)
    return P.DebuffAny(P.REND_DEBUFFS, unit or "target")
end

function P.SunderOn(unit)
    return P.DebuffAny(P.SUNDER_DEBUFFS, unit or "target")
end

-- ============================================================
-- 距离三态
-- ============================================================

function P.RangeAnswer(spell, spellID, unit)
    unit = unit or "target"
    if not P.Exists(unit) then return false end
    if type(IsSpellInRange) == "function" then
        local ok, res = pcall(IsSpellInRange, spell, unit)
        if ok then
            if res == true or res == 1 then return true end
            if res == false or res == 0 then return false end
        end
    end
    if C_Spell and type(C_Spell.IsSpellInRange) == "function" then
        local key = spellID
        if key == nil and type(WR_ResolveSpellID) == "function" then
            local okID, sid = pcall(WR_ResolveSpellID, spell)
            if okID and type(sid) == "number" and sid > 0 then key = sid end
        end
        local ok, res = pcall(C_Spell.IsSpellInRange, key or spell, unit)
        if ok then
            if res == true or res == 1 then return true end
            if res == false or res == 0 then return false end
        end
    end
    return nil
end

function P.SpellKnown(spell)
    if type(WR_Forever_IsSpellKnown) == "function" then
        local ok, v = pcall(WR_Forever_IsSpellKnown, spell)
        if ok and v == true then return true end
    end
    if type(WR_ResolveSpellID) == "function" then
        local ok, sid = pcall(WR_ResolveSpellID, spell)
        if ok and sid ~= nil then return true end
    end
    return false
end

function P.Usable(spell)
    if not P.SpellKnown(spell) then return false end
    if type(WR_SpellUsable) == "function" then
        local ok, v = pcall(WR_SpellUsable, spell, true)
        if ok then return v == true end
    end
    return true
end

-- 近战 5 码；英勇投掷 8~30 码；其余 none。
local MELEE_SPELL, MELEE_ID = "破甲攻击", 11597
local RANGED_SPELL, RANGED_ID = "英勇投掷", 57755

function P.RangeMode(unit)
    unit = unit or "target"
    if not P.TargetValid(unit) then return "none" end

    local now = GetTime()
    if rangeCacheUnit == unit and rangeCacheMode and (now - rangeCacheAt) < 0.05 then
        return rangeCacheMode
    end

    local mode
    local dist = Num(TargetRange, nil)
    if dist == nil then
        dist = Num(P.Safe(WR_UnitRange, unit), nil)
    end
    if dist ~= nil then
        if dist <= 5 then
            mode = "melee"
        elseif dist >= 8 and dist <= 30 then
            mode = "ranged"
        else
            mode = "none"
        end
    else
        local near = P.RangeAnswer(MELEE_SPELL, MELEE_ID, unit)
        if near == true then
            mode = "melee"
        else
            local far = P.RangeAnswer(RANGED_SPELL, RANGED_ID, unit)
            if far == true then mode = "ranged" else mode = "none" end
        end
    end

    rangeCacheUnit, rangeCacheAt, rangeCacheMode = unit, now, mode
    return mode
end

-- ============================================================
-- 施法回执 / 本地 CD
-- ============================================================

local function CastName(v)
    if IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    if type(WR_Forever_NormalizeSpellKey) == "function" then
        local ok, base = pcall(WR_Forever_NormalizeSpellKey, v)
        if ok and type(base) == "string" and base ~= "" then return base end
    end
    local s = string.gsub(v, "%s*（等级%s*%d+）%s*$", "")
    if s == v then s = string.gsub(v, "%s*%(等级%s*%d+%)%s*$", "") end
    return s
end

P.CastAt = P.CastAt or {}

function P.NoteCast(name, at)
    local nm = CastName(name)
    if nm and P.CD[nm] ~= nil then
        P.CastAt[nm] = tonumber(at) or GetTime()
    end
end

function P.Sync()
    local c = WR_Forever_LastPlayerCast
    if type(c) == "table" then
        local t = Num(c.time, 0)
        if t > castSeen then
            castSeen = t
            P.NoteCast(c.spellName, t)
        end
    end
    local f = WR_Forever_LastPlayerCastFailed
    if type(f) == "table" then
        local t = Num(f.time, 0)
        if t > failSeen then
            failSeen = t
        end
    end
end

function P.Ready(spell)
    local cd = P.CD[spell]
    if not cd or cd <= 0 then return true end
    P.Sync()
    -- 客户端拒绝过（无盾可碎 / 目标无武器 / 免疫）：本地静默 15 秒再试，
    -- 否则失败的 80 级技能会每 0.3 秒重新点亮提示。
    if P.FailedRecently(spell, P.FAIL_SILENCE[spell] or 15) then return false end
    -- 客户端能读到冷却时（登录时技能已在转），直接按客户端冷却拦一次。
    if type(WR_SpellCooldownInfo) == "function" then
        local ok, start, dur = pcall(WR_SpellCooldownInfo, spell)
        if ok then
            local s, d = Num(start, 0), Num(dur, 0)
            if d > 0 and (s + d) > (GetTime() + 0.2) then return false end
        end
    end
    local castAt = P.CastAt[spell]
    if castAt then
        return (GetTime() - castAt) >= cd
    end
    return true
end

function P.FailedRecently(spell, seconds)
    local f = WR_Forever_LastPlayerCastFailed
    if type(f) ~= "table" then return false end
    local nm = CastName(f.spellName)
    if nm ~= spell then return false end
    local t = Num(f.time, 0)
    if t <= 0 then return false end
    return (GetTime() - t) <= (tonumber(seconds) or 15)
end

function P.CastWithin(spell, seconds)
    P.Sync()
    local castAt = P.CastAt[spell]
    if not castAt then return false end
    return (GetTime() - castAt) <= (tonumber(seconds) or 2)
end

-- ============================================================
-- 光环确认窗
-- ============================================================

function P.KeyFor(spec, kind)
    return tostring(spec or "") .. ":" .. tostring(kind or "")
end

function P.AuraPending(spec, kind, spell, slot, checkFn)
    local key = P.KeyFor(spec, kind)
    local st = pendingAura[key]
    if not st then return false end

    local now = GetTime()
    local guid = P.GUID("target")
    if now >= st.expireAt
       or (st.guid ~= nil and (guid == nil or guid ~= st.guid)) then
        pendingAura[key] = nil
        return false
    end

    local landed = false
    if type(checkFn) == "function" then
        local ok, v = pcall(checkFn)
        landed = ok and v == true
    else
        landed = P.DebuffLeft(st.spell or spell, "target") > 0
    end
    if landed then
        pendingAura[key] = nil
        return false
    end

    if type(WR_HideSkillColorSlot) == "function" then
        pcall(WR_HideSkillColorSlot, st.spell or spell, st.slot or slot)
    end
    return true
end

function P.NoteAura(spec, kind, spell, slot, seconds)
    if not spell or not slot then return end
    pendingAura[P.KeyFor(spec, kind)] = {
        guid = P.GUID("target"),
        expireAt = GetTime() + (tonumber(seconds) or 1.25),
        spell = spell,
        slot = slot,
    }
end

function P.ClearAura(spec, kind)
    pendingAura[P.KeyFor(spec, kind)] = nil
end

-- ============================================================
-- 配置读取
-- ============================================================

function P.Prefix(spec)
    return SPEC_PREFIX[spec] or "WQZ"
end

function P.On(spec, key, default)
    if type(PigSet) ~= "table" then return default == true end
    local v = PigSet[P.Prefix(spec) .. "_" .. tostring(key or "")]
    if v == nil then return default == true end
    return v == true or v == 1
end

function P.Val(spec, key, default)
    if type(PigSet) ~= "table" then return default end
    return Num(PigSet[P.Prefix(spec) .. "_" .. tostring(key or "")], default)
end

function P.Show(spell, slot)
    if type(WR_ColorFrame_ShowSkill) ~= "function" then return false end
    local ok, v = pcall(WR_ColorFrame_ShowSkill, spell, slot)
    return ok and v == true
end

function P.Reset()
    rangeCacheUnit, rangeCacheAt, rangeCacheMode = nil, 0, nil
    pendingAura = {}
    P.CastAt = {}
    castSeen, failSeen = 0, 0
end

-- ============================================================
-- 事件：回执记账 / 换目标清缓存
-- ============================================================

if type(CreateFrame) == "function" then
    local f = CreateFrame("Frame")
    if f and f.RegisterEvent then
        pcall(f.RegisterEvent, f, "UNIT_SPELLCAST_SUCCEEDED")
        pcall(f.RegisterEvent, f, "PLAYER_TARGET_CHANGED")
        pcall(f.RegisterEvent, f, "PLAYER_ENTERING_WORLD")
        pcall(f.RegisterEvent, f, "PLAYER_DEAD")
        if f.SetScript then
            f:SetScript("OnEvent", function(_, event, unit, _, spellID, spellName)
                if event == "UNIT_SPELLCAST_SUCCEEDED" then
                    if unit == "player" then P.NoteCast(spellName, GetTime()) end
                elseif event == "PLAYER_TARGET_CHANGED" then
                    rangeCacheUnit, rangeCacheAt, rangeCacheMode = nil, 0, nil
                    pendingAura = {}
                elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_DEAD" then
                    P.Reset()
                end
            end)
        end
    end
end

-- ============================================================
-- 调试：/warprt
-- ============================================================

SLASH_WARRIORPORT1 = "/warprt"
SlashCmdList["WARRIORPORT"] = function()
    P.Sync()
    local spec = "武器"
    if type(WR_GetMyTalent) == "function" then
        local ok, v = pcall(WR_GetMyTalent)
        if ok and type(v) == "string" then spec = v end
    end
    local stance = P.Stance()
    local stanceName = (stance == 1 and "战斗") or (stance == 2 and "防御") or (stance == 3 and "狂暴") or "未知"
    print("|cffC79C6E[WarriorPort]|r 专精=" .. spec
        .. " 姿态=" .. stanceName
        .. " 距离=" .. P.RangeMode("target")
        .. " 目标=" .. (P.TargetValid("target") and "有效" or "无"))
    print("  怒气=" .. string.format("%.0f", P.Rage())
        .. " 血量=" .. (P.HpPct("player") and string.format("%.0f%%", P.HpPct("player") * 100) or "?"))
    print("  猝死=" .. (P.HasSuddenDeath() and "是" or "否")
        .. " 血之气息=" .. (P.HasBloodsurge() and "是" or "否")
        .. " 复仇触发=" .. (P.HasRevengeProc() and "是" or "否")
        .. " 盾牌格挡=" .. (P.HasShieldBlock() and "在" or "无"))
    print("  撕裂=" .. (P.RendOn("target") and "在" or "无")
        .. " 破甲=" .. (P.SunderOn("target") and "在" or "无"))
    local cds = { "利刃风暴", "碎裂投掷", "英勇投掷", "震荡波", "狂怒回复", "缴械" }
    local parts = {}
    for i = 1, #cds do
        local left = 0
        if not P.Ready(cds[i]) then
            local castAt = P.CastAt[cds[i]] or 0
            left = math.max(0, P.CD[cds[i]] - (GetTime() - castAt))
        end
        parts[#parts + 1] = cds[i] .. "=" .. string.format("%.0f", left)
    end
    print("  80级CD: " .. table.concat(parts, "  "))
end
