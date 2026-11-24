-- ============================================================
-- Mage_Forever_Port.lua  MMauto 法师专精移植层（仅 MAGE）
-- ------------------------------------------------------------
-- 只做四件事：
--   1. 距离三态：melee（10 码内）/ ranged（35 码内）/ none，供三系共用；
--   2. 施法回执：读 WR_Forever_LastPlayerCast，记录最近一次成功/失败施法；
--   3. 光环确认窗：活动炸弹 / 寒冰指 / 法术连击 提示后 1.25 秒内不重复点亮；
--   4. 触发判定：法术连击 / 寒冰指 / 飞弹速射 / 冻结目标 / 水元素存活。
--
-- 不写 Core，不改其他职业，不注册任何 ZZ_TBC_* 全局。
-- 所有外部读取都走 pcall + Secret 检查；读不到按「未知」保守处理。
-- ============================================================

if WR_PlayerClass ~= "MAGE" then return end

WR_MagePort = WR_MagePort or {}
local P = WR_MagePort

local SPEC_PREFIX = {
    ["奥术"] = "AF",
    ["火焰"] = "HY",
    ["冰霜"] = "BF",
}

-- 距离三态缓存：同一 tick / 50ms 内多次询问只探测一次。
local rangeCacheUnit, rangeCacheAt, rangeCacheMode = nil, 0, nil

-- 光环确认窗：key = spec .. ":" .. kind
local pendingAura = {}

-- 施法回执游标
local lastCastSeen, lastCastName, lastCastAt = 0, nil, 0
local lastFailSeen, lastFailName, lastFailAt = 0, nil, 0

-- ============================================================
-- 安全读取
-- ============================================================

local function IsSecret(v)
    if type(WR_IsSecretValue) ~= "function" then return false end
    local ok, res = pcall(WR_IsSecretValue, v)
    return ok and res == true
end

local function SafeString(v)
    if type(v) ~= "string" or IsSecret(v) then return nil end
    if v == "" then return nil end
    return v
end

local function SafeBool(v)
    if IsSecret(v) then return nil end
    if v == true or v == 1 then return true end
    if v == false or v == 0 then return false end
    return nil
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
    local guid = P.Safe(UnitGUID, unit or "target")
    return SafeString(guid)
end

function P.Exists(unit)
    local v = P.Safe(UnitExists, unit)
    return v == true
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
    if type(WR_PlayerMove) ~= "function" then return false end
    return P.Safe(WR_PlayerMove) == true
end

function P.Casting()
    if type(WR_SafeCastingName) == "function" then
        local v = P.Safe(WR_SafeCastingName, "player")
        if type(v) == "string" and v ~= "" then return true end
    end
    if type(UnitCastingInfo) == "function" then
        local v = P.Safe(UnitCastingInfo, "player")
        if type(v) == "string" and v ~= "" then return true end
    end
    return false
end

function P.Channeling()
    if type(WR_SafeChannelName) == "function" then
        local v = P.Safe(WR_SafeChannelName, "player")
        if type(v) == "string" and v ~= "" then return true end
    end
    if type(UnitChannelInfo) == "function" then
        local v = P.Safe(UnitChannelInfo, "player")
        if type(v) == "string" and v ~= "" then return true end
    end
    return false
end

function P.Busy()
    return P.Casting() or P.Channeling()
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
        if type(hp) == "number" and type(max) == "number" and max > 0 then
            return hp / max
        end
    end
    return nil
end

function P.MpPct(unit)
    if type(WR_GetUnitMP) == "function" then
        local v = P.Safe(WR_GetUnitMP, unit or "player")
        if type(v) == "number" then return v end
    end
    if type(UnitPower) == "function" and type(UnitPowerMax) == "function" then
        local mp = P.Safe(UnitPower, unit or "player", 0)
        local max = P.Safe(UnitPowerMax, unit or "player", 0)
        if type(mp) == "number" and type(max) == "number" and max > 0 then
            return mp / max
        end
    end
    return nil
end

function P.PetAlive()
    if not P.Exists("pet") then return false end
    if P.Dead("pet") then return false end
    if type(WR_GetUnitHP) == "function" then
        local hp = P.Safe(WR_GetUnitHP, "pet")
        if type(hp) == "number" and hp <= 0 then return false end
    end
    return true
end

-- ============================================================
-- 光环读取
-- ============================================================

function P.BuffLeft(name, unit)
    if type(WR_GetUnitBuffTime) ~= "function" then return 0 end
    local v = P.Safe(WR_GetUnitBuffTime, unit or "player", name)
    return Num(v, 0)
end

function P.DebuffLeft(name, unit)
    if type(WR_GetUnitDebuffTime) ~= "function" then return 0 end
    local v = P.Safe(WR_GetUnitDebuffTime, unit or "target", name)
    return Num(v, 0)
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

-- 触发类 buff：名字按本服 / 3.3.5 两套别名并查
P.HOT_STREAK_BUFFS = { "法术连击", "Hot Streak" }
P.FINGERS_BUFFS = { "寒冰指", "冰霜之指", "Fingers of Frost" }
P.MISSILE_BUFFS = { "飞弹连射", "奥术飞弹速射", "飞弹速射", "Missile Barrage" }
P.FROZEN_DEBUFFS = { "冰霜新星", "冰冻", "深度冻结", "Frozen" }
P.BOMB_DEBUFFS = { "活动炸弹", "活体炸弹", "Living Bomb" }

function P.HasHotStreak()
    return P.BuffAny(P.HOT_STREAK_BUFFS, "player")
end

function P.HasFingersOfFrost()
    return P.BuffAny(P.FINGERS_BUFFS, "player")
end

function P.HasMissileBarrage()
    return P.BuffAny(P.MISSILE_BUFFS, "player")
end

function P.FrozenTarget(unit)
    return P.DebuffAny(P.FROZEN_DEBUFFS, unit or "target")
end

function P.BombOn(unit)
    return P.DebuffAny(P.BOMB_DEBUFFS, unit or "target")
end

-- ============================================================
-- 距离三态
-- ============================================================

-- 单个技能的距离答案：true 可达 / false 不可达 / nil 无答案。
function P.RangeAnswer(spell, spellID, unit)
    unit = unit or "target"
    if not P.Exists(unit) then return false end

    if type(IsSpellInRange) == "function" then
        local ok, res = pcall(IsSpellInRange, spell, unit)
        if ok then
            local b = SafeBool(res)
            if b ~= nil then return b end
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
            local b = SafeBool(res)
            if b ~= nil then return b end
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

-- 法师近战圈：冰霜新星 / 冲击波 / 冰锥术 的有效距离。
-- 远程圈：寒冰箭 33 码、火球术 35 码，统一按 35 码上限。
local MELEE_SPELL, MELEE_ID = "冰霜新星", 865
local RANGED_SPELL, RANGED_ID = "寒冰箭", 116

function P.RangeMode(unit)
    unit = unit or "target"
    if not P.TargetValid(unit) then return "none" end

    local now = GetTime()
    if rangeCacheUnit == unit and rangeCacheMode and (now - rangeCacheAt) < 0.05 then
        return rangeCacheMode
    end

    local mode
    local far = P.RangeAnswer(RANGED_SPELL, RANGED_ID, unit)
    if far == true then
        mode = "ranged"
    elseif far == false then
        local near = P.RangeAnswer(MELEE_SPELL, MELEE_ID, unit)
        if near == true then
            mode = "melee"
        elseif near == false then
            mode = "none"
        else
            local dist = Num(TargetRange, nil)
            if dist == nil then
                dist = Num(WR_UnitRange and P.Safe(WR_UnitRange, unit), nil)
            end
            if dist == nil then
                mode = "none"
            elseif dist <= 10 then
                mode = "melee"
            elseif dist <= 35 then
                mode = "ranged"
            else
                mode = "none"
            end
        end
    else
        local dist = Num(TargetRange, nil)
        if dist == nil then
            dist = Num(WR_UnitRange and P.Safe(WR_UnitRange, unit), nil)
        end
        if dist == nil then
            mode = "none"
        elseif dist <= 10 then
            mode = "melee"
        elseif dist <= 35 then
            mode = "ranged"
        else
            mode = "none"
        end
    end

    rangeCacheUnit, rangeCacheAt, rangeCacheMode = unit, now, mode
    return mode
end

-- 读条技能距离硬门：明确不可达就不提示。
function P.SpellReach(spell, spellID, unit)
    return P.RangeAnswer(spell, spellID, unit or "target") ~= false
end

-- ============================================================
-- 施法回执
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

-- 每 tick 调一次：把 Core 的回执搬进本地游标。
function P.Sync()
    local c = WR_Forever_LastPlayerCast
    if type(c) == "table" then
        local t = Num(c.time, 0)
        if t > lastCastSeen then
            lastCastSeen = t
            local nm = CastName(c.spellName)
            if nm then
                lastCastName, lastCastAt = nm, t
            end
        end
    end

    local f = WR_Forever_LastPlayerCastFailed
    if type(f) == "table" then
        local t = Num(f.time, 0)
        if t > lastFailSeen then
            lastFailSeen = t
            local nm = CastName(f.spellName)
            if nm then
                lastFailName, lastFailAt = nm, t
            end
        end
    end
end

function P.LastCast()
    P.Sync()
    return lastCastName, lastCastAt
end

function P.LastFailedCast()
    P.Sync()
    return lastFailName, lastFailAt
end

-- 施放后 N 秒内视为「刚放过」：用于活动炸弹 / 寒冰指这类本地记账。
function P.CastWithin(spell, seconds)
    P.Sync()
    if lastCastName ~= spell then return false end
    local win = tonumber(seconds) or 2
    return (GetTime() - lastCastAt) <= win
end

function P.FailedWithin(spell, seconds)
    P.Sync()
    if lastFailName ~= spell then return false end
    local win = tonumber(seconds) or 1
    return (GetTime() - lastFailAt) <= win
end

-- ============================================================
-- 光环确认窗
-- ============================================================

function P.KeyFor(spec, kind)
    return tostring(spec or "") .. ":" .. tostring(kind or "")
end

-- 推荐后 1.25 秒内：光环没出现就熄灭该技能槽并让出本轮，
-- 避免 AHK 每 40ms 重复按同一个必败技能。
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
        landed = P.BuffLeft(st.spell or spell, "player") > 0
              or P.DebuffLeft(st.spell or spell, "target") > 0
    end
    if landed then
        pendingAura[key] = nil
        return false
    end

    local hideName = st.spell or spell
    local hideSlot = st.slot or slot
    if hideName and hideSlot and type(WR_HideSkillColorSlot) == "function" then
        pcall(WR_HideSkillColorSlot, hideName, hideSlot)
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
    return SPEC_PREFIX[spec] or "AF"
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

-- ============================================================
-- 显示 / 重置
-- ============================================================

function P.Show(spell, slot)
    if type(WR_ColorFrame_ShowSkill) ~= "function" then return false end
    local ok, v = pcall(WR_ColorFrame_ShowSkill, spell, slot)
    return ok and v == true
end

function P.Reset()
    rangeCacheUnit, rangeCacheAt, rangeCacheMode = nil, 0, nil
    pendingAura = {}
    lastCastSeen, lastCastName, lastCastAt = 0, nil, 0
    lastFailSeen, lastFailName, lastFailAt = 0, nil, 0
end

-- ============================================================
-- 事件：换目标 / 进世界 / 死亡 → 清缓存，避免旧结论套新目标
-- ============================================================

if type(CreateFrame) == "function" then
    local f = CreateFrame("Frame")
    if f and f.RegisterEvent then
        pcall(f.RegisterEvent, f, "PLAYER_TARGET_CHANGED")
        pcall(f.RegisterEvent, f, "PLAYER_ENTERING_WORLD")
        pcall(f.RegisterEvent, f, "PLAYER_DEAD")
        if f.SetScript then
            f:SetScript("OnEvent", function(_, event)
                if event == "PLAYER_TARGET_CHANGED" then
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
-- 调试：/mageprt
-- ============================================================

SLASH_MAGEPORT1 = "/mageprt"
SlashCmdList["MAGEPORT"] = function()
    P.Sync()
    local spec = "奥术"
    if type(WR_GetMyTalent) == "function" then
        local ok, v = pcall(WR_GetMyTalent)
        if ok and type(v) == "string" then spec = v end
    end
    local hp = P.HpPct("player")
    local mp = P.MpPct("player")
    print("|cff69CCF0[MagePort]|r 专精=" .. spec
        .. " 距离=" .. P.RangeMode("target")
        .. " 目标=" .. (P.TargetValid("target") and "有效" or "无"))
    print("  血量=" .. (hp and string.format("%.0f%%", hp * 100) or "?")
        .. " 蓝量=" .. (mp and string.format("%.0f%%", mp * 100) or "?"))
    print("  法术连击=" .. (P.HasHotStreak() and "是" or "否")
        .. " 寒冰指=" .. (P.HasFingersOfFrost() and "是" or "否")
        .. " 飞弹速射=" .. (P.HasMissileBarrage() and "是" or "否"))
    print("  目标冻结=" .. (P.FrozenTarget("target") and "是" or "否")
        .. " 活动炸弹=" .. (P.BombOn("target") and "在" or "无")
        .. " 水元素=" .. (P.PetAlive() and "在" or "无"))
    print("  最近成功=" .. tostring(lastCastName or "无")
        .. " 最近失败=" .. tostring(lastFailName or "无"))
end
