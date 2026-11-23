-- ============================================================
-- Warlock_Forever_Port.lua  MMauto 术士专精移植层（仅 WARLOCK）
-- ------------------------------------------------------------
-- 只做六件事：
--   1. 自身 DoT 权威读取（HARMFUL|PLAYER）与「名义时长 + 施法回执」排程：
--      无限服战斗中目标光环是 secret 值，旧逻辑把「读不到」当成「不存在」，
--      每 tick 重复推荐同一个 DoT；这里改成回执驱动，读不到也按名义时长补。
--   2. 起手顺序：献祭 → 腐蚀术 → 痛苦/末日灾祸，每一步等施法回执再推进。
--   3. 夜幕（暗影冥思 17941）瞬发暗影箭。
--   4. 低血吸取生命 + 生命分流后接吸取生命（把分流的血吸回来）。
--   5. 宠物攻击（动作位 30，同目标 1 秒节流，宠物已在打则不推荐）。
--   6. 恶魔学识灵魂链接 / 诅咒增幅；毁灭燃烧末段收尾与暗灼收尾判定。
--
-- 不写 Core，不改其他职业，不注册任何 ZZ_TBC_* 全局。
-- 所有外部读取都走 pcall + WR_IsSecretValue；读不到按「未知」保守处理。
-- ============================================================

if WR_PlayerClass ~= "WARLOCK" then return end

WR_WarlockPort = WR_WarlockPort or {}
local P = WR_WarlockPort

local SPEC_PREFIX = {
    ["痛苦"]     = "SS_TK",
    ["恶魔学识"] = "SS_EM",
    ["毁灭"]     = "SS_HM",
}

-- 名义持续时间（秒）。目标光环读不到时用它 + 施法回执推算补放时机。
local DUR = {
    ["献祭"]     = 15,
    ["腐蚀术"]   = 18,
    ["生命虹吸"] = 30,
    ["痛苦灾祸"] = 24,
    ["末日灾祸"] = 60,
    ["元素诅咒"] = 300,
    ["虚弱诅咒"] = 120,
    ["鲁莽诅咒"] = 120,
    ["语言诅咒"] = 60,
    ["疲劳诅咒"] = 30,
}

-- 读条技能的前摇（用于起手等待窗）。瞬时 DoT 为 0。
local CASTTIME = {
    ["献祭"] = 1.5,
}

-- 色块槽位（与 Warlock_Macros.lua 的宏表一致，改动需两边同步）
local SLOT = {
    ["献祭"]     = 36,
    ["腐蚀术"]   = 41,
    ["生命虹吸"] = 81,
    ["痛苦灾祸"] = 107,
    ["末日灾祸"] = 108,
    ["元素诅咒"] = 94,
    ["虚弱诅咒"] = 95,
    ["鲁莽诅咒"] = 96,
    ["语言诅咒"] = 101,
    ["疲劳诅咒"] = 109,
    ["暗影箭"]   = 6,
    ["吸取生命"] = 86,
    ["宠物攻击"] = 30,
    ["灵魂链接"] = 31,
    ["诅咒增幅"] = 83,
}

-- 调度状态
local S = {
    queue = {},        -- 起手队列（技能名）
    due = {},          -- 名义到期时刻
    hold = {},         -- 刚推荐/刚读条的静默窗
    shown = {},        -- 本步已展示次数（无回执累计）
    tries = {},        -- 超时次数
    dead = {},         -- 该招暂停到什么时候
    stepAt = 0,        -- 本步展示时刻
    stepKey = nil,
    stepCast = 0,
    castSeen = 0,      -- 已处理的成功回执时间
    failSeen = 0,      -- 已处理的失败回执时间
    tapAt = 0,         -- 上一次生命分流成功时刻
    petGUID = nil,
    petAt = 0,
    ampAt = 0,
    soulAt = 0,
}

-- ============================================================
-- 安全读取
-- ============================================================

local function IsSecret(v)
    if type(WR_IsSecretValue) ~= "function" then return false end
    local ok, res = pcall(WR_IsSecretValue, v)
    return ok and res == true
end

function P.Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return nil end
    if IsSecret(a) then return nil end
    return a, b, c
end

local function Num(v, d)
    if IsSecret(v) then return d end
    local n = tonumber(v)
    if type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge then
        return n
    end
    return d
end

-- 快照当前回执时间：进世界/死亡/换目标后，旧回执不能记到新目标头上
local function SnapshotReceipts()
    local c = WR_Forever_LastPlayerCast
    S.castSeen = type(c) == "table" and Num(c.time, 0) or 0
    local f = WR_Forever_LastPlayerCastFailed
    S.failSeen = type(f) == "table" and Num(f.time, 0) or 0
end

function P.GUID(unit)
    local guid = P.Safe(UnitGUID, unit or "target")
    if type(guid) == "string" and guid ~= "" then return guid end
    return nil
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
    return P.Safe(UnitCanAttack, "player", unit or "target") == true
end

function P.TargetOK()
    if not P.Exists("target") then return false end
    if P.Dead("target") then return false end
    return P.CanAttack("target")
end

function P.InCombat(unit)
    return P.Safe(UnitAffectingCombat, unit or "player") == true
end

function P.Moving()
    if type(WR_PlayerMove) ~= "function" then return false end
    local ok, v = pcall(WR_PlayerMove)
    return ok and not IsSecret(v) and v == true
end

function P.Casting()
    if type(WR_SafeCastingName) == "function" then
        local ok, name = pcall(WR_SafeCastingName, "player")
        if ok and type(name) == "string" and name ~= "" then return true end
    end
    return false
end

function P.Channeling()
    if type(WR_SafeChannelName) == "function" then
        local ok, name = pcall(WR_SafeChannelName, "player")
        if ok and type(name) == "string" and name ~= "" then return true end
    end
    return false
end

function P.Busy()
    return P.Casting() or P.Channeling()
end

function P.Mounted()
    if type(IsMounted) == "function" then
        if P.Safe(IsMounted) == true then return true end
    end
    if type(UnitInVehicle) == "function" then
        if P.Safe(UnitInVehicle, "player") == true then return true end
    end
    return false
end

function P.HpPct(unit)
    local v = P.Safe(WR_GetUnitHP, unit or "player")
    return Num(v, 1)
end

function P.MpPct(unit)
    local v = P.Safe(WR_GetUnitMP, unit or "player")
    return Num(v, 1)
end

function P.TTD()
    local v = P.Safe(WR_GetUnitDeathTime, "target")
    return Num(v, 8888)
end

function P.InRange()
    local r = P.Safe(WR_UnitRange, "target")
    return type(r) == "number" and r <= 35
end

function P.PetAlive()
    if not P.Exists("pet") then return false end
    if P.Dead("pet") then return false end
    return true
end

function P.Show(spell, slot)
    if WR_ColorFrame_ShowSkill == nil then return false end
    local ok, shown = pcall(WR_ColorFrame_ShowSkill, spell, slot)
    return ok and shown == true
end

function P.Usable(spell)
    if WR_SpellUsable == nil then return true end
    local ok, usable = pcall(WR_SpellUsable, spell, true)
    return ok and usable == true
end

function P.Known(spell, default)
    if type(WR_Forever_IsSpellKnown) == "function" then
        local ok, known = pcall(WR_Forever_IsSpellKnown, spell)
        if ok and known ~= nil then return known == true end
    end
    return default == true
end

function P.Buff(name)
    local t = P.Safe(WR_GetUnitBuffTime, "player", name)
    return Num(t, 0)
end

function P.HasShadowTrance()
    if P.Buff("暗影冥思") > 0 then return true end
    local t = P.Safe(WR_GetUnitBuffTime, "player", 17941, nil, "ID")
    return Num(t, 0) > 0
end

-- ============================================================
-- 配置
-- ============================================================

function P.Prefix(spec)
    return SPEC_PREFIX[spec]
end

function P.On(spec, key, default)
    local prefix = SPEC_PREFIX[spec]
    if not prefix or type(PigSet) ~= "table" then return default == true end
    local v = PigSet[prefix .. "_" .. key]
    if v == true then return true end
    if v == false then return false end
    return default == true
end

function P.Val(spec, key, default)
    local prefix = SPEC_PREFIX[spec]
    if not prefix or type(PigSet) ~= "table" then return default end
    return Num(PigSet[prefix .. "_" .. key], default)
end

function P.SpecOn(spec)
    if not SPEC_PREFIX[spec] then return false end
    return P.On(spec, "PORT", true)
end

-- ============================================================
-- 自身 DoT 权威读取
-- ------------------------------------------------------------
-- HARMFUL|PLAYER 是服务端来源过滤；兼容实现可能不支持该过滤串，
-- 失败时退回 HARMFUL 扫描并逐条核对 sourceUnit。
-- 扫描失败（战斗中 secret）返回 known=false，交给调度器按时长补放。
-- ============================================================

local scan = { at = -1, known = false, map = {} }

local function ScanOnce()
    local now = GetTime()
    if now - scan.at < 0.08 then return scan end
    scan.at = now
    scan.known = false
    scan.map = {}

    local api = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if type(api) ~= "function" then return scan end

    local function Collect(filter, checkSource)
        local complete = true
        for i = 1, 40 do
            local ok, data = pcall(api, "target", i, filter)
            if not ok then complete = false; break end
            if data == nil then break end
            if type(data) ~= "table" then complete = false; break end
            local name = data.name
            if IsSecret(name) then complete = false; break end
            if type(name) == "string" and name ~= "" then
                local take = true
                if checkSource then
                    local src = data.sourceUnit
                    if IsSecret(src) then
                        -- 来源读不到 → 本次扫描不算权威，退回「名义时长 + 回执」排程
                        complete = false
                        break
                    elseif src ~= nil then
                        take = (src == "player") or (P.Safe(UnitIsUnit, src, "player") == true)
                    end
                end
                if take then
                    local exp = Num(data.expirationTime, 0)
                    scan.map[name] = (exp > 0) and (exp - now) or 999
                end
            end
        end
        return complete
    end

    if Collect("HARMFUL|PLAYER", false) then
        scan.known = true
        return scan
    end
    -- 过滤串不支持时退回全量 HARMFUL + 来源核对
    if Collect("HARMFUL", true) then
        scan.known = true
    end
    return scan
end

-- 返回 active, remain, known
local function AuraOf(name)
    local s = ScanOnce()
    if s.known then
        local r = s.map[name]
        if r ~= nil then
            if r > 900 then return true, nil, true end
            return true, r, true
        end
        return false, nil, true
    end
    local t = P.Safe(WR_GetUnitDebuffTime, "target", name, true)
    if type(t) == "number" then
        if t > 0 then
            if t > 900 then return true, nil, true end
            return true, t, true
        end
        return false, nil, false   -- 数字 0 在无限服也可能是「读不到」，按未知处理
    end
    return false, nil, false
end

-- ============================================================
-- DoT 调度：需要补吗
-- ------------------------------------------------------------
-- 规则：
--   · 光环确认在身 → 同步剩余时间，快到期才补（不剪断最后一跳）
--   · 光环确认不在 → 脱战直接补；战斗中仍按 due（防止读出假 0 连放）
--   · 光环读不到   → 只要 due 到期就补
-- ============================================================

function P.NeedRefresh(name)
    local dur = DUR[name] or 12
    local now = GetTime()
    if now < (S.hold[name] or 0) then return false end
    -- 起手段判定这一招按不出来（展示 4 次无回执 / 连续超时）时，普通 DOT 段也要一起停
    if now < (S.dead[name] or 0) then return false end

    local active, remain, known = AuraOf(name)
    if active then
        local left = remain
        if left == nil or left <= 0 then
            -- 存在但无到期时间：按名义时长的一半兜底，避免每 tick 重推
            left = dur * 0.5
        end
        if left > 1.5 then
            S.due[name] = now + left
            return false
        end
        return true
    end

    if known and not P.InCombat("player") then
        S.due[name] = 0
        return true
    end

    return now >= (S.due[name] or 0)
end

function P.NoteShown(name)
    if not DUR[name] then return end
    local now = GetTime()
    S.hold[name] = now + (CASTTIME[name] or 0) + 0.9
    if (S.due[name] or 0) < now + 2 then S.due[name] = now + 2 end
end

local function OnDotLanded(name, t)
    local dur = DUR[name] or 12
    S.due[name] = t + dur - 0.4
    S.hold[name] = t + (CASTTIME[name] or 0) + 0.5
    S.shown[name] = 0
    if S.queue[1] == name then
        table.remove(S.queue, 1)
        S.stepAt = 0
        S.stepKey = nil
    end
end

-- ============================================================
-- 施法回执（核心 Forever_APIShim 记账，不重复注册 CLEU）
-- ============================================================

-- 回执技能名归一：剥「(等级 N)」「（等级 N）」等后缀；
-- secret string 的 type() 仍是 "string"，必须先用 IsSecret 拦住。
local function CastName(v)
    if IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    if type(WR_Forever_NormalizeSpellKey) == "function" then
        local ok, base = pcall(WR_Forever_NormalizeSpellKey, v)
        if ok and type(base) == "string" and base ~= "" then return base end
    end
    return v
end

function P.Sync()
    local c = WR_Forever_LastPlayerCast
    if type(c) == "table" then
        local t = Num(c.time, 0)
        if t > (S.castSeen or 0) then
            S.castSeen = t
            local name = CastName(c.spellName)
            if name then
                if DUR[name] then OnDotLanded(name, t) end
                if name == "生命分流" then S.tapAt = t end
            end
        end
    end

    local f = WR_Forever_LastPlayerCastFailed
    if type(f) == "table" then
        local t = Num(f.time, 0)
        if t > (S.failSeen or 0) then
            S.failSeen = t
            local name = CastName(f.spellName)
            if name and DUR[name] then
                -- 读条失败/被打断 = 没挂上：清到期、放回队首
                S.due[name] = 0
                S.hold[name] = 0
                S.stepAt = 0
                if S.queue[1] ~= name then table.insert(S.queue, 1, name) end
            end
        end
    end
end

-- ============================================================
-- 起手顺序
-- ============================================================

local function CurrentSpec()
    if type(WR_GetMyTalent) == "function" then
        local ok, spec = pcall(WR_GetMyTalent)
        if ok and type(spec) == "string" and SPEC_PREFIX[spec] then return spec end
    end
    return "痛苦"
end

function P.BaneName(spec)
    local kind = P.Val(spec, "BANE_KIND", 1)
    if kind == 2 then return "末日灾祸" end
    return "痛苦灾祸"
end

function P.BaneTTD(spec)
    local need = P.Val(spec, "BANE_TTD", 12)
    if P.BaneName(spec) == "末日灾祸" then
        if need < 60 then need = 60 end
    end
    return need
end

local function DotOn(spec, name)
    if not P.On(spec, "DOT", true) then return false end
    if name == "献祭" then return P.On(spec, "DOT_XJ", true) end
    if name == "腐蚀术" then return P.On(spec, "DOT_FSS", true) end
    -- 恶魔学识默认不挂虹吸（菜单默认关），痛苦默认开
    if name == "生命虹吸" then return P.On(spec, "DOT_SMHX", spec ~= "恶魔学识") end
    if name == "痛苦灾祸" or name == "末日灾祸" then return P.On(spec, "BANE_ON", true) end
    return false
end

local function WorthTTD(spec, name)
    local ttd = P.TTD()
    if ttd >= 900 then return true end
    local need
    if name == "献祭" then
        need = P.Val(spec, "DOT_XJ_TTD", 8)
    elseif name == "腐蚀术" then
        need = P.Val(spec, "DOT_FSS_TTD", 6)
    elseif name == "痛苦灾祸" or name == "末日灾祸" then
        need = P.BaneTTD(spec)
    elseif name == "生命虹吸" then
        need = P.Val(spec, "DOT_SMHX_TTD", 0)
    end
    if not need or need <= 0 then return true end
    return ttd > need
end

local function RebuildQueue(spec)
    S.queue = {}
    S.stepAt = 0
    S.stepKey = nil
    S.due = {}
    S.hold = {}
    S.shown = {}
    S.tries = {}
    S.dead = {}
    if not P.TargetOK() then return end
    local list = {}
    if DotOn(spec, "献祭") then list[#list + 1] = "献祭" end
    if DotOn(spec, "腐蚀术") then list[#list + 1] = "腐蚀术" end
    local bane = P.BaneName(spec)
    if DotOn(spec, bane) then list[#list + 1] = bane end
    -- 恶魔学识起手最后接生命虹吸（与原版 MKWarlockOrder 一致；开关默认关）
    if spec == "恶魔学识" and DotOn(spec, "生命虹吸") then list[#list + 1] = "生命虹吸" end
    S.queue = list
end

function P.ResetTarget()
    scan.at, scan.map = -1, {}
    SnapshotReceipts()
    RebuildQueue(CurrentSpec())
end

-- 调试/测试：返回当前起手队列的副本
function P.Queue()
    local t = {}
    for i = 1, #S.queue do t[i] = S.queue[i] end
    return t
end

function P.Reset()
    S.queue = {}
    S.due = {}
    S.hold = {}
    S.shown = {}
    S.tries = {}
    S.dead = {}
    S.stepAt, S.stepKey, S.stepCast = 0, nil, 0
    SnapshotReceipts()
    S.tapAt = 0
    S.petGUID, S.petAt = nil, 0
    S.ampAt, S.soulAt = 0, 0
    scan.at, scan.map = -1, {}
end

-- 展示一招 DoT；成功返回 true
local function ShowDot(name)
    local slot = SLOT[name]
    if not slot then return false end
    if not P.Usable(name) then return false end
    if P.Show(name, slot) then
        S.hold[name] = GetTime() + (CASTTIME[name] or 0) + 0.9
        return true
    end
    return false
end

-- 返回 true = 本 tick 由起手段占住（含「已展示、等回执」的等待窗）
function P.OpenerStep(spec)
    if not P.SpecOn(spec) then return false end
    if not P.On(spec, "OPENER", true) then return false end
    if P.Busy() then return false end
    if not P.TargetOK() then return false end

    P.Sync()

    local now = GetTime()
    local q = S.queue
    if #q == 0 then return false end

    -- 上一步已展示：等回执，超时重试/跳过，绝不卡死在队首
    if S.stepAt > 0 then
        if now < S.stepAt + (S.stepCast or 0) + 1.2 then
            return true
        end
        local key = S.stepKey
        S.stepAt, S.stepKey, S.stepCast = 0, nil, 0
        if key then
            S.tries[key] = (S.tries[key] or 0) + 1
            if S.tries[key] >= 2 then
                S.dead[key] = now + 30
                if S.queue[1] == key then table.remove(S.queue, 1) end
            end
        end
    end

    while #q > 0 do
        local name = q[1]
        local slot = SLOT[name]

        if not slot then
            table.remove(q, 1)
        elseif (S.dead[name] or 0) > now then
            -- 按不出来：交给后续普通 DOT 段，30 秒后再试
            table.remove(q, 1)
        elseif not DotOn(spec, name) then
            -- 起手排队后用户又关掉了这一项：直接移出队列
            table.remove(q, 1)
        elseif not WorthTTD(spec, name) then
            table.remove(q, 1)
        elseif (S.shown[name] or 0) >= 4 then
            -- 展示 4 次无任何回执：暂停 30 秒，让循环继续
            S.dead[name] = now + 30
            table.remove(q, 1)
        elseif not P.Usable(name) then
            -- 低等级确实没学 → 移出队列；蓝不够/距离不够 → 本轮让给别的动作
            local lvl = P.Safe(UnitLevel, "player") or 0
            local isKnown = nil
            if type(WR_Forever_IsSpellKnown) == "function" then
                local ok, known = pcall(WR_Forever_IsSpellKnown, name)
                if ok then isKnown = known end
            end
            if isKnown == false and lvl > 0 and lvl < 20 then
                table.remove(q, 1)
            else
                return false
            end
        else
            if ShowDot(name) then
                S.shown[name] = (S.shown[name] or 0) + 1
                S.stepAt = now
                S.stepKey = name
                S.stepCast = CASTTIME[name] or 0
                return true
            end
            table.remove(q, 1)
        end
    end
    return false
end

-- ============================================================
-- 夜幕瞬发
-- ============================================================

function P.NightfallStep(spec)
    if not P.SpecOn(spec) then return false end
    if not P.On(spec, "NIGHTFALL", true) then return false end
    if P.Busy() or P.Mounted() then return false end
    if not P.TargetOK() or not P.InRange() then return false end
    if not P.Known("暗影箭", true) then return false end
    if not P.HasShadowTrance() then return false end
    if not P.Usable("暗影箭") then return false end
    return P.Show("暗影箭", SLOT["暗影箭"])
end

-- ============================================================
-- 低血吸取生命 / 分流后吸血
-- ============================================================

function P.DrainStep(spec)
    if not P.SpecOn(spec) then return false end
    P.Sync()
    local now = GetTime()
    -- 施法回执的技能名在受限战斗里可能读不到；上一 tick 刚推荐过生命分流也认作分流回血窗
    if WR_SoD_ShownSkill == "生命分流" then S.tapAt = now end
    local want = false

    if P.On(spec, "TAP_FOLLOW", true) and S.tapAt > 0 and (now - S.tapAt) <= 3 then
        want = true
    end
    local hpNeed = P.Val(spec, "DRAIN_HP", 40)
    if hpNeed > 0 and P.HpPct("player") <= hpNeed / 100 then
        want = true
    end
    if not want then return false end

    if not P.On(spec, "DRAIN", true) then return false end
    if not P.InCombat("player") then return false end
    if not P.TargetOK() or not P.InRange() then return false end
    if P.Busy() or P.Moving() then return false end
    if not P.Known("吸取生命", true) then return false end
    if not P.Usable("吸取生命") then return false end

    if P.Show("吸取生命", SLOT["吸取生命"]) then
        S.tapAt = 0
        return true
    end
    return false
end

-- ============================================================
-- 宠物攻击
-- ============================================================

local TWIN_BOSSES = {
    ["光明邪使菲奥拉"] = true,
    ["黑暗邪使艾蒂丝"] = true,
}

function P.PetAttackStep(spec)
    if not P.SpecOn(spec) then return false end
    if not P.On(spec, "PET_ATK", true) then return false end
    if not P.InCombat("player") then return false end
    if not P.PetAlive() then return false end
    if not P.TargetOK() then return false end

    local name = P.Safe(WR_SafeUnitName, "target")
    if type(name) == "string" and TWIN_BOSSES[name] then return false end

    local guid = P.GUID("target") or "target"
    local now = GetTime()
    if guid == S.petGUID and (now - S.petAt) < 1.0 then return false end

    if P.Safe(UnitIsUnit, "pettarget", "target") == true then
        S.petGUID, S.petAt = guid, now
        return false
    end

    if P.Show("宠物攻击", SLOT["宠物攻击"]) then
        S.petGUID, S.petAt = guid, now
        return true
    end
    return false
end

-- ============================================================
-- 恶魔学识：灵魂链接 / 诅咒增幅
-- ============================================================

function P.SoulLinkStep(spec)
    if spec ~= "恶魔学识" then return false end
    if not P.SpecOn(spec) then return false end
    if not P.On(spec, "SOUL_LINK", true) then return false end
    if not P.Known("灵魂链接", false) then return false end
    if not P.PetAlive() then return false end
    if P.Buff("灵魂链接") > 0 then return false end
    if P.Busy() or P.Mounted() then return false end
    local now = GetTime()
    -- 光环读不到时 Buff 恒为 0，2 秒节流避免每 tick 重复推荐
    if (now - (S.soulAt or 0)) < 2.0 then return false end
    if P.Show("灵魂链接", SLOT["灵魂链接"]) then
        S.soulAt = now
        return true
    end
    return false
end

function P.AmplifyStep(spec)
    if spec ~= "恶魔学识" then return false end
    if not P.SpecOn(spec) then return false end
    if not P.On(spec, "AMPLIFY", true) then return false end
    if not P.Known("诅咒增幅", false) then return false end
    if P.Buff("诅咒增幅") > 0 then return false end
    if not P.TargetOK() or not P.InRange() then return false end
    if P.Busy() or P.Mounted() then return false end
    local now = GetTime()
    if (now - (S.ampAt or 0)) < 1.5 then return false end
    if P.Show("诅咒增幅", SLOT["诅咒增幅"]) then
        S.ampAt = now
        return true
    end
    return false
end

-- ============================================================
-- 毁灭：燃烧 / 暗影灼烧判定
-- ============================================================

-- 燃烧会吃掉献祭：只在献祭末段或目标将死时打，别剪断最后一跳。
function P.CanConflagrate()
    if not P.SpecOn("毁灭") then return false end
    if not P.On("毁灭", "CONFLAG", true) then return false end
    local ttd = P.TTD()
    if ttd < 900 and ttd <= 2.0 then return true end
    local active, remain, known = AuraOf("献祭")
    if known then
        if not active then return false end
        if remain == nil then return false end
        return remain <= 1.2
    end
    -- 光环读不到：用排程的名义到期时间（施法回执写入）判最后一段
    local due = S.due["献祭"]
    if due and due > 0 then
        return (due - GetTime()) <= 1.2
    end
    return false
end

-- 献祭进入 1.6 秒末段且燃烧当下可用：DOT 段先别重挂，让 CoreStep 收尾。
function P.ImmolateEndingSoon()
    if not P.SpecOn("毁灭") then return false end
    if not P.On("毁灭", "CONFLAG", true) then return false end
    if type(WR_SpellUsable) ~= "function" then return false end
    if not P.Usable("燃烧") then return false end
    local active, remain, known = AuraOf("献祭")
    if known then
        if not active or remain == nil then return false end
        return remain <= 1.6
    end
    local due = S.due["献祭"]
    return (due ~= nil and due > 0 and (due - GetTime()) <= 1.6) or false
end

-- 暗影灼烧：低血 / 即将死亡 / 移动空档
function P.CanShadowburn()
    if not P.SpecOn("毁灭") then return false end
    if not P.On("毁灭", "SBURN", true) then return false end
    if P.HpPct("target") < 0.20 then return true end
    local ttd = P.TTD()
    if ttd < 900 and ttd <= 1.65 then return true end
    return P.Moving()
end

-- ============================================================
-- 事件：换目标重建起手队列
-- ============================================================

local frame = CreateFrame("Frame")
local events = {
    "PLAYER_TARGET_CHANGED",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_DEAD",
}
for i = 1, #events do
    pcall(frame.RegisterEvent, frame, events[i])
end

frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_TARGET_CHANGED" then
        P.ResetTarget()
    elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_DEAD" then
        P.Reset()
        -- 进世界/复活后若已有目标，立刻重建起手队列，不用等下一次换目标
        P.ResetTarget()
    end
end)

-- ============================================================
-- 调试：/wlkprt [aff|demo|dest|reset]
-- ============================================================

local function QueueText()
    if #S.queue == 0 then return "(空)" end
    return table.concat(S.queue, " > ")
end

SLASH_WLKPORT1 = "/wlkprt"
SlashCmdList["WLKPORT"] = function(msg)
    local arg = string.lower(tostring(msg or ""))
    if string.find(arg, "reset", 1, true) then
        P.Reset()
        P.ResetTarget()
        print("|cff9482C9[WarlockPort]|r 已重置排程与起手队列。")
        return
    end

    local spec = CurrentSpec()
    if string.find(arg, "aff", 1, true) or string.find(arg, "痛苦", 1, true) then
        spec = "痛苦"
    elseif string.find(arg, "demo", 1, true) or string.find(arg, "恶魔", 1, true) then
        spec = "恶魔学识"
    elseif string.find(arg, "dest", 1, true) or string.find(arg, "毁灭", 1, true) then
        spec = "毁灭"
    end

    local now = GetTime()
    print("|cff9482C9[WarlockPort]|r 专精=" .. spec
        .. " 排程=" .. (P.SpecOn(spec) and "开" or "关")
        .. " 起手=" .. (P.On(spec, "OPENER", true) and "开" or "关")
        .. " 夜幕=" .. (P.On(spec, "NIGHTFALL", true) and "开" or "关"))
    print("  队列=" .. QueueText()
        .. " 等待回执=" .. tostring(S.stepKey or "无"))
    local names = { "献祭", "腐蚀术", "生命虹吸", "痛苦灾祸", "末日灾祸" }
    for i = 1, #names do
        local n = names[i]
        local due = S.due[n]
        if due ~= nil then
            local left = due - now
            if left < 0 then left = 0 end
            print("  " .. n .. " 剩余名义=" .. string.format("%.1f", left) .. " 秒")
        end
    end
    print("  夜幕触发=" .. (P.HasShadowTrance() and "是" or "否")
        .. " 血量=" .. string.format("%.0f%%", P.HpPct("player") * 100)
        .. " 分流回血窗=" .. tostring(S.tapAt > 0 and (now - S.tapAt) <= 3))
    print("  宠物=" .. (P.PetAlive() and "活着" or "无/死")
        .. " 灵魂链接=" .. (P.Buff("灵魂链接") > 0 and "在" or "无")
        .. " 诅咒增幅=" .. (P.Buff("诅咒增幅") > 0 and "在" or "无"))
end
