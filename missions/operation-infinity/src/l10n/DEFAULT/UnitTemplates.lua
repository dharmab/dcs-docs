-- =============================================================================
-- UNIT TEMPLATES
-- Defines unit compositions for all difficulty levels
-- =============================================================================

-- Guard against multiple script loads
if _G.UnitTemplatesLoaded then
    env.info("[UnitTemplates] Script already loaded, skipping")
    return
end
_G.UnitTemplatesLoaded = true

env.info("[UnitTemplates] Script loading...")

UnitTemplates = {}

-- =============================================================================
-- ISAF PLATOON (Immortal/Invisible - for firefight visuals)
-- =============================================================================

UnitTemplates.ISAFPlatoon = {
    { type = "M-1 Abrams", count = 2 },
    { type = "M-2 Bradley", count = 2 },
    { type = "Vulcan", count = 1 },
}
-- Placed behind the platoon after its formation is laid out, enough of them
-- to keep every unit in rearm range (see generateFrontlinePlatoon)
UnitTemplates.ISAFAmmoTruck = "CHAP_M1083"

-- =============================================================================
-- ERUSEA PLATOONS BY DIFFICULTY
-- =============================================================================

UnitTemplates.EruseaPlatoon = {
    VeryEasy = {
        { type = "Leclerc", count = 2 },
        { type = "Marder", count = 2 },
    },
    Easy = {
        { type = "Leclerc", count = 2 },
        { type = "Marder", count = 2 },
        { type = "ZSU-23-4 Shilka", count = 1 },
    },
    Normal = {
        { type = "Leclerc", count = 2 },
        { type = "Marder", count = 2 },
        { type = "Gepard", count = 1 },
    },
    Hard = {
        { type = "Leclerc", count = 2 },
        { type = "Marder", count = 2 },
        { type = "Gepard", count = 1 },
    },
}

-- =============================================================================
-- SHORAD UNITS BY DIFFICULTY
-- =============================================================================

UnitTemplates.SHORAD = {
    VeryEasy = {},
    Easy = {
        { type = "Ural-375 ZU-23", count = 1 },
        { type = "Strela-1 9P31", count = 1 },
    },
    Normal = {
        { type = "Ural-375 ZU-23", count = 1 },
        { type = "Strela-10M3", count = 1 },
        { type = "ZSU-23-4 Shilka", count = 1 },
    },
    Hard = {
        { type = "Gepard", count = 1 },
        { type = "Strela-10M3", count = 1 },
        { type = "2S6 Tunguska", count = 1 },
    },
}

-- =============================================================================
-- SAM SITE COMPOSITIONS BY DIFFICULTY
-- launcher = true units ring the site; the rest cluster at its center
-- =============================================================================

UnitTemplates.SAMSites = {
    Easy = {
        -- Incomplete = half the launchers. Keep the P-19: there is no solid
        -- evidence the SNR-75 can acquire targets on its own in DCS.
        SA2Incomplete = {
            { type = "p-19 s-125 sr", count = 1 },
            { type = "SNR_75V", count = 1 },
            { type = "S_75M_Volhov", count = 3, launcher = true },
        },
        SA9 = {
            { type = "Strela-1 9P31", count = 2 },
        },
        SA13 = {
            { type = "Strela-10M3", count = 2 },
        },
    },
    Normal = {
        SA2 = {
            { type = "p-19 s-125 sr", count = 1 },
            { type = "SNR_75V", count = 1 },
            { type = "S_75M_Volhov", count = 6, launcher = true },
        },
        SA3 = {
            { type = "p-19 s-125 sr", count = 1 },
            { type = "snr s-125 tr", count = 1 },
            { type = "5p73 s-125 ln", count = 4, launcher = true },
        },
        SA6 = {
            { type = "Kub 1S91 str", count = 1 },
            { type = "Kub 2P25 ln", count = 4, launcher = true },
        },
        SA8 = {
            { type = "Osa 9A33 ln", count = 2 },
        },
        EWR = {
            { type = "1L13 EWR", count = 1 },
        },
    },
    Hard = {
        SA10 = {
            { type = "S-300PS 40B6MD sr", count = 1 },
            { type = "S-300PS 64H6E sr", count = 1 },
            { type = "S-300PS 40B6M tr", count = 1 },
            { type = "S-300PS 5P85C ln", count = 4, launcher = true },
            { type = "S-300PS 5P85D ln", count = 2, launcher = true },
            { type = "S-300PS 54K6 cp", count = 1 },
        },
        SA11 = {
            { type = "SA-11 Buk SR 9S18M1", count = 1 },
            { type = "SA-11 Buk CC 9S470M1", count = 1 },
            { type = "SA-11 Buk LN 9A310M1", count = 4, launcher = true },
        },
        SA6 = {
            { type = "Kub 1S91 str", count = 1 },
            { type = "Kub 2P25 ln", count = 4, launcher = true },
        },
        SA15 = {
            { type = "Tor 9A331", count = 2 },
        },
        EWR = {
            { type = "1L13 EWR", count = 1 },
            { type = "55G6 EWR", count = 1 },
        },
    },
}

-- Launcher ring radius around the site center by SAM type, in meters, from
-- the launcher distances in docs/recipes/sam-site-setup.md. Each launcher's
-- radius varies by up to jitter. SA-11 is 1-2 km between TELARs, which is
-- about 0.7-1.4 km from the center with four on the ring.
UnitTemplates.SAMLauncherRings = {
    SA2 = { radius = 1500, jitter = 500 },
    SA2Incomplete = { radius = 1500, jitter = 500 },
    SA3 = { radius = 1000, jitter = 500 },
    SA6 = { radius = 1000, jitter = 500 },
    SA10 = { radius = 2000, jitter = 1000 },
    SA11 = { radius = 1050, jitter = 350 },
}

-- =============================================================================
-- AIRBASE SHORAD BY DIFFICULTY
-- Short-range air defense units positioned near enemy airbases
-- to defend against low-level OCA strikes
-- =============================================================================

UnitTemplates.AirbaseSHORAD = {
    VeryEasy = {},
    Easy = {
        { type = "Ural-375 ZU-23", count = 2 },
        { type = "Strela-1 9P31", count = 1 },
    },
    Normal = {
        { type = "ZSU-23-4 Shilka", count = 2 },
        { type = "Strela-10M3", count = 2 },
    },
    Hard = {
        { type = "Gepard", count = 2 },
        { type = "Strela-10M3", count = 2 },
    },
}

-- =============================================================================
-- AAA BY DIFFICULTY
-- =============================================================================

UnitTemplates.AAA = {
    VeryEasy = {},
    Easy = {
        { type = "Ural-375 ZU-23", count = 2 },
        { type = "ZSU-23-4 Shilka", count = 1 },
    },
    Normal = {
        { type = "Ural-375 ZU-23", count = 3 },
        { type = "ZSU-23-4 Shilka", count = 2 },
        { type = "Gepard", count = 1 },
    },
    Hard = {
        { type = "Ural-375 ZU-23", count = 4 },
        { type = "ZSU-23-4 Shilka", count = 2 },
        { type = "Gepard", count = 2 },
    },
}

-- =============================================================================
-- FIGHTER CONFIGURATIONS BY DIFFICULTY
-- =============================================================================

UnitTemplates.Fighters = {
    VeryEasy = {
        types = {},
        maxAirborne = 0,
    },
    Easy = {
        types = { "MiG-21Bis", "F-5E", "F-5E-3" },
        skills = { "Average", "Good", "High" },
        maxAirborne = 2,
        payloads = {
            ["MiG-21Bis"] = {
                pylons = {
                    [1] = { CLSID = "{R-60M}" },
                    [2] = { CLSID = "{PTB_490C_MIG21}" },
                    [3] = { CLSID = "{PTB_490C_MIG21}" },
                    [4] = { CLSID = "{R-60M}" },
                },
                fuel = 2280,
                flare = 0,
                chaff = 0,
                gun = 100,
            },
            ["F-5E"] = {
                pylons = {
                    [1] = { CLSID = "{AIM-9P5}" },
                    [3] = { CLSID = "{0395076D-2F77-4420-9D33-087A4571B44B}" },
                    [5] = { CLSID = "{AIM-9P5}" },
                },
                fuel = 2046,
                flare = 15,
                chaff = 15,
                gun = 100,
            },
            ["F-5E-3"] = {
                pylons = {
                    [1] = { CLSID = "{AIM-9P5}" },
                    [3] = { CLSID = "{0395076D-2F77-4420-9D33-087A4571B44B}" },
                    [5] = { CLSID = "{AIM-9P5}" },
                },
                fuel = 2046,
                flare = 15,
                chaff = 15,
                gun = 100,
            },
        },
    },
    Normal = {
        types = { "MiG-29A", "MiG-29S", "Mirage 2000-5", "F-16A" },
        skills = { "Good", "High", "Excellent" },
        maxAirborne = 4,
        payloads = {
            ["MiG-29A"] = {
                pylons = {
                    [1] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                    [2] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
                    [3] = { CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}" },
                    [4] = { CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}" },
                    [5] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
                    [6] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                },
                fuel = 3376,
                flare = 30,
                chaff = 30,
                gun = 100,
            },
            ["MiG-29S"] = {
                pylons = {
                    [1] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                    [2] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
                    [3] = { CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}" },
                    [4] = { CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}" },
                    [5] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
                    [6] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                },
                fuel = 3376,
                flare = 30,
                chaff = 30,
                gun = 100,
            },
            ["Mirage 2000-5"] = {
                pylons = {
                    [1] = { CLSID = "{Matra_Magic_II}" },
                    [2] = { CLSID = "{Matra_Super_530D}" },
                    [5] = { CLSID = "{M2000_RPL_522}" },
                    [8] = { CLSID = "{Matra_Super_530D}" },
                    [9] = { CLSID = "{Matra_Magic_II}" },
                },
                fuel = 3165,
                flare = 112,
                chaff = 112,
                gun = 100,
            },
            ["F-16A"] = {
                pylons = {
                    [1] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
                    [2] = { CLSID = "{AIM-9L}" },
                    [4] = { CLSID = "{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}" },
                    [6] = { CLSID = "{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}" },
                    [8] = { CLSID = "{AIM-9L}" },
                    [9] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
                },
                fuel = 3104,
                flare = 60,
                chaff = 60,
                gun = 100,
            },
        },
    },
    Hard = {
        types = { "F-15C", "Su-27", "F-16C_50", "FA-18C_hornet", "J-11A" },
        skills = { "High", "Excellent" },
        maxAirborne = 6,
        payloads = {
            ["F-15C"] = {
                pylons = {
                    [1] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
                    [2] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
                    [3] = { CLSID = "{E1F29B21-F291-4589-9FD8-3272EEC69506}" },
                    [5] = { CLSID = "{E1F29B21-F291-4589-9FD8-3272EEC69506}" },
                    [7] = { CLSID = "{E1F29B21-F291-4589-9FD8-3272EEC69506}" },
                    [9] = { CLSID = "{E1F29B21-F291-4589-9FD8-3272EEC69506}" },
                    [10] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
                    [11] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
                },
                fuel = 6103,
                flare = 60,
                chaff = 120,
                gun = 100,
            },
            ["Su-27"] = {
                pylons = {
                    [1] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                    [2] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
                    [3] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
                    [4] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
                    [5] = { CLSID = "{B79C379A-9E87-4E50-A1EE-7F7E29C2E87A}" },
                    [6] = { CLSID = "{B79C379A-9E87-4E50-A1EE-7F7E29C2E87A}" },
                    [7] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
                    [8] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
                    [9] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
                    [10] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                },
                fuel = 9400,
                flare = 96,
                chaff = 96,
                gun = 100,
            },
            ["F-16C_50"] = {
                pylons = {
                    [1] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
                    [2] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
                    [3] = { CLSID = "{5CE2FF2A-645A-4197-B48D-8720A31E718B}" },
                    [4] = { CLSID = "{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}" },
                    [6] = { CLSID = "{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}" },
                    [7] = { CLSID = "{5CE2FF2A-645A-4197-B48D-8720A31E718B}" },
                    [8] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
                    [9] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
                },
                fuel = 3249,
                flare = 60,
                chaff = 60,
                gun = 100,
            },
            ["FA-18C_hornet"] = {
                pylons = {
                    [1] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
                    [2] = { CLSID = "{5CE2FF2A-645A-4197-B48D-8720A31E718B}" },
                    [3] = { CLSID = "{FPU_8A_FUEL_TANK}" },
                    [5] = { CLSID = "{FPU_8A_FUEL_TANK}" },
                    [7] = { CLSID = "{FPU_8A_FUEL_TANK}" },
                    [8] = { CLSID = "{5CE2FF2A-645A-4197-B48D-8720A31E718B}" },
                    [9] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
                },
                fuel = 4900,
                flare = 60,
                chaff = 60,
                gun = 100,
            },
            ["J-11A"] = {
                pylons = {
                    [1] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                    [2] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
                    [3] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
                    [4] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
                    [5] = { CLSID = "{B79C379A-9E87-4E50-A1EE-7F7E29C2E87A}" },
                    [6] = { CLSID = "{B79C379A-9E87-4E50-A1EE-7F7E29C2E87A}" },
                    [7] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
                    [8] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
                    [9] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
                    [10] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                },
                fuel = 9400,
                flare = 96,
                chaff = 96,
                gun = 100,
            },
        },
    },
}

-- =============================================================================
-- HELICOPTER CONFIGURATIONS BY DIFFICULTY
-- =============================================================================

UnitTemplates.Helicopters = {
    Easy = {
        types = { "Mi-24P", "Mi-24V", "Ka-50" },
    },
    Normal = {
        types = { "Mi-24P", "Ka-50", "AH-64A" },
    },
    Hard = {
        types = { "Ka-50", "AH-64D" },
    },
}

-- =============================================================================
-- LOGISTICS CONVOY
-- =============================================================================

UnitTemplates.LogisticsConvoy = {
    { type = "Ural-375", count = 4 },
    { type = "BRDM-2", count = 1 },
    { type = "Ural-375 ZU-23", count = 1 },
}

-- =============================================================================
-- ARTILLERY BATTERY
-- =============================================================================

-- Soviet and Russian self-propelled batteries. Each has:
--   guns: the firing line; escort: may be missing like other platoon units.
--   range: { min, max } meters the AI fires at (ThreatRangeMin and
--     ThreatRange in Quaggles' DCS Lua Datamine).
--   rearOffset: { min, max } meters behind the frontline platoon it shells,
--     inside range. Guns sit 5-15 km back and rockets 15-30 km, as in recent
--     wars; short-ranged systems sit closer.
--   weight: relative chance of being picked.
-- Ammo trucks are added separately so a battery never runs dry; see
-- BattlefieldGeneration:generateArtilleryBattery.
UnitTemplates.ArtilleryBatteries = {
    {
        name = "2S3 Akatsiya",
        guns = { { type = "SAU Akatsia", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 30, 17000 },
        rearOffset = { 5000, 15000 },
        weight = 3,
    },
    {
        name = "2S19 Msta-S",
        guns = { { type = "SAU Msta", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 30, 23500 },
        rearOffset = { 5000, 15000 },
        weight = 3,
    },
    {
        name = "2S1 Gvozdika",
        guns = { { type = "SAU Gvozdika", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 30, 15000 },
        rearOffset = { 5000, 12000 },
        weight = 2,
    },
    {
        name = "BM-21 Grad",
        guns = { { type = "Grad-URAL", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 5000, 19000 },
        rearOffset = { 8000, 16000 },
        weight = 2,
    },
    {
        name = "BM-27 Uragan",
        guns = { { type = "Uragan_BM-27", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 11500, 35800 },
        rearOffset = { 15000, 30000 },
        weight = 2,
    },
    {
        name = "BM-30 Smerch",
        guns = { { type = "Smerch_HE", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 20000, 70000 },
        rearOffset = { 22000, 30000 },
        weight = 1,
    },
}

-- Cargo trucks with the warehouse attribute rearm nearby units (docs/units/ground.md)
UnitTemplates.AmmoTruck = "Ural-375"
-- Guns served by each ammo truck
UnitTemplates.GunsPerAmmoTruck = 2

-- Random battery from ArtilleryBatteries, by weight
function UnitTemplates:getRandomArtilleryBattery()
    local totalWeight = 0
    for _, battery in ipairs(self.ArtilleryBatteries) do
        totalWeight = totalWeight + battery.weight
    end
    local roll = math.random() * totalWeight
    for _, battery in ipairs(self.ArtilleryBatteries) do
        roll = roll - battery.weight
        if roll < 0 then
            return battery
        end
    end
    return self.ArtilleryBatteries[#self.ArtilleryBatteries]
end

-- =============================================================================
-- SUPPLY DEPOT
-- =============================================================================

-- Layout in meters from the depot center: forward is toward the nearest road
-- (the depot's entrance), right is to its right. Trucks are the target group;
-- statics are decoration spawned once and never virtualized. Static
-- categories and shape names are as the Mission Editor saves them. A static
-- with a chance spawns in that fraction of depots; the rest always spawn.
--
-- Each depot has truckCount trucks (min/max). They take that many types
-- from a shuffled copy of truckTypes and park in that many random truckSlots.
local WATCH_TOWER_CHANCE = 0.3
UnitTemplates.SupplyDepot = {
    truckCount = { 4, 8 },
    truckTypes = {
        { type = "Ural-375" },
        { type = "Ural-375" },
        { type = "Ural-375" },
        { type = "Ural-375" },
        { type = "KAMAZ Truck" },
        { type = "KAMAZ Truck" },
        { type = "Ural-375 PBU" },
        { type = "Ural-375 PBU" },
    },
    truckSlots = {
        -- Front row, noses toward the road
        { forward = 12, right = -15 },
        { forward = 12, right = -5 },
        { forward = 12, right = 5 },
        { forward = 12, right = 15 },
        -- Back row
        { forward = -8, right = -15 },
        { forward = -8, right = -5 },
        { forward = -8, right = 5 },
        { forward = -8, right = 15 },
    },
    statics = {
        { type = "FARP Fuel Depot", category = "Fortifications", shape = "GSM Rus", forward = 5, right = -42 },
        { type = "FARP Tent", category = "Fortifications", shape = "PalatkaB", forward = -32, right = -28 },
        { type = "FARP Tent", category = "Fortifications", shape = "PalatkaB", forward = -32, right = -16 },
        { type = "FARP Tent", category = "Fortifications", shape = "PalatkaB", forward = -32, right = -4 },
        { type = "FARP Ammo Dump Coating", category = "Fortifications", shape = "SetkaKP", forward = -32, right = 30 },
        { type = "ammo_cargo", category = "Cargos", shape = "ammo_box_cargo", forward = -16, right = 36 },
        { type = "ammo_cargo", category = "Cargos", shape = "ammo_box_cargo", forward = -16, right = 40 },
        { type = "M92_Ammo_Pallet", category = "Cargos", shape = "M92_Cargo03", forward = -20, right = 28 },
        { type = "M92_Ammo_Pallet", category = "Cargos", shape = "M92_Cargo03", forward = -20, right = 31 },
        { type = "M92_Ammo_Pallet", category = "Cargos", shape = "M92_Cargo03", forward = -23, right = 28 },
        { type = "M92_Ammo_Pallet", category = "Cargos", shape = "M92_Cargo03", forward = -23, right = 31 },
        -- Armed watch tower at the entrance corner. It stands out from the
        -- air, so only some depots have one.
        {
            type = "house2arm",
            category = "Fortifications",
            shape = "ohr-vyshka",
            forward = 28,
            right = 36,
            chance = WATCH_TOWER_CHANCE,
        },
    },
}

-- =============================================================================
-- SCATTERED PATROL TYPES
-- Small groups of units spread across the battlefield
-- =============================================================================

UnitTemplates.ScatteredPatrols = {
    -- Tank patrols - MBT sections, some with an IFV escort
    TankPatrol = {
        weight = 20, -- Relative spawn weight
        templates = {
            { { type = "Leclerc", count = 3 } },
            { { type = "Leopard-2", count = 3 } },
            { { type = "Challenger2", count = 2 } },
            { { type = "T-80UD", count = 3 } },
            { { type = "T-72B", count = 4 } },
            { { type = "Leclerc", count = 2 }, { type = "Marder", count = 2 } },
            { { type = "T-72B", count = 2 }, { type = "BMP-2", count = 2 } },
        },
    },

    -- AAA positions - single or pair of AAA guns
    AAAPosition = {
        weight = 20,
        templates = {
            { { type = "Ural-375 ZU-23", count = 1 } },
            { { type = "Ural-375 ZU-23", count = 2 } },
            { { type = "ZSU-23-4 Shilka", count = 1 } },
            { { type = "ZU-23 Emplacement Closed", count = 1 } },
            { { type = "ZU-23 Emplacement", count = 1 } },
        },
    },

    -- APC/IFV patrols - sections of APCs or IFVs
    APCPatrol = {
        weight = 20,
        templates = {
            { { type = "Marder", count = 3 } },
            { { type = "BMP-2", count = 3 } },
            { { type = "BMP-3", count = 2 } },
            { { type = "BTR-80", count = 3 } },
            { { type = "MCV-80", count = 2 } },
        },
    },

    -- Scout patrols - light recon and ATGM vehicles. No HMMWVs: ISAF uses
    -- them, so players could not tell friend from foe from the air.
    ScoutPatrol = {
        weight = 25,
        templates = {
            { { type = "BRDM-2", count = 2 } },
            { { type = "BRDM-2", count = 3 } },
            { { type = "BTR-80", count = 1 }, { type = "BRDM-2", count = 2 } },
            { { type = "BRDM-2", count = 1 }, { type = "BRDM-2_malyutka", count = 2 } },
            { { type = "VAB_Mephisto", count = 3 } },
            { { type = "BRDM-2", count = 2 }, { type = "VAB_Mephisto", count = 2 } },
            { { type = "Cobra", count = 2 } },
            { { type = "Cobra", count = 2 }, { type = "BRDM-2", count = 1 } },
        },
    },

    -- Truck stops - parked logistics vehicles
    TruckStop = {
        weight = 15,
        templates = {
            { { type = "Ural-375", count = 2 } },
            { { type = "GAZ-66", count = 3 } },
            { { type = "Ural-375", count = 1 }, { type = "GAZ-66", count = 1 } },
            { { type = "KAMAZ Truck", count = 2 } },
        },
    },

    -- MANPADS teams - infantry with portable SAMs
    MANPADSTeam = {
        weight = 10,
        templates = {
            { { type = "SA-18 Igla manpad", count = 1 } },
            { { type = "Soldier stinger", count = 1 } },
            { { type = "SA-18 Igla manpad", count = 2 } },
        },
    },

    -- Fuel trucks - explosive targets
    FuelTruck = {
        weight = 5,
        templates = {
            { { type = "ATZ-10", count = 1 } },
            { { type = "ATZ-10", count = 2 } },
        },
    },
}

-- Get a random patrol type and template based on weights
function UnitTemplates:getRandomScatteredPatrol()
    -- Calculate total weight
    local totalWeight = 0
    local patrolTypes = {}
    for typeName, config in pairs(self.ScatteredPatrols) do
        totalWeight = totalWeight + config.weight
        patrolTypes[#patrolTypes + 1] = { name = typeName, config = config, weight = config.weight }
    end

    -- Select type based on weight
    local roll = math.random() * totalWeight
    local cumulative = 0
    local selectedType = patrolTypes[1]

    for _, patrol in ipairs(patrolTypes) do
        cumulative = cumulative + patrol.weight
        if roll <= cumulative then
            selectedType = patrol
            break
        end
    end

    -- Select random template from the chosen type
    local templates = selectedType.config.templates
    local template = templates[math.random(#templates)]

    return template, selectedType.name
end

-- =============================================================================
-- CHECKPOINT - Road checkpoint with light defense
-- =============================================================================

UnitTemplates.Checkpoint = {
    { type = "BRDM-2", count = 1 },
    { type = "Ural-375 ZU-23", count = 1 },
    { type = "Ural-375", count = 1 },
}

-- =============================================================================
-- ARMOR PATROL - Heavier armored patrols for approach routes
-- =============================================================================

UnitTemplates.ArmorPatrol = {
    templates = {
        { { type = "Leclerc", count = 2 } },
        { { type = "Leopard-2", count = 2 } },
        { { type = "T-72B", count = 2 } },
        { { type = "BMP-3", count = 2 }, { type = "T-72B", count = 1 } },
        { { type = "T-80UD", count = 2 } },
        { { type = "Challenger2", count = 2 } },
    },
}

-- Get a random armor patrol template
function UnitTemplates:getRandomArmorPatrol()
    local templates = self.ArmorPatrol.templates
    return templates[math.random(#templates)]
end

-- =============================================================================
-- UNIT SUBSTITUTIONS
-- =============================================================================

-- Equivalent unit types that can be swapped for variety
UnitTemplates.Substitutions = {
    -- Main Battle Tanks
    ["Leclerc"] = { "Leclerc", "Leopard-2", "Challenger2" },
    ["Leopard-2"] = { "Leopard-2", "Leclerc", "Challenger2" },
    ["Challenger2"] = { "Challenger2", "Leclerc", "Leopard-2" },
    ["M-1 Abrams"] = { "M-1 Abrams" },

    -- IFVs
    ["Marder"] = { "Marder", "BMP-3", "MCV-80" },
    ["BMP-3"] = { "BMP-3", "Marder", "MCV-80" },
    ["M-2 Bradley"] = { "M-2 Bradley" },

    -- SHORAD/AAA
    ["Gepard"] = { "Gepard", "ZSU-23-4 Shilka" },
    ["ZSU-23-4 Shilka"] = { "ZSU-23-4 Shilka", "Gepard" },
    ["Vulcan"] = { "Vulcan" },
    ["2S6 Tunguska"] = { "2S6 Tunguska" },
    ["Strela-10M3"] = { "Strela-10M3", "Strela-1 9P31" },
    ["Strela-1 9P31"] = { "Strela-1 9P31", "Strela-10M3" },
    ["Ural-375 ZU-23"] = { "Ural-375 ZU-23" },

    -- Trucks/Logistics
    ["Ural-375"] = { "Ural-375", "GAZ-66" },
    ["GAZ-66"] = { "GAZ-66", "Ural-375" },
    ["BRDM-2"] = { "BRDM-2" },

    -- Artillery
    ["SAU Akatsia"] = { "SAU Akatsia", "SAU Msta", "SAU Gvozdika" },
    ["SAU Msta"] = { "SAU Msta", "SAU Akatsia" },
    ["SAU Gvozdika"] = { "SAU Gvozdika", "SAU Akatsia" },

    -- Supply
    ["CHAP_M1083"] = { "CHAP_M1083" },
}

-- =============================================================================
-- UTILITY FUNCTIONS
-- =============================================================================

-- Get a substitute unit type (or original if no substitution)
function UnitTemplates:getSubstitute(unitType, chance)
    chance = chance or 0.3

    -- Only substitute with given probability
    if math.random() > chance then
        return unitType
    end

    local alternatives = self.Substitutions[unitType]
    if alternatives and #alternatives > 1 then
        return alternatives[math.random(#alternatives)]
    end

    return unitType
end

function UnitTemplates:getRandomSkill(difficulty)
    local config = self.Fighters[difficulty]
    if not config or not config.skills then
        return "Average"
    end
    return config.skills[math.random(#config.skills)]
end

function UnitTemplates:getRandomFighterType(difficulty)
    local config = self.Fighters[difficulty]
    if not config or not config.types or #config.types == 0 then
        return nil
    end
    return config.types[math.random(#config.types)]
end

function UnitTemplates:getPayload(difficulty, aircraftType)
    local config = self.Fighters[difficulty]
    if not config or not config.payloads then
        return nil
    end
    return config.payloads[aircraftType]
end

env.info("[UnitTemplates] Loaded successfully")
