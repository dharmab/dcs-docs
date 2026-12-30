-- Warehouses
--
-- Stocks weapons at the bases where players rearm, and removes the weapons from
-- later eras when players choose to restrict weapons to the era.
--
-- Scripts cannot change the stock of a warehouse with unlimited munitions, or
-- turn unlimited munitions off. The home airfield and the carrier therefore
-- have limited munitions and no weapons in the `warehouses` file, and this
-- script gives them more of every weapon than players can use.

-- Guard against multiple script loads
if _G.Warehouses then
    Logging:create("Warehouses").info("script already loaded")
    return
end

---Weapon stock of the player bases.
Warehouses = {}

Warehouses.config = {
    -- Items of each type. Large enough that players never run out.
    stockCount = 1000000,
    -- Seconds between checks for restricted weapons that returned to stock
    restrictionInterval = 30,
}

Warehouses.state = {
    ---Bases already logged as missing so timer loops do not repeat the error
    ---@type table<string, boolean>
    missingBases = {},
    ---Active list of restricted weapon resource names, or nil if unrestricted
    ---@type string[]?
    restrictedNames = nil,
    ---Whether the repeating removal loop is running
    restrictionLoopStarted = false,
}

---Weapons that player aircraft can carry and that entered service after the
---1960s-1970s era, by the first era that has them. A weapon that is not listed
---is available in every era. Post Cold War has every weapon, including those
---newer than the 2000s.
---
---The names are `_unique_resource_name` in Quaggles' DCS Lua Datamine
---(_G/weapons_table, _G/rockets, and _G/bombs). They often differ from the
---display names, which are in comments where the name is unclear.
---@type table<Era, string[]>
Warehouses.WeaponsByFirstEra = {
    Eighties = {
        -- Air-to-air missiles
        "weapons.missiles.AIM-7F",
        "weapons.missiles.AIM_7", -- AIM-7M
        "weapons.missiles.AIM-7MH",
        "weapons.missiles.AIM-7P",
        "weapons.missiles.AIM-9JULI",
        "weapons.missiles.AIM-9L",
        "weapons.missiles.AIM_9", -- AIM-9M
        "weapons.missiles.CATM_9M",
        "weapons.missiles.AIM-9P",
        "weapons.missiles.AIM-9P3",
        "weapons.missiles.AIM-9P5",
        "weapons.missiles.AIM_54C_Mk47",
        "weapons.missiles.AIM_54C_Mk60",
        "weapons.missiles.MMagicII",
        "weapons.missiles.R_550", -- Magic 2
        "weapons.missiles.Super_530D",
        "weapons.missiles.Matra Super 530D",
        "weapons.missiles.Super_530F",
        "weapons.missiles.P_27P", -- R-27R
        "weapons.missiles.P_27PE", -- R-27ER
        "weapons.missiles.P_27T", -- R-27T
        "weapons.missiles.P_27TE", -- R-27ET
        "weapons.missiles.P_60", -- R-60M
        "weapons.missiles.P_73", -- R-73
        "weapons.missiles.Rb 24J",
        "weapons.missiles.Rb 74",
        -- Air-to-surface missiles and decoys
        "weapons.missiles.ADM_141A",
        "weapons.missiles.AGM_65D",
        "weapons.missiles.AGM_65E",
        "weapons.missiles.AGM_65F",
        "weapons.missiles.AGM_65G",
        "weapons.missiles.TGM_65D",
        "weapons.missiles.TGM_65G",
        "weapons.missiles.AGM_84D",
        "weapons.missiles.AGM_84E",
        -- An AGM-88C, but DCS has no earlier HARM
        "weapons.missiles.AGM_88",
        "weapons.missiles.RB75T",
        "weapons.missiles.Rb 15F",
        "weapons.missiles.Rb 15F (for A.I.)",
        "weapons.missiles.Sea_Eagle",
        "weapons.missiles.S_25L",
        "weapons.missiles.Vikhr_M",
        "weapons.missiles.X_25ML", -- Kh-25ML
        "weapons.missiles.Kh25MP_PRGS1VP", -- Kh-25MP
        "weapons.missiles.X_29L", -- Kh-29L
        "weapons.missiles.X_29T", -- Kh-29T
        "weapons.missiles.X_58", -- Kh-58U
        -- Bombs
        "weapons.bombs.BAP-100",
        "weapons.bombs.BAP_100",
        "weapons.bombs.BAT-120",
        "weapons.bombs.BLG66",
        "weapons.bombs.BLG66_BELOUGA",
        "weapons.bombs.BLG66_EG",
        "weapons.bombs.BetAB_500ShP",
        "weapons.bombs.CBU_87",
        "weapons.bombs.CBU_99",
        "weapons.bombs.Durandal",
        "weapons.bombs.GBU_16",
        "weapons.bombs.GBU_24",
        "weapons.bombs.HB_F4E_GBU15V1",
        "weapons.bombs.KAB_500Kr",
        "weapons.bombs.RBK_500AO",
        "weapons.bombs.RBK_500SOAB",
        "weapons.bombs.RBK_500U",
        "weapons.bombs.RBK_500U_BETAB_M",
        "weapons.bombs.RBK_500U_OAB_2_5RT",
        -- Rockets: S-8 and S-13
        "weapons.nurs.C_8",
        "weapons.nurs.C_8CM",
        "weapons.nurs.C_8OFP2",
        "weapons.nurs.C_8OM",
        "weapons.nurs.C_13",
        -- JF-17 weapons that stand in for 1980s equivalents, because the JF-17 has
        -- no others
        "weapons.missiles.PL-5EII",
        "weapons.bombs.Type_200A",
        "weapons.nurs.Rkt_90-1_HE",
    },
    PostColdWar = {
        "weapons.missiles.AIM_9X",
        "weapons.missiles.AIM_120", -- AIM-120B
        "weapons.missiles.AIM_120C",
        "weapons.missiles.P_77", -- R-77
        "weapons.missiles.AGM_65H",
        "weapons.missiles.AGM_65K",
        "weapons.missiles.AGM_65L",
        "weapons.missiles.AGR_20A", -- APKWS with M151
        "weapons.missiles.AGR_20_M282", -- APKWS with M282
        "weapons.missiles.CATM_65K",
        "weapons.missiles.TGM_65H",
        "weapons.missiles.AGM_84H",
        "weapons.missiles.AGM_154", -- AGM-154C
        "weapons.missiles.AGM_154A",
        "weapons.missiles.BK90_MJ1",
        "weapons.missiles.BK90_MJ1_MJ2",
        "weapons.missiles.BK90_MJ2",
        "weapons.missiles.X_25MP", -- Kh-25MPU
        "weapons.bombs.CBU_97",
        "weapons.bombs.CBU_103",
        "weapons.bombs.CBU_105",
        "weapons.bombs.GBU_31",
        "weapons.bombs.GBU_31_V_2B",
        "weapons.bombs.GBU_31_V_3B",
        "weapons.bombs.GBU_31_V_4B",
        "weapons.bombs.GBU_32_V_2B",
        "weapons.bombs.GBU_38",
        "weapons.bombs.GBU_54_V_1B",
        -- JF-17 weapons
        "weapons.missiles.SD-10",
        "weapons.missiles.BRM-1_90MM",
        "weapons.missiles.C_701IR",
        "weapons.missiles.C_701T",
        "weapons.missiles.C_802AK",
        "weapons.missiles.CM-802AKG",
        "weapons.missiles.CM_802AKG",
        "weapons.missiles.CM-400AKG",
        "weapons.missiles.GB-6",
        "weapons.missiles.GB-6-HE",
        "weapons.missiles.GB-6-SFW",
        "weapons.missiles.LD-10",
        "weapons.missiles.LS_6",
        "weapons.missiles.LS_6_500",
        "weapons.bombs.LS_6_100",
    },
}

local log = Logging:create("Warehouses")

---Find the warehouses where players rearm.
---@return table<string, Warehouse> warehouses Keyed by base name
function Warehouses:getPlayerWarehouses()
    local baseNames = { OperationInfinity.config.homeAirbase }
    if CarrierOps:hasCarrier() then
        baseNames[#baseNames + 1] = CarrierOps.config.carrier.unitName
    end

    local warehouses = {}
    for _, name in ipairs(baseNames) do
        local airbase = Airbase.getByName(name)
        local warehouse = airbase and airbase:getWarehouse()
        if warehouse then
            self.state.missingBases[name] = nil
            warehouses[name] = warehouse
        elseif not self.state.missingBases[name] then
            self.state.missingBases[name] = true
            local reason = airbase and "noWarehouse" or "noAirbase"
            log.error("warehouse not found", { base = name, reason = reason })
        end
    end
    return warehouses
end

---Stock every weapon, pylon, pod, and fuel tank at the player bases.
function Warehouses:stockAllWeapons()
    local WEAPON_PREFIX = "weapons."

    local names = {}
    for name, wsType in pairs(Warehouse.getResourceMap()) do
        -- Types such as gun shells have the wsType { 0, 0, 0, 0 }, which does
        -- not identify a warehouse item
        local isWarehouseItem = wsType[1] ~= 0
        if name:sub(1, #WEAPON_PREFIX) == WEAPON_PREFIX and isWarehouseItem then
            names[#names + 1] = name
        end
    end

    for base, warehouse in pairs(self:getPlayerWarehouses()) do
        log.info("warehouse stocking", { base = base, itemTypes = #names })
        local failed = 0
        for _, name in ipairs(names) do
            local ok, err = pcall(warehouse.setItem, warehouse, name, self.config.stockCount)
            if not ok then
                failed = failed + 1
                log.error("weapon not stocked", { base = base, weapon = name, reason = tostring(err) })
            end
        end
        log.info("warehouse stocked", { base = base, stocked = #names - failed, failed = failed })
    end
end

---List the weapons that are newer than an era.
---@param era Era
---@return string[] names
function Warehouses:getRestrictedWeapons(era)
    local LATER_ERAS = {
        Seventies = { "Eighties", "PostColdWar" },
        Eighties = { "PostColdWar" },
        PostColdWar = {},
    }

    local laterEras = LATER_ERAS[era]
    if not laterEras then
        log.error("unknown era for weapon restriction", { era = tostring(era) })
        return {}
    end

    local names = {}
    for _, firstEra in ipairs(laterEras) do
        for _, name in ipairs(self.WeaponsByFirstEra[firstEra]) do
            names[#names + 1] = name
        end
    end
    return names
end

---Remove weapons from the player bases.
---@param names string[]
function Warehouses:removeWeapons(names)
    for base, warehouse in pairs(self:getPlayerWarehouses()) do
        local removed = 0
        for _, name in ipairs(names) do
            local countOk, count = pcall(warehouse.getItemCount, warehouse, name)
            if not countOk then
                log.error("weapon count unreadable", { base = base, weapon = name, reason = tostring(count) })
            elseif type(count) == "number" and count > 0 then
                local setOk, err = pcall(warehouse.setItem, warehouse, name, 0)
                if not setOk then
                    log.error("weapon not removed", { base = base, weapon = name, reason = tostring(err) })
                else
                    removed = removed + 1
                    log.debug("weapon removed", { base = base, weapon = name })
                end
            end
        end
        if removed > 0 then
            log.info("weapons removed", { base = base, removed = removed, restricted = #names })
        end
    end
end

---Remove the weapons that are newer than an era for the rest of the mission.
---@param era Era
function Warehouses:restrictToEra(era)
    local names = self:getRestrictedWeapons(era)
    log.info("weapons restricted to era", { era = era, restricted = #names })
    self.state.restrictedNames = names
    if #names == 0 or self.state.restrictionLoopStarted then
        return
    end

    self.state.restrictionLoopStarted = true
    -- An aircraft that spawned before the restriction may return its weapons to
    -- the warehouse when it lands, so the removal repeats
    BatchScheduler:repeatEvery({
        name = "removeWeapons",
        log = log,
        interval = self.config.restrictionInterval,
        firstDelay = 1,
        fn = function()
            if Warehouses.state.restrictedNames and #Warehouses.state.restrictedNames > 0 then
                Warehouses:removeWeapons(Warehouses.state.restrictedNames)
            end
        end,
    })
end

log.info("script loaded")
