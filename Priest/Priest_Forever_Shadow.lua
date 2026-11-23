-- ★ 2026-11-17 职业隔离：非本职业直接跳过，避免职业代码/全局符号污染
if WR_PlayerClass and WR_PlayerClass ~= "PRIEST" then return end
-- ============================================================
-- Priest Forever · Shadow 专精循环
-- 共享 helper 见 Priest_Forever.lua（公共件）
-- 由程序从原单文件物理拆分，逻辑未改动
-- ============================================================

function WR_PriestForeverShadow()
    -- ===== 1. 基础变量 =====
    ShiFaSuDu = 0.3
    GCD = WR_GetGCD("精神鞭笞")
    PlayerHP = WR_GetUnitHP("player")
    PlayerMP = WR_GetUnitMP("player")
    PlayerMove = WR_PlayerMove()
    TargetRange = WR_UnitRange("target")
    TargetInCombat = WR_UnitInCombat("target")
    TargetDeathTime = WR_GetUnitDeathTime("target")
    UnitCount8  = WR_GetRangeHarmUnitCount(8)
    UnitCount10 = WR_GetRangeHarmUnitCount(10)

    -- ===== 2. 进入战斗主循环门（防ADD）=====
    local bossFrameActive = false
    for i = 1, 4 do if UnitExists("boss" .. i) then bossFrameActive = true; break end end
    local inBossEncounter = bossFrameActive and (UnitAffectingCombat("player") or UnitAffectingCombat("target"))
    local allowAdd = (PigSet.FANG_ADD_MS ~= 0)
    if not (inBossEncounter or (UnitAffectingCombat("player") and TargetInCombat and allowAdd)) then
        -- ★★★ 2026-11-21 三十六次修复（与戒律同构）：「脱战了还会亮输出色块」。
        -- 色块不会因为 return false 就消失（WR_ColorFrame_Show 只在自己被调用时
        -- 才先隐藏全部），MainLoop 的收尾清扫只管「资源不足」一种情形。
        -- 这里在脱战早退前主动收掉本专精的战斗专用槽位，避免上一 tick 的色块
        -- 常亮被 AHK 连按（脱战后还在放技能，一打就又进战斗）。
        if type(WR_HideSkillColorSlot) == "function" then
            local combatSlots = {
                { "暗言术：痛", 2 }, { "吸血鬼之触", 1 }, { "噬灵疫病", 3 },
                { "心灵震爆", 4 }, { "暗言术：死", 176 }, { "精神鞭笞", 5 },
                { "暗影魔", 7 }, { "消散", 11 }, { "吸血鬼的拥抱", 10 },
                { "沉默", 80 }, { "暗影形态", 8 }, { "射击", 198 },
            }
            for i = 1, #combatSlots do
                pcall(WR_HideSkillColorSlot, combatSlots[i][1], combatSlots[i][2])
            end
        end
        return false
    end

    local inRange = (TargetRange and TargetRange <= 35)

    -- ===== 3. 单体核心（仅当在射程）=====
    if inRange then
        -- 3.1 暗言术：痛
        -- 痛由 WR_PriestForeverRotation 最前的 WR_PriestPainPriorityStep 统一处理：
        -- 开关打开且目标缺痛时第一时间亮槽位 2；这里不再重复判定/熄灭，
        -- 否则会把上一步刚亮的色块在同一 tick 内收掉。

        -- 3.2 吸血鬼之触（保持）
        if WR_GetUnitDebuffTime("target", "吸血鬼之触") == 0 and WR_SpellUsable("吸血鬼之触", true) then
            if WR_ColorFrame_ShowSkill("吸血鬼之触", 1) then return true end
        end

        -- 3.3 噬灵疫病（Void Plague 胸符文；保持）
        if WR_GetUnitDebuffTime("target", "噬灵疫病") == 0
           and WR_SpellUsable("噬灵疫病", true) then
            if WR_ColorFrame_ShowSkill("噬灵疫病", 3) then return true end
        end

        -- 3.4 心灵震爆（CD 即放）
        if WR_SpellUsable("心灵震爆", true) then
            if WR_ColorFrame_ShowSkill("心灵震爆", 4) then return true end
        end

        -- 3.5 暗言术：死（Shadow Word: Death 手符文；斩杀/低血）
        if WR_SpellUsable("暗言术：死", true) then
            if WR_ColorFrame_ShowSkill("暗言术：死", 176) then return true end
        end

        -- 3.6 精神鞭笞（常驻填充）
        if WR_SpellUsable("精神鞭笞", true) then
            if WR_ColorFrame_ShowSkill("精神鞭笞", 5) then return true end
        end
    end

    -- ===== 4. 法力 / 保命 =====
    if PlayerMP < 0.30 and WR_SpellUsable("暗影魔", true) then
        if WR_ColorFrame_ShowSkill("暗影魔", 7) then return true end
    end
    if PlayerHP < 0.35 and WR_SpellUsable("消散", true) then
        if WR_ColorFrame_ShowSkill("消散", 11) then return true end
    end


    -- ★ 无限天赋技能（原旋转未引用；已学会才提示，缺失自动跳过）
    if WR_Forever_IsSpellKnown and WR_Forever_IsSpellKnown("吸血鬼的拥抱") and WR_SpellUsable("吸血鬼的拥抱", true) then
        if WR_ColorFrame_ShowSkill("吸血鬼的拥抱", 10) then return true end
    end
    if WR_Forever_IsSpellKnown and WR_Forever_IsSpellKnown("沉默") and WR_SpellUsable("沉默", true) then
        if WR_ColorFrame_ShowSkill("沉默", 80) then return true end
    end
    if WR_Forever_IsSpellKnown and WR_Forever_IsSpellKnown("暗影形态") and WR_SpellUsable("暗影形态", true) then
        if WR_ColorFrame_ShowSkill("暗影形态", 8) then return true end
    end

    -- 魔杖步已集中到 WR_PriestForeverRotation 开头（开关语义：选中目标就丢魔杖）
    return false
end
