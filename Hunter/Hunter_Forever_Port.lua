-- ============================================================
-- Hunter_Forever_Port.lua  MMauto 猎人专精移植层（仅 HUNTER）
-- ------------------------------------------------------------
-- 只做四件事：
--   1. 距离三态：ranged / melee / none，供三系共用；
--   2. 自动射击状态与切目标转火（动作位 199）；
--   3. 猎人印记 / 三种钉刺的推荐确认窗口；
--   4. 宠物攻击、召唤雄鹰、兽王多目标多重、练级省蓝。
--
-- 不写 Core，不改其他职业，不注册任何 ZZ_TBC_* 全局。
-- 所有外部读取都走 pcall + Secret 检查；读不到按“未知”保守处理。
-- ============================================================

if WR_PlayerClass ~= "HUNTER" then return end

WR_HunterPort = WR_HunterPort or {}
local P = WR_HunterPort

local SPEC_PREFIX = {
    ["野兽控制"] = "SWL",
    ["射击"]     = "SJL",
    ["生存"]     = "SCL",
}

-- 距离三态缓存：同一 tick / 50ms 内多次询问只探测一次。
local rangeCacheUnit, rangeCacheAt, rangeCacheMode = nil, 0, nil
local pendingAura = {}

local autoActive = false
local autoStopAt = 0
local autoOfferGUID, autoOfferAt = nil, 0

local boundGUID = nil
local retargetGUID, retargetAt = nil, 0

local petAttackGUID, petAttackAt = nil, 0
local hawkRetryAt = 0

local tooCloseUntil, tooCloseGUID = 0, nil
local aimedRetryUntil = 0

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
    return v
end

local function SafeBool(v)
    if IsSecret(v) then return nil end
    if v == true or v == 1 then return true end
    if v == false or v == 0 then return false end
    return nil
end

function P.Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return nil end
    if IsSecret(a) then return nil end
    return a, b, c
end

function P.GUID(unit)
    if type(UnitGUID) ~= "function" then return nil end
    local ok, guid = pcall(UnitGUID, unit or "target")
    if not ok then return nil end
    guid = SafeString(guid)
    if guid and guid ~= "" then return guid end
    return nil
end

function P.Exists(unit)
    if type(UnitExists) ~= "function" then return false end
    local ok, v = pcall(UnitExists, unit)
    return ok and not IsSecret(v) and v == true
end

function P.CanAttack(unit)
    if type(UnitCanAttack) ~= "function" then return false end
    local ok, v = pcall(UnitCanAttack, "player", unit)
    return ok and not IsSecret(v) and v == true
end

function P.Dead(unit)
    if type(UnitIsDeadOrGhost) == "function" then
        local ok, v = pcall(UnitIsDeadOrGhost, unit)
        if ok and not IsSecret(v) then return v == true end
    end
    if type(UnitIsDead) == "function" then
        local ok, v = pcall(UnitIsDead, unit)
        if ok and not IsSecret(v) then return v == true end
    end
    return false
end

function P.TargetValid(unit)
    unit = unit or "target"
    if not P.Exists(unit) then return false end
    if not P.CanAttack(unit) then return false end
    if P.Dead(unit) then return false end
    return true
end

function P.InCombat(unit)
    if type(UnitAffectingCombat) ~= "function" then return false end
    local ok, v = pcall(UnitAffectingCombat, unit or "player")
    return ok and not IsSecret(v) and v == true
end

function P.Moving()
    if type(WR_PlayerMove) ~= "function" then return false end
    local ok, v = pcall(WR_PlayerMove)
    return ok and not IsSecret(v) and v == true
end

function P.Casting()
    if type(UnitCastingInfo) == "function" then
        local ok, name = pcall(UnitCastingInfo, "player")
        if ok and name ~= nil then return true end
    end
    if type(UnitChannelInfo) == "function" then
        local ok, name = pcall(UnitChannelInfo, "player")
        if ok and name ~= nil then return true end
    end
    return false
end

function P.Mounted()
    if type(IsMounted) == "function" then
        local ok, v = pcall(IsMounted)
        if ok and not IsSecret(v) and v == true then return true end
    end
    if type(UnitInVehicle) == "function" then
        local ok, v = pcall(UnitInVehicle, "player")
        if ok and not IsSecret(v) and v == true then return true end
    end
    return false
end

function P.PetAlive()
    if not P.Exists("pet") then return false end
    if P.Dead("pet") then return false end
    if type(WR_GetUnitHP) == "function" then
        local ok, hp = pcall(WR_GetUnitHP, "pet")
        if ok and type(hp) == "number" and not IsSecret(hp) and hp <= 0 then return false end
    end
    return true
end

function P.PlayerMP()
    local okMP, mp = pcall(tonumber, PlayerMP)
    if not okMP then mp = nil end
    if mp and not IsSecret(mp) then return mp end
    if type(WR_GetUnitMP) == "function" then
        local ok, v = pcall(WR_GetUnitMP, "player")
        if ok and type(v) == "number" and not IsSecret(v) then return v end
    end
    return nil
end

function P.DebuffPresent(spell, unit)
    if type(WR_GetUnitDebuffTime) ~= "function" then return false end
    local ok, left = pcall(WR_GetUnitDebuffTime, unit or "target", spell, false)
    return ok and type(left) == "number" and not IsSecret(left) and left > 0
end

function P.BuffPresent(spell, unit)
    if type(WR_GetUnitBuffTime) ~= "function" then return false end
    local ok, left = pcall(WR_GetUnitBuffTime, unit or "player", spell, false)
    return ok and type(left) == "number" and not IsSecret(left) and left > 0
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
        if ok then return v == true end
    end
    if type(WR_ResolveSpellID) == "function" then
        local ok, sid = pcall(WR_ResolveSpellID, spell)
        if ok then return sid ~= nil end
    end
    return true
end

-- 已学直接射击探测。任一技能明确可达 → ranged 优先。
local DIRECT_SHOTS = {
    { "奥术射击", 3044 },
    { "毒蛇钉刺", 1978 },
    { "震荡射击", 5116 },
    { "多重射击", 2643 },
    { "瞄准射击", 19434 },
}

local MELEE_SHOTS = {
    { "摔绊", 2974 },
    { "猛禽一击", 2973 },
    { "猫鼬撕咬", 1495 },
}

local function Probe(list, unit)
    local sawNo, sawAnswer = false, false
    for i = 1, #list do
        local name, id = list[i][1], list[i][2]
        if P.SpellKnown(name) then
            local answer = P.RangeAnswer(name, id, unit)
            if answer == true then return true end
            if answer == false then sawNo, sawAnswer = true, true end
        end
    end
    if sawAnswer and sawNo then return false end
    return nil
end

function P.AutoShotInRange(unit)
    unit = unit or "target"
    if not P.Exists(unit) then return false end
    if type(IsSpellInRange) == "function" then
        local ok, res = pcall(IsSpellInRange, "自动射击", unit)
        if ok then
            local b = SafeBool(res)
            if b ~= nil then return b end
        end
        ok, res = pcall(IsSpellInRange, "Auto Shot", unit)
        if ok then
            local b = SafeBool(res)
            if b ~= nil then return b end
        end
    end
    if C_Spell and type(C_Spell.IsSpellInRange) == "function" then
        local ok, res = pcall(C_Spell.IsSpellInRange, 75, unit)
        if ok then
            local b = SafeBool(res)
            if b ~= nil then return b end
        end
    end
    return nil
end

function P.TooCloseLatched(unit)
    if GetTime() >= (tooCloseUntil or 0) then return false end
    if not tooCloseGUID then return true end
    local guid = P.GUID(unit or "target")
    return guid ~= nil and guid == tooCloseGUID
end

function P.RangeMode(unit)
    unit = unit or "target"
    if not P.TargetValid(unit) then return "none" end

    local now = GetTime()
    if rangeCacheUnit == unit and rangeCacheMode and now - rangeCacheAt < 0.05 then
        return rangeCacheMode
    end

    local ranged = Probe(DIRECT_SHOTS, unit)
    local mode
    if ranged == true then
        mode = "ranged"
    else
        local melee = Probe(MELEE_SHOTS, unit)
        if melee == true then
            mode = "melee"
        elseif P.TooCloseLatched(unit) then
            mode = "none"
        elseif ranged == false then
            -- 直接射击明确说不可达，且近战也不可达：死区/超距。
            mode = "none"
        else
            -- 所有直接射击都没有可用答案时，才让 Auto Shot / LibRangeCheck 兜底。
            local auto = P.AutoShotInRange(unit)
            if auto == true then
                mode = "ranged"
            elseif auto == nil then
                local okDist, dist = pcall(tonumber, TargetRange)
                if not okDist then dist = nil end
                if dist and dist > 0 and dist < 999 then
                    if dist <= 5 then
                        mode = "melee"
                    elseif dist <= 8 then
                        -- 猎人 5-8 码死区：远程打不到、近战也够不着。
                        mode = "none"
                    elseif dist <= 40 then
                        mode = "ranged"
                    else
                        mode = "none"
                    end
                else
                    mode = "none"
                end
            else
                mode = "none"
            end
        end
    end

    rangeCacheUnit, rangeCacheAt, rangeCacheMode = unit, now, mode
    return mode
end

-- 远程动作硬门：距离三态必须是 ranged，且该技能自己的距离答案不为 false。
function P.ShotInRange(spell, spellID, unit)
    unit = unit or "target"
    if P.RangeMode(unit) ~= "ranged" then return false end
    return P.RangeAnswer(spell, spellID, unit) ~= false
end

-- 工具性法术的距离门：不要求处于远程平射区，只排除“明确不可达”。
function P.SpellReach(spell, spellID, unit)
    return P.RangeAnswer(spell, spellID, unit or "target") ~= false
end

-- ============================================================
-- 自动射击状态 / 转火
-- ============================================================

function P.AutoShotActive()
    if type(IsCurrentSpell) == "function" then
        local ok, res = pcall(IsCurrentSpell, 75)
        if ok and not IsSecret(res) and res then
            autoActive, autoStopAt = true, 0
            return true
        end
    end
    if C_Spell and type(C_Spell.IsCurrentSpell) == "function" then
        local ok, res = pcall(C_Spell.IsCurrentSpell, 75)
        if ok and not IsSecret(res) and res then
            autoActive, autoStopAt = true, 0
            return true
        end
    end
    if autoActive then
        if not autoStopAt or autoStopAt <= 0 then return true end
        -- Classic 在移动/读条边缘会瞬发 STOP，0.9 秒内仍按“已开启”处理。
        if GetTime() - autoStopAt < 0.90 then return true end
        autoActive = false
    end
    return false
end

function P.AutoShotStopRecent()
    return autoStopAt and autoStopAt > 0 and (GetTime() - autoStopAt) < 0.90
end

-- 是否允许本 tick 推荐“开启自动射击”。
function P.AutoShotReady(unit)
    unit = unit or "target"
    if P.AutoShotActive() then return false end
    if P.AutoShotStopRecent() then return false end
    if P.Moving() or P.Casting() or P.Mounted() then return false end
    if P.RangeMode(unit) ~= "ranged" then return false end

    local guid = P.GUID(unit) or "target"
    if guid == autoOfferGUID and GetTime() - (autoOfferAt or 0) < 1.25 then return false end
    return true
end

function P.NoteAutoShotOffer(unit)
    autoOfferGUID = P.GUID(unit) or "target"
    autoOfferAt = GetTime()
end

local function AddAllowed(spec)
    if type(WR_HunterForever_AddAllowed) ~= "function" then return false end
    local ok, v = pcall(WR_HunterForever_AddAllowed, spec)
    return ok and v == true
end

-- 目标切换后，自动射击的重复状态仍指向旧目标；用动作位 199 重新对准。
function P.AutoRetargetStep(spec)
    if not P.On(spec, "RS_RETARGET", true) then return false end
    if not P.AutoShotActive() then return false end
    if not P.TargetValid("target") then return false end
    if not (AddAllowed(spec) or TargetInCombat or P.InCombat("target")) then return false end
    if P.Moving() or P.Casting() or P.Mounted() then return false end

    local guid = P.GUID("target")
    if not guid then return false end
    if not boundGUID then
        -- 重载/进战后第一次：把当前目标当作已绑定，等下一次换目标再转火。
        boundGUID = guid
        return false
    end
    if guid == boundGUID then return false end
    if guid == retargetGUID and GetTime() - (retargetAt or 0) < 1.25 then return false end
    if P.RangeMode("target") ~= "ranged" then return false end
    if type(WR_ColorFrame_ShowSkill) ~= "function" then return false end

    if WR_ColorFrame_ShowSkill("自动射击转火", 199) then
        retargetGUID, retargetAt = guid, GetTime()
        return true
    end
    return false
end

-- ============================================================
-- 宠物攻击
-- ============================================================

local function PetTargetingCurrent()
    if not P.Exists("pettarget") then return false end
    if type(UnitIsUnit) ~= "function" then return false end
    local ok, same = pcall(UnitIsUnit, "pettarget", "target")
    return ok and not IsSecret(same) and same == true
end

function P.PetAttackStep(spec)
    if not P.On(spec, "PET_ON", true) then return false end
    if not P.On(spec, "PET_ATTACK", true) then return false end
    if not P.PetAlive() then return false end
    if not P.TargetValid("target") then return false end
    if not (AddAllowed(spec) or TargetInCombat or P.InCombat("target")) then return false end
    if P.Mounted() then return false end
    if PetTargetingCurrent() then return false end

    local guid = P.GUID("target") or "target"
    if guid == petAttackGUID and GetTime() - (petAttackAt or 0) < 2.0 then return false end
    if type(WR_ColorFrame_ShowSkill) ~= "function" then return false end

    if WR_ColorFrame_ShowSkill("宠物攻击", 21) then
        petAttackGUID, petAttackAt = guid, GetTime()
        return true
    end
    return false
end

-- ============================================================
-- 召唤雄鹰 / 召唤猎鹰
-- ============================================================

function P.HawkName()
    if P.SpellKnown("召唤猎鹰") then return "召唤猎鹰" end
    if P.SpellKnown("召唤雄鹰") then return "召唤雄鹰" end
    return "召唤猎鹰"
end

function P.HawkLearned()
    return P.SpellKnown("召唤猎鹰") or P.SpellKnown("召唤雄鹰")
end

local function UsableHawk()
    if type(WR_SpellUsable) ~= "function" then return nil end
    local names = { "召唤猎鹰", "召唤雄鹰" }
    for i = 1, #names do
        local ok, usable = pcall(WR_SpellUsable, names[i], true)
        if ok and usable then return names[i] end
    end
    return nil
end

function P.HawkStep(spec)
    if spec ~= "野兽控制" and spec ~= "射击" then return false end
    if not P.On(spec, "RS_ZLJY", true) then return false end
    if P.Mounted() or P.Casting() then return false end
    if not (P.InCombat("player") or P.InCombat("target") or P.AutoShotActive()) then return false end
    if GetTime() < hawkRetryAt then return false end

    local name = UsableHawk()
    if not name then return false end
    if type(WR_ColorFrame_ShowSkill) ~= "function" then return false end

    if WR_ColorFrame_ShowSkill(name, 92) then
        hawkRetryAt = GetTime() + 1.0
        return true
    end
    return false
end

-- ============================================================
-- 印记 / 钉刺确认窗口
-- ============================================================

function P.KeyFor(spec, kind)
    return tostring(spec or "") .. ":" .. tostring(kind or "")
end

-- 推荐后 1.25 秒内：光环没出现就熄灭该技能槽并让出本轮伤害段，
-- 避免 AHK 每 40ms 重复按同一个必败技能。
function P.AuraPending(spec, kind, spell, slot)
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
    if P.DebuffPresent(st.spell or spell, "target") then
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

-- ============================================================
-- 钉刺选择 / 兽王射击模式 / 奥术门
-- ============================================================

function P.SelectedSting(spec)
    if spec ~= "野兽控制" then
        return "毒蛇钉刺", 6, "sting"
    end
    local mode = 1
    if type(PigSet) == "table" then
        mode = tonumber(PigSet.LR_SWL_BM_STING_MODE) or 1
    end
    if mode == 2 then return "毒蝎钉刺", 112, "scorpid" end
    if mode == 3 then return "蝰蛇钉刺", 113, "viper" end
    if mode == 4 then return nil end
    return "毒蛇钉刺", 6, "sting"
end

function P.TargetHasMana()
    if type(UnitPowerType) ~= "function" then return false end
    local ok, ptype = pcall(UnitPowerType, "target")
    if not ok or IsSecret(ptype) or type(ptype) ~= "number" or ptype ~= 0 then return false end
    if type(UnitPowerMax) ~= "function" then return false end
    local okMax, maxPower = pcall(UnitPowerMax, "target", 0)
    if not okMax or IsSecret(maxPower) or type(maxPower) ~= "number" then return false end
    return maxPower > 0
end

function P.BMShotMode(spec)
    if spec ~= "野兽控制" then return "aimed" end
    local prefer = 1
    if type(PigSet) == "table" then
        prefer = tonumber(PigSet.LR_SWL_DCMZ) or 1
    end
    if prefer == 2 then return "multi" end
    if P.On(spec, "BM_MULTI_AOE", true)
       and type(WR_GetRangeHarmUnitCount) == "function" then
        local ok, count = pcall(WR_GetRangeHarmUnitCount, 35, true)
        if ok and type(count) == "number" and not IsSecret(count) and count >= 2 then
            return "multi"
        end
    end
    return "aimed"
end

function P.ArcaneAllowed(spec)
    -- 兽王：召唤猎鹰与奥术射击共冷却，猎鹰开关开启时完全停用奥术。
    if spec == "野兽控制" and P.On(spec, "RS_ZLJY", true) and P.HawkLearned() then
        return false
    end
    if P.On(spec, "RS_MANA_SAVE", false) then
        if not P.PetAlive() then return true end
        local mp = P.PlayerMP()
        if not mp then return false end
        return mp >= 0.5
    end
    return true
end

-- ============================================================
-- 配置读取
-- ============================================================

function P.On(spec, suffix, default)
    local prefix = SPEC_PREFIX[spec] or "SWL"
    local var = "LR_" .. prefix .. "_" .. suffix
    if type(PigSet) ~= "table" then return default == true end
    local v = PigSet[var]
    if v == true then return true end
    if v == false then return false end
    return default == true
end

function P.Val(spec, suffix, default)
    local prefix = SPEC_PREFIX[spec] or "SWL"
    local var = "LR_" .. prefix .. "_" .. suffix
    if type(PigSet) ~= "table" then return default end
    local n = tonumber(PigSet[var])
    if type(n) == "number" then return n end
    return default
end

-- ============================================================
-- 事件
-- ============================================================

local frame = CreateFrame("Frame")
local events = {
    "PLAYER_TARGET_CHANGED",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_DEAD",
    "UI_ERROR_MESSAGE",
    "START_AUTOREPEAT_SPELL",
    "STOP_AUTOREPEAT_SPELL",
    "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_FAILED",
}
for i = 1, #events do
    pcall(frame.RegisterEvent, frame, events[i])
end

frame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "PLAYER_TARGET_CHANGED" then
        tooCloseUntil, tooCloseGUID = 0, nil
        rangeCacheUnit, rangeCacheMode = nil, nil
        return
    end

    if event == "PLAYER_ENTERING_WORLD" then
        tooCloseUntil, tooCloseGUID = 0, nil
        rangeCacheUnit, rangeCacheMode = nil, nil
        autoActive, autoStopAt = false, 0
        autoOfferGUID, autoOfferAt = nil, 0
        boundGUID = nil
        retargetGUID, retargetAt = nil, 0
        petAttackGUID, petAttackAt = nil, 0
        hawkRetryAt = 0
        aimedRetryUntil = 0
        pendingAura = {}
        return
    end

    if event == "PLAYER_REGEN_ENABLED" then
        autoActive, autoStopAt = false, 0
        boundGUID = nil
        rangeCacheUnit, rangeCacheMode = nil, nil
        return
    end

    if event == "PLAYER_DEAD" then
        autoActive, autoStopAt = false, 0
        boundGUID = nil
        pendingAura = {}
        return
    end

    if event == "START_AUTOREPEAT_SPELL" then
        autoActive, autoStopAt = true, 0
        local guid = P.GUID("target")
        if guid then boundGUID = guid end
        return
    end

    if event == "STOP_AUTOREPEAT_SPELL" then
        autoStopAt = GetTime()
        return
    end

    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- arg1=unit, arg2=castGUID, arg3=spellID
        local unit = SafeString(arg1)
        local okID, spellID = pcall(tonumber, arg3)
        if unit == "player" and okID and spellID == 75 then
            local guid = P.GUID("target")
            if guid then boundGUID = guid end
        end
        return
    end

    if event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then
        -- arg1=unit, arg2=castGUID, arg3=spellID
        local unit = SafeString(arg1)
        local okID, spellID = pcall(tonumber, arg3)
        if unit == nil or unit == "player" then
            if okID and spellID == 19434 then
                aimedRetryUntil = GetTime() + 3
            end
        end
        return
    end

    if event == "UI_ERROR_MESSAGE" then
        -- arg1=errorType, arg2=message
        local message = SafeString(arg2)
        if not message then return end
        local tooClose = false
        if type(SPELL_FAILED_TOO_CLOSE) == "string" and message == SPELL_FAILED_TOO_CLOSE then
            tooClose = true
        end
        if not tooClose and (string.find(message, "距离太近", 1, true)
            or string.find(message, "距离过近", 1, true)) then
            tooClose = true
        end
        if not tooClose and string.find(string.lower(message), "too close", 1, true) then
            tooClose = true
        end
        if tooClose then
            tooCloseUntil = GetTime() + 1.50
            tooCloseGUID = P.GUID("target")
        end
    end
end)

function P.AimedRetryActive()
    return GetTime() < aimedRetryUntil
end

-- ============================================================
-- 调试：/hprt [bm|mm|sv]  只读打印三态与开关取值，不改任何状态
-- ============================================================
SLASH_HUNTERPORT1 = "/hprt"
SlashCmdList["HUNTERPORT"] = function(msg)
    local spec = "野兽控制"
    local arg = string.lower(tostring(msg or ""))
    if string.find(arg, "mm", 1, true) or string.find(arg, "射击", 1, true) then
        spec = "射击"
    elseif string.find(arg, "sv", 1, true) or string.find(arg, "生存", 1, true) then
        spec = "生存"
    end

    local sting = P.SelectedSting(spec)
    local function b(v) return v and "开" or "关" end
    print("|cffABD473[HunterPort]|r 专精=" .. spec
        .. " 距离=" .. tostring(P.RangeMode("target"))
        .. " TargetRange=" .. tostring(P.Safe(tonumber, TargetRange))
        .. " 移动=" .. b(P.Moving()))
    print("  自动射击 激活=" .. b(P.AutoShotActive())
        .. " 可推荐=" .. b(P.AutoShotReady("target"))
        .. " 停射近=" .. b(P.AutoShotStopRecent()))
    print("  宠物 存活=" .. b(P.PetAlive())
        .. " 攻击开关=" .. b(P.On(spec, "PET_ATTACK", true))
        .. " 已锁当前目标=" .. b(P.Safe(UnitIsUnit, "pettarget", "target")))
    print("  钉刺=" .. tostring(sting)
        .. " 瞄准重补=" .. b(P.AimedRetryActive())
        .. " 兽王射击模式=" .. P.BMShotMode(spec)
        .. " 奥术允许=" .. b(P.ArcaneAllowed(spec)))
    print("  配置 转火=" .. b(P.On(spec, "RS_RETARGET", true))
        .. " 多目标多重=" .. b(P.On(spec, "BM_MULTI_AOE", true))
        .. " 练级省蓝=" .. b(P.On(spec, "RS_MANA_SAVE", false))
        .. " 召唤猎鹰=" .. b(P.On(spec, "RS_ZLJY", true))
        .. " 已学=" .. b(P.HawkLearned()))
end
