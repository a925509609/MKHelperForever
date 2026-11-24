-- ★ 2026-11-17 职业隔离：非本职业直接跳过，避免职业代码/全局符号污染
if WR_PlayerClass and WR_PlayerClass ~= "PRIEST" then return end
-- ============================================================
-- Priest_Forever.lua  《魔兽世界：无限》(Forever) PRIEST 完整循环
-- ------------------------------------------------------------
-- 机械转译自原 SoD 旋转：移除全部 WR_SoD_HasRune 符文门（无限无符文系统），
-- 改走 WR_SpellUsable（已含 WR_Forever_SkillAbsent 缺失闸门）+ WR_Forever_IsSpellKnown。
-- 无限里真实存在的经典/TBC 技能按原名解析；缺失的 WotLK/SoD 专属技能由闸门跳过。
-- ============================================================

-- ============================================================
-- ★ 2026-11-23 修复：聊天刷 178 次
--   `Priest_Forever.lua:13: attempt to call a nil value`
-- ------------------------------------------------------------
-- 原「第 0 步 自动丢魔杖」调用 WR_UnitIsNPC —— 全仓库（Core/Priest/其它职业）
-- 都没有这个函数，于是每个 tick 都在进入专精分支之前抛错：
--   · 牧师三个专精的循环整体不执行；
--   · 上一 tick 亮着的色块没人收，AHK 按着旧槽位一直发键。
-- 同一段还把「丢魔杖」写死槽位 1，而槽位 1 = 吸血鬼之触宏（NUMPAD1）——
-- 即使判空修好，点亮槽 1 也会按出吸血鬼之触。
--
-- 现在：判定抽成 WR_PriestWandTargetOK（secret 防护），
-- 槽位统一走 198（ALT-CTRL-NUMPADPLUS → `/cast [nochanneling] !射击`，
-- 真机 tooltip：射击 = spellID 5019，1.1 秒施法时间，30 码）。
-- ★ 2026-11-23 最终口径：
--   · 宏带 ! 前缀（/cast [nochanneling] !射击），重复按不会把射击按停；
--   · 确认正在射击 → 不亮 198，立即放行专精循环；
--   · 专精一有动作就收口 198，不留色块被 AHK 连按；
--   · 0.8 秒防连发窗口，没确认射击就补一发，不再等 2 秒发呆。
-- ============================================================

-- 射击状态：
--   lit        = 最近一次点亮 198 的时刻（未确认射击时的重试窗口）
--   seen       = 最近一次确认「正在射击」的时刻
--   confirmed  = 已经确认打出过射击；确认后不再重复按，减少无谓发键
--   confirmedAt= 最近一次确认时刻
--   epoch      = 换目标/进战斗的复位时刻，早于它的旧施放记录不算数
-- 重试间隔：0.8 秒。宏已改 /cast [nochanneling] !射击，! 前缀保证
-- 重复按不会把自动射击按停，所以这里只需要防「同一 tick 连发」，
-- 不再需要 2 秒的长窗口（那会让换目标/被打断后最多发呆 2 秒）。
WR_PriestShootIntervalSec = 0.8
-- 单次点亮保持窗口：色块亮这么久，保证 AHK 的取色轮询一定能读到；
-- 之后到 0.8 秒前保持熄灭，避免色块常亮被 AHK 连续发键。
WR_PriestShootHoldSec = 0.45
WR_PriestShootSeenTTL = 2.5
WR_PriestShootState = {
    lit = 0, seen = 0,
    guid = nil, confirmed = false, confirmedAt = 0, epoch = 0,
    scanAt = 0, autoRepeat = false,
    wasCombat = false,
}

-- 最近一次换目标的时刻（PLAYER_TARGET_CHANGED）。
-- 战斗里 UnitGUID 可能是 secret，不能把「痛的施放记录」和当前目标做 GUID
-- 绑定；改用事件时间做归属闸：施放记录晚于当前目标被选中的时刻，才认定
-- 这一发是打给当前目标的。换目标后旧目标的记录自动失效。
WR_PriestTargetChangedAt = 0

-- secret boolean/string 安全收敛：比较本身也可能抛错，所以连比较一起 pcall。
local function WR_PriestSafeTrue(v)
    local ok, hit = pcall(function() return v == true end)
    return ok and hit == true
end
local function WR_PriestSafeFalse(v)
    local ok, hit = pcall(function() return v == false end)
    return ok and hit == true
end
local function WR_PriestNonEmpty(v)
    local ok, hit = pcall(function() return v ~= nil and v ~= "" end)
    return ok and hit == true
end

local function WR_PriestHideShoot()
    if type(WR_HideSkillColorSlot) == "function" then
        pcall(WR_HideSkillColorSlot, "射击", 198)
    end
end

local function WR_PriestShootResetConfirm()
    WR_PriestShootState.confirmed = false
    WR_PriestShootState.confirmedAt = 0
    WR_PriestShootState.lit = 0
    WR_PriestShootState.seen = 0
    WR_PriestShootState.autoRepeat = false
    WR_PriestShootState.scanAt = 0
end

-- 轻量复位：只清「正在射击」确认，保留 IsAutoRepeatAction 的扫描缓存。
-- 专精每 tick 有动作时都会走这里；若连 scanAt 一起清，等于每 tick 扫 120 个
-- 动作条格子，10 tick/秒就是 1200 次 pcall。
local function WR_PriestShootClearConfirm(resetLit)
    WR_PriestShootState.confirmed = false
    WR_PriestShootState.confirmedAt = 0
    if resetLit then WR_PriestShootState.lit = 0 end
end

-- 通用单位 GUID 读取：secret/空串一律当作「读不到」。
-- 绝不能把 secret 值直接拿去和旧值比较 —— 会抛
-- "attempt to compare a secret value"，外层 pcall 一吞就把整步判死。
local function WR_PriestUnitGUID(unit)
    if type(UnitGUID) ~= "function" then return nil end
    local ok, g = pcall(UnitGUID, unit)
    if not ok then return nil end
    if type(WR_IsSecretValue) == "function" then
        local okS, secret = pcall(WR_IsSecretValue, g)
        if okS and secret then return nil end
    end
    if type(g) ~= "string" then return nil end
    local okE, empty = pcall(function() return g == "" end)
    if not okE or empty then return nil end
    return g
end

local function WR_PriestShootGUID()
    return WR_PriestUnitGUID("target")
end

-- 换目标复位：GUID 在战斗里可能是 secret，PLAYER_TARGET_CHANGED 是唯一
-- 不依赖 GUID 的换目标信号。宏已改 /cast [nochanneling] !射击（! 前缀），
-- 重复按不会把射击按停，所以换目标后可以放心立刻补一发。
-- 同时清掉痛的归属，避免旧目标的「刚提示过」压住新目标的痛。
function WR_PriestShootOnTargetChanged()
    WR_PriestTargetChangedAt = GetTime()
    -- 换目标 epoch：本服的权威换目标信号（GUID 在战斗里可能读不到）。
    -- 递增后，上一只怪锁定的钥匙自动失效，新目标重新锁一把。
    WR_PriestPainEpoch = (WR_PriestPainEpoch or 0) + 1
    WR_PriestPainKeySnap.epoch = -1
    WR_PriestPainKeySnap.key = nil
    WR_PriestShootState.guid = nil
    WR_PriestShootState.epoch = GetTime()
    WR_PriestShootResetConfirm()
    if type(WR_PriestPainAsked) == "table" then
        WR_PriestPainAsked.guid = nil
        WR_PriestPainAsked.unit = nil
        WR_PriestPainAsked.at = 0
    end
    -- 血量差分样本按目标归属；战斗中 GUID 可能是 secret，靠事件复位才可靠。
    -- 不复位的话，换到一只残血同名怪会继承上一只的掉血速率。
    if type(WR_PriestPainTTDSample) == "table" then
        WR_PriestPainTTDSample.unit = nil
        WR_PriestPainTTDSample.guid = nil
        WR_PriestPainTTDSample.hp = 0
        WR_PriestPainTTDSample.metric = nil
        WR_PriestPainTTDSample.at = 0
        WR_PriestPainTTDSample.ttd = nil
        WR_PriestPainTTDSample.ttdAt = 0
    end
    if type(WR_PriestPainTipCache) == "table" then
        WR_PriestPainTipCache.unit = nil
        WR_PriestPainTipCache.at = 0
        WR_PriestPainTipCache.value = nil
    end
end

if type(CreateFrame) == "function" then
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_TARGET_CHANGED")
    f:SetScript("OnEvent", function() WR_PriestShootOnTargetChanged() end)
end

local function WR_PriestShootIsName(name)
    if type(name) ~= "string" then return false end
    local ok, hit = pcall(function()
        return name == "射击" or name == "Shoot" or name == "魔杖"
    end)
    return ok and hit == true
end

-- 把「最近一次玩家施放」分类：shoot / other / unknown。
-- 关键：secret 名字/ID 一律归为 unknown，不能当成「别的法术打断了射击」，
-- 否则战斗中每个射击事件都会被误判成打断 → 2 秒后再按一次把射击按停。
local function WR_PriestShootCastKind(cast)
    if type(cast) ~= "table" then return "unknown" end
    local sid = cast.spellID
    local sidType = type(sid)
    if sidType == "number" or sidType == "string" then
        local okS, secret = pcall(function()
            return type(WR_IsSecretValue) == "function" and WR_IsSecretValue(sid) == true
        end)
        if okS and secret then return "unknown" end
        if sidType == "number" then
            local okZ, zero = pcall(function() return sid == 0 end)
            if okZ and not zero then
                local okEq, shoot = pcall(function() return sid == 5019 end)
                if okEq then return shoot and "shoot" or "other" end
            end
        end
    end
    local name = cast.spellName
    if type(name) ~= "string" then return "unknown" end
    local okS, secret = pcall(function()
        return type(WR_IsSecretValue) == "function" and WR_IsSecretValue(name) == true
    end)
    if okS and secret then return "unknown" end
    local okE, empty = pcall(function() return name == "" end)
    if not okE or empty then return "unknown" end
    local okN, shoot = pcall(function()
        return name == "射击" or name == "Shoot" or name == "魔杖"
    end)
    if okN then return shoot and "shoot" or "other" end
    return "unknown"
end

local function WR_PriestShootMarkSeen(now)
    WR_PriestShootState.seen = now
    WR_PriestShootState.confirmed = true
    WR_PriestShootState.confirmedAt = now
end

-- 最近一次「射击」确认：本地施放记账 + 事件桥的最后一次玩家施法。
-- 返回：recent=最近是否有射击记录；last=最近一次玩家施放时刻（用于判断射击是否被其它法术打断）。
local function WR_PriestShootRecentCast(now)
    local best, last = nil, nil
    local epoch = WR_PriestShootState.epoch or 0
    if type(WR_Forever_CastLogByID) == "table" then
        local at = WR_Forever_CastLogByID[5019]
        if type(at) == "number" and at >= (epoch - 0.5) then best = at end
    end
    if type(WR_Forever_CastLog) == "table" then
        local names = { "射击", "Shoot", "魔杖" }
        for i = 1, #names do
            local at = WR_Forever_CastLog[names[i]]
            if type(at) == "number" and at >= (epoch - 0.5) and (best == nil or at > best) then
                best = at
            end
        end
    end
    local lastCast = WR_Forever_LastPlayerCast
    if type(lastCast) == "table" then
        local t = lastCast.time
        if type(t) == "number" and t > 0 then
            last = t
            if WR_PriestShootCastKind(lastCast) == "shoot" then
                if t >= (epoch - 0.5) and (best == nil or t > best) then best = t end
            end
        end
    end
    if best ~= nil then
        local ok, fresh = pcall(function() return (now - best) <= WR_PriestShootSeenTTL end)
        if ok and fresh then
            WR_PriestShootMarkSeen(now)
            return true, last
        end
    end
    return false, last
end

-- 是否正在自动射击。真机 2026-11-23 实测：
--   · IsAutoRepeatSpell("射击") 恒 nil —— 本服不认这个法术；
--   · IsCurrentSpell(5019) 在射时也会出现 false（只在 1.1 秒施法窗口内 true）；
--   · IsAutoRepeatAction 动作条扫描在射时恒 true（0.5 秒缓存）；
--   · UNIT_SPELLCAST_SUCCEEDED(5019) 每次射击刷新。
-- 所以只把「肯定证据为 true」当在射；任何单通道 false 都不代表停射。
-- 停射由 confirmedAt 超过 TTL、且所有通道都没有肯定证据来判定。
local function WR_PriestShootAutoRepeat(now)
    if type(IsAutoRepeatSpell) == "function" then
        local keys = { "射击", "Shoot", 5019 }
        for i = 1, #keys do
            local ok, v = pcall(IsAutoRepeatSpell, keys[i])
            if ok and WR_PriestSafeTrue(v) then
                WR_PriestShootMarkSeen(now)
                return true
            end
        end
    end
    if type(IsAutoRepeatAction) ~= "function" then return false end
    if (now - (WR_PriestShootState.scanAt or 0)) < 0.5 then
        return WR_PriestShootState.autoRepeat == true
    end
    WR_PriestShootState.scanAt = now
    local found = false
    for i = 1, 120 do
        local ok, v = pcall(IsAutoRepeatAction, i)
        if ok and WR_PriestSafeTrue(v) then found = true; break end
    end
    WR_PriestShootState.autoRepeat = found
    if found then WR_PriestShootMarkSeen(now) end
    return found
end

-- 只回答「此刻有没有明确证据表明正在射击」，不带 confirmed 记忆。
-- 痛优先步要用它放行「射击」，但绝不能放行惩击/治疗等读条。
-- 返回：evidence（true/false）, lastCastAt（最近一次玩家施放时刻，可能为 nil）
local function WR_PriestShootEvidence(now)
    now = now or GetTime()
    if type(IsCurrentSpell) == "function" then
        local okId, shooting = pcall(IsCurrentSpell, 5019)
        if okId and WR_PriestSafeTrue(shooting) then
            WR_PriestShootMarkSeen(now)
            return true
        end
        local okName, shootingName = pcall(IsCurrentSpell, "射击")
        if okName and WR_PriestSafeTrue(shootingName) then
            WR_PriestShootMarkSeen(now)
            return true
        end
    end
    if WR_PriestShootAutoRepeat(now) then return true end
    if type(WR_SafeCastingName) == "function" then
        local ok, v = pcall(WR_SafeCastingName, "player")
        if ok and WR_PriestShootIsName(v) then
            WR_PriestShootMarkSeen(now)
            return true
        end
    end
    if type(WR_SafeChannelName) == "function" then
        local ok, v = pcall(WR_SafeChannelName, "player")
        if ok and WR_PriestShootIsName(v) then
            WR_PriestShootMarkSeen(now)
            return true
        end
    end
    -- 施放记账只在「最近一次玩家施放不是明确其它法术」时才算证据。
    -- 否则刚读了一个治疗/惩击，2.5 秒内的旧射击记录会把痛误判成「射击中」，
    -- 让痛在治疗读条期间抢色块。
    local lastCast = WR_Forever_LastPlayerCast
    local lastKind = WR_PriestShootCastKind(lastCast)
    if lastKind == "other" then
        local at = type(lastCast) == "table" and lastCast.time or nil
        return false, at
    end
    local recent, lastCastAt = WR_PriestShootRecentCast(now)
    if recent then return true, lastCastAt end
    return false, lastCastAt
end

-- 确认「正在射击」：多通道，任一肯定证据即 true。
function WR_PriestIsShooting()
    local now = GetTime()
    local evidence, lastCastAt = WR_PriestShootEvidence(now)
    if evidence then return true end
    -- ★ 2026-11-23 真机修复「魔杖发呆」：
    --   用户日志 AutoRepeat=nil IsCurrentSpell=false 确认=true lit 距今 9 秒。
    --   旧实现只要 confirmed=true 就永久认定在射 → 魔杖永不补按 → 站桩。
    --   2.5 秒内没有任何肯定证据（IsCurrentSpell / AutoRepeat / 新鲜施放
    --   记账）→ 射击已经停了，清确认，让 WandStep 允许补一发。
    --   宏带 ! 前缀，补按不会把仍在进行的射击按停；仍在射时
    --   IsCurrentSpell 每 tick 刷新 confirmedAt，不会误判过期。
    if WR_PriestShootState.confirmed then
        local confirmedAt = WR_PriestShootState.confirmedAt or 0
        local okStale, stale = pcall(function() return (now - confirmedAt) > WR_PriestShootSeenTTL end)
        if okStale and stale then
            WR_PriestShootResetConfirm()
        end
    end
    -- 已确认过射击后，只要没有「更新的非射击施放」就视为仍在射击。
    -- 宏带 ! 前缀后重复按不会按停，但这层记忆仍能减少无谓发键。
    if WR_PriestShootState.confirmed and type(lastCastAt) == "number" then
        local confirmedAt = WR_PriestShootState.confirmedAt or 0
        local okNewer, newer = pcall(function() return lastCastAt > confirmedAt + 0.05 end)
        if okNewer and newer then
            local lastCast = WR_Forever_LastPlayerCast
            local kind = WR_PriestShootCastKind(lastCast)
            if kind == "other" then
                -- 玩家读了其它法术 → 射击已被打断，允许下一轮重新补射。
                WR_PriestShootResetConfirm()
                return false
            elseif kind == "shoot" then
                WR_PriestShootMarkSeen(now)
            end
        end
    end
    if WR_PriestShootState.confirmed then return true end
    return false
end

-- 战斗内魔杖步。
-- lightAllowed=false：只做「收口」—— 把所有不该亮 198 的情形主动熄灭，
--   不点亮。专精循环本 tick 有动作时调用一次，防止上一 tick 的 198
--   留在屏幕上被 AHK 连按。
-- lightAllowed=true（默认）：前面都没动作时补一发射击。
-- 返回 true = 本 tick 提示射击；false = 不提示。
function WR_PriestWandStep(lightAllowed)
    if lightAllowed == nil then lightAllowed = true end
    local now = GetTime()
    if not PigSet.MS_AUTO_WAND then
        WR_PriestShootResetConfirm()
        WR_PriestHideShoot()
        return false
    end
    local combat = false
    if type(UnitAffectingCombat) == "function" then
        local ok, v = pcall(UnitAffectingCombat, "player")
        combat = ok and WR_PriestSafeTrue(v)
    end
    if not combat then
        WR_PriestShootState.wasCombat = false
        WR_PriestShootState.guid = nil
        WR_PriestShootResetConfirm()
        WR_PriestHideShoot()
        return false
    end
    if not WR_PriestShootState.wasCombat then
        -- 新一场战斗：清确认，允许立刻补第一发。
        WR_PriestShootState.wasCombat = true
        WR_PriestShootState.epoch = now
        WR_PriestShootResetConfirm()
    end
    if not WR_PriestWandTargetOK("target") then
        WR_PriestHideShoot()
        return false
    end
    local guid = WR_PriestShootGUID()
    if guid ~= nil and WR_PriestShootState.guid ~= guid then
        -- 换目标：旧目标的射击记录全部作废，立刻允许新目标补一发。
        WR_PriestShootState.guid = guid
        WR_PriestShootState.epoch = now
        WR_PriestShootResetConfirm()
    end
    if WR_PriestIsShooting() then
        WR_PriestHideShoot()
        return false
    end
    if not lightAllowed then
        -- 本 tick 有专精动作/痛优先：只收口，不抢色块。
        WR_PriestHideShoot()
        return false
    end
    local lit = WR_PriestShootState.lit or 0
    local since = now - lit
    -- 保持窗口：198 继续亮着，让 AHK 在它的扫描周期内至少读到一次。
    -- 不刷新 lit，所以窗口从「本次点亮」起算，不会无限续期。
    if lit > 0 and since < WR_PriestShootHoldSec then
        if type(WR_ColorFrame_ShowSkill) == "function" then
            pcall(WR_ColorFrame_ShowSkill, "射击", 198)
        end
        return true
    end
    local okWait, waiting = pcall(function() return since < WR_PriestShootIntervalSec end)
    if okWait and waiting then
        WR_PriestHideShoot()
        return false
    end
    if type(WR_ColorFrame_ShowSkill) == "function" then
        local shown = WR_ColorFrame_ShowSkill("射击", 198)
        if shown then
            WR_PriestShootState.lit = now
            return true
        end
    end
    return false
end

-- 敌对目标判定：存在 + 活着 + 不是友方。
-- Forever 12.x 战斗中 UnitIsDeadOrGhost / UnitIsFriend 可能是 secret boolean，
-- 直接 == 比较会抛错，所以「调用 + 比较」一起放进 pcall；读不到按放行处理
-- （宁可多判一次，不可把整条循环打断）。
function WR_PriestHostileTargetOK(unit)
    if type(UnitExists) ~= "function" then return false end
    local okE, exists = pcall(UnitExists, unit)
    if not okE or exists ~= true then return false end
    if type(UnitIsDeadOrGhost) == "function" then
        local okD, dead = pcall(function() return UnitIsDeadOrGhost(unit) == true end)
        if okD and dead then return false end
    end
    if type(UnitIsFriend) == "function" then
        local okF, friend = pcall(function() return UnitIsFriend("player", unit) == true end)
        if okF and friend then return false end
    end
    return true
end

-- 魔杖目标判定：敌对 + 不是玩家 + 30 码内。
-- ★ 2026-11-23 真机修正：牧师本体的攻击动作叫「射击」（spellID 5019，
--   1.1 秒施法时间，tooltip 明写 30 码）。不建宏的话 AHK 只会碰游戏自己的
--   绑定键（宏走 SetOverrideBindingClick，和常规绑定不同通道，不冲突）。
function WR_PriestWandTargetOK(unit)
    if not WR_PriestHostileTargetOK(unit) then return false end
    if type(UnitIsPlayer) == "function" then
        local okP, isPlayer = pcall(function() return UnitIsPlayer(unit) == true end)
        if okP and isPlayer then return false end
    end
    if type(UnitCanAttack) == "function" then
        local okA, can = pcall(function() return UnitCanAttack("player", unit) == true end)
        if okA and not can then return false end
    end
    if type(WR_UnitRange) == "function" then
        local okR, inRange = pcall(function()
            local r = WR_UnitRange(unit)
            -- 读不到距离（nil）不拦；读到数字才判 30 码
            -- 999 是 WR_UnitRange 的「读不到」哨兵值（Core/Core_Functions.lua:3203），
            -- 必须和「明确超距」分开，否则战斗中 secret 会把整条魔杖分支误杀。
            return type(r) ~= "number" or r == 999 or r <= 30
        end)
        if okR and inRange == false then return false end
    end
    return true
end

-- ============================================================
-- 暗言术：痛 · 战斗内维持判定
-- ------------------------------------------------------------
-- 本服（Forever 12.x）在战斗中把光环设成 secret：索引、槽位、经典 UnitDebuff
-- 三条读取通道全部被拒（"Auras cannot be accessed when secret
-- while tainted"）。旧写法把「读不到」当成「没有痛」→ 每 tick 都点亮痛的
-- 槽位，AHK 连按 → 痛被反复重上，看起来就是「色块一直亮」。
--
-- 这里补本地施放记账（UNIT_SPELLCAST_SUCCEEDED → WR_Forever_CastLog）：
--   ① 光环读得到 → 以光环为准；
--   ② 读不到 → 先看「最近一次痛的施放成功记录」：
--        · 记录晚于当前目标被选中的时刻 → 认定当前目标有痛，持续时间内
--          不再提示。**手动释放的痛也走这条**，否则手动补完还会自动补一发；
--        · 成功证据优先于失败：AHK 在 GCD 内重复按同一个色块会让客户端
--          回「痛失败」，旧实现先看失败 → 把刚打上的痛当成没打上 → 反复补。
--   ③ 没有成功记录才看本地提示账：
--        · 只有提示记录、没有施放回执 → 按满持续时间压住；
--        · 客户端明确回「痛失败」→ 允许重试，但受 WR_PriestPainRetryGap
--          节流，GCD 内不会每 tick 重亮。
--   ④ 战斗里 UnitGUID 本身也可能是 secret：不能拿它和旧值比较（会抛
--      "attempt to compare a secret value"）。GUID 读不到时退回按单位 token
--      归属（本模块只对 "target" 上痛），换目标由 PLAYER_TARGET_CHANGED 清账。
-- ============================================================
WR_PriestPainDuration = 18   -- 3.3.5 暗言术：痛基础持续 18 秒
-- 明确失败 / 漏按后的最小重试间隔：GCD（1.5 秒）内重按只会再失败一次。
WR_PriestPainRetryGap = 1.2
-- 单次提示保持窗口：AHK 扫描 30ms、同色重按间隔 50~150ms，
-- 至少亮 0.5 秒才能稳定读到；窗口内不重新记账，到期即收，不会无限续命。
WR_PriestPainPromptHold = 0.5
-- 各 rank 的 spellID：记账走 ID 通道时用（名字在战斗中可能读不到）
WR_PriestPainIDs = { 589, 594, 970, 992, 2767, 10892, 10893, 10894, 25368, 48113 }
WR_PriestPainAsked = { guid = nil, unit = nil, at = 0 }

-- ============================================================
-- 痛 · 按目标归属的记忆（2026-11-23 真机第二轮）
-- ------------------------------------------------------------
-- 现象：痛已经挂在 A 身上，切到 B 再切回 A → 又补一发（用户实测，
--   `[MK 痛] ... 换目标=44938.54 施放=44939.07`，切回后 0.5 秒内重上）。
-- 成因两条，缺一条都复现：
--   ① 换目标把本地账本（asked / cast owner / 提示缓存）全清了；
--   ② 提示数据流在 PLAYER_TARGET_CHANGED 之后头几帧还没就绪 → 未知，
--      未知走账本 → 账本 0 → 判缺 → 点亮 → AHK 按键。
-- 战斗里 UnitGUID / UnitName 还可能短暂 secret（Core/GX.lua:1830 防骑
-- 智慧审判的同款盲区：事件时刻 secret、查询时刻恢复可读）。照那套三件套做：
--   ① PLAYER_TARGET_CHANGED 递增 epoch（唯一不依赖 GUID 的换目标信号）；
--   ② 每个 epoch 第一次读到的钥匙（GUID 或名字）锁定复用，中途漂移不改钥匙；
--   ③ 钥匙 + 确认证据（提示命中 / 光环命中 / 施放成功）记 18 秒到期，
--      切回同一把钥匙直接认账，不再依赖提示通道当场可读。
-- ============================================================
WR_PriestPainEpoch = 0
WR_PriestPainKeySnap = { epoch = -1, key = nil }
WR_PriestPainPresent = {}
WR_PriestPainPresentCap = 96
-- 名字钥匙（GUID 读不到时的兜底）窗口压到 4 秒：同名怪在 WoW 里很常见
-- （一堆「巫翼杀戮者」），18 秒会把同名的另一只也压住。GUID 钥匙仍按 18 秒。
WR_PriestPainNameMemory = 4
-- 换目标后的提示数据沉降窗口：提示通道还没就绪、而记忆里确实有刚上过痛的
-- 目标时，先按住这一小段，等下一帧再判，绝不靠猜补一发。
WR_PriestPainSettle = 0.35

-- 目标钥匙：GUID 优先，名字兜底。两者都 secret → nil（交回时间闸）。
local function WR_PriestPainKey(unit)
    local g = WR_PriestUnitGUID(unit)
    if g then
        local okK, key = pcall(function() return "G:" .. g end)
        if okK and type(key) == "string" then return key end
    end
    if type(UnitName) ~= "function" then return nil end
    local ok, v = pcall(UnitName, unit)
    if not ok or type(v) ~= "string" then return nil end
    if type(WR_IsSecretValue) == "function" then
        local okS, secret = pcall(WR_IsSecretValue, v)
        if okS and secret then return nil end
    end
    local okE, empty = pcall(function() return v == "" end)
    if not okE or empty then return nil end
    local okK, key = pcall(function() return "N:" .. v end)
    if okK and type(key) == "string" then return key end
    return nil
end

-- 取当前目标钥匙：读到就锁进本 epoch；读不到复用本 epoch 的锁定值。
-- 复用是必要的：上痛那一刻 GUID 可能刚好 secret，切回来时又可读，
-- 不复用就会出现「记账用名字、查询用 GUID」对不上。
local function WR_PriestPainLockKey(unit)
    local key = WR_PriestPainKey(unit or "target")
    if key ~= nil then
        WR_PriestPainKeySnap.epoch = WR_PriestPainEpoch
        WR_PriestPainKeySnap.key = key
        return key
    end
    if WR_PriestPainKeySnap.epoch == WR_PriestPainEpoch then
        return WR_PriestPainKeySnap.key
    end
    return nil
end

-- 记一条「这个目标身上有痛」。src = tip / aura / cast。
function WR_PriestPainNotePresent(unit, src)
    local key = WR_PriestPainLockKey(unit or "target")
    if key == nil then return end
    local now = GetTime()
    local life = WR_PriestPainDuration
    local okP, prefix = pcall(string.sub, key, 1, 1)
    if okP and prefix == "N" then life = WR_PriestPainNameMemory end
    local count = 0
    for _ in pairs(WR_PriestPainPresent) do count = count + 1 end
    if count > WR_PriestPainPresentCap then
        -- 上限保护：只清过期条目；全都没过期说明目标数异常，全清重建。
        local kept = 0
        for k, e in pairs(WR_PriestPainPresent) do
            local okE, alive = pcall(function() return type(e) == "table" and now < (e.expire or 0) end)
            if not okE or not alive then
                WR_PriestPainPresent[k] = nil
            else
                kept = kept + 1
            end
        end
        if kept > WR_PriestPainPresentCap then WR_PriestPainPresent = {} end
    end
    WR_PriestPainPresent[key] = {
        expire = now + life,
        src = src or "cast",
        at = now,
        falseHits = 0,
        falseAt = 0,
    }
end

-- 当前目标的记忆条目（过期即删）。nil = 没记过 / 已到期。
local function WR_PriestPainLiveMemory(unit)
    local key = WR_PriestPainLockKey(unit or "target")
    if key == nil then return nil end
    local e = WR_PriestPainPresent[key]
    if type(e) ~= "table" then return nil end
    local now = GetTime()
    local ok, alive = pcall(function() return now < (e.expire or 0) end)
    if not ok or not alive then
        WR_PriestPainPresent[key] = nil
        return nil
    end
    return e, key
end

-- 记忆里是否还有「活着的」目标（用于沉降闸：只有确实刚上过痛才按住）。
local function WR_PriestPainAnyLive()
    local now = GetTime()
    for _, e in pairs(WR_PriestPainPresent) do
        local ok, alive = pcall(function() return type(e) == "table" and now < (e.expire or 0) end)
        if ok and alive then return true end
    end
    return false
end

-- 痛的施放归属：成功施放时快照当前目标 GUID。
-- 战斗里 GUID 可能是 secret（快照 nil，交回 tooltip / 账本）；
-- 能读到时，切走再切回同一只怪可以直接认账。
WR_PriestPainCastOwner = { guid = nil, at = 0 }
if type(CreateFrame) == "function" then
    local f = CreateFrame("Frame")
    f:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    f:SetScript("OnEvent", function(_, _, unit, spellName, spellID)
        if unit ~= "player" then return end
        local isPain = false
        if type(spellID) == "number" then
            for i = 1, #WR_PriestPainIDs do
                local ok, eq = pcall(function() return spellID == WR_PriestPainIDs[i] end)
                if ok and eq then isPain = true; break end
            end
        end
        if not isPain and type(spellName) == "string" then
            local ok, hit = pcall(function()
                return spellName == "暗言术：痛" or spellName == "暗言术:痛"
                    or spellName == "Shadow Word: Pain"
            end)
            isPain = ok and hit == true
        end
        if isPain then
            WR_PriestPainCastOwner.guid = WR_PriestUnitGUID("target")
            WR_PriestPainCastOwner.at = GetTime()
            -- 按钥匙记 18 秒：施放时刻 GUID 读不到也能用锁定的名字钥匙落账。
            if type(WR_PriestPainNotePresent) == "function" then
                pcall(WR_PriestPainNotePresent, "target", "cast")
            end
        end
    end)
end

-- 目标剩余存活时间估算（两条通道）。
-- 用户口径：怪活不过一个完整 DOT → 不浪费 GCD 上痛。
--
--   ① 姓名板缓存 WR_GetUnitDeathTime：只对「有可见姓名板且 NPGUID 命中」的怪
--      有效。普通怪没姓名板、姓名板被关、战斗中 GUID 不可读时恒回 8888
--      —— 2026-11-23 真机两条日志都是 TTD=8888，条件形同虚设。
--   ② 本地血量差分：nameplate 通道失效时兜底。
--      · 先读原始 UnitHealth（经典/SoD 可用）；
--      · 本服 UnitHealth / UnitHealthMax / UnitHealthPercent 对插件全是
--        secret（Core/GX.lua 有真机实证），改读 UI 血条几何：
--        填充纹理宽度 / 条宽度 = 血量百分比（EllesmereUI 姓名板优先，
--        其次 C_NamePlate，其次暴雪 TargetFrame）；
--      · 采样窗口 ≥0.5 秒（低于这个间隔的整数血量差噪声太大）；
--      · ttd = 当前血量（或百分比）/ 每秒掉血，上限钳到 600 秒；
--      · 血量不动 → 未知；血量回升（被治疗/换怪）→ 旧样本作废。
--
-- 未知一律放行：宁可多上一次，也不能因为读不到就永远不上痛。
WR_PriestPainTTDSample = { unit = nil, guid = nil, hp = 0, metric = nil, at = 0, ttd = nil, ttdAt = 0 }
WR_PriestPainTTDMinSpan = 0.5
WR_PriestPainTTDCap = 600
-- 估算结果保持窗口：主循环每帧调用，差分会话每 0.5 秒才有一次新值。
-- 不保持的话「过短」只在算出差值的那一帧成立，下一帧又变成未知 → 色块照常亮。
WR_PriestPainTTDHold = 1.5

-- 从 StatusBar 几何读血量百分比。
-- 本服（Forever 12.x）UnitHealth / UnitHealthMax / UnitHealthPercent 对插件
-- 全是 secret（Core/GX.lua 有真机 /script 实证），但安全代码仍会把血条画出来：
-- 填充纹理宽度 / 条宽度 = 血量百分比，这两个都是普通数字。
local function WR_PriestBarFillPct(bar)
    if not bar then return nil end
    -- ① StatusBar 数值（值不是 secret 时最准）
    local okV, v, vmin, vmax = pcall(function()
        if type(bar.GetValue) ~= "function" then return nil end
        local value = bar:GetValue()
        local mn, mx = bar:GetMinMaxValues()
        return value, mn, mx
    end)
    if okV then
        -- 比较/算术必须整体包 pcall：secret 数值 type() 仍是 number，
        -- 一旦在这里裸比较就会抛 "attempt to compare a secret number value"。
        local okP, pct = pcall(function()
            if type(v) ~= "number" or type(vmin) ~= "number" or type(vmax) ~= "number" then return nil end
            if vmax <= vmin then return nil end
            return (v - vmin) / (vmax - vmin)
        end)
        if okP and type(pct) == "number" and pct >= 0 and pct <= 1.02 then return pct end
    end
    -- ② 填充纹理宽度 / 条宽度（secret 数值照样能渲染，几何可读）
    local okT, wpct = pcall(function()
        if type(bar.GetStatusBarTexture) ~= "function" or type(bar.GetWidth) ~= "function" then return nil end
        local tex = bar:GetStatusBarTexture()
        if not tex or type(tex.GetWidth) ~= "function" then return nil end
        local w = bar:GetWidth()
        local tw = tex:GetWidth()
        if type(w) ~= "number" or type(tw) ~= "number" or w <= 1 then return nil end
        local p = tw / w
        if p < 0 or p > 1.02 then return nil end
        return p
    end)
    if not okT then wpct = nil end
    if type(wpct) ~= "number" then wpct = nil end
    -- ③ 纹理 UV 裁剪：有的客户端 StatusBar 用 TexCoord 裁切而不是改宽度，
    --    这时 GetWidth 恒等于整条宽度。UV 也是普通浮点，可读。
    local okU, upct = pcall(function()
        if type(bar.GetStatusBarTexture) ~= "function" then return nil end
        local tex = bar:GetStatusBarTexture()
        if not tex or type(tex.GetTexCoord) ~= "function" then return nil end
        local l, r = tex:GetTexCoord()
        if type(l) ~= "number" or type(r) ~= "number" then return nil end
        local p = r - l
        if p < 0 or p > 1.02 then return nil end
        return p
    end)
    if not okU then upct = nil end
    if type(upct) ~= "number" then upct = nil end
    -- 宽度恒为满格而 UV 是分数 → 说明这条客户端走 UV 裁剪，以 UV 为准。
    if upct and (not wpct or (wpct > 0.999 and upct < 0.999)) then return upct end
    if wpct then return wpct end
    return nil
end

-- 从 FontString 文本里抠百分比（"42%" / "42 %"）。
-- EUI 的百分比文字是引擎侧 SetFormattedText 出来的：字符串本身通常不再是
-- secret，比几何更抗版本变化。拿不到/不是百分比一律 nil。
local function WR_PriestTextPct(fs)
    if not fs then return nil end
    local ok, txt = pcall(function() return fs:GetText() end)
    if not ok or type(txt) ~= "string" then return nil end
    if type(WR_IsSecretValue) == "function" then
        local okS, secret = pcall(WR_IsSecretValue, txt)
        if okS and secret then return nil end
    end
    local okP, num = pcall(function()
        local s = string.match(txt, "(%d+%.?%d*)%s*%%")
        if not s then return nil end
        return tonumber(s)
    end)
    if okP and type(num) == "number" and num >= 0 and num <= 100 then
        return num / 100
    end
    return nil
end

-- 在 EUI 姓名板 ns 里定位当前单位的板子。
--   ① _cachedTargetPlate：EUI 自己在 PLAYER_TARGET_CHANGED 里维护；
--   ② ns.plates 是按单位 token（nameplate1…）存的，不能拿 "target" 直接索引，
--      必须逐个比 plate.unit（UnitIsUnit 是唯一不受 secret 影响的比较）。
-- 真机 2026-11-23：只有 ① 导致「血条=无」，板子其实一直在。
local function WR_PriestPlateByUnit(ens, unit)
    if type(ens) ~= "table" then return nil end
    local cached = ens._cachedTargetPlate
    if type(cached) == "table" and cached.health then
        if unit ~= "target" then
            local u = cached.unit
            if type(u) == "string" and u == unit then return cached end
        else
            return cached
        end
    end
    local plates = ens.plates
    local function scan(tbl)
        if type(tbl) ~= "table" then return nil end
        local direct = tbl[unit]
        if type(direct) == "table" and direct.health then return direct end
        for _, pl in pairs(tbl) do
            if type(pl) == "table" and pl.health then
                local u = pl.unit
                if u == unit then return pl end
                if type(u) == "string" and type(UnitIsUnit) == "function" then
                    local ok, same = pcall(UnitIsUnit, u, unit)
                    if ok and same == true then return pl end
                end
            end
        end
        return nil
    end
    -- 主姓名板池；再退「友方 / NPC 覆盖层」板池（同一 ns，另一张表）
    return scan(plates) or scan(ens.friendlyPlates)
end

-- 目标框体候选：暴雪 TargetFrame、ElvUI、PitBull、oUF、ShadowedUF。
-- 同机若装了多套，取第一个能读出百分比的。
local function WR_PriestUnitFrameCandidates(unit)
    local list = {}
    if unit ~= "target" then return list end
    local names = {
        "TargetFrame", "ElvUF_Target", "PitBull4_Frames_Target",
        "oUF_Target", "ShadowedUF_Target", "EUI_TargetFrame",
    }
    for i = 1, #names do
        local f = nil
        pcall(function() f = _G and _G[names[i]] end)
        if f then list[#list + 1] = { name = names[i], frame = f } end
    end
    return list
end

-- EllesmereUI 单位框体的目标框：全局名 EllesmereUIUnitFrames_Target，
-- 血量条是它的 .Health 字段（EUI_UnitFrames_Builders.lua:835）。
-- 用户把敌方姓名板关掉 / 目标没有可见姓名板时，这是唯一还在画的真实血条。
-- 版本差异兜底：扫 EllesmereUIUnitFrames_Hider 的子帧，按 _euiUnit 认。
WR_PriestEUIUnitFrameCache = nil
local function WR_PriestEUIUnitFrame()
    local f = WR_PriestEUIUnitFrameCache
    if f ~= nil and f.Health ~= nil then
        local ok, shown = pcall(function() return f:IsShown() end)
        if ok and shown then return f end
        if not ok then return f end
        WR_PriestEUIUnitFrameCache = nil
    end
    local g = nil
    pcall(function() g = _G and _G.EllesmereUIUnitFrames_Target end)
    if g ~= nil and g.Health ~= nil then
        WR_PriestEUIUnitFrameCache = g
        return g
    end
    local hider = nil
    pcall(function() hider = _G and _G.EllesmereUIUnitFrames_Hider end)
    if hider ~= nil and type(hider.GetChildren) == "function" then
        local ok, kids = pcall(function() return { hider:GetChildren() } end)
        if ok and type(kids) == "table" then
            for i = 1, #kids do
                local c = kids[i]
                if c ~= nil and c._euiUnit == "target" and c.Health ~= nil then
                    WR_PriestEUIUnitFrameCache = c
                    return c
                end
            end
        end
    end
    return nil
end

-- 目标血量百分比：EUI 姓名板优先，其次暴雪姓名板，再次目标框体。
-- 全部读不到返回 nil（= 未知，TTD 门放行；绝不猜 0/1）。
function WR_PriestPainBarPct(unit)
    unit = unit or "target"
    WR_PriestPainBarSrc = nil
    -- ① EllesmereUI 自定义姓名板（用户实际使用）
    local ens = nil
    pcall(function() ens = _G and _G.EllesmereNameplates_NS end)
    local plate = WR_PriestPlateByUnit(ens, unit)
    if plate then
        local pct = WR_PriestBarFillPct(plate.health)
        if pct then WR_PriestPainBarSrc = "板几何"; return pct end
        -- 血条几何读不到时退文字（EUI 可配成百分比文字）
        pct = WR_PriestTextPct(plate.hpText) or WR_PriestTextPct(plate.hpNumber)
        if pct then WR_PriestPainBarSrc = "板文字"; return pct end
    end
    -- ② 暴雪 C_NamePlate（EUI 未接管或使用暴雪姓名板时）
    if type(C_NamePlate) == "table" and type(C_NamePlate.GetNamePlateForUnit) == "function" then
        local ok, bp = pcall(C_NamePlate.GetNamePlateForUnit, unit)
        if ok and bp then
            local uf = bp.UnitFrame
            local bar = uf and (uf.health or uf.HealthBar or uf.healthBar)
            local pct = WR_PriestBarFillPct(bar)
            if pct then WR_PriestPainBarSrc = "暴雪板"; return pct end
        end
    end
    -- ③ EUI 单位框体的目标框（姓名板没开时唯一还在更新的真实血条）
    local euf = WR_PriestEUIUnitFrame()
    if euf ~= nil then
        local pct = WR_PriestBarFillPct(euf.Health or euf.health)
        if pct then WR_PriestPainBarSrc = "EUI框体"; return pct end
    end
    -- ④ 目标框体（暴雪 / ElvUI / PitBull / oUF / ShadowedUF）
    local list = WR_PriestUnitFrameCandidates(unit)
    for i = 1, #list do
        local f = list[i].frame
        local pct = WR_PriestBarFillPct(f.healthBar or f.HealthBar or f.health or f.Health)
        if pct then WR_PriestPainBarSrc = list[i].name; return pct end
    end
    -- ⑤ GUID 直查（12.x 的 UnitPercentHealthFromGUID）：不给框体也能问客户端。
    --    多数情况会回 secret（被 issecretvalue 挡掉）；能读到就是干净百分比。
    --    0..100 与 0..1 两种口径都兼容：>1 按百分比，<=1 按小数 —— 取错方向
    --    只会让 1% 读成满血（少拦一次），不会把满血读成濒死（多拦）。
    if type(UnitPercentHealthFromGUID) == "function" then
        local g = WR_PriestUnitGUID(unit)
        if g ~= nil then
            local ok, v = pcall(UnitPercentHealthFromGUID, g)
            if ok and type(v) == "number" then
                local secret = false
                if type(WR_IsSecretValue) == "function" then
                    local okS, s = pcall(WR_IsSecretValue, v)
                    secret = okS and s == true
                end
                if not secret then
                    local okP, pct = pcall(function()
                        local p = (v > 1) and (v / 100) or v
                        if p < 0 then p = 0 end
                        if p > 1 then p = 1 end
                        return p
                    end)
                    if okP and type(pct) == "number" then
                        WR_PriestPainBarSrc = "GUID直查"
                        return pct
                    end
                end
            end
        end
    end
    return nil
end

function WR_PriestPainEstimateTTD(unit)
    unit = unit or "target"
    -- ① 姓名板缓存：8888=未知，0=读不到/已死，只有 0<ttd<999 是有效秒数
    if type(WR_GetUnitDeathTime) == "function" then
        local ok, ttd = pcall(WR_GetUnitDeathTime, unit)
        if ok and type(ttd) == "number" then
            local okV, valid = pcall(function() return ttd > 0 and ttd < 999 end)
            if okV and valid then return ttd end
        end
    end
    -- ② 血量标量：优先原始绝对血量（经典/SoD），读不到再走 UI 血条百分比。
    --    不走 WR_SafeUnitHealth —— 它在 secret 时会拿「满血/1」兜底，
    --    看起来像正常数字，会把恒定不变的假血量喂进差分。
    local hp, metric = nil, nil
    if type(UnitHealth) == "function" then
        local okH, v = pcall(UnitHealth, unit)
        if okH and type(v) == "number" and v > 1 then
            local secret = false
            if type(WR_IsSecretValue) == "function" then
                local okS, s = pcall(WR_IsSecretValue, v)
                secret = okS and s == true
            end
            if not secret then hp, metric = v, "hp" end
        end
    end
    if not hp and type(WR_PriestPainBarPct) == "function" then
        local okB, pct = pcall(WR_PriestPainBarPct, unit)
        if okB and type(pct) == "number" and pct > 0.001 then hp, metric = pct, "bar" end
    end
    if not hp then
        WR_PriestPainTTDSample.unit = nil
        return nil
    end
    local guid = nil
    if type(WR_PriestUnitGUID) == "function" then
        guid = WR_PriestUnitGUID(unit)   -- 已过滤 secret，读不到返回 nil
    end
    local now = GetTime()
    local s = WR_PriestPainTTDSample
    local same = (s.unit == unit) and (s.metric == metric)
    if same and s.guid ~= nil and guid ~= nil then
        local okEq, eq = pcall(function() return s.guid == guid end)
        same = okEq and eq == true
    end
    -- 百分比是 0~1，绝对血量是万级，回升阈值分开定
    local riseMin = (metric == "bar") and 0.002 or 0.5
    local okUp, rose = pcall(function() return hp > (s.hp or 0) + riseMin end)
    if not same or not okUp or rose then
        s.unit, s.guid, s.hp, s.metric, s.at, s.ttd, s.ttdAt = unit, guid, hp, metric, now, nil, 0
        return nil
    end
    -- 最近一次估算在保持窗口内 → 直接复用，保证跨帧判定稳定
    local function cached()
        if type(s.ttd) == "number" and s.ttd > 0 and (now - (s.ttdAt or 0)) < WR_PriestPainTTDHold then
            return s.ttd
        end
        return nil
    end
    local dt = now - (s.at or 0)
    if dt < WR_PriestPainTTDMinSpan then return cached() end
    local drop = s.hp - hp
    s.hp, s.at = hp, now
    if drop <= 0 then return cached() end
    local dps = drop / dt
    if dps <= 0 then return cached() end
    local ttd = hp / dps
    if ttd > WR_PriestPainTTDCap then ttd = WR_PriestPainTTDCap end
    -- 平滑：血条百分比有整数/动画抖动，单帧尖峰不直接决定 18 秒门槛。
    local last = cached()
    if last then ttd = last * 0.7 + ttd * 0.3 end
    s.ttd, s.ttdAt = ttd, now
    return ttd
end

-- 明确估算出 0 < ttd < 持续时间才拦；nil/8888/0 一律放行。
function WR_PriestPainTTDTooShort(unit)
    if type(WR_PriestPainEstimateTTD) ~= "function" then return false end
    local ok, ttd = pcall(WR_PriestPainEstimateTTD, unit)
    if not ok or type(ttd) ~= "number" then return false end
    local okLow, low = pcall(function()
        return ttd > 0 and ttd < WR_PriestPainDuration
    end)
    return okLow and low == true
end

local function PriestPainCastLogAt()
    if type(WR_Forever_CastLog) == "table" then
        local key = "暗言术：痛"
        if type(WR_Forever_NormalizeSpellKey) == "function" then
            local ok, v = pcall(WR_Forever_NormalizeSpellKey, key)
            if ok and type(v) == "string" and v ~= "" then key = v end
        end
        local at = WR_Forever_CastLog[key]
        if type(at) == "number" then return at end
    end
    if type(WR_Forever_CastLogByID) == "table" then
        local best
        for i = 1, #WR_PriestPainIDs do
            local at = WR_Forever_CastLogByID[WR_PriestPainIDs[i]]
            if type(at) == "number" and (best == nil or at > best) then best = at end
        end
        if best then return best end
    end
    return nil
end

-- 本次「提示上痛」之后有没有明确失败/被打断的回执。
-- 只认「能确定是痛」的失败：名字/ID 都读不到时返回 false。
-- 旧实现把「读不到」当「可能是痛」→ 战斗里任何别的法术失败（包括 AHK
-- 在 GCD 内的重复按键）都会解锁重试 → 痛刚上完又被补一发。
local function PriestPainCastFailedSince(askedAt)
    local f = WR_Forever_LastPlayerCastFailed
    if type(f) ~= "table" then return false end
    local t = f.time
    if type(t) ~= "number" or t <= 0 then return false end
    local okNewer, newer = pcall(function() return t >= (askedAt - 0.25) end)
    if not okNewer or not newer then return false end

    local sid = f.spellID
    if type(sid) == "number" then
        local secret = false
        if type(WR_IsSecretValue) == "function" then
            local okS, v = pcall(WR_IsSecretValue, sid)
            secret = okS and v == true
        end
        if not secret then
            local okZ, zero = pcall(function() return sid <= 0 end)
            if okZ and not zero then
                for i = 1, #WR_PriestPainIDs do
                    local okEq, eq = pcall(function() return sid == WR_PriestPainIDs[i] end)
                    if okEq and eq then return true end
                end
                return false -- 明确是别的法术失败
            end
        end
    end
    local name = f.spellName
    if type(name) == "string" then
        local secret = false
        if type(WR_IsSecretValue) == "function" then
            local okS, v = pcall(WR_IsSecretValue, name)
            secret = okS and v == true
        end
        if not secret then
            local okEmpty, empty = pcall(function() return name == "" end)
            if okEmpty and not empty then
                local okEq, eq = pcall(function()
                    local n = name
                    if type(WR_Forever_NormalizeSpellKey) == "function" then
                        local okN, v = pcall(WR_Forever_NormalizeSpellKey, n)
                        if okN and type(v) == "string" and v ~= "" then n = v end
                    end
                    return n == "暗言术：痛" or n == "Shadow Word: Pain"
                end)
                return okEq and eq == true
            end
        end
    end
    -- 名字/ID 都读不到：不猜。宁可相信 18 秒的本地压账，也不无限重试。
    return false
end

-- 自 askedAt 以来是否已有「痛成功打出去了」的证据。
-- 成功必须优先于失败：AHK 在 GCD 内重复按同一色块时，客户端会回
-- UNIT_SPELLCAST_FAILED（痛），若先判失败就会把刚打上的痛当成没打上。
local function PriestPainCastConfirmedSince(askedAt)
    local at = PriestPainCastLogAt()
    if type(at) ~= "number" then return false end
    local okNewer, newer = pcall(function() return at >= (askedAt - 0.25) end)
    if not okNewer or not newer then return false end
    local okFresh, fresh = pcall(function() return (GetTime() - at) < WR_PriestPainDuration end)
    return okFresh and fresh == true
end

-- ============================================================
-- 暗言术：痛 · 提示数据流（C_TooltipInfo）
-- ------------------------------------------------------------
-- 切走再切回同一个有痛的怪时，本地账本按「换目标时刻」失效，施放记录又
-- 没有目标字段 → 会把已有的痛判成缺失，再补一发。
-- 本客户端光环 API 在战斗里被 secret 拒绝，但引擎组装的 debuff tooltip
-- 数据仍可读（防骑清洁术 CleanseTooltipScan 同源实证）：
--   · data.id 或提示行「法术ID: N」命中痛 → 明确在身；
--   · 扫到空槽位且全程没有 secret → 明确不在；
--   · 调用被拒 / 出现 secret → 未知，交回原有账本逻辑。
-- 只认肯定证据：未知绝不覆盖 18 秒压账。
-- ============================================================
WR_PriestPainTipCache = { unit = nil, at = 0, value = nil }
WR_PriestPainTipInterval = 0.5
WR_PriestPainTipDeniedUntil = 0

local function WR_PriestTipPlainText(v)
    if type(v) ~= "string" then return nil end
    if type(WR_IsSecretValue) == "function" then
        local okS, secret = pcall(WR_IsSecretValue, v)
        if okS and secret then return nil end
    end
    return v
end

local function WR_PriestTipTextIsPain(v)
    v = WR_PriestTipPlainText(v)
    if v == nil then return false end
    local ok, hit = pcall(function()
        return string.find(v, "暗言术：痛", 1, true) ~= nil
            or string.find(v, "暗言术:痛", 1, true) ~= nil
            or string.find(v, "Shadow Word: Pain", 1, true) ~= nil
    end)
    return ok and hit == true
end

local function WR_PriestTipTextSpellID(v)
    v = WR_PriestTipPlainText(v)
    if v == nil then return nil end
    local ok, sid = pcall(function()
        local low = string.lower(v)
        if not (string.find(low, "法术id", 1, true) or string.find(low, "spell id", 1, true)) then
            return nil
        end
        local digits = string.match(v, "(%d+)")
        if not digits then return nil end
        return tonumber(digits)
    end)
    if ok and type(sid) == "number" then return sid end
    return nil
end

local function WR_PriestPainIDHit(id)
    for i = 1, #WR_PriestPainIDs do
        local ok, eq = pcall(function() return id == WR_PriestPainIDs[i] end)
        if ok and eq then return true end
    end
    return false
end

-- 返回：hit=这一格是不是痛；readable=这一格有没有可读字段
local function WR_PriestTipDataHasPain(data)
    if type(data) ~= "table" and type(data) ~= "userdata" then return false, false end
    local readable = false
    local okId, id = pcall(function() return data.id end)
    if okId and type(id) == "number" then
        local secret = false
        if type(WR_IsSecretValue) == "function" then
            local okS, s = pcall(WR_IsSecretValue, id)
            secret = okS and s == true
        end
        if not secret then
            readable = true
            if WR_PriestPainIDHit(id) then return true, true end
        end
    end
    local okL, lines = pcall(function() return data.lines end)
    if not okL or type(lines) ~= "table" then return false, readable end
    local okN, n = pcall(function() return #lines end)
    if not okN or type(n) ~= "number" then return false, readable end
    for j = 1, n do
        local line = lines[j]
        if type(line) == "table" then
            local okA, left = pcall(function() return line.leftText end)
            local okB, right = pcall(function() return line.rightText end)
            if okA and WR_PriestTipPlainText(left) ~= nil then
                readable = true
                if WR_PriestTipTextIsPain(left) then return true, true end
                local sid = WR_PriestTipTextSpellID(left)
                if sid and WR_PriestPainIDHit(sid) then return true, true end
            end
            if okB and WR_PriestTipPlainText(right) ~= nil then
                readable = true
                if WR_PriestTipTextIsPain(right) then return true, true end
                local sid = WR_PriestTipTextSpellID(right)
                if sid and WR_PriestPainIDHit(sid) then return true, true end
            end
        end
    end
    return false, readable
end

-- true=明确在身；false=明确不在；nil=未知（API 被拒 / 全程 secret）
function WR_PriestPainTooltipPresence(unit)
    unit = unit or "target"
    local now = GetTime()
    local c = WR_PriestPainTipCache
    if c.unit == unit and (now - (c.at or 0)) < WR_PriestPainTipInterval then
        return c.value
    end
    -- 上一次所有候选都被拒：2.5 秒内不再打引擎
    if now < (WR_PriestPainTipDeniedUntil or 0) then return nil end
    c.unit, c.at, c.value = unit, now, nil
    local TI = C_TooltipInfo
    if type(TI) ~= "table" then return nil end
    local fns = {}
    local function add(fn, extra)
        if type(fn) == "function" then fns[#fns + 1] = { fn = fn, extra = extra } end
    end
    add(TI.GetUnitDebuffByIndex)
    add(TI.GetUnitDebuff)
    add(TI.GetUnitAuraByIndex, "HARMFUL")
    add(TI.GetUnitAura, "HARMFUL")
    local anyCallOK = false
    for f = 1, #fns do
        local cand = fns[f]
        local sawUnknown, ended = false, false
        for i = 1, 40 do
            local ok, data
            if cand.extra ~= nil then
                ok, data = pcall(cand.fn, unit, i, cand.extra)
            else
                ok, data = pcall(cand.fn, unit, i)
            end
            if not ok then sawUnknown = true; break end
            anyCallOK = true
            if data == nil then ended = true; break end
            local hit, readable = WR_PriestTipDataHasPain(data)
            if hit then
                c.value = true
                return true
            end
            if not readable then sawUnknown = true end
        end
        if ended and not sawUnknown then
            c.value = false
            return false
        end
    end
    if not anyCallOK then WR_PriestPainTipDeniedUntil = now + 2.5 end
    return nil
end

-- true = 需要补痛；false = 已有 / 刚提示过
function WR_PriestPainMissing(unit)
    -- ⓪ 提示数据流：切走再切回来时，本地账本会失效，但 tooltip 仍能看到痛
    local tip = nil
    if type(WR_PriestPainTooltipPresence) == "function" then
        local okT, v = pcall(WR_PriestPainTooltipPresence, unit)
        if okT then tip = v end
        if okT and tip == true then
            -- 最硬证据：顺手落进按目标记忆，之后切走再切回不用再求提示通道
            pcall(WR_PriestPainNotePresent, unit, "tip")
            return false
        end
    end
    -- ⓪a 按目标记忆：18 秒内切回同一把钥匙（GUID / 名字）→ 直接认账。
    --     提示明确「不在」时不能单帧推翻记忆：换目标后头几帧的提示数据
    --     可能还没就绪（真机复现就是这个窗口里补了一发）。要连续两次、
    --     间隔 ≥1 秒都明确说没有，才认「已被驱散/提前结束」并清记忆。
    local mem, memKey = WR_PriestPainLiveMemory(unit)
    if mem ~= nil then
        if tip ~= false then return false end
        local now = GetTime()
        -- 刚打上痛的 3 秒内，提示数据流可能还没刷新（读出来还是「不在」）；
        -- 这段窗口一律按「有」处理，绝不因为提示慢半拍再补一发。
        local okAge, age = pcall(function() return now - (mem.at or 0) end)
        if okAge and type(age) == "number" and age < 3.0 then return false end
        local okD, d = pcall(function() return now - (mem.falseAt or 0) end)
        if (mem.falseHits or 0) == 0 or (okD and d >= 1.0) then
            mem.falseHits = (mem.falseHits or 0) + 1
            mem.falseAt = now
        end
        if (mem.falseHits or 0) < 2 then return false end
        -- 两次确证不在：清掉这条记忆，继续往下判（确实该补）
        if memKey ~= nil then
            local okC, _ = pcall(function() WR_PriestPainPresent[memKey] = nil end)
            if not okC then WR_PriestPainPresent = {} end
        end
    end
    -- ⓪b 施放时快照的目标 GUID：能读到时，切走再切回同一只怪仍算有痛
    --     tooltip 明确「不在」时不信旧快照（痛可能已被驱散/提前结束）。
    if tip ~= false and type(WR_PriestPainCastOwner) == "table"
        and type(WR_PriestPainCastOwner.guid) == "string" then
        local guid = WR_PriestUnitGUID(unit)
        if guid ~= nil then
            local ownerAt = WR_PriestPainCastOwner.at or 0
            local okEq, eq = pcall(function() return guid == WR_PriestPainCastOwner.guid end)
            local okFresh, fresh = pcall(function() return (GetTime() - ownerAt) < WR_PriestPainDuration end)
            if okEq and okFresh and eq and fresh then return false end
        end
    end
    -- ① 光环直查（读得到就是最准的）
    if type(WR_Forever_AuraPresence) == "function" then
        local ok, up = pcall(WR_Forever_AuraPresence, unit, "暗言术：痛", WR_PriestPainIDs, "HARMFUL")
        if ok and up == true then
            pcall(WR_PriestPainNotePresent, unit, "aura")
            return false
        end
    end
    -- ② 经典读秒（脱战可用；战斗中通常恒 0，不能当「没有」）
    --   注意 WR_GetUnitDebuffTime 的第四参是 "NAME"/"ID" 模式，不是 ID 数组；
    --   第三/四参留空走「名字（含等级后缀归一）+ spellID」混合匹配。
    if type(WR_GetUnitDebuffTime) == "function" then
        local ok, left = pcall(WR_GetUnitDebuffTime, unit, "暗言术：痛")
        if ok then
            local okPos, up = pcall(function() return type(left) == "number" and left > 0 end)
            if okPos and up then return false end
        end
    end
    -- ③ 全局施放记账优先：手动上的痛同样算数。
    --    旧实现只在「本模块提示过」之后才看施放记录 → 玩家手动补痛时
    --    askedAt=0 → 直接判缺 → 自动再补一发（用户实测的双痛）。
    --    施放记录没有目标字段，用「换目标时刻」做归属闸；这里不加容差，
    --    因为换目标事件之后才到达的施放记录才可能是新目标的。
    local now = GetTime()
    local castAt = PriestPainCastLogAt()
    if type(castAt) == "number" then
        local changedAt = WR_PriestTargetChangedAt or 0
        local okC, current = pcall(function() return castAt >= changedAt end)
        local okF, fresh = pcall(function() return (now - castAt) < WR_PriestPainDuration end)
        if okC and okF and current and fresh then
            -- 施放记录晚于换目标 → 归属当前目标，落记忆供之后的切回使用
            pcall(WR_PriestPainNotePresent, unit, "cast")
            return false
        end
    end
    -- ③b 换目标沉降闸：提示通道未知 + 记忆里确实有刚上过痛的目标
    --     （很可能就是刚切走的那只）→ 本 tick 先按住，下一帧再判。
    --     只花 0.35 秒，且只在「没有任何正向证据」时生效，
    --     新鲜目标（记忆为空）依旧是第一时间点亮。
    if tip == nil and WR_PriestPainAnyLive() then
        local changedAt = WR_PriestTargetChangedAt or 0
        local okS, since = pcall(function() return now - changedAt end)
        if okS and type(since) == "number" and since < WR_PriestPainSettle then
            return false
        end
    end
    -- ④ 本地记账（GUID 可能是 secret，读不到就按单位 token 归属）
    local guid = WR_PriestUnitGUID(unit)
    local askedGUID = WR_PriestPainAsked.guid
    if type(WR_IsSecretValue) == "function" and askedGUID ~= nil then
        local okS, secret = pcall(WR_IsSecretValue, askedGUID)
        if okS and secret then askedGUID = nil end
    end
    local sameTarget = false
    if guid ~= nil and askedGUID ~= nil then
        local okEq, eq = pcall(function() return askedGUID == guid end)
        sameTarget = okEq and eq == true
    else
        -- 任一侧 GUID 不可读：退回单位 token（"target"）归属，绝不比较 secret
        sameTarget = (WR_PriestPainAsked.unit == unit)
    end
    if sameTarget then
        local askedAt = WR_PriestPainAsked.at or 0
        if askedAt > 0 then
            -- 4.1 成功证据优先：刚打出去（含手动）→ 持续时间内不再提示。
            if PriestPainCastConfirmedSince(askedAt) then
                pcall(WR_PriestPainNotePresent, unit, "cast")
                return false
            end
            -- 4.2 客户端明确回「痛失败/被打断」→ 允许重试；
            --     PriorityStep 再用 RetryGap 节流，GCD 内不会每 tick 重亮。
            if PriestPainCastFailedSince(askedAt) then return true end
            -- 4.3 没有成功/失败回执：
            --     · 施放通道曾经记到过痛（castAt 非 nil）→ 通道可用，这次
            --       多半是 AHK 漏读/按键被吞。给 1.2 秒重试间隔，超时判缺；
            --     · 从未记到过痛 → 通道可能不可读，按满持续时间压住，
            --       避免记不上账时反复重上。
            if type(castAt) == "number" then
                local okGap, inGap = pcall(function() return (now - askedAt) < WR_PriestPainRetryGap end)
                if okGap and inGap then return false end
            else
                local okW, waiting = pcall(function() return (now - askedAt) < WR_PriestPainDuration end)
                if okW and waiting then return false end
            end
        end
    end
    return true
end

-- 点亮前调用：记录「这一刻向哪个目标要过痛」，供下一 tick 归因
function WR_PriestPainMarkAsked(unit)
    -- GUID 读不到也必须记时间：否则下一 tick 会判「从没提示过」→ 每 tick 重亮。
    WR_PriestPainAsked.guid = WR_PriestUnitGUID(unit)
    WR_PriestPainAsked.unit = unit
    WR_PriestPainAsked.at = GetTime()
    -- 痛一定会打断魔杖射击：清掉「正在射击」确认，等痛打完后允许补射。
    -- 不依赖施放记账是否可读（战斗里名字/ID 可能是 secret）。
    WR_PriestShootClearConfirm(true)
end

-- ============================================================
-- 暗言术：痛 · 全专精最优先步
-- ------------------------------------------------------------
-- 用户口径：「痛功能打开后，要第一时间上痛」。
-- 放在 WR_PriestForeverRotation 最前，先于魔杖/专精循环：
--   开关开 + 战斗中 + 敌对目标 + 目标缺痛 → 本 tick 只亮槽位 2。
-- 其余情况一律主动熄 2，绝不让色块挂屏被 AHK 连按。
-- ============================================================
function WR_PriestPainPriorityStep()
    local function hidePain()
        if type(WR_HideSkillColorSlot) == "function" then
            pcall(WR_HideSkillColorSlot, "暗言术：痛", 2)
        end
        return false
    end
    if not (PigSet and WR_PriestSafeTrue(PigSet.MS_AUTO_TONG)) then return hidePain() end
    if type(UnitAffectingCombat) ~= "function" then return hidePain() end
    local okC, combat = pcall(UnitAffectingCombat, "player")
    if not okC or not WR_PriestSafeTrue(combat) then return hidePain() end
    -- 施法/引导/坐骑/载具/吃喝时不要抢色块（痛是瞬发，移动不拦）。
    -- ★ 射击除外：魔杖射击本身就以「射击」的名字出现在施法/引导通道里，
    --   把它当忙会让开着魔杖时痛永远轮不到 —— 与「痛第一时间」相反。
    --   只放行有明确射击证据的那一次；惩击/治疗等其它读条仍然拦。
    local shootNow = false
    if type(WR_PriestShootEvidence) == "function" then
        local okS, ev = pcall(WR_PriestShootEvidence, GetTime())
        shootNow = okS and WR_PriestSafeTrue(ev)
    end
    if type(WR_SafeCastingName) == "function" then
        local ok, v = pcall(WR_SafeCastingName, "player")
        if ok and WR_PriestNonEmpty(v) then
            if not (shootNow or WR_PriestShootIsName(v)) then return hidePain() end
        end
    end
    if type(WR_SafeChannelName) == "function" then
        local ok, v = pcall(WR_SafeChannelName, "player")
        if ok and WR_PriestNonEmpty(v) then
            if not (shootNow or WR_PriestShootIsName(v)) then return hidePain() end
        end
    end
    if type(IsMounted) == "function" then
        local ok, v = pcall(IsMounted)
        if ok and WR_PriestSafeTrue(v) then return hidePain() end
    end
    if type(UnitInVehicle) == "function" then
        local ok, v = pcall(UnitInVehicle, "player")
        if ok and WR_PriestSafeTrue(v) then return hidePain() end
    end
    if type(WR_GetUnitBuffTime) == "function" then
        local ok, v = pcall(WR_GetUnitBuffTime, "player",
            { "喝水", "进食", "饮用", "食物", "饮料", "饮水" }, nil, "NAME")
        if ok and type(v) == "number" then
            local okPos, eating = pcall(function() return v > 0 end)
            if okPos and eating then return hidePain() end
        end
    end
    local target = "target"
    if type(WR_PriestHostileTargetOK) == "function" and not WR_PriestHostileTargetOK(target) then
        return hidePain()
    end
    -- 射程：IsSpellInRange 最准；读不到再退回 WR_UnitRange（999=未知放行）
    local rangeChecked = false
    if type(IsSpellInRange) == "function" then
        local ok, inr = pcall(IsSpellInRange, "暗言术：痛", target)
        local okNil, isNil = false, true
        if ok then
            okNil, isNil = pcall(function() return inr == nil end)
        end
        if ok and okNil and not isNil then
            rangeChecked = true
            local okCmp, out = pcall(function() return inr == 0 or inr == false end)
            if okCmp and out then return hidePain() end
        end
    end
    if not rangeChecked and type(WR_UnitRange) == "function" then
        local ok, r = pcall(WR_UnitRange, target)
        if ok then
            local okOut, out = pcall(function()
                return type(r) == "number" and r > 30 and r < 999
            end)
            if okOut and out then return hidePain() end
        end
    end
    -- 目标活不过一个完整的痛 → 不上（TTD 读不到/未知按放行）
    if type(WR_PriestPainTTDTooShort) == "function" and WR_PriestPainTTDTooShort(target) then
        return hidePain()
    end
    -- 可施放：优先用戒律层的 CanCast（含已学会闸门），没有就退回 WR_SpellUsable
    local castable = false
    local PD = WR_PriestForeverPD
    if type(PD) == "table" and type(PD.CanCast) == "function" then
        local ok, can = pcall(PD.CanCast, "暗言术：痛")
        castable = ok and WR_PriestSafeTrue(can)
    elseif type(WR_Forever_SkillAbsent) == "table" and WR_PriestSafeTrue(WR_Forever_SkillAbsent["暗言术：痛"]) then
        castable = false
    else
        local learned = nil
        if type(WR_Forever_SpellLearned) == "function" then
            local okL, v = pcall(WR_Forever_SpellLearned, "暗言术：痛")
            if okL then learned = v end
        end
        if WR_PriestSafeFalse(learned) then
            castable = false
        elseif type(WR_SpellUsable) == "function" then
            local okU, v = pcall(WR_SpellUsable, "暗言术：痛", true)
            castable = okU and WR_PriestSafeTrue(v)
        end
    end
    if not castable then return hidePain() end

    -- 本次提示的回执状态：成功/失败都还没回来时，提示仍然「在场」。
    -- 保持窗口 + 重试间隔的口径：
    --   · 0~0.5 秒：持续亮，保证 AHK 30ms 扫描一定能读到（不重新记账）；
    --   · 0.5~1.2 秒：熄灭等待，避免色块常亮被 AHK 每 50~150ms 连按；
    --   · 1.2 秒仍无回执：重试（AHK 漏读 / 按键被吞 / 事件丢失）。
    -- 一旦成功回执出现，Missing 返回 false，立即停止，不会补第二发。
    local now = GetTime()
    local askedAt = WR_PriestPainAsked.at or 0
    local promptActive, sinceAsk = false, 0
    if askedAt > 0 then
        local confirmed = PriestPainCastConfirmedSince(askedAt)
        local failed = PriestPainCastFailedSince(askedAt)
        promptActive = (not confirmed and not failed)
        local okD, d = pcall(function() return now - askedAt end)
        if okD and type(d) == "number" then sinceAsk = d end
    end
    if promptActive and sinceAsk < WR_PriestPainPromptHold then
        if type(WR_ColorFrame_ShowSkill) == "function" then
            local ok, shown = pcall(WR_ColorFrame_ShowSkill, "暗言术：痛", 2)
            if ok and WR_PriestSafeTrue(shown) then return true end
        end
        return hidePain()
    end

    -- 缺痛判定：光环读得到按光环；战斗 secret 时走本地施放记账
    if type(WR_PriestPainMissing) ~= "function" then return hidePain() end
    local okM, missing = pcall(WR_PriestPainMissing, target)
    if not okM or not WR_PriestSafeTrue(missing) then return hidePain() end
    -- 明确失败后的重试间隔：GCD 内重亮只会被客户端再拒一次，
    -- AHK 还会因为色块常亮持续发键。
    if askedAt > 0 and PriestPainCastFailedSince(askedAt) then
        local okGap, inGap = pcall(function() return (now - askedAt) < WR_PriestPainRetryGap end)
        if okGap and inGap then return hidePain() end
    end
    if type(WR_PriestPainMarkAsked) == "function" then
        pcall(WR_PriestPainMarkAsked, target)
    end
    if type(WR_ColorFrame_ShowSkill) == "function" then
        local ok, shown = pcall(WR_ColorFrame_ShowSkill, "暗言术：痛", 2)
        if ok and WR_PriestSafeTrue(shown) then return true end
    end
    return hidePain()
end

function WR_PriestForeverRotation()
    local spec = WR_GetMyTalent()
    local isForever = WR_Forever_ClientInfo().isForever
    -- 非 Forever 客户端：回退原 SoD 实现
    if not isForever then
        -- 0. 全专精通用：自动魔杖（旧客户端保持原优先级）
        if WR_PriestWandStep() then return end
        if spec == "戒律" then WR_RunHealerWithFleshPriority(WR_PriestDisCipline) end
        if spec == "神圣" then WR_RunHealerWithFleshPriority(WR_PriestHoly) end
        if spec == "暗影" then WR_PriestShadow() end
        return
    end
    -- 0. 痛优先：开关打开且目标缺痛时，本 tick 只提示痛
    if type(WR_PriestPainPriorityStep) == "function" and WR_PriestPainPriorityStep() then return end
    -- Forever 路径
    local acted = false
    if spec == "戒律" then acted = WR_RunHealerWithFleshPriority(WR_PriestForeverDiscipline) end
    if spec == "神圣" then acted = WR_RunHealerWithFleshPriority(WR_PriestForeverHoly) end
    if spec == "暗影" then acted = WR_PriestForeverShadow() end
    if acted then
        -- 专精有动作：主动收掉上一 tick 的射击色块（有些步只设焦点/开关，
        -- 不点亮任何色块，不会自动覆盖 198）。lightAllowed=false 只熄不亮。
        -- 同时清掉「正在射击」确认：任何专精动作都可能已经打断射击，
        -- 不能等施放记账（战斗中可能整条 secret）才允许补射。
        WR_PriestShootClearConfirm(true)
        if type(WR_PriestWandStep) == "function" then WR_PriestWandStep(false) end
        return
    end
    -- 最后才兜底魔杖：专精循环没事可做时才提示，绝不抢在痛/治疗/输出前面。
    -- 点亮后有 0.45 秒保持窗口，AHK 不会因为只亮一帧而漏读。
    if WR_PriestWandStep() then return end
end

-- ============================================================
-- /mkpwand 真机诊断：一眼看清「魔杖为什么没按 / 痛为什么没上」
-- ============================================================
SLASH_MKPWAND1 = "/mkpwand"
SlashCmdList["MKPWAND"] = function()
    local now = GetTime()
    local function SafeBool(v)
        local ok, hit = pcall(function() return v == true end)
        if not ok then return "secret" end
        return tostring(hit)
    end
    local function SafeStr(v)
        local ok, s = pcall(tostring, v)
        if ok then return s end
        return "<secret>"
    end
    local function Num(v)
        if type(v) ~= "number" then return SafeStr(v) end
        local ok, s = pcall(string.format, "%.2f", v)
        if ok then return s end
        return "<secret>"
    end
    local function Age(v)
        if type(v) ~= "number" or v <= 0 then return "-" end
        return Num(now - v)
    end
    local combat = "?"
    if type(UnitAffectingCombat) == "function" then
        local ok, v = pcall(UnitAffectingCombat, "player")
        combat = ok and SafeBool(v) or "err"
    end
    local target = "?"
    if type(UnitExists) == "function" then
        local ok, v = pcall(UnitExists, "target")
        target = ok and SafeBool(v) or "err"
    end
    local range = "?"
    if type(WR_UnitRange) == "function" then
        local ok, v = pcall(WR_UnitRange, "target")
        range = ok and SafeStr(v) or "err"
    end
    local auto, cur = "nil", "nil"
    if type(IsAutoRepeatSpell) == "function" then
        local ok, v = pcall(IsAutoRepeatSpell, "射击")
        auto = ok and SafeBool(v) or "err"
    end
    if type(IsCurrentSpell) == "function" then
        local ok, v = pcall(IsCurrentSpell, 5019)
        cur = ok and SafeBool(v) or "err"
    end
    local last = WR_Forever_LastPlayerCast or {}
    print("|cff00ff00[MK 魔杖]|r 开关=" .. tostring(PigSet.MS_AUTO_WAND)
        .. " 战斗=" .. combat .. " 目标=" .. target .. " 距离=" .. range)
    print("  自动重复API=" .. auto .. " IsCurrentSpell=" .. cur
        .. " 确认=" .. tostring(WR_PriestShootState.confirmed)
        .. " 确认距今=" .. Age(WR_PriestShootState.confirmedAt)
        .. " lit=" .. Num(WR_PriestShootState.lit)
        .. " 距今=" .. Age(WR_PriestShootState.lit))
    -- 逐通道拆开：本服到底哪条能读到「在射」，一眼看清。
    --   IsAutoRepeatSpell 在真机日志里恒 nil；IsAutoRepeatAction 扫描结果
    --   存在 WR_PriestShootState.autoRepeat；施法名/引导名能读到「射击」时
    --   也是硬证据；射击记账只看 ID 5019。
    local castName, channelName = "nil", "nil"
    if type(WR_SafeCastingName) == "function" then
        local ok, v = pcall(WR_SafeCastingName, "player")
        castName = ok and SafeStr(v) or "err"
    end
    if type(WR_SafeChannelName) == "function" then
        local ok, v = pcall(WR_SafeChannelName, "player")
        channelName = ok and SafeStr(v) or "err"
    end
    local shotAt = nil
    if type(WR_Forever_CastLogByID) == "table" then
        shotAt = WR_Forever_CastLogByID[5019]
    end
    print("  动作条扫描=" .. SafeBool(WR_PriestShootState.autoRepeat)
        .. " 施法名=" .. castName
        .. " 引导名=" .. channelName
        .. " 射击记账距今=" .. (type(shotAt) == "number" and Num(now - shotAt) or "nil"))
    print("  最近施放=" .. SafeStr(last.spellName) .. "(" .. SafeStr(last.spellID) .. ")"
        .. " 距今=" .. Age(last.time)
        .. " 分类=" .. tostring(WR_PriestShootCastKind(last)))
    local okM, missing = pcall(WR_PriestPainMissing, "target")
    local okPA, painCastAt = pcall(PriestPainCastLogAt)
    -- 三态显示：是=缺痛；否=已有/刚提示过；ERR=函数真抛错（附错误文本）。
    -- 旧写法 `okM and missing or "ERR"` 在 missing=false 时也会落到 "ERR"，
    -- 把「痛已确认」误显示成错误。
    local painText
    if okM then
        painText = WR_PriestSafeTrue(missing) and "是" or "否"
    else
        painText = "ERR:" .. tostring(missing)
    end
    -- 两条通道分开打：nameplate=姓名板缓存（8888=没有姓名板/没命中），
    -- 估算=目标血量差分。真机 TTD 恒 8888 时看后者。
    local ttdText = "?"
    if type(WR_GetUnitDeathTime) == "function" then
        local okT, ttd = pcall(WR_GetUnitDeathTime, "target")
        ttdText = okT and Num(ttd) or "err"
    end
    local ttdEstText = "?"
    if type(WR_PriestPainEstimateTTD) == "function" then
        local okT, ttd = pcall(WR_PriestPainEstimateTTD, "target")
        ttdEstText = (okT and type(ttd) == "number") and Num(ttd) or "未知"
    end
    -- 血条几何通道：本服 UnitHealth* 全 secret，这是唯一还能读出趋势的来源。
    local barText = "无"
    if type(WR_PriestPainBarPct) == "function" then
        local okB, pct = pcall(WR_PriestPainBarPct, "target")
        if okB and type(pct) == "number" then
            barText = Num(pct * 100) .. "%(" .. tostring(WR_PriestPainBarSrc or "?") .. ")"
        end
    end
    local sampleText = "无"
    if type(WR_PriestPainTTDSample) == "table" and WR_PriestPainTTDSample.unit ~= nil
        and type(WR_PriestPainTTDSample.hp) == "number" then
        sampleText = SafeStr(WR_PriestPainTTDSample.metric or "?") .. "@"
            .. Num(WR_PriestPainTTDSample.hp)
            .. "/" .. Age(WR_PriestPainTTDSample.at)
    end
    local tipText = "未知"
    if type(WR_PriestPainTooltipPresence) == "function" then
        local okT, v = pcall(WR_PriestPainTooltipPresence, "target")
        if okT then
            if v == true then tipText = "有" elseif v == false then tipText = "无" end
        end
    end
    -- 按目标记忆：切回目标的认账依据。键=GUID/名字（读不到就是「无」），
    -- 记忆=还剩多少秒到期（无=没记过/已过期）。
    local keyText, memText = "无", "无"
    do
        local okM, mem = pcall(WR_PriestPainLiveMemory, "target")
        if okM and type(mem) == "table" then
            local okR, left = pcall(function() return (mem.expire or 0) - now end)
            if okR and type(left) == "number" then memText = Num(left) end
        end
        local okK, key = pcall(WR_PriestPainLockKey, "target")
        if okK and type(key) == "string" then
            local okP, prefix = pcall(string.sub, key, 1, 1)
            if okP then keyText = (prefix == "G") and "GUID" or "名字" end
        end
    end
    print("|cff00ff00[MK 痛]|r 开关=" .. tostring(PigSet.MS_AUTO_TONG)
        .. " asked=" .. Num(WR_PriestPainAsked.at)
        .. " 距今=" .. Age(WR_PriestPainAsked.at)
        .. " unit=" .. SafeStr(WR_PriestPainAsked.unit)
        .. " 换目标=" .. Num(WR_PriestTargetChangedAt or 0)
        .. " 施放=" .. (okPA and Num(painCastAt) or "ERR")
        .. " 缺失=" .. painText
        .. " TTD=" .. ttdText .. "/" .. ttdEstText
        .. " 提示=" .. tipText
        .. " 键=" .. keyText
        .. " 记忆=" .. memText)
    -- 血量通道自述：下次真机粘贴这一行就能定位「血条=无」卡在哪。
    --   板=N    EUI 姓名板池里当前有几块板
    --   缓存=    EUI 自己缓存的目标板是否存在
    --   框体=    EUI 单位框体目标框（.Health）是否存在
    local plateInfo = "板=?"
    local ens2 = nil
    pcall(function() ens2 = _G and _G.EllesmereNameplates_NS end)
    if type(ens2) == "table" then
        local n = 0
        if type(ens2.plates) == "table" then for _ in pairs(ens2.plates) do n = n + 1 end end
        plateInfo = "板=" .. tostring(n) .. " 缓存=" .. tostring(ens2._cachedTargetPlate ~= nil)
    end
    local eufInfo = "框体=?"
    if type(WR_PriestEUIUnitFrame) == "function" then
        eufInfo = "框体=" .. tostring(WR_PriestEUIUnitFrame() ~= nil)
    end
    print("  血条=" .. barText .. " 样本=" .. sampleText .. " " .. plateInfo .. " " .. eufInfo)
end

-- ============================================================
-- /mkpttd 真机探针：目标血量百分比到底卡在哪一条通道
-- ------------------------------------------------------------
-- 2026-11-23 真机 `/mkpwand` 显示「血条=无 样本=无」→ TTD 恒未知 →
-- 「活不过一个 DOT 就不上痛」的门形同虚设（残血照样上痛）。
-- 本命令把每个候选逐条打出来，一条命令定位：
--   EUI 姓名板 ns / 板子数量 / 当前板 / plate.health / 几何 / 文字
--   暴雪姓名板 UnitFrame.health / 目标框体候选 / UnitHealth 系列是否 secret
-- ============================================================
SLASH_MKPTTD1 = "/mkpttd"
SlashCmdList["MKPTTD"] = function()
    local now = GetTime()
    local function Secret(v)
        if type(WR_IsSecretValue) == "function" then
            local ok, s = pcall(WR_IsSecretValue, v)
            if ok and s == true then return true end
        end
        return false
    end
    local function Classify(v)
        if v == nil then return "nil" end
        if Secret(v) then return "secret" end
        if type(v) == "number" then
            local ok, s = pcall(string.format, "%.3f", v)
            return ok and s or "?"
        end
        if type(v) == "boolean" then return tostring(v) end
        if type(v) == "string" then return "str" end
        return type(v)
    end
    local function Try(f)
        local ok, v = pcall(f)
        if not ok then return "err" end
        return Classify(v)
    end
    local function Show(v)
        local ok, s = pcall(tostring, v)
        return ok and s or "<secret>"
    end

    print("|cff00ff00[MK TTD]|r 目标=" .. Try(function() return UnitExists("target") end)
        .. " 战斗=" .. Try(function() return UnitAffectingCombat("player") end))

    -- A 原生血量四件套：只看返回的是普通数字还是 secret
    print("  A 原生: Health=" .. Try(function() return UnitHealth("target") end)
        .. " Max=" .. Try(function() return UnitHealthMax("target") end)
        .. " Missing=" .. Try(function() return UnitHealthMissing("target") end)
        .. " Pct=" .. Try(function() return UnitHealthPercent("target", true) end))

    -- B 曲线版百分比（EUI 同款调用口径）：值本身仍是 secret，确认口径即可
    local curveText = "无CurveConstants"
    if type(CurveConstants) == "table" and CurveConstants.ScaleTo100 ~= nil then
        curveText = Try(function() return UnitHealthPercent("target", true, CurveConstants.ScaleTo100) end)
    end
    print("  B 曲线Pct=" .. curveText)

    -- C GUID 直查：唯一的「不给框体也能查百分比」API
    local guid = nil
    pcall(function() guid = UnitGUID("target") end)
    local guidText = "无GUID"
    if guid ~= nil then
        if Secret(guid) then
            guidText = "GUID=secret → " .. Try(function() return UnitPercentHealthFromGUID(guid) end)
        else
            guidText = "GUID=可读 → " .. Try(function() return UnitPercentHealthFromGUID(guid) end)
        end
    end
    print("  C GUID直查=" .. guidText)

    -- D securecall：安全执行上下文里能不能拿到普通血量
    local secText = "无API"
    if type(securecall) == "function" and type(UnitHealth) == "function" then
        secText = Try(function() return securecall(UnitHealth, "target") end)
    end
    print("  D securecall(UnitHealth)=" .. secText)

    -- E 客户端机密策略（C_Secrets，12.x 新增）
    local pol = "无C_Secrets"
    if type(C_Secrets) == "table" then
        pol = "HealthMax=" .. Try(function() return C_Secrets.ShouldUnitHealthMaxBeSecret("target") end)
            .. " 身份=" .. Try(function() return C_Secrets.ShouldUnitIdentityBeSecret("target") end)
            .. " 可比=" .. Try(function() return C_Secrets.CanCompareUnitTokens("target", "target") end)
    end
    print("  E 机密策略: " .. pol)

    -- F 姓名板池
    local ens = nil
    pcall(function() ens = _G and _G.EllesmereNameplates_NS end)
    local plateCount, plateUnit, plateBar = 0, "nil", nil
    if type(ens) == "table" then
        if type(ens.plates) == "table" then
            for _ in pairs(ens.plates) do plateCount = plateCount + 1 end
        end
        local p = WR_PriestPlateByUnit(ens, "target")
        if p then
            plateUnit = Show(p.unit)
            plateBar = p.health
        end
    end
    print("  F 板: ns=" .. Try(function() return type(ens) == "table" end)
        .. " 板数=" .. tostring(plateCount)
        .. " 单位=" .. plateUnit)

    -- G 条内读数：Value / MinMax / 宽 / 填充宽 / UV —— 逐项标 secret 或数字
    local function BarDetail(bar)
        if bar == nil then return "无" end
        local mm = "err"
        local okMM, mn, mx = pcall(function() return bar:GetMinMaxValues() end)
        if okMM then mm = Classify(mn) .. "/" .. Classify(mx) end
        local tw, uv = "err", "err"
        local okT, tex = pcall(function() return bar:GetStatusBarTexture() end)
        if okT and tex ~= nil then
            local okW, w = pcall(function() return tex:GetWidth() end)
            if okW then tw = Classify(w) end
            local okC, l, r = pcall(function() return tex:GetTexCoord() end)
            if okC then uv = Classify(l) .. "," .. Classify(r) end
        end
        return "Value=" .. Try(function() return bar:GetValue() end)
            .. " MinMax=" .. mm
            .. " 宽=" .. Try(function() return bar:GetWidth() end)
            .. " 填充宽=" .. tw
            .. " UV=" .. uv
    end
    print("  G 板条: " .. BarDetail(plateBar))

    -- H EUI 单位框体目标框
    local euf = nil
    if type(WR_PriestEUIUnitFrame) == "function" then euf = WR_PriestEUIUnitFrame() end
    print("  H EUI框体=" .. Try(function() return euf ~= nil end)
        .. " 条=" .. BarDetail(euf and (euf.Health or euf.health) or nil))

    -- I 百分比文字
    local txt = "无"
    if plateBar ~= nil and type(ens) == "table" then
        local p = WR_PriestPlateByUnit(ens, "target")
        if p then
            txt = Try(function() return p.hpText:GetText() end)
                .. "/" .. Try(function() return p.hpNumber:GetText() end)
        end
    end
    print("  I 文字: " .. txt)

    -- J 汇总
    local ttd, est = nil, nil
    if type(WR_GetUnitDeathTime) == "function" then
        local ok, v = pcall(WR_GetUnitDeathTime, "target")
        if ok then ttd = v end
    end
    if type(WR_PriestPainEstimateTTD) == "function" then
        local ok, v = pcall(WR_PriestPainEstimateTTD, "target")
        if ok then est = v end
    end
    local sample = "无"
    if type(WR_PriestPainTTDSample) == "table" and WR_PriestPainTTDSample.unit ~= nil then
        local s = WR_PriestPainTTDSample
        sample = Show(s.metric) .. "@" .. Classify(s.hp) .. "/"
            .. (type(s.at) == "number" and string.format("%.2f", now - s.at) or "?")
    end
    print("  J TTD=" .. Classify(ttd) .. " 估算=" .. Classify(est)
        .. " 门=" .. Try(function()
            return type(WR_PriestPainTTDTooShort) == "function" and WR_PriestPainTTDTooShort("target") or nil
        end)
        .. " 样本=" .. sample)
end
