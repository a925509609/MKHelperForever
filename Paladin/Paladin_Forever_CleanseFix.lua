-- ============================================================
-- Paladin/Paladin_Forever_CleanseFix.lua
-- 《魔兽世界：无限》圣骑士 战斗中清洁术修复（2026-11-24）
-- ------------------------------------------------------------
-- 症状：脱战中毒 / 疾病 / 魔法都能正常驱散，战斗中一次都不驱。
-- 根因（静态审查结论）：
--   11-23 的「事件驱动快照」重构后，WR_PaladinForever_UnitHasDispel 只剩
--     ① 引擎 AuraSlot 按钮 OnShow/OnHide
--     ② WR_AuraSnapshot 事件快照
--   两路都拿不到 true 就直接 return false，旧链只有「快照层不存在」时才跑。
--   而快照在受限战斗里读不到（GX 11-23 真机：快照=0条/减益不可读），
--   于是战斗中唯一还有希望的就是 11-23 新加的槽位通道 —— 从未真机验证。
--
--   与此同时，11-23 把 WR_PaladinForever_CleansePollTick / CleanseCandKick
--   在快照层存在时整体停用，等于把 11-21 已验证「唯一被客户端明确允许在
--   受限战斗里使用」的 RequiresNonSecretAura 族也一起关了：
--     · C_UnitAuras.GetPlayerAuraBySpellID(spellID)   （player）
--     · C_UnitAuras.GetUnitAuraBySpellID(unit, spellID)（任意单位）
--     · GetAuraDataBySpellName(unit, name, "HARMFUL")（按名字问在不在）
--   这些 API 只回答「在 / 不在」，不枚举光环、不读 name/spellId/dispelName。
--
-- 本文件做的事（纯附加，只覆盖圣骑士的全局函数）：
--   1. 把指示块过滤器统一成 "HARMFUL|RAID"（11-23 注释自己说不要用
--      RAID_PLAYER_DISPELLABLE）。
--   2. 重写 WR_PaladinForever_UnitHasDispel：槽位 → 快照 → 名字轮询 →
--      玩家 ID 直查 → 候选集 spellID 轮询 → 类型名直查 → tooltip 扫描。
--      只采信 true；读不到一律不判无。
--   3. 槽位通道改三态：OnShow 后 true；只有 OnHide / 成功探针之后才 false；
--      初始化时的 rec.hit=false 不再当作「引擎明确没有」。
--   4. 把白名单 / 已发现 ID 预先并入候选集，保证 ID 轮询即使不建库也能命中。
--   5. 脱战后台补建候选集（战斗内不跑，零战斗开销）。
--
-- 安装：
--   把本文件放到 Paladin\Paladin_Forever_CleanseFix.lua，
--   并在 MKHelperForever.toc 的 Paladin\Paladin_Forever.lua 之后加一行：
--       Paladin\Paladin_Forever_CleanseFix.lua
--   新增 TOC 文件需要完全退出游戏重进（/reload 不刷新 TOC 文件列表）。
--   若不想改 TOC，也可以把本文件内容整段追加到 Paladin_Forever.lua 末尾，
--   然后 /reload 即可。
-- ============================================================
if WR_PlayerClass and WR_PlayerClass ~= "PALADIN" then return end

-- ------------------------------------------------------------
-- 1. 指示块过滤器：统一成引擎侧「我本人能驱散」的 HARMFUL|RAID
-- ------------------------------------------------------------
WR_PaladinForever_CLEANSE_INDICATOR_FILTER = "HARMFUL|RAID"

-- ------------------------------------------------------------
-- 2. 候选集预并：白名单 + 已发现 ID
--    CleanseCandStep 只有在建库推进到 ①c 才会 merge；若玩家跑过
--    /mkfspellscan，它会先去扫 spellDB，可能很久都轮不到 merge。
--    这里在加载 / 登录 / 每次判定前把这两张表并进去，保证 spellID
--    轮询即使一帧都没建库，也能覆盖这些已知 ID。
-- ------------------------------------------------------------
local function CleanseFixMergeIDs()
    local C = WR_PaladinForever_CLEANSE_CAND
    if type(C) ~= "table" then return end
    if type(C.seen) ~= "table" then C.seen = {} end
    if type(C.ids) ~= "table" then C.ids = {} end
    local function add(t)
        if type(t) ~= "table" then return end
        for sid, kind in pairs(t) do
            if type(sid) == "number" and sid > 0
                and (kind == "poison" or kind == "disease" or kind == "magic")
                and not C.seen[sid] then
                C.seen[sid] = true
                C.ids[#C.ids + 1] = sid
            end
        end
    end
    add(WR_PaladinForever_CLEANSE_KNOWN_AURA_IDS)
    add(WR_PaladinForever_CLEANSE_DISCOVERED_IDS)
    C.count = #C.ids
end
CleanseFixMergeIDs()

local cleanseFixLastMerge
local function CleanseFixMergeIDsThrottled()
    local now = GetTime()
    if type(cleanseFixLastMerge) == "number" and (now - cleanseFixLastMerge) < 1 then
        return
    end
    cleanseFixLastMerge = now
    pcall(CleanseFixMergeIDs)
end

-- ------------------------------------------------------------
-- 3. 槽位通道改三态
--    原实现 rec.hit 初始就是 false，于是「还没有任何 OnShow/OnHide」时
--    会返回 false（= 引擎明确没有），把后面的肯定证据通道一票否决。
--    现在：只有真的收到过 OnShow/OnHide（或 0.5 秒探针成功写过 rec.hit）
--    之后，才允许 false；否则返回 nil（未知）。
-- ------------------------------------------------------------
local origCleanseSlotPresence = WR_PaladinForever_CleanseSlotPresence
if type(origCleanseSlotPresence) == "function" then
    function WR_PaladinForever_CleanseSlotPresence(unit)
        local v = origCleanseSlotPresence(unit)
        if v == false then
            local rec = WR_PaladinForever_CleanseSlot
                and WR_PaladinForever_CleanseSlot[unit]
            if type(rec) ~= "table" then return nil end
            local events = (tonumber(rec.showCount) or 0)
                + (tonumber(rec.hideCount) or 0)
            if events <= 0 then return nil end
        end
        return v
    end
end

-- ------------------------------------------------------------
-- 4. 玩家自身 ID 直查加 0.1 秒缓存（白名单 + 已发现最多约 250 条，
--    主循环 10Hz 每 tick 全扫一遍太重；0.1 秒对 2 秒~10 分钟的减益无感）。
-- ------------------------------------------------------------
local cleanseFixIDAt, cleanseFixIDVal = 0, nil
local function CleanseFixPlayerIDHit(unit)
    local now = GetTime()
    if (now - cleanseFixIDAt) < 0.1 then return cleanseFixIDVal end
    cleanseFixIDAt = now
    local ok, v = pcall(WR_PaladinForever_PlayerAuraIDHasDispellable, unit)
    cleanseFixIDVal = (ok and v == true) and true or nil
    return cleanseFixIDVal
end

-- 任意单位的候选集轮询加 0.1 秒缓存：主循环 10Hz、每个单位每次最多 240 条，
-- 不缓存时多单位同时判定会明显增加 C 调用量。0.1 秒仍能推进 10 批/秒，
-- 对 2 秒级短 debuff 也足够。
local cleanseFixScanAt = {}
local cleanseFixScanVal = {}
local function CleanseFixIDScanHit(unit)
    local now = GetTime()
    local at = cleanseFixScanAt[unit]
    if type(at) == "number" and (now - at) < 0.1 then
        return cleanseFixScanVal[unit]
    end
    cleanseFixScanAt[unit] = now
    local ok, v = pcall(WR_PaladinForever_CleanseIDScan, unit)
    cleanseFixScanVal[unit] = (ok and v == true) and true or nil
    return cleanseFixScanVal[unit]
end

-- ------------------------------------------------------------
-- 5. 新主入口：保留原通道 + 恢复 RequiresNonSecretAura 直查
-- ------------------------------------------------------------
function WR_PaladinForever_UnitHasDispel(unit)
    if type(unit) ~= "string" or unit == "" then return false end
    local okE, exists = pcall(UnitExists, unit)
    if not okE or not exists then return false end
    local okD, dead = pcall(UnitIsDeadOrGhost, unit)
    if okD and dead then return false end

    -- 友方校验：优先用原函数；缺失时用 UnitIsFriend 兜底。
    local friendlyOK = true
    if WR_PaladinForever_UnitIsFriendly ~= nil then
        local okF, f = pcall(WR_PaladinForever_UnitIsFriendly, unit)
        if okF and f == false then friendlyOK = false end
    elseif UnitIsFriend ~= nil then
        local okF, f = pcall(UnitIsFriend, "player", unit)
        if okF and f == false then friendlyOK = false end
    end
    if not friendlyOK then return false end

    local function hit()
        if WR_PaladinForever_CleanseNothingClear ~= nil then
            pcall(WR_PaladinForever_CleanseNothingClear, unit)
        end
        return true
    end

    -- ① 引擎 AuraSlot 按钮（11-23 新通道；三态版，初始 false 不再否决）
    local slotHit = nil
    if type(WR_PaladinForever_CleanseSlotPresence) == "function" then
        local okS, v = pcall(WR_PaladinForever_CleanseSlotPresence, unit)
        if okS then slotHit = v end
    end
    if slotHit == true then return hit() end

    -- ② 事件快照（脱战 / 非受限时精确；受限战斗里通常是 nil）
    local snapHit = nil
    if type(WR_PaladinForever_CleanseSnapshotHits) == "function" then
        local okSnap, v = pcall(WR_PaladinForever_CleanseSnapshotHits, unit)
        if okSnap then snapHit = v end
    end
    if snapHit == true then return hit() end
    -- ★ 只有「非受限」时才把快照的 false 当权威否；受限战斗里的快照 false
    --   可能是旧缓存，继续走下面的免读回通道。
    if snapHit == false and not WR_PaladinForever_AurasRestricted() then
        return false
    end

    -- ③ RequiresNonSecretAura：按名字问「在不在」
    --    名字表 = 手写白名单 ∪ 脱战已发现名字，内部 0.25 秒节流。
    if type(WR_PaladinForever_CleanseNamePoll) == "function" then
        local okN, nm = pcall(WR_PaladinForever_CleanseNamePoll, unit)
        if okN and nm == true then return hit() end
    end

    -- ④ RequiresNonSecretAura：player 按白名单 / 已发现 spellID 直查
    --    这是本服受限战斗里唯一被客户端明确允许的 API 族：
    --    GetPlayerAuraBySpellID(spellID) 非 nil = 该 debuff 在身上。
    if unit == "player" and type(WR_PaladinForever_PlayerAuraIDHasDispellable) == "function" then
        if CleanseFixPlayerIDHit(unit) == true then return hit() end
    end

    -- ⑤ RequiresNonSecretAura：任意单位按候选集 spellID 轮询
    --    GetUnitAuraBySpellID(unit, spellID) 非 nil = 命中。
    CleanseFixMergeIDsThrottled()
    if type(WR_PaladinForever_CleanseIDScan) == "function" then
        if CleanseFixIDScanHit(unit) == true then return hit() end
    end

    -- ⑥ 经典 UnitDebuff 的驱散类型名直查（包装层 + 受限时函数内部会返回 nil）
    if type(WR_PaladinForever_UnitDebuffByDispelKind) == "function" then
        local okK, k = pcall(WR_PaladinForever_UnitDebuffByDispelKind, unit)
        if okK and k == true then return hit() end
    end

    -- ⑦ 引擎侧 tooltip 数据流（只认肯定证据；0.2 秒节流，被拒会自动退避）
    if type(WR_PaladinForever_CleanseTooltipScan) == "function" then
        local okT, t = pcall(WR_PaladinForever_CleanseTooltipScan, unit)
        if okT and t == true then return hit() end
    end

    -- 精度优先：所有肯定证据都读不到 → 不点亮（宁可不驱，不空放 GCD）
    return false
end

-- 兼容旧名：WR_PaladinForever_HasDispel 内部走全局查找，会自动指向新函数。

-- ------------------------------------------------------------
-- 6. 登录 / 进世界：并入已知 ID；脱战后台补建候选集
--    CleanseCandStep 只读客户端静态法术数据 + C_TooltipInfo.GetSpellByID，
--    不碰任何光环 API，不会产生战斗 Taint；且只在脱战/非受限时跑。
-- ------------------------------------------------------------
if type(CreateFrame) == "function" then
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:SetScript("OnEvent", function()
        pcall(CleanseFixMergeIDs)
    end)

    local drv = CreateFrame("Frame")
    local acc = 0
    drv:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + (tonumber(elapsed) or 0)
        if acc < 0.2 then return end
        acc = 0
        -- 战斗中 / 受限内容不做任何读取或建库，避免额外开销与 Taint
        local okC, c = pcall(UnitAffectingCombat, "player")
        local inCombat = okC and c == true
        local restricted = false
        if type(WR_PaladinForever_AurasRestricted) == "function" then
            local okR, r = pcall(WR_PaladinForever_AurasRestricted)
            restricted = okR and r == true
        end
        if inCombat or restricted then return end

        -- ★ 2026-11-24：快照层存在时，旧名称发现驱动帧从未创建 →
        --   已发现名字恒 0。这里补一条脱战驱动，喂 RequiresNonSecretAura
        --   按名字直查的名字表（本身 1 秒节流）。
        if type(WR_PaladinForever_CleanseNameDiscoveryTick) == "function" then
            pcall(WR_PaladinForever_CleanseNameDiscoveryTick)
        end

        -- 候选集补建：已建库就跳过建库，但驱动本身常驻（供上面的名称发现继续跑）。
        local C = WR_PaladinForever_CLEANSE_CAND
        if type(C) ~= "table" or C.built then return end
        if type(C.retryAt) == "number" and GetTime() < C.retryAt then return end
        pcall(WR_PaladinForever_CleanseCandStep)
    end)
    drv:Show()
end
