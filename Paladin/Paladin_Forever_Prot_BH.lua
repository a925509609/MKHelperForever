-- ============================================================
-- Paladin_Forever_Prot_BH.lua
-- 彼岸花（无限服 2026-11-15 版）防骑页 → MK 防护主循环移植层
-- ------------------------------------------------------------
-- 只服务 PALADIN / 防护：
--   · 文件头职业门 + 每个入口再判一次专精，神圣 / 惩戒 / 其他职业直接返回；
--   · 不注册任何 ZZ_* 全局，不写 Core，不改别的职业文件。
--
-- 移植内容（彼岸花「防护」页里 MK 原先没有的四条）：
--   1. 圣殿骑士壁垒：战斗中自身血量 ≤ 阈值、身上没有自律、CD 好 → 放；
--   2. 愤怒审判（嘲讽）：目标已进战斗、没在打我、审判就绪且在射程 →
--      先换愤怒圣印，再审判（愤怒圣印的审判带嘲讽），完事由 MK 圣印状态机
--      自动换回常驻圣印；
--   3. 迅捷审判：审判剩余冷却 ≥ 阈值时，先放迅捷审判清掉审判 CD，
--      下一拍直接补一发审判（不等本地 CD 记账走完）；
--   4. 神圣之盾三条件：卡CD / 怪的目标是我 / 自身血量 ≤ 阈值，任一满足即补，
--      身上已有神圣之盾时后两条不再重复提示。
--
-- 颜色槽（职业专用段，不与 201-240 全局段冲突）：
--   72 = 圣殿骑士壁垒（宏 ALT-CTRL-F4）
--   73 = 迅捷审判     （宏 ALT-SHIFT-F4）
--   这两个槽原本是空位（Paladin_Macros.lua 里 197/200 已占用，72/73 是唯一空档）。
--   AHK 启动器的 ColorMap 需要按 gen_ahk_colormap.py 重新生成一次，
--   否则色块会亮、按键不会发。
-- ============================================================

if WR_PlayerClass and WR_PlayerClass ~= "PALADIN" then return end

WR_PaladinBH = WR_PaladinBH or {}
local P = WR_PaladinBH

local SLOT_BARRIER = 72
local SLOT_SWIFT   = 73

-- 本地冷却兜底（客户端 CD 在战斗中读不到，全靠施放成功事件记账）
local CD_BARRIER = 120   -- 圣殿骑士壁垒：2 分钟
local CD_SWIFT   = 60    -- 迅捷审判：1 分钟

local AURA_BARRIER = "圣殿骑士壁垒"
local AURA_BARRIER_ALT = "圣殿壁垒"
local AURA_FORBEARANCE = "自律"
local AURA_HOLY_SHIELD = "神圣之盾"

-- ============================================================
-- 小工具
-- ============================================================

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

-- type()=="function" 只认真 Lua 函数；离线夹具里的 Python 可调用对象是
-- "userdata"。两者都算可调用，避免夹具里整层静默失效。
local function IsFn(v)
    local t = type(v)
    return t == "function" or t == "userdata"
end

-- secret 安全布尔：读不到（secret / 非布尔）返回 nil，由调用方按保守值处理。
-- 直接 `secret == true` 在无限客户端会抛 "attempt to compare secret"，
-- 所以先把值判 secret 再比较。
local function SafeBool(v)
    if IsFn(WR_IsSecretValue) then
        local okS, s = pcall(WR_IsSecretValue, v)
        if okS and s == true then return nil end
    end
    if v == true or v == 1 then return true end
    if v == false or v == 0 then return false end
    return nil
end

-- 光环名包含指定圣印名？secret string 上直接 string.find 会抛错，必须 pcall。
local function AuraNameHas(name, needle)
    if type(name) ~= "string" or type(needle) ~= "string" then return false end
    local ok, found = pcall(string.find, name, needle, 1, true)
    return ok and found ~= nil
end

-- 自律（Forbearance）是 HARMFUL debuff，不是 HELPful buff。
-- ★ 2026-11-27：旧写法 WR_GetUnitBuffTime(player, "自律") 在 HARMFUL 表里
--   永远查不到 → 壁垒在自律期间照常点亮；圣疗 / 圣盾也不判自律 → 白按一次。
local function HasForbearance()
    if IsFn(WR_GetUnitDebuffTime) then
        local ok, v = pcall(WR_GetUnitDebuffTime, "player", AURA_FORBEARANCE)
        if ok then
            local n = tonumber(v)
            if n ~= nil and n > 0 then return true end
        end
        return false
    end
    local cache = type(WR_AuraCache) == "table" and WR_AuraCache["player"] or nil
    local auras = type(cache) == "table" and cache.HARMFUL or nil
    if type(auras) == "table" then
        for i = 1, #auras do
            local aura = auras[i]
            local nm = type(aura) == "table" and aura.name or nil
            if AuraNameHas(nm, AURA_FORBEARANCE) then return true end
        end
    end
    return false
end

-- 玩家是否在战斗中；读不到按「在战斗」处理（保命技能宁可多亮一次）。
local function InCombat()
    if not IsFn(WR_PaladinForever_PlayerInCombat) then return true end
    local ok, v = pcall(WR_PaladinForever_PlayerInCombat)
    if not ok then return true end
    local b = SafeBool(v)
    if b == nil then return true end
    return b
end

function P.IsProt()
    -- 1 秒缓存：WR_GetMyTalent 每次都要走天赋页扫描，主循环每 tick 调一次太浪费；
    -- 切天赋后最多 1 秒生效，对防护循环无感。
    local now = GetTime()
    if P.SpecCacheAt and (now - P.SpecCacheAt) < 1.0 then
        return P.SpecCache == true
    end
    local fn = WR_GetMyTalent
    if not IsFn(fn) then
        P.SpecCacheAt, P.SpecCache = now, false
        return false
    end
    local ok, spec = pcall(fn)
    local isProt = ok and spec == "防护"
    P.SpecCacheAt, P.SpecCache = now, isProt
    return isProt
end

-- 主开关：默认开；关掉后本文件所有步骤都不执行，防护回到 MK 原循环
local function MasterOn()
    return CfgOn("FH_BH_LOOP", true)
end

local function Known(name)
    if IsFn(WR_PaladinForever_SpellKnown) then
        local ok, v = pcall(WR_PaladinForever_SpellKnown, name)
        if ok and v == true then return true end
    end
    if IsFn(WR_Forever_IsSpellKnown) then
        local ok, v = pcall(WR_Forever_IsSpellKnown, name)
        if ok and v == true then return true end
    end
    return false
end

-- 自身 Buff 剩余时间；读不到返回 nil（secret / 接口缺失都算读不到）
local function SelfBuffRemain(name)
    if not IsFn(WR_GetUnitBuffTime) then return nil end
    local ok, v = pcall(WR_GetUnitBuffTime, "player", name)
    if not ok then return nil end
    -- ★ 2026-11-27 修正：WR_GetUnitBuffTime 对「没有这个 Buff」返回 0，
    --   旧实现 0 也是 number 直接 return → HasSelfBuff 恒真 →
    --   壁垒 / 圣盾 / 神圣之盾 全都判成「已有」，永远不放。
    if type(v) == "number" then
        if v > 0 then return v end
        return nil
    end
    if SafeBool(v) == true then return 1 end
    return nil
end

local function HasSelfBuff(name)
    return SelfBuffRemain(name) ~= nil
end

local function PlayerHP()
    if not IsFn(WR_GetUnitHP) then return 100 end
    local ok, hp = pcall(WR_GetUnitHP, "player")
    if ok and type(hp) == "number" then
        -- WR_GetUnitHP 返回 0..1 比例；本文件的阈值都是百分数（35/50/90）
        if hp <= 1.5 then return hp * 100 end
        return hp
    end
    return 100
end

-- 统一点亮入口：先写槽位映射（宏里已登记），再走 MK 的色块总闸
local function Show(skill, slot, cd)
    if not IsFn(WR_ColorFrame_ShowSkill) then return false end
    local ok
    if cd and cd > 0 and IsFn(WR_PaladinForever_ShowSkillCD) then
        ok = WR_PaladinForever_ShowSkillCD(skill, slot, cd)
    else
        ok = WR_ColorFrame_ShowSkill(skill, slot)
    end
    if ok then
        if IsFn(WR_PaladinForever_MarkPrompt) then
            pcall(WR_PaladinForever_MarkPrompt, skill, slot)
        end
        if IsFn(WR_PaladinForever_HideSkillLater) then
            pcall(WR_PaladinForever_HideSkillLater, skill, slot,
                WR_PaladinForever_PROMPT_HOLD or 1.5)
        end
    end
    return ok == true
end

-- ============================================================
-- 1. 圣殿骑士壁垒
-- ------------------------------------------------------------
-- 彼岸花口径：战斗中自己血量 ≤ 拉条、身上没有自律、冷却好、点了天赋才放；
--   护盾 8 秒、自律 1 分钟。拉到 0 = 关闭。
-- 读不到自律（secret）时按「没有」处理 —— 宁可多按一次，也不整场不放。
-- ============================================================
function P.BarrierStep()
    if not MasterOn() then return false end
    if not CfgOn("FH_BH_BARRIER", true) then return false end
    if not P.IsProt() then return false end

    local hpLine = CfgNum("FH_BH_BARRIER_HP", 35)
    if hpLine <= 0 then return false end
    if not (Known(AURA_BARRIER) or Known(AURA_BARRIER_ALT)) then return false end
    if PlayerHP() > hpLine then return false end
    if HasForbearance() then return false end
    if HasSelfBuff(AURA_BARRIER) or HasSelfBuff(AURA_BARRIER_ALT) then return false end

    if not InCombat() then return false end

    -- 本地兜底防连刷：本服施放成功事件对自定义技能不一定回传，
    -- 6 秒内不重复亮（自律/护盾一旦挂上，上面两个 Buff 门会接管）。
    local now = GetTime()
    if P.BarrierAt and (now - P.BarrierAt) < 6 then return false end
    -- 有成功施放记录时按本地 CD 挡；没有记录只按上面的 6 秒兜底重试。
    if IsFn(WR_PaladinForever_GetLastCastAt) then
        local okC, castAt = pcall(WR_PaladinForever_GetLastCastAt, AURA_BARRIER)
        if okC and type(castAt) == "number" and (now - castAt) < CD_BARRIER then
            return false
        end
    end
    -- 传 cd=0（不走 ShowSkillCD 的 20 秒中长 CD 重试），保命技能要更密的重试
    local shown = Show(AURA_BARRIER, SLOT_BARRIER, 0)
    if shown then P.BarrierAt = now end
    return shown
end

-- ============================================================
-- 1b. 保命三条：圣疗术 / 圣盾术 / 喝红药
-- ------------------------------------------------------------
-- 彼岸花防护页的三条拉条。MK 面板本来就有 FH_SL / FH_SDS 两个
-- 下拉，但循环从来不读（死开关）；FH_HXY 干脆没有。这里把它们
-- 接上，默认值与面板一致：FH_SL=6、FH_SDS=6 都是「不使用」。
-- 下拉序号 1..5 对应 10%..50%，6 = 关。
-- ============================================================
local function PctFromIndex(idx)
    local n = tonumber(idx)
    if not n or n < 1 or n > 5 then return nil end
    return n * 10
end

function P.LayHandsStep()
    if not MasterOn() then return false end
    if not P.IsProt() then return false end
    local line = PctFromIndex(CfgNum("FH_SL", 6))
    if not line then return false end
    if PlayerHP() > line then return false end
    if HasForbearance() then return false end
    if not Known("圣疗术") then return false end
    -- 圣疗 20 分钟 CD：第一发立刻亮，亮过就按完整 CD 锁，避免连按
    return Show("圣疗术", 48, 1200)
end

function P.DivineShieldStep()
    if not MasterOn() then return false end
    if not P.IsProt() then return false end
    local line = PctFromIndex(CfgNum("FH_SDS", 6))
    if not line then return false end
    if PlayerHP() > line then return false end
    if HasForbearance() then return false end
    if HasSelfBuff("圣盾术") then return false end
    if not Known("圣盾术") then return false end
    return Show("圣盾术", 18, 300)
end

function P.PotionStep()
    if not MasterOn() then return false end
    if not P.IsProt() then return false end
    local line = CfgNum("FH_HXY", 90)
    if line <= 0 then return false end
    if PlayerHP() >= line then return false end
    -- ★ 2026-11-27 修正：旧版没有战斗门，脱战跑路血量 <90% 也会一直亮 79，
    --   AHK 连按把红药当水喝。红药只在战斗中兜底。
    if not InCombat() then return false end
    if not IsFn(WR_Use_ZLYS) then return false end
    local okU, can = pcall(WR_Use_ZLYS)
    if not okU or can ~= true then return false end
    return Show("治疗药水", 79, 0)
end

-- ============================================================
-- 2. 愤怒审判（嘲讽）
-- ------------------------------------------------------------
-- 彼岸花口径：当前目标已经在战斗中、没在打我、在审判射程内，就
--   先换愤怒圣印再对它审判（愤怒圣印的审判带嘲讽）。
-- 两段式：phase 0 切印 → 等一个 GCD（≥0.8 秒）→ phase 1 审判。
-- 审判 CD 必须已就绪；迅捷审判正在跑的时候让路（SwiftStep 自己会接审判）。
-- ============================================================
local TAUNT_TIMEOUT = 6.0

function P.TauntStep()
    if not MasterOn() then return false end
    if not CfgOn("FH_BH_TAUNT", false) then return false end
    if not P.IsProt() then return false end
    if not Known("愤怒圣印") or not Known("审判") then return false end

    local now = GetTime()
    local phase = P.TauntPhase
    if phase and P.TauntAt and (now - P.TauntAt) > TAUNT_TIMEOUT then
        P.TauntPhase, P.TauntAt = nil, nil
        phase = nil
    end

    if not phase then
        -- 触发条件
        local okE, exists = pcall(UnitExists, "target")
        if not okE or SafeBool(exists) ~= true then return false end
        local okA, attackable = pcall(UnitCanAttack, "player", "target")
        if not okA or SafeBool(attackable) ~= true then return false end
        local okD, dead = pcall(UnitIsDeadOrGhost, "target")
        if okD and SafeBool(dead) == true then return false end
        -- 已经在打我 → 不需要嘲讽
        if IsFn(WR_PaladinForever_TargetTargetIsPlayer) then
            local okT, me = pcall(WR_PaladinForever_TargetTargetIsPlayer)
            if okT and SafeBool(me) == true then return false end
        end
        -- 目标得已经在战斗里（彼岸花口径）
        local okC, inC = pcall(UnitAffectingCombat, "target")
        if okC and SafeBool(inC) ~= true then return false end
        -- 审判必须就绪且在射程
        if IsFn(WR_PaladinForever_CanHitTarget) then
            local okR, can = pcall(WR_PaladinForever_CanHitTarget, "审判", "target")
            if not okR or SafeBool(can) ~= true then return false end
        end
        if IsFn(WR_PaladinForever_JudgementRemain) then
            local okJ, remain = pcall(WR_PaladinForever_JudgementRemain)
            if okJ and type(remain) == "number" and remain > 0.6 then return false end
        end
        -- 已经是愤怒圣印：不用切印，直接审判（审判本身带嘲讽）
        -- ★ 2026-11-27 修正：旧实现读 WR_PaladinForever_MainSeal()，那是面板里
        --   「选中的常驻圣印」，不是身上实际挂的圣印。默认面板选愤怒时它恒等于
        --   「愤怒圣印」→ 永远跳过切印；面板选光明时又永远误判没挂 → 实际身上
        --   已经是愤怒也会重复切印。改用引擎/缓存里的当前圣印名。
        local alreadyWrath = false
        if IsFn(WR_PaladinForever_SealBuffState) then
            local okS, state, nm = pcall(WR_PaladinForever_SealBuffState)
            if okS and state == "up" then
                alreadyWrath = AuraNameHas(nm, "愤怒圣印")
            elseif okS and state == "unknown" then
                -- 光环读不到：只有「30 秒内成功上过愤怒」才认为是愤怒，
                -- 避免开场第一次嘲讽时误判。
                local at = WR_PaladinForever_ProtSealCastAt
                if type(WR_PaladinForever_LastSealAppliedName) == "string"
                   and AuraNameHas(WR_PaladinForever_LastSealAppliedName, "愤怒圣印")
                   and type(at) == "number" and (now - at) < 30 then
                    alreadyWrath = true
                end
            end
        end
        if alreadyWrath then
            local shownNow = Show("审判", 2, 0)
            if shownNow then
                P.TauntPhase, P.TauntAt = nil, nil
            end
            return shownNow
        end
        -- 切印放行窗口（与光明/十字军/智慧审判同一机制）
        WR_PaladinForever_SealSwitchAllowUntil = now + 0.5
        -- ★ 不走 ShowSealBlock：它带「能平砍才允许切印」的门（CanMeleeSwing），
        --   而嘲讽的对象常在 8~10 码外、只是审判够得着。这里直接点亮 11 号色块。
        if Show("愤怒圣印", 11, 0) then
            P.TauntPhase, P.TauntAt = 1, now
            return true
        end
        return false
    end

    -- phase 1：等 GCD 后打审判
    if (now - (P.TauntAt or now)) < 0.8 then return false end
    if IsFn(WR_PaladinForever_CanHitTarget) then
        local okR, can = pcall(WR_PaladinForever_CanHitTarget, "审判", "target")
        if not okR or SafeBool(can) ~= true then
            P.TauntPhase, P.TauntAt = nil, nil
            return false
        end
    end
    local shown = Show("审判", 2, 0)
    if shown then
        P.TauntPhase, P.TauntAt = nil, nil
    end
    return shown
end

-- ============================================================
-- 3. 迅捷审判
-- ------------------------------------------------------------
-- 彼岸花口径：审判剩余冷却 ≥ 拉条秒数、目标能打且在审判射程内，
--   就放迅捷审判把审判冷却清掉，紧接着审判。
-- 两段式：phase 0 迅捷 → 等 GCD → phase 1 直接补审判（绕过本地 CD 记账）。
-- ============================================================
local SWIFT_TIMEOUT = 5.0

function P.SwiftStep()
    if not MasterOn() then return false end
    if not CfgOn("FH_BH_SWIFT", true) then return false end
    if not P.IsProt() then return false end
    if not Known("迅捷审判") or not Known("审判") then return false end

    local now = GetTime()
    local phase = P.SwiftPhase
    if phase and P.SwiftAt and (now - P.SwiftAt) > SWIFT_TIMEOUT then
        P.SwiftPhase, P.SwiftAt = nil, nil
        phase = nil
    end

    if not phase then
        -- ★ 2026-11-27 修正：迅捷只用于战斗中清审判 CD。旧版没战斗门，
        --   脱战（刚打完怪审判还在转）也会亮 73，AHK 直接空放 1 分钟 CD。
        if not InCombat() then return false end
        local threshold = CfgNum("FH_BH_SWIFT_CD", 6)
        if threshold <= 0 then return false end
        -- 刚放完迅捷+补审判的窗口内不重复亮（本地 4 秒兜底）
        if P.SwiftShownAt and (now - P.SwiftShownAt) < 4 then return false end
        if not IsFn(WR_PaladinForever_JudgementRemain) then return false end
        local okJ, remain = pcall(WR_PaladinForever_JudgementRemain)
        if not okJ or type(remain) ~= "number" then return false end
        if remain < threshold then return false end
        if IsFn(WR_PaladinForever_CanHitTarget) then
            local okR, can = pcall(WR_PaladinForever_CanHitTarget, "审判", "target")
            if not okR or SafeBool(can) ~= true then return false end
        end
        if IsFn(WR_PaladinForever_GetLastCastAt) then
            local okC, castAt = pcall(WR_PaladinForever_GetLastCastAt, "迅捷审判")
            if okC and type(castAt) == "number" and (now - castAt) < CD_SWIFT then
                return false
            end
        end
        local shown = Show("迅捷审判", SLOT_SWIFT, 0)
        if shown then
            P.SwiftPhase, P.SwiftAt = 1, now
            P.SwiftShownAt = now
        end
        return shown
    end

    if (now - (P.SwiftAt or now)) < 0.8 then return false end
    if IsFn(WR_PaladinForever_CanHitTarget) then
        local okR, can = pcall(WR_PaladinForever_CanHitTarget, "审判", "target")
        if not okR or SafeBool(can) ~= true then
            P.SwiftPhase, P.SwiftAt = nil, nil
            return false
        end
    end
    local shown = Show("审判", 2, 0)
    if shown then
        P.SwiftPhase, P.SwiftAt = nil, nil
    end
    return shown
end

-- ============================================================
-- 4. 神圣之盾三条件（供主循环的 holyShieldEligible 调用）
-- ------------------------------------------------------------
-- 彼岸花口径：勾了几个条件就任一满足即放——
--   · 卡CD使用（默认勾）：冷却好了就放，不看身上有没有；
--   · 怪的目标是我：当前目标正在打我、身上没有神圣之盾才补；
--   · 自身血量：自己血量 ≤ 拉条、身上没有神圣之盾才补。
-- 三个都不勾 = 不放（返回 false）。
-- ============================================================
function P.HolyShieldByConditions()
    -- nil = 本模块不接管，主循环继续用 MK 原规则
    if not MasterOn() then return nil end
    if not CfgOn("FH_BH_SHIELD", true) then
        return nil
    end
    if not P.IsProt() then return nil end
    if not Known("神圣之盾") then return false end

    local meMode  = CfgOn("FH_SZS_TARGETME", false)
    local hpLine  = CfgNum("FH_SZS_HP", 0)
    -- 兼容 MK 旧语义：
    --   · 默认（目标为我未勾、血量线 0）→ 卡CD模式，与原「神圣之盾」一致；
    --   · 勾了「目标为我」→ 只按目标判断，除非再显式勾「卡CD」；
    --   · 设了血量线 → 默认让位给血量条件（想同时卡CD 就勾上「卡CD」）。
    local cdMode  = CfgOn("FH_SZS_CD", false) or (not meMode and hpLine <= 0)
    local hpMode  = hpLine > 0 and PlayerHP() <= hpLine

    if not (cdMode or meMode or hpMode) then return false end

    local shieldUp = HasSelfBuff(AURA_HOLY_SHIELD)
    if cdMode then return true end          -- 卡 CD：身上有没有都打
    if shieldUp then return false end        -- 另外两条：有盾就不补
    if meMode then
        if IsFn(WR_PaladinForever_TargetTargetIsPlayer) then
            local okT, me = pcall(WR_PaladinForever_TargetTargetIsPlayer)
            if okT and SafeBool(me) == true then return true end
        end
    end
    if hpMode then return true end
    return false
end

-- ============================================================
-- 入口：主循环每 tick 调用一次
--   返回 true = 本 tick 已点亮色块，调用方直接 return true；
--   返回 false = 没接管，继续走 MK 原有链路。
-- 顺序：壁垒（保命）→ 嘲讽 → 迅捷。
-- ============================================================
function P.PreStep()
    if not MasterOn() then return false end
    if not P.IsProt() then return false end

    local okB, rB = pcall(P.BarrierStep)
    if okB and rB == true then return true end

    local okL, rL = pcall(P.LayHandsStep)
    if okL and rL == true then return true end

    local okD, rD = pcall(P.DivineShieldStep)
    if okD and rD == true then return true end

    local okP, rP = pcall(P.PotionStep)
    if okP and rP == true then return true end

    local okT, rT = pcall(P.TauntStep)
    if okT and rT == true then return true end

    local okS, rS = pcall(P.SwiftStep)
    if okS and rS == true then return true end

    return false
end

-- 供主循环查询：奉献数量阈值（0 = 不使用）
function P.ConsecrationMin()
    local n = CfgNum("FH_FX_N", 3)
    if n <= 0 then return nil end
    return math.floor(n)
end
