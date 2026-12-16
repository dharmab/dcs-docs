-- Unit templates
--
-- Defines the composition of each group type at each difficulty: frontline
-- platoons, SAM sites, SHORAD, artillery batteries, supply depots,
-- encampments, repair points, and patrols.
--
-- Also defines interceptor types, pilot skill levels, and loadouts for each
-- difficulty.
--
-- Groups mix equivalent vehicles of the same role. For example, a tank
-- platoon can field Leclercs, Leopard 2s, or Challenger 2s. This adds variety
-- between groups of the same type and makes the battlefield more visually
-- interesting.

-- Guard against multiple script loads
if _G.UnitTemplatesLoaded then
    Logging:create("UnitTemplates").info("script already loaded")
    return
end
_G.UnitTemplatesLoaded = true

---Unit compositions for all difficulty levels.
UnitTemplates = {}

---ISAF frontline platoon. It is immortal and invisible, for firefight visuals.
---@type TemplateEntry[]
UnitTemplates.ISAFPlatoon = {
    { type = "M-1 Abrams", count = 2 },
    { type = "M-2 Bradley", count = 2 },
    { type = "Vulcan", count = 1 },
}
---Placed behind the platoon after its formation is laid out, enough of them
---to keep every unit in rearm range (see generateFrontlinePlatoon).
UnitTemplates.ISAFAmmoTruck = "CHAP_M1083"

---Erusea frontline platoons by difficulty.
---@type table<string, TemplateEntry[]>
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

---SHORAD units by difficulty.
---@type table<string, TemplateEntry[]>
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

---SAM site compositions by difficulty, laid out by
---`BattlefieldGeneration:buildSAMUnits` to match docs/recipes/sam-site-setup.md.
---Units with `launcher = true` are scattered around the site center as set in
---`UnitTemplates.SAMLauncherScatter`, or else placed on a circle at the radius
---in `UnitTemplates.SAMLauncherRings`. Units with `remote = true`
---are placed away from the center, at the radius in `UnitTemplates.SAMRemoteRings`.
---The first remaining unit is placed at the center, and the rest close to it.
UnitTemplates.SAMSites = {
    Easy = {
        -- Incomplete = half the launchers. Keep the P-19: there is no solid
        -- evidence the SNR-75 can acquire targets on its own in DCS.
        SA2Incomplete = {
            { type = "p-19 s-125 sr", count = 1, remote = true },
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
            { type = "p-19 s-125 sr", count = 1, remote = true },
            { type = "SNR_75V", count = 1 },
            { type = "S_75M_Volhov", count = 6, launcher = true },
        },
        SA3 = {
            { type = "p-19 s-125 sr", count = 1, remote = true },
            { type = "snr s-125 tr", count = 1 },
            { type = "5p73 s-125 ln", count = 4, launcher = true },
        },
        SA6 = {
            { type = "Kub 1S91 str", count = 1 },
            { type = "Kub 2P25 ln", count = 4, launcher = true },
        },
        SA8 = {
            { type = "Osa 9A33 ln", count = 2, launcher = true },
        },
        EWR = {
            { type = "1L13 EWR", count = 1 },
        },
    },
    Hard = {
        SA10 = {
            { type = "S-300PS 40B6MD sr", count = 1, remote = true },
            { type = "S-300PS 64H6E sr", count = 1, remote = true },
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
            { type = "Tor 9A331", count = 2, launcher = true },
        },
        EWR = {
            { type = "1L13 EWR", count = 1 },
            { type = "55G6 EWR", count = 1 },
        },
    },
}

---Launcher ring radius around the site center by SAM type, in meters, from
---the launcher distances in docs/recipes/sam-site-setup.md. Each launcher's
---radius varies by up to jitter. The launchers are spread evenly around the
---ring, which gives the SA-2 "flower" and the SA-3 square. SA-8 (1-3 km) and
---SA-15 (0.5-2 km) sites have two TLARs on opposite sides of the ring, so the
---TLARs are about twice the radius apart.
---@type table<string, { radius: number, jitter: number }>
UnitTemplates.SAMLauncherRings = {
    SA2 = { radius = 1500, jitter = 500 },
    SA2Incomplete = { radius = 1500, jitter = 500 },
    SA3 = { radius = 1000, jitter = 500 },
    SA8 = { radius = 1000, jitter = 450 },
    SA15 = { radius = 650, jitter = 350 },
}

---Launcher scatter by SAM type, in meters, for the mobile systems that
---docs/recipes/sam-site-setup.md describes as dispersed with no regular shape.
---Each launcher is placed at random minDistance-maxDistance from the site
---center, and at least minSpacing from the other launchers.
---
---The distances from the center are from the doc. The doc gives a spacing
---only for the SA-11 (1-2 km between TELARs). Its 0.7-1.4 km from the center
---keeps most TELARs within 2 km of their nearest neighbor. The SA-6 and SA-10
---spacings are chosen so no two launchers are parked side by side.
---@type table<string, { minDistance: number, maxDistance: number, minSpacing: number }>
UnitTemplates.SAMLauncherScatter = {
    SA6 = { minDistance = 500, maxDistance = 1500, minSpacing = 400 },
    SA10 = { minDistance = 1000, maxDistance = 3000, minSpacing = 500 },
    SA11 = { minDistance = 700, maxDistance = 1400, minSpacing = 1000 },
}

---Remote unit ring radius around the site center by SAM type, in meters, from
---the search radar distances in docs/recipes/sam-site-setup.md: a few hundred
---meters from the SA-2 Fan Song, and several kilometers from the SA-3 and
---SA-10 sites.
---@type table<string, { radius: number, jitter: number }>
UnitTemplates.SAMRemoteRings = {
    SA2 = { radius = 300, jitter = 100 },
    SA2Incomplete = { radius = 300, jitter = 100 },
    SA3 = { radius = 4000, jitter = 1000 },
    SA10 = { radius = 4000, jitter = 1000 },
}

---Short-range air defense units by difficulty, positioned near enemy airbases
---to defend against low-level OCA strikes.
---@type table<string, TemplateEntry[]>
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

---Fighter types, skills, and payloads by difficulty. Frontline fighters
---launch from the airfield nearest the intruders. Long-range interceptors
---launch from airfields behind it (see AirIntercept). A type can be in both
---lists.
UnitTemplates.Fighters = {
    VeryEasy = {
        frontlineTypes = {},
        longRangeTypes = {},
        maxAirborne = 0,
    },
    Easy = {
        frontlineTypes = { "MiG-21Bis", "F-5E", "F-5E-3" },
        longRangeTypes = { "MiG-21Bis", "MiG-25PD", "Tornado IDS" },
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
            ["MiG-25PD"] = {
                pylons = {
                    [1] = { CLSID = "{APU-60-1_R_60M}" },
                    [2] = { CLSID = "{5F26DBC2-FB43-4153-92DE-6BBCE26CB0FF}" },
                    [3] = { CLSID = "{5F26DBC2-FB43-4153-92DE-6BBCE26CB0FF}" },
                    [4] = { CLSID = "{APU-60-1_R_60M}" },
                },
                fuel = 15245,
                flare = 0,
                chaff = 0,
                gun = 0,
            },
            ["Tornado IDS"] = {
                pylons = {
                    [2] = { CLSID = "{EF124821-F9BB-4314-A153-E0E2FE1162C4}" },
                    [3] = { CLSID = "{AIM-9P5}" },
                    [10] = { CLSID = "{AIM-9P5}" },
                    [11] = { CLSID = "{EF124821-F9BB-4314-A153-E0E2FE1162C4}" },
                },
                fuel = 4663,
                flare = 45,
                chaff = 90,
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
        frontlineTypes = { "MiG-29A", "MiG-29S", "F-16A" },
        longRangeTypes = { "MiG-29S", "M-2000C", "MiG-25PD" },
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
            ["MiG-25PD"] = {
                pylons = {
                    [1] = { CLSID = "{5F26DBC2-FB43-4153-92DE-6BBCE26CB0FF}" },
                    [2] = { CLSID = "{4EDBA993-2E34-444C-95FB-549300BF7CAF}" },
                    [3] = { CLSID = "{4EDBA993-2E34-444C-95FB-549300BF7CAF}" },
                    [4] = { CLSID = "{5F26DBC2-FB43-4153-92DE-6BBCE26CB0FF}" },
                },
                fuel = 15245,
                flare = 0,
                chaff = 0,
                gun = 0,
            },
            ["M-2000C"] = {
                pylons = {
                    [1] = { CLSID = "{MMagicII}" },
                    [2] = { CLSID = "{Matra_S530D}" },
                    [5] = { CLSID = "{M2KC_RPL_522}" },
                    [8] = { CLSID = "{Matra_S530D}" },
                    [9] = { CLSID = "{MMagicII}" },
                },
                fuel = 3165,
                flare = 16,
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
        frontlineTypes = { "F-16C_50", "FA-18C_hornet" },
        longRangeTypes = { "F-15C", "Su-27", "J-11A" },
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

---Helicopter types by difficulty.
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

---@type TemplateEntry[]
UnitTemplates.LogisticsConvoy = {
    { type = "Ural-375", count = 4 },
    { type = "BRDM-2", count = 1 },
    { type = "Ural-375 ZU-23", count = 1 },
}

---A Soviet or Russian self-propelled artillery battery. Ammo trucks are added
---separately so a battery never runs dry; see
---`BattlefieldGeneration:generateArtilleryBattery`.
---@class ArtilleryBattery
---@field name string
---@field guns TemplateEntry[] The firing line
---@field escort TemplateEntry[] May be missing like other platoon units
---@field range number[] { min, max } meters the AI fires at (ThreatRangeMin and ThreatRange in Quaggles' DCS Lua Datamine)
---@field rearOffset number[] { min, max } meters behind the frontline platoon it shells, inside range. Guns are placed 5-15 km back and rockets 15-30 km, as in recent wars. Short-ranged systems are placed closer.
---@field weight number Relative chance of being picked

---@type ArtilleryBattery[]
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

---Cargo trucks with the warehouse attribute rearm nearby units (docs/units/ground.md).
UnitTemplates.AmmoTruck = "Ural-375"
---Guns served by each ammo truck.
UnitTemplates.GunsPerAmmoTruck = 2

---Pick a random battery from `UnitTemplates.ArtilleryBatteries`, by weight.
---@return ArtilleryBattery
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

local WATCH_TOWER_CHANCE = 0.3
-- Chance of each extra tent in an encampment
local EXTRA_TENT_CHANCE = 0.5

---Compound (supply depot, encampment, repair point) layout in meters from the
---compound center: forward is toward the nearest road (the compound's
---entrance), right is to its right. Vehicles are the target group. Statics are
---decoration spawned once and never virtualized. Static categories and shape
---names are as the Mission Editor saves them (Quaggles' DCS Lua Datamine). A
---static with a chance spawns in that fraction of compounds. The rest always
---spawn.
---
---Each compound has every fixedVehicles entry, with the unit type
---substitutions platoons use, plus vehicleCount (min/max) vehicles that take
---that many types from a shuffled copy of vehicleTypes and park in that many
---random vehicleSlots.
---@class CompoundTemplate
---@field fixedVehicles { type: string, forward: number, right: number }[]
---@field vehicleCount integer[] { min, max }
---@field vehicleTypes { type: string }[]
---@field vehicleSlots { forward: number, right: number }[]
---@field statics { type: string, category: string, shape: string, forward: number, right: number, chance?: number }[]

---@type CompoundTemplate
UnitTemplates.SupplyDepot = {
    fixedVehicles = {},
    vehicleCount = { 4, 8 },
    vehicleTypes = {
        { type = "Ural-375" },
        { type = "Ural-375" },
        { type = "Ural-375" },
        { type = "Ural-375" },
        { type = "KAMAZ Truck" },
        { type = "KAMAZ Truck" },
        { type = "Ural-375 PBU" },
        { type = "Ural-375 PBU" },
    },
    vehicleSlots = {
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

---Encampment: a headquarters with its command post vehicle and staff car
---beside an office container, a row of tents, and a vehicle park toward the
---road. See `UnitTemplates.SupplyDepot` for the layout fields.
---@type CompoundTemplate
UnitTemplates.Encampment = {
    fixedVehicles = {
        { type = "Ural-375 PBU", forward = 2, right = -8 },
        { type = "UAZ-469", forward = 4, right = 6 },
    },
    vehicleCount = { 3, 6 },
    vehicleTypes = {
        { type = "Ural-375" },
        { type = "Ural-375" },
        { type = "GAZ-66" },
        { type = "GAZ-66" },
        { type = "KAMAZ Truck" },
        { type = "UAZ-469" },
        { type = "UAZ-469" },
        { type = "BRDM-2" },
    },
    vehicleSlots = {
        -- Vehicle park, noses toward the road
        { forward = 20, right = -26 },
        { forward = 20, right = -16 },
        { forward = 20, right = 14 },
        { forward = 20, right = 24 },
        -- Beside the headquarters
        { forward = 6, right = 32 },
        { forward = 6, right = 42 },
        { forward = -8, right = 32 },
        { forward = -8, right = 42 },
    },
    statics = {
        {
            type = "Container_office",
            category = "Fortifications",
            shape = "M92_Container_office",
            forward = -8,
            right = 10,
        },
        {
            type = "Container_generator",
            category = "Fortifications",
            shape = "M92_Container_generator",
            forward = -8,
            right = 20,
        },
        { type = "FARP Tent", category = "Fortifications", shape = "PalatkaB", forward = -26, right = -30 },
        { type = "FARP Tent", category = "Fortifications", shape = "PalatkaB", forward = -26, right = -18 },
        { type = "FARP Tent", category = "Fortifications", shape = "PalatkaB", forward = -26, right = -6 },
        { type = "FARP Tent", category = "Fortifications", shape = "PalatkaB", forward = -26, right = 6 },
        {
            type = "FARP Tent",
            category = "Fortifications",
            shape = "PalatkaB",
            forward = -26,
            right = 18,
            chance = EXTRA_TENT_CHANCE,
        },
        {
            type = "FARP Tent",
            category = "Fortifications",
            shape = "PalatkaB",
            forward = -26,
            right = 30,
            chance = EXTRA_TENT_CHANCE,
        },
        { type = "Tent03", category = "Fortifications", shape = "M92_Tent03", forward = -44, right = -14 },
        {
            type = "Tent04",
            category = "Fortifications",
            shape = "M92_Tent04",
            forward = -44,
            right = 14,
            chance = EXTRA_TENT_CHANCE,
        },
        { type = "M92_MRE_Pallet", category = "Cargos", shape = "M92_Cargo01", forward = -14, right = 34 },
        { type = "barrels_cargo", category = "Cargos", shape = "barrels_cargo", forward = -14, right = 42 },
        {
            type = "house2arm",
            category = "Fortifications",
            shape = "ohr-vyshka",
            forward = 30,
            right = -40,
            chance = WATCH_TOWER_CHANCE,
        },
    },
}

local REPAIR_TANK = "Leclerc"

---Repair point: tanks lined up for repair with their crews, recovery and
---supply trucks toward the road, and parts and ammunition stacked at the
---back. See `UnitTemplates.SupplyDepot` for the layout fields.
---@type CompoundTemplate
UnitTemplates.RepairPoint = {
    fixedVehicles = {
        { type = REPAIR_TANK, forward = 0, right = -16 },
        { type = REPAIR_TANK, forward = 0, right = 0 },
        -- Repair crews behind the tanks
        { type = "Soldier AK", forward = -9, right = -12 },
        { type = "Infantry AK", forward = -9, right = 4 },
    },
    vehicleCount = { 3, 5 },
    vehicleTypes = {
        { type = "T-72B" },
        { type = REPAIR_TANK },
        { type = "Ural-4320T" },
        { type = "Ural-375" },
        { type = "Ural-375" },
        { type = "KAMAZ Truck" },
        { type = "GAZ-66" },
    },
    vehicleSlots = {
        -- Rest of the repair line
        { forward = 0, right = 16 },
        { forward = 0, right = 32 },
        -- Truck row, noses toward the road
        { forward = 18, right = -22 },
        { forward = 18, right = -8 },
        { forward = 18, right = 8 },
        { forward = 18, right = 24 },
    },
    statics = {
        { type = "Toolbox01", category = "Fortifications", shape = "M92_Toolbox01", forward = -10, right = -20 },
        { type = "Toolbox02", category = "Fortifications", shape = "M92_Toolbox02", forward = -10, right = -3 },
        { type = "FARP Tent", category = "Fortifications", shape = "PalatkaB", forward = -32, right = 0 },
        {
            type = "Container_generator",
            category = "Fortifications",
            shape = "M92_Container_generator",
            forward = -30,
            right = 14,
        },
        -- Spare parts
        { type = "uh1h_cargo", category = "Cargos", shape = "ab-212_cargo", forward = -16, right = 8 },
        { type = "uh1h_cargo", category = "Cargos", shape = "ab-212_cargo", forward = -16, right = 12 },
        { type = "container_cargo", category = "Cargos", shape = "bw_container_cargo", forward = -18, right = 20 },
        {
            type = "iso_container_small",
            category = "Cargos",
            shape = "iso_container_small_cargo",
            forward = -22,
            right = 32,
        },
        { type = "barrels_cargo", category = "Cargos", shape = "barrels_cargo", forward = -14, right = 42 },
        { type = "FARP Fuel Depot", category = "Fortifications", shape = "GSM Rus", forward = -32, right = 44 },
        -- Ammunition
        { type = "FARP Ammo Dump Coating", category = "Fortifications", shape = "SetkaKP", forward = -34, right = -30 },
        { type = "M92_Ammo_Pallet", category = "Cargos", shape = "M92_Cargo03", forward = -20, right = -28 },
        { type = "M92_Ammo_Pallet", category = "Cargos", shape = "M92_Cargo03", forward = -20, right = -25 },
        { type = "M92_Ammo_Pallet", category = "Cargos", shape = "M92_Cargo03", forward = -23, right = -28 },
        { type = "M92_Ammo_Pallet", category = "Cargos", shape = "M92_Cargo03", forward = -23, right = -25 },
        { type = "ammo_cargo", category = "Cargos", shape = "ammo_box_cargo", forward = -16, right = -36 },
        { type = "ammo_cargo", category = "Cargos", shape = "ammo_box_cargo", forward = -16, right = -40 },
    },
}

---Small groups of units spread across the battlefield, by patrol type.
---@type table<string, { weight: number, templates: TemplateEntry[][] }>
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

---Pick a random patrol type by weight, then a random template of that type.
---@return TemplateEntry[] template
---@return string patrolType Key in `UnitTemplates.ScatteredPatrols`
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

---Road checkpoint with light defense.
---@type TemplateEntry[]
UnitTemplates.Checkpoint = {
    { type = "BRDM-2", count = 1 },
    { type = "Ural-375 ZU-23", count = 1 },
    { type = "Ural-375", count = 1 },
}

---Heavier armored patrols for approach routes.
---@type { templates: TemplateEntry[][] }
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

---@return TemplateEntry[]
function UnitTemplates:getRandomArmorPatrol()
    local templates = self.ArmorPatrol.templates
    return templates[math.random(#templates)]
end

---Equivalent unit types that can be swapped for variety.
---@type table<string, string[]>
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

---Get a substitute unit type from `UnitTemplates.Substitutions`.
---@param unitType string
---@param chance? number Probability of substituting (default DEFAULT_SUBSTITUTION_CHANCE)
---@return string unitType The original type if not substituted
function UnitTemplates:getSubstitute(unitType, chance)
    local DEFAULT_SUBSTITUTION_CHANCE = 0.3

    chance = chance or DEFAULT_SUBSTITUTION_CHANCE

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

---Ground unit types by the role tag in their unit names. SAM is a self-contained
---short-range SAM vehicle; SR, TR, STR, LN, and CP are parts of a SAM site.
---@type table<string, string[]>
UnitTemplates.TypesByRole = {
    Tank = { "T-72B", "T-80UD", "Leclerc", "Leopard-2", "Challenger2", "M-1 Abrams" },
    IFV = { "BMP-2", "BMP-3", "Marder", "MCV-80", "M-2 Bradley" },
    APC = { "BTR-80" },
    Scout = { "BRDM-2", "Cobra" },
    ATGM = { "BRDM-2_malyutka", "VAB_Mephisto" },
    Inf = { "Soldier AK", "Infantry AK" },
    MANPADS = { "SA-18 Igla manpad", "Soldier stinger" },
    AAA = { "ZSU-23-4 Shilka", "Gepard", "Vulcan", "Ural-375 ZU-23", "ZU-23 Emplacement", "ZU-23 Emplacement Closed" },
    SAM = { "Strela-10M3", "Strela-1 9P31", "Osa 9A33 ln", "Tor 9A331", "2S6 Tunguska" },
    SR = { "p-19 s-125 sr", "SA-11 Buk SR 9S18M1", "S-300PS 64H6E sr", "S-300PS 40B6MD sr" },
    TR = { "snr s-125 tr", "SNR_75V", "S-300PS 40B6M tr" },
    STR = { "Kub 1S91 str" },
    LN = {
        "5p73 s-125 ln",
        "S_75M_Volhov",
        "Kub 2P25 ln",
        "SA-11 Buk LN 9A310M1",
        "S-300PS 5P85C ln",
        "S-300PS 5P85D ln",
    },
    CP = { "SA-11 Buk CC 9S470M1", "S-300PS 54K6 cp", "Ural-375 PBU" },
    EWR = { "1L13 EWR", "55G6 EWR" },
    Arty = { "SAU Akatsia", "SAU Msta", "SAU Gvozdika" },
    MLRS = { "Grad-URAL", "Uragan_BM-27", "Smerch_HE" },
    Truck = { "Ural-375", "Ural-4320T", "GAZ-66", "KAMAZ Truck", "CHAP_M1083" },
    Fuel = { "ATZ-10" },
    Car = { "UAZ-469" },
}

---Role tag by unit type, built from `UnitTemplates.TypesByRole`.
---@type table<string, string>
UnitTemplates.RoleTags = {}
for tag, types in pairs(UnitTemplates.TypesByRole) do
    for _, unitType in ipairs(types) do
        assert(not UnitTemplates.RoleTags[unitType], unitType .. " has two role tags")
        UnitTemplates.RoleTags[unitType] = tag
    end
end

-- Fallback tag for a type missing from `UnitTemplates.RoleTags`
local DEFAULT_ROLE_TAG = "Unit"

---Get the role tag of a ground unit type for its unit name.
---@param unitType string
---@return string tag DEFAULT_ROLE_TAG if the type has no tag
function UnitTemplates:getRoleTag(unitType)
    return self.RoleTags[unitType] or DEFAULT_ROLE_TAG
end

---@alias FighterRole "frontline"|"longRange"|"all"

---Get the fighter types of a role. "all" is both lists without duplicates.
---@param difficulty string
---@param role FighterRole
---@return string[] types Empty if the difficulty has no fighters
function UnitTemplates:getFighterTypes(difficulty, role)
    local config = self.Fighters[difficulty]
    if not config then
        return {}
    end
    if role == "frontline" then
        return config.frontlineTypes
    end
    if role == "longRange" then
        return config.longRangeTypes
    end
    local types, seen = {}, {}
    for _, list in ipairs({ config.frontlineTypes, config.longRangeTypes }) do
        for _, fighterType in ipairs(list) do
            if not seen[fighterType] then
                seen[fighterType] = true
                types[#types + 1] = fighterType
            end
        end
    end
    return types
end

---@param difficulty string
---@return string skill "Average" if the difficulty has no fighter skills
function UnitTemplates:getRandomSkill(difficulty)
    local config = self.Fighters[difficulty]
    if not config or not config.skills then
        return "Average"
    end
    return config.skills[math.random(#config.skills)]
end

---@param difficulty string
---@param aircraftType string
---@return table? payload Mission editor payload table
function UnitTemplates:getPayload(difficulty, aircraftType)
    local config = self.Fighters[difficulty]
    if not config or not config.payloads then
        return nil
    end
    return config.payloads[aircraftType]
end

Logging:create("UnitTemplates").info("script loaded")
