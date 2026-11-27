-- ============================================================
-- Paladin_Forever_Holy_BH.lua
-- 彼岸花（无限服 2026-11-15 版）奶骑页 → MK 神圣主循环移植层
-- ------------------------------------------------------------
-- 只服务 PALADIN / 神圣：
--   · 文件头职业门 + 入口再判专精，惩戒 / 防护直接返回；
--   · 不注册 ZZ_*，不写 Core，不动其他职业。
--
-- 本层补的是 MK 奶骑页相对彼岸花还缺的三条（其余圣印 / 审判 /
-- 圣光守望 / 震击 / 圣光术 / 闪现 / 圣疗 / 红药 / 驱散 / 祝福 /
-- 过量停条 MK 已有，且默认值与彼岸花一致，不再重复挂逻辑）：
--   1. 坦克权重 SS_TANK_WEIGHT（-100..100）：
--      挑治疗对象时把坦克掉的血放大 / 缩小。
--      当作血量 = 1 - (1 - 实际血量) × (1 + 权重/100)
--      正数多奶坦克（40 → 50% 血当 30%），负数少奶（-50 → 50% 当 75%），
--      -100 = 永远当满血 = 不奶坦克。只影响选人，不影响治疗量。
--   2. 不加术士 SS_NO_WARLOCK：
--      开着时挑人奶不算术士（术士常用生命分流自己掉血），
--      但自己是术士时不受影响。
--   3. 技能等级 SS_FL_RANK / SS_HL_RANK / SS_HS_RANK：
--      0 = 最高级；1..N = 固定放该等级。通过重写对应宏实现
--      （色块只认技能名，真正决定放几级的是 AHK 按下的那条宏）。
--      圣光闪现 10 / 109，圣光术 110，神圣震击 113。
-- ============================================================

if WR_PlayerClass and WR_PlayerClass ~= "PALADIN" then return end

WR_PaladinBH = WR_PaladinBH or {}
local P = WR_PaladinBH
P.Holy = P.Holy or {}
local H = P.Holy

local function IsFn(v)
    local t = type(v)
    return t == "function" or t == "userdata"
end

local function CfgNum(key, def)
    if type(PigSet) ~= "table" then return def end
    local v = tonumber(PigSet[key])
    if v == nil then return def end
    return v
end

local function CfgOn(key, def)
    if type(PigSet) ~= "table" then return def end
    local v = PigSet[key]
    if v == nil then return def end
    return v ~= false and v ~= 0
end

-- ============================================================
-- 1. 不加术士
-- ============================================================
local function UnitClassFile(unit)
    if type(UnitClass) == "function" then
        local ok, _, cls = pcall(UnitClass, unit)
        if ok and type(cls) == "string" then return cls end
    end
    if IsFn(UnitClassBase) then
        local ok, cls = pcall(UnitClassBase, unit)
        if ok and type(cls) == "string" then return cls end
    end
    return nil
end

function H.ShouldSkipUnit(unit)
    if type(unit) ~= "string" or unit == "" then return false end
    -- 自己是术士时不受影响
    if unit == "player" then return false end
    if not CfgOn("SS_NO_WARLOCK", false) then return false end
    local okSame, same = pcall(UnitIsUnit, unit, "player")
    if okSame and same == true then return false end
    return UnitClassFile(unit) == "WARLOCK"
end

-- ============================================================
-- 2. 坦克权重
-- ============================================================
function H.TankWeight()
    local w = CfgNum("SS_TANK_WEIGHT", 0)
    if w > 100 then w = 100 elseif w < -100 then w = -100 end
    return w
end

-- 返回：调整后的 score, 是否跳过
--   score 越小越优先（MK 原语义：hp 直接比大小）
--   hp 0..1；权重 0 时完全沿用 MK 原公式（-0.02 坦克微优先）
function H.AdjustScore(unit, hp, score)
    local hp = tonumber(hp) or 1
    local w = H.TankWeight()
    local isTank = false
    if IsFn(WR_PaladinForeverHoly_IsTank) then
        local ok, v = pcall(WR_PaladinForeverHoly_IsTank, unit)
        isTank = ok and v == true
    end
    if not isTank then return score, false end
    if w == 0 then return (tonumber(score) or hp) - 0.02, false end
    if w <= -100 then return score, true end
    -- 坦克掉血按 (1 + w/100) 放大/缩小；血量越少差距越大
    local eff = 1 - (1 - hp) * (1 + w / 100)
    if eff < 0 then eff = 0 elseif eff > 1 then eff = 1 end
    local base = tonumber(score) or hp
    return base - hp + eff, false
end

-- ============================================================
-- 3. 技能等级：重写宏
-- ============================================================
local RANK_DEFS = {
    {
        var = "SS_FL_RANK", max = 7, spell = "圣光闪现",
        slots = {
            { 10,  "NUMPAD0",       "/CAST %s" },
            { 109, "ALT-SHIFT-F12", "/cast [@focus,help,nodead] %s; %s" },
        },
    },
    {
        var = "SS_HL_RANK", max = 9, spell = "圣光术",
        slots = {
            { 110, "ALT-SHIFT-F10", "/cast [@focus,help,nodead] %s; %s" },
        },
    },
    {
        var = "SS_HS_RANK", max = 4, spell = "神圣震击",
        slots = {
            { 113, "ALT-CTRL--", "/cast [@focus] %s" },
        },
    },
}

local function Ranked(spell, rank)
    rank = tonumber(rank) or 0
    if rank < 1 then return spell end
    return string.format("%s(等级 %d)", spell, math.floor(rank))
end

function H.ApplyHealRanks(force)
    if not IsFn(WR_CreateMacro) then return false end
    local sig = {}
    for i = 1, #RANK_DEFS do
        local def = RANK_DEFS[i]
        local rank = CfgNum(def.var, 0)
        if rank < 1 then rank = 0 end
        if rank > def.max then rank = def.max end
        sig[i] = rank
    end
    local key = table.concat(sig, "/")
    if not force and H.RankSig == key then return false end

    -- ★ 2026-11-27 修正：SetOverrideBindingClick / SetAttribute 在战斗锁定中
    --   会被客户端拒绝。旧实现先把 RankSig 记为「已应用」再写宏，战斗第一次
    --   调用失败后整场都不会重试，脱战后等级设置也不生效。现在战斗中直接
    --   返回 false，下个 tick 再试；全部写完才提交签名。
    if type(InCombatLockdown) == "function" then
        local okC, locked = pcall(InCombatLockdown)
        if okC and locked == true then return false end
    end

    for i = 1, #RANK_DEFS do
        local def = RANK_DEFS[i]
        local name = Ranked(def.spell, sig[i])
        for j = 1, #def.slots do
            local keyName, fmt = def.slots[j][2], def.slots[j][3]
            local ok, body = pcall(string.format, fmt, name, name)
            if ok then
                pcall(WR_CreateMacro, keyName, body)
            end
        end
    end
    H.RankSig = key
    return true
end
