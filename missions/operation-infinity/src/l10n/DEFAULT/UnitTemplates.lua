-- Unit templates
--
-- Defines the composition of each group type: frontline platoons, SAM sites,
-- SHORAD, artillery batteries, supply depots, encampments, repair points, and
-- patrols. The equipment depends on the era. The difficulty only decides
-- whether very hard SAMs are replaced (see
-- UnitTemplates.VeryHardSAMSubstitutes).
--
-- ISAF uses US ground equipment. Erusea uses a mix of Soviet, French, German,
-- and Italian ground equipment. DCS has no Italian ground vehicles, so the
-- Leopard 1, which Italy also used, stands in for them.
--
-- Also defines interceptor types, pilot skill levels, and loadouts.
--
-- Groups mix equivalent vehicles of the same role. For example, a tank
-- platoon can field Leclercs, Leopard 2s, or T-72s. This adds variety
-- between groups of the same type and makes the battlefield more visually
-- interesting.

-- Guard against multiple script loads
if _G.UnitTemplates then
    Logging:create("UnitTemplates").info("script already loaded")
    return
end

---Unit compositions for all eras.
UnitTemplates = {}

---Selects the equipment of both sides. Seventies is the 1960s to mid-1970s,
---Eighties the 1970s to early 1990s, and PostColdWar the 1990s to 2000s.
---@alias Era "Seventies"|"Eighties"|"PostColdWar"

---ISAF frontline platoons by era. They are immortal and invisible, for
---firefight visuals. The M-60 is an M60A3 from 1978, but DCS has no older US
---tank from after World War II.
---@type table<Era, TemplateEntry[]>
UnitTemplates.ISAFPlatoon = {
    Seventies = {
        { type = "M-60", count = 2 },
        { type = "M-113", count = 2 },
        { type = "Vulcan", count = 1 },
    },
    Eighties = {
        { type = "M-1 Abrams", count = 2 },
        { type = "M-2 Bradley", count = 2 },
        { type = "Vulcan", count = 1 },
    },
    PostColdWar = {
        { type = "M-1 Abrams", count = 2 },
        { type = "M-2 Bradley", count = 2 },
        { type = "M6 Linebacker", count = 1 },
    },
}
---Placed behind the platoon after its formation is laid out, enough of them
---to keep every unit in rearm range (see generateFrontlinePlatoon).
---@type table<Era, string>
UnitTemplates.ISAFAmmoTruck = {
    Seventies = "M 818",
    Eighties = "M 818",
    PostColdWar = "CHAP_M1083",
}

---Erusea frontline platoons by era. Each platoon uses a random template of
---the era.
---@type table<Era, TemplateEntry[][]>
UnitTemplates.EruseaPlatoons = {
    Seventies = {
        {
            { type = "Leopard1A3", count = 2 },
            { type = "Marder", count = 2 },
            { type = "ZSU-23-4 Shilka", count = 1 },
        },
        {
            { type = "T-55", count = 2 },
            { type = "BMP-1", count = 2 },
            { type = "ZSU-23-4 Shilka", count = 1 },
        },
    },
    Eighties = {
        {
            { type = "leopard-2A4", count = 2 },
            { type = "Marder", count = 2 },
            { type = "Gepard", count = 1 },
        },
        {
            { type = "T-72B", count = 2 },
            { type = "BMP-2", count = 2 },
            { type = "ZSU-23-4 Shilka", count = 1 },
        },
    },
    PostColdWar = {
        {
            { type = "Leclerc", count = 2 },
            { type = "Marder", count = 2 },
            { type = "Gepard", count = 1 },
        },
        {
            { type = "Leopard-2", count = 2 },
            { type = "Marder", count = 2 },
            { type = "Gepard", count = 1 },
        },
        -- Two T-72 templates, because the T-72 is the era's most common tank
        {
            { type = "T-72B", count = 2 },
            { type = "BMP-2", count = 2 },
            { type = "ZSU-23-4 Shilka", count = 1 },
        },
        {
            { type = "T-72B", count = 2 },
            { type = "BMP-3", count = 2 },
            { type = "ZSU-23-4 Shilka", count = 1 },
        },
    },
}

---SHORAD units by era.
---@type table<Era, TemplateEntry[]>
UnitTemplates.SHORAD = {
    Seventies = {
        { type = "Ural-375 ZU-23", count = 1 },
        { type = "Strela-1 9P31", count = 1 },
        { type = "ZSU-23-4 Shilka", count = 1 },
    },
    Eighties = {
        { type = "Roland ADS", count = 1 },
        { type = "Strela-10M3", count = 1 },
        { type = "ZSU-23-4 Shilka", count = 1 },
    },
    PostColdWar = {
        { type = "Gepard", count = 1 },
        { type = "Strela-10M3", count = 1 },
        { type = "2S6 Tunguska", count = 1 },
    },
}

---A SAM site unit entry with optional placement flags.
---@class SAMTemplateEntry: TemplateEntry
---@field launcher? boolean Placed on the launcher scatter/ring
---@field remote? boolean Placed away from the site center

---Air-to-air fighter payload configuration.
---@class FighterPayload
---@field pylons table<integer, { CLSID: string }>
---@field fuel number Kilograms
---@field flare integer
---@field chaff integer
---@field gun integer Percent

---SAM site compositions, laid out by
---`BattlefieldGeneration:buildSAMUnits` to match docs/recipes/sam-site-setup.md.
---`OperationInfinity.config.samCounts` sets which types each era has.
---Units with `launcher = true` are scattered around the site center as set in
---`UnitTemplates.SAMLauncherScatter`, or else placed on a circle at the radius
---in `UnitTemplates.SAMLauncherRings`. Units with `remote = true`
---are placed away from the center, at the radius in `UnitTemplates.SAMRemoteRings`.
---The first remaining unit is placed at the center, and the rest close to it.
---@type table<string, SAMTemplateEntry[]>
UnitTemplates.SAMSites = {
    -- Keep the P-19: there is no solid evidence the SNR-75 can acquire targets
    -- on its own in DCS.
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
    SA5 = {
        { type = "P14_SR", count = 1, remote = true },
        { type = "RPC_5N62V", count = 1 },
        { type = "S-200_Launcher", count = 6, launcher = true },
    },
    SA6 = {
        { type = "Kub 1S91 str", count = 1 },
        { type = "Kub 2P25 ln", count = 4, launcher = true },
    },
    SA8 = {
        { type = "Osa 9A33 ln", count = 2, launcher = true },
    },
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
    SA15 = {
        { type = "Tor 9A331", count = 2, launcher = true },
    },
}

---Very hard SAM types, each with the easier type that replaces it on
---difficulties without very hard SAMs. A very hard SAM has a long range, and
---most players can fly neither above its maximum altitude nor below its radar.
---
---Limits in Quaggles' DCS Lua Datamine: the SA-10 reaches 120 km and 27 km
---altitude, and the SA-11 50 km and 22 km. Both engage down to about 25 m. The
---SA-6 reaches only 8 km altitude, and the SA-3 only 18 km range. The SA-2 has
---similar limits to the SA-11, but its missile is slower (Mach 2.6, not 3.4)
---and the site has one tracking radar, where every SA-11 launcher has its own.
---
---The SA-5 reaches 255 km and 40 km altitude, but cannot engage below 300 m.
---It is included although players can fly under it, because the Seventies have
---no other candidate.
---@type table<string, string>
UnitTemplates.VeryHardSAMSubstitutes = {
    SA5 = "SA2",
    SA10 = "SA2",
    SA11 = "SA6",
}

---SHORAD site type paired with long-range SAM sites, by era. A key in
---`UnitTemplates.SAMSites`.
---@type table<Era, string>
UnitTemplates.PointDefense = {
    Seventies = "SA8",
    Eighties = "SA8",
    PostColdWar = "SA15",
}

---Early warning radars by era. DCS has no dedicated early warning radar older
---than the 1L13, so the Seventies use the P-14 and P-19 search radars.
---@type table<Era, TemplateEntry[]>
UnitTemplates.EWRs = {
    Seventies = {
        { type = "P14_SR", count = 1 },
        { type = "p-19 s-125 sr", count = 1 },
    },
    Eighties = {
        { type = "1L13 EWR", count = 1 },
    },
    PostColdWar = {
        { type = "1L13 EWR", count = 1 },
        { type = "55G6 EWR", count = 1 },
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
    SA3 = { radius = 1000, jitter = 500 },
    SA5 = { radius = 3000, jitter = 500 },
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
---meters from the SA-2 Fan Song and SA-5 Square Pair, and several kilometers from the SA-3 and
---SA-10 sites.
---@type table<string, { radius: number, jitter: number }>
UnitTemplates.SAMRemoteRings = {
    SA2 = { radius = 300, jitter = 100 },
    SA3 = { radius = 4000, jitter = 1000 },
    SA5 = { radius = 500, jitter = 200 },
    SA10 = { radius = 4000, jitter = 1000 },
}

---Short-range air defense units by era, positioned near enemy airbases
---to defend against low-level OCA strikes.
---@type table<Era, TemplateEntry[]>
UnitTemplates.AirbaseSHORAD = {
    Seventies = {
        { type = "S-60_Type59_Artillery", count = 2 },
        { type = "ZSU-23-4 Shilka", count = 1 },
        { type = "Strela-1 9P31", count = 2 },
    },
    Eighties = {
        { type = "ZSU-23-4 Shilka", count = 2 },
        { type = "Strela-10M3", count = 1 },
        { type = "Roland ADS", count = 1 },
    },
    PostColdWar = {
        { type = "Gepard", count = 2 },
        { type = "Strela-10M3", count = 1 },
        { type = "Roland ADS", count = 1 },
    },
}

---Fighter types by era. Frontline fighters launch from the airfield nearest
---the intruders. Long-range interceptors launch from airfields behind it (see
---AirIntercept). A type can be in both lists.
---@type table<Era, { frontlineTypes: string[], longRangeTypes: string[] }>
UnitTemplates.Fighters = {
    Seventies = {
        frontlineTypes = { "MiG-21Bis", "F-5E-3" },
        longRangeTypes = { "MiG-21Bis", "F-4E", "Mirage-F1CE" },
    },
    Eighties = {
        frontlineTypes = { "MiG-23MLD", "MiG-29A", "F-16A" },
        longRangeTypes = { "MiG-25PD", "M-2000C", "Su-27" },
    },
    PostColdWar = {
        frontlineTypes = { "MiG-29S", "F-16C_50", "FA-18C_hornet" },
        longRangeTypes = { "F-15C", "Su-27", "J-11A" },
    },
}

---Woodland and green liveries of both sides' ground units by unit type. The
---source mission is set in July, so most are summer liveries. The winter
---variants use them too. A type that is not listed has no such livery in
---docs/data/liveries.csv, and keeps the paint of its model.
---@type table<string, string>
UnitTemplates.GroundLiveries = {
    ["T-55"] = "summer",
    ["T-80B"] = "summer",
    ["T-80UD"] = "summer",
    ["T-90"] = "Summer",
    Leopard1A3 = "summer",
    ["leopard-2A4"] = "summer",
    ["Leopard-2A5"] = "summer",
    ["Leopard-2"] = "summer",
    ["M-60"] = "summer",
    ["M-1 Abrams"] = "summer",
    ["BMP-1"] = "summer",
    ["BMP-2"] = "summer",
    ["BMP-3"] = "Summer",
    Marder = "summer",
    ["M-2 Bradley"] = "summer",
    ["BTR-60"] = "summer",
    ["BTR-70"] = "summer",
    ["BTR-80"] = "Green summer",
    MTLB = "summer",
    ["M-113"] = "summer",
    ["BRDM-2"] = "summer",
    ["BRDM-2_malyutka"] = "summer",
    VAB_Mephisto = "woodland_Summer",
    ["ZSU-23-4 Shilka"] = "summer",
    ZSU_57_2 = "summer",
    Gepard = "summer",
    Vulcan = "summer",
    ["ZU-23 Emplacement"] = "GRC_summer",
    ["ZU-23 Emplacement Closed"] = "GRC_summer",
    ["S-60_Type59_Artillery"] = "default",
    ["Strela-10M3"] = "summer",
    ["Strela-1 9P31"] = "summer",
    ["Osa 9A33 ln"] = "GRC_summer",
    ["Tor 9A331"] = "summer",
    ["2S6 Tunguska"] = "summer",
    ["M6 Linebacker"] = "summer",
    ["p-19 s-125 sr"] = "summer",
    P14_SR = "autumn",
    ["SA-11 Buk SR 9S18M1"] = "summer",
    ["S-300PS 64H6E sr"] = "summer",
    ["S-300PS 40B6MD sr"] = "summer",
    ["snr s-125 tr"] = "summer",
    SNR_75V = "summer",
    RPC_5N62V = "Green_Summer",
    ["S-300PS 40B6M tr"] = "summer",
    ["Kub 1S91 str"] = "summer",
    ["5p73 s-125 ln"] = "summer",
    S_75M_Volhov = "summer",
    ["S-200_Launcher"] = "Green_Summer",
    ["Kub 2P25 ln"] = "summer",
    ["S-300PS 5P85C ln"] = "summer",
    ["S-300PS 5P85D ln"] = "summer",
    ["SA-11 Buk CC 9S470M1"] = "summer",
    ["S-300PS 54K6 cp"] = "summer",
    ["1L13 EWR"] = "summer",
    ["55G6 EWR"] = "summer",
    ["SAU Akatsia"] = "summer",
    ["SAU Msta"] = "summer",
    ["SAU Gvozdika"] = "summer",
    ["Grad-URAL"] = "summer",
    ["Uragan_BM-27"] = "summer",
    Smerch_HE = "summer",
    ["Ural-4320T"] = "summer",
    ["GAZ-66"] = "summer",
    ["KAMAZ Truck"] = "summer",
    ["M 818"] = "summer",
    CHAP_M1083 = "Summer",
    ["ZIL-131 KUNG"] = "summer",
    ["ATZ-10"] = "summer",
}

---Liveries of Erusean fighters by aircraft type: woodland, green, tan, or dark
---where docs/data/liveries.csv has one. The MiG-25PD, MiG-29A, and Su-27 have
---none, so theirs are gray. A type that is not listed uses the default livery.
---@type table<string, string[]>
UnitTemplates.FighterLiveries = {
    ["MiG-21Bis"] = {
        "VVS - 115 GvIAP",
        "VVS - 185th GvIAP",
        "Germany East - JG-3 Green",
        "Germany East - JG-8 Brown",
        "Bulgaria - 1-3 IAE",
        "Libya - Early",
    },
    ["F-5E-3"] = {
        "GB No.29 Squadron RAF",
        "USAF 'Southeast Asia'",
        "IR IRIAF Azarakhsh",
        "IR IRIAF Camo",
    },
    ["F-4E"] = { "IRIAF Asia Minor" },
    ["Mirage-F1CE"] = {
        "Aerges Camo",
        "ALA 14 Camu Lagarto 1975-1990",
        "Ecuador Air Force 21st Combat Wing Taura Air base",
        "VI Escadre de chasse Atlas",
    },
    ["MiG-23MLD"] = { "Algerian Air Force" },
    ["MiG-25PD"] = { "af standard" },
    ["MiG-29A"] = { "SyAAF" },
    ["Su-27"] = { "HAF AEGEAN GHOST" },
    ["M-2000C"] = {
        "Peru052",
        "UAE Air Force",
    },
    ["MiG-29S"] = {
        "115 GvIAP_Termez",
        "773 IAP_Damgarten",
        "Egyptian Air Force Desert",
    },
    ["F-16C_50"] = { "18th AGRS BDU Splinter" },
    ["FA-18C_hornet"] = {
        "Fictional UK Air Force",
        "Fictional Israel Air Force",
        "NAWDC brown",
    },
    ["F-15C"] = { "65th Aggressor SQN (WA) MiG" },
    ["J-11A"] = {
        "PLAAF OPFOR 'Jungle' (Fictional)",
        "PLAAF OPFOR 'Desert' (Fictional)",
    },
}

---Fighter pilot skills, picked at random per flight.
---@type string[]
UnitTemplates.FighterSkills = { "Good", "High", "Excellent" }

---Fighter payloads by aircraft type. Use only stores that the type's
---`Pylons` table in Quaggles' DCS Lua Datamine lists for the station.
---Otherwise, the fighter may spawn without the store.
---@type table<string, FighterPayload>
UnitTemplates.FighterPayloads = {
    -- 2 R-3R, 2 R-13M
    ["MiG-21Bis"] = {
        pylons = {
            [1] = { CLSID = "{R-3R}" },
            [2] = { CLSID = "{R-13M}" },
            [3] = { CLSID = "{PTB_490C_MIG21}" },
            [4] = { CLSID = "{R-13M}" },
            [5] = { CLSID = "{R-3R}" },
        },
        fuel = 2280,
        flare = 0,
        chaff = 0,
        gun = 100,
    },
    -- 2 AIM-9J
    ["F-5E-3"] = {
        pylons = {
            [1] = { CLSID = "{AIM-9J}" },
            [4] = { CLSID = "{0395076D-2F77-4420-9D33-087A4398130B}" },
            [7] = { CLSID = "{AIM-9J}" },
        },
        fuel = 2046,
        flare = 15,
        chaff = 30,
        gun = 100,
    },
    -- 4 AIM-7E, 4 AIM-9P
    ["F-4E"] = {
        pylons = {
            [2] = { CLSID = "{773675AB-7C29-422f-AFD8-32844A7B7F17}" },
            [3] = { CLSID = "{AIM-7E}" },
            [4] = { CLSID = "{AIM-7E}" },
            [5] = { CLSID = "{8B9E3FD0-F034-4A07-B6CE-C269884CC71B}" },
            [6] = { CLSID = "{AIM-7E}" },
            [7] = { CLSID = "{AIM-7E}" },
            [8] = { CLSID = "{773675AB-7C29-422f-AFD8-32844A7B7F17}" },
        },
        fuel = 4864,
        flare = 30,
        chaff = 60,
        gun = 100,
    },
    -- 2 R.530F EM, 2 Magic 1
    ["Mirage-F1CE"] = {
        pylons = {
            [1] = { CLSID = "{R550_Magic_1}" },
            [3] = { CLSID = "{R530F_EM}" },
            [4] = { CLSID = "PTB-1200-F1" },
            [5] = { CLSID = "{R530F_EM}" },
            [7] = { CLSID = "{R550_Magic_1}" },
        },
        fuel = 3356,
        flare = 15,
        chaff = 30,
        gun = 100,
    },
    -- 1 R-24R, 1 R-24T, 4 R-60M
    ["MiG-23MLD"] = {
        pylons = {
            [2] = { CLSID = "{CCF898C9-5BC7-49A4-9D1E-C3ED3D5166A1}" },
            [3] = { CLSID = "{B0DBC591-0F52-4F7D-AD7B-51E67725FB81}" },
            [4] = { CLSID = "{A5BAEAB7-6FAF-4236-AF72-0FD900F493F9}" },
            [5] = { CLSID = "{275A2855-4A79-4B2D-B082-91EA2ADF4691}" },
            [6] = { CLSID = "{6980735A-44CC-4BB9-A1B5-591532F1DC69}" },
        },
        fuel = 3800,
        flare = 60,
        chaff = 60,
        gun = 100,
    },
    -- 2 R-27R, 2 R-73, 2 R-60M
    ["MiG-29A"] = {
        pylons = {
            [1] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
            [2] = { CLSID = "{682A481F-0CB5-4693-A382-D00DD4A156D7}" },
            [3] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
            [4] = { CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}" },
            [5] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
            [6] = { CLSID = "{682A481F-0CB5-4693-A382-D00DD4A156D7}" },
            [7] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
        },
        fuel = 3376,
        flare = 30,
        chaff = 30,
        gun = 100,
    },
    -- 2 AIM-7M, 4 AIM-9M
    ["F-16A"] = {
        pylons = {
            [1] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
            [2] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
            [3] = { CLSID = "{8D399DDA-FF81-4F14-904D-099B34FE7918}" },
            [4] = { CLSID = "{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}" },
            [7] = { CLSID = "{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}" },
            [8] = { CLSID = "{8D399DDA-FF81-4F14-904D-099B34FE7918}" },
            [9] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
            [10] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
        },
        fuel = 3104,
        flare = 30,
        chaff = 60,
        gun = 100,
    },
    -- 2 R-40RD, 2 R-40TD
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
    -- 2 Super 530D, 2 Magic II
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
    -- 2 R-27ER, 2 R-27R, 2 R-27T, 2 R-73, Sorbtsiya jammer pods (each requires the other)
    ["Su-27"] = {
        pylons = {
            [1] = { CLSID = "{44EE8698-89F9-48EE-AF36-5FD31896A82F}" },
            [2] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
            [3] = { CLSID = "{88DAC840-9F75-4531-8689-B46E64E42E53}" },
            [4] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
            [5] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
            [6] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
            [7] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
            [8] = { CLSID = "{88DAC840-9F75-4531-8689-B46E64E42E53}" },
            [9] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
            [10] = { CLSID = "{44EE8698-89F9-48EE-AF36-5FD31896A82A}" },
        },
        fuel = 9400,
        flare = 96,
        chaff = 96,
        gun = 100,
    },
    -- 4 AIM-120C, 2 AIM-9X, ALQ-184 jammer pod
    ["F-16C_50"] = {
        pylons = {
            [1] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
            [2] = { CLSID = "{5CE2FF2A-645A-4197-B48D-8720AC69394F}" },
            [3] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
            [4] = { CLSID = "{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}" },
            [5] = { CLSID = "ALQ_184" },
            [6] = { CLSID = "{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}" },
            [7] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
            [8] = { CLSID = "{5CE2FF2A-645A-4197-B48D-8720AC69394F}" },
            [9] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
        },
        fuel = 3249,
        flare = 60,
        chaff = 60,
        gun = 100,
    },
    -- 4 AIM-120C, 2 AIM-9X
    ["FA-18C_hornet"] = {
        pylons = {
            [1] = { CLSID = "{5CE2FF2A-645A-4197-B48D-8720AC69394F}" },
            [2] = { CLSID = "LAU-115_2*LAU-127_AIM-120C" },
            [3] = { CLSID = "{FPU_8A_FUEL_TANK}" },
            [5] = { CLSID = "{FPU_8A_FUEL_TANK}" },
            [7] = { CLSID = "{FPU_8A_FUEL_TANK}" },
            [8] = { CLSID = "LAU-115_2*LAU-127_AIM-120C" },
            [9] = { CLSID = "{5CE2FF2A-645A-4197-B48D-8720AC69394F}" },
        },
        fuel = 4900,
        flare = 60,
        chaff = 60,
        gun = 100,
    },
    -- 2 R-77, 2 R-27ER, 2 R-73
    ["MiG-29S"] = {
        pylons = {
            [1] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
            [2] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
            [3] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
            [4] = { CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}" },
            [5] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
            [6] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
            [7] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
        },
        fuel = 3493,
        flare = 30,
        chaff = 30,
        gun = 100,
    },
    -- 6 AIM-120C, 2 AIM-9M. The jammer is built in.
    ["F-15C"] = {
        pylons = {
            [1] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
            [2] = { CLSID = "{E1F29B21-F291-4589-9FD8-3272EEC69506}" },
            [3] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
            [4] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
            [5] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
            [6] = { CLSID = "{E1F29B21-F291-4589-9FD8-3272EEC69506}" },
            [7] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
            [8] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
            [9] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
            [10] = { CLSID = "{E1F29B21-F291-4589-9FD8-3272EEC69506}" },
            [11] = { CLSID = "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}" },
        },
        fuel = 6103,
        flare = 60,
        chaff = 120,
        gun = 100,
    },
    -- 4 R-77, 2 R-27ER, 4 R-73
    ["J-11A"] = {
        pylons = {
            [1] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
            [2] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
            [3] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
            [4] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
            [5] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
            [6] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
            [7] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
            [8] = { CLSID = "{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}" },
            [9] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
            [10] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
        },
        fuel = 9400,
        flare = 96,
        chaff = 96,
        gun = 100,
    },
}

---Payloads that replace `FighterPayloads` in a specific era, keyed by era then
---aircraft type.
---@type table<Era, table<string, FighterPayload>>
UnitTemplates.EraFighterPayloads = {
    Eighties = {
        -- 2 R-27ER, 2 R-27R, 2 R-27T, 4 R-73
        ["Su-27"] = {
            pylons = {
                [1] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                [2] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                [3] = { CLSID = "{88DAC840-9F75-4531-8689-B46E64E42E53}" },
                [4] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
                [5] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
                [6] = { CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}" },
                [7] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" },
                [8] = { CLSID = "{88DAC840-9F75-4531-8689-B46E64E42E53}" },
                [9] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
                [10] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" },
            },
            fuel = 9400,
            flare = 96,
            chaff = 96,
            gun = 100,
        },
    },
}

---Every vehicle in the convoy fits every era.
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
---@field eras table<Era, boolean> Eras that use the battery
---@field guns TemplateEntry[] The firing line
---@field escort TemplateEntry[] May be missing like other platoon units
---@field range number[] { min, max } meters the AI fires at (ThreatRangeMin and ThreatRange in Quaggles' DCS Lua Datamine)
---@field rearOffset number[] { min, max } meters behind the frontline platoon it shells, inside range. Guns are placed 5-15 km back and rockets 15-30 km, as in recent wars. Short-ranged systems are placed closer.
---@field weight number Relative chance of being picked

---@type ArtilleryBattery[]
UnitTemplates.ArtilleryBatteries = {
    {
        name = "2S3 Akatsiya",
        eras = { Seventies = true, Eighties = true, PostColdWar = true },
        guns = { { type = "SAU Akatsia", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 30, 17000 },
        rearOffset = { 5000, 15000 },
        weight = 3,
    },
    {
        name = "2S19 Msta-S",
        eras = { PostColdWar = true },
        guns = { { type = "SAU Msta", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 30, 23500 },
        rearOffset = { 5000, 15000 },
        weight = 3,
    },
    {
        name = "2S1 Gvozdika",
        eras = { Seventies = true, Eighties = true },
        guns = { { type = "SAU Gvozdika", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 30, 15000 },
        rearOffset = { 5000, 12000 },
        weight = 2,
    },
    {
        name = "BM-21 Grad",
        eras = { Seventies = true, Eighties = true, PostColdWar = true },
        guns = { { type = "Grad-URAL", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 5000, 19000 },
        rearOffset = { 8000, 16000 },
        weight = 2,
    },
    {
        name = "BM-27 Uragan",
        eras = { Eighties = true, PostColdWar = true },
        guns = { { type = "Uragan_BM-27", count = 4 } },
        escort = { { type = "BRDM-2", count = 1 } },
        range = { 11500, 35800 },
        rearOffset = { 15000, 30000 },
        weight = 2,
    },
    {
        name = "BM-30 Smerch",
        eras = { PostColdWar = true },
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

---Pick a random battery of the era from `UnitTemplates.ArtilleryBatteries`, by
---weight.
---@param era Era
---@return ArtilleryBattery
function UnitTemplates:getRandomArtilleryBattery(era)
    local batteries = {}
    local totalWeight = 0
    for _, battery in ipairs(self.ArtilleryBatteries) do
        if battery.eras[era] then
            batteries[#batteries + 1] = battery
            totalWeight = totalWeight + battery.weight
        end
    end
    local roll = math.random() * totalWeight
    for _, battery in ipairs(batteries) do
        roll = roll - battery.weight
        if roll < 0 then
            return battery
        end
    end
    return batteries[#batteries]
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
---Each compound has every fixedVehicles entry and every eraFixedVehicles entry
---of the era, with the unit type substitutions platoons use, plus vehicleCount
---(min/max) vehicles drawn at random from the era's vehicleTypes, at most
---count of each type, and parked in random vehicleSlots.
---@class CompoundTemplate
---@field fixedVehicles { type: string, forward: number, right: number }[]
---@field eraFixedVehicles? table<Era, { type: string, forward: number, right: number }[]>
---@field vehicleCount integer[] { min, max }
---@field vehicleTypes table<Era, TemplateEntry[]> The counts add up to at least the maximum vehicleCount
---@field vehicleSlots { forward: number, right: number }[]
---@field statics { type: string, category: string, shape: string, forward: number, right: number, chance?: number }[]

---@type CompoundTemplate
UnitTemplates.SupplyDepot = {
    fixedVehicles = {},
    vehicleCount = { 4, 8 },
    vehicleTypes = {
        Seventies = {
            { type = "Ural-375", count = 4 },
            { type = "GAZ-66", count = 2 },
            { type = "ZIL-131 KUNG", count = 2 },
        },
        Eighties = {
            { type = "Ural-375", count = 4 },
            { type = "KAMAZ Truck", count = 2 },
            { type = "ZIL-131 KUNG", count = 2 },
        },
        PostColdWar = {
            { type = "Ural-375", count = 4 },
            { type = "KAMAZ Truck", count = 2 },
            { type = "ZIL-131 KUNG", count = 2 },
        },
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
        { type = "ZIL-131 KUNG", forward = 2, right = -8 },
        { type = "UAZ-469", forward = 4, right = 6 },
    },
    vehicleCount = { 3, 6 },
    vehicleTypes = {
        Seventies = {
            { type = "Ural-375", count = 3 },
            { type = "GAZ-66", count = 2 },
            { type = "UAZ-469", count = 2 },
            { type = "BRDM-2", count = 1 },
        },
        Eighties = {
            { type = "Ural-375", count = 2 },
            { type = "GAZ-66", count = 2 },
            { type = "KAMAZ Truck", count = 1 },
            { type = "UAZ-469", count = 2 },
            { type = "BRDM-2", count = 1 },
        },
        PostColdWar = {
            { type = "Ural-375", count = 2 },
            { type = "GAZ-66", count = 2 },
            { type = "KAMAZ Truck", count = 1 },
            { type = "UAZ-469", count = 2 },
            { type = "BRDM-2", count = 1 },
        },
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

---Repair point: tanks lined up for repair with their crews, recovery and
---supply trucks toward the road, and parts and ammunition stacked at the
---back. See `UnitTemplates.SupplyDepot` for the layout fields.
---@type CompoundTemplate
UnitTemplates.RepairPoint = {
    fixedVehicles = {
        -- Repair crews behind the tanks
        { type = "Soldier AK", forward = -9, right = -12 },
        { type = "Infantry AK", forward = -9, right = 4 },
    },
    eraFixedVehicles = {
        Seventies = {
            { type = "Leopard1A3", forward = 0, right = -16 },
            { type = "Leopard1A3", forward = 0, right = 0 },
        },
        Eighties = {
            { type = "leopard-2A4", forward = 0, right = -16 },
            { type = "leopard-2A4", forward = 0, right = 0 },
        },
        PostColdWar = {
            { type = "Leclerc", forward = 0, right = -16 },
            { type = "Leclerc", forward = 0, right = 0 },
        },
    },
    vehicleCount = { 3, 5 },
    vehicleTypes = {
        Seventies = {
            { type = "T-55", count = 1 },
            { type = "Leopard1A3", count = 1 },
            { type = "Ural-4320T", count = 1 },
            { type = "Ural-375", count = 2 },
            { type = "GAZ-66", count = 2 },
        },
        Eighties = {
            { type = "T-72B", count = 1 },
            { type = "leopard-2A4", count = 1 },
            { type = "Ural-4320T", count = 1 },
            { type = "Ural-375", count = 2 },
            { type = "KAMAZ Truck", count = 1 },
            { type = "GAZ-66", count = 1 },
        },
        PostColdWar = {
            { type = "T-72B", count = 1 },
            { type = "Leclerc", count = 1 },
            { type = "Ural-4320T", count = 1 },
            { type = "Ural-375", count = 2 },
            { type = "KAMAZ Truck", count = 1 },
            { type = "GAZ-66", count = 1 },
        },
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

---Small groups of units spread across the battlefield, by patrol type. The
---weight is the relative chance of the type being picked. A patrol type
---without templates for an era is not used in it.
---@type table<string, { weight: number, templates: table<Era, TemplateEntry[][]> }>
UnitTemplates.ScatteredPatrols = {
    -- Tank patrols - MBT sections, some with an IFV escort
    TankPatrol = {
        weight = 20,
        templates = {
            Seventies = {
                { { type = "Leopard1A3", count = 3 } },
                { { type = "T-55", count = 3 } },
                { { type = "T-55", count = 4 } },
                { { type = "Leopard1A3", count = 2 }, { type = "Marder", count = 2 } },
                { { type = "T-55", count = 2 }, { type = "BMP-1", count = 2 } },
            },
            Eighties = {
                { { type = "leopard-2A4", count = 3 } },
                { { type = "Leopard1A3", count = 3 } },
                { { type = "T-80B", count = 3 } },
                { { type = "T-72B", count = 4 } },
                { { type = "leopard-2A4", count = 2 }, { type = "Marder", count = 2 } },
                { { type = "T-72B", count = 2 }, { type = "BMP-2", count = 2 } },
            },
            PostColdWar = {
                { { type = "Leclerc", count = 3 } },
                { { type = "Leopard-2A5", count = 3 } },
                { { type = "Leopard-2", count = 3 } },
                { { type = "T-80UD", count = 3 } },
                { { type = "T-90", count = 2 } },
                { { type = "T-72B", count = 3 } },
                { { type = "T-72B", count = 4 } },
                { { type = "Leclerc", count = 2 }, { type = "Marder", count = 2 } },
                { { type = "T-72B", count = 2 }, { type = "BMP-2", count = 2 } },
            },
        },
    },

    -- AAA positions - single or pair of AAA guns
    AAAPosition = {
        weight = 20,
        templates = {
            Seventies = {
                { { type = "Ural-375 ZU-23", count = 1 } },
                { { type = "Ural-375 ZU-23", count = 2 } },
                { { type = "ZSU-23-4 Shilka", count = 1 } },
                { { type = "ZU-23 Emplacement Closed", count = 1 } },
                { { type = "ZU-23 Emplacement", count = 1 } },
                { { type = "ZSU_57_2", count = 1 } },
            },
            Eighties = {
                { { type = "Ural-375 ZU-23", count = 1 } },
                { { type = "Ural-375 ZU-23", count = 2 } },
                { { type = "ZSU-23-4 Shilka", count = 1 } },
                { { type = "ZU-23 Emplacement Closed", count = 1 } },
                { { type = "ZU-23 Emplacement", count = 1 } },
                { { type = "Gepard", count = 1 } },
            },
            PostColdWar = {
                { { type = "Ural-375 ZU-23", count = 1 } },
                { { type = "Ural-375 ZU-23", count = 2 } },
                { { type = "ZSU-23-4 Shilka", count = 1 } },
                { { type = "ZU-23 Emplacement Closed", count = 1 } },
                { { type = "ZU-23 Emplacement", count = 1 } },
                { { type = "Gepard", count = 1 } },
            },
        },
    },

    -- APC/IFV patrols - sections of APCs or IFVs
    APCPatrol = {
        weight = 20,
        templates = {
            Seventies = {
                { { type = "Marder", count = 3 } },
                { { type = "BMP-1", count = 3 } },
                { { type = "BTR-60", count = 3 } },
                { { type = "MTLB", count = 3 } },
            },
            Eighties = {
                { { type = "Marder", count = 3 } },
                { { type = "TPZ", count = 3 } },
                { { type = "BMP-1", count = 3 } },
                { { type = "BMP-2", count = 3 } },
                { { type = "BTR-70", count = 3 } },
                { { type = "BTR-80", count = 3 } },
            },
            PostColdWar = {
                { { type = "Marder", count = 3 } },
                { { type = "TPZ", count = 3 } },
                { { type = "BMP-2", count = 3 } },
                { { type = "BMP-3", count = 2 } },
                { { type = "BTR-80", count = 3 } },
            },
        },
    },

    -- Scout patrols - light recon and ATGM vehicles. No HMMWVs: ISAF uses
    -- them, so players could not tell friend from foe from the air.
    ScoutPatrol = {
        weight = 25,
        templates = {
            Seventies = {
                { { type = "BRDM-2", count = 2 } },
                { { type = "BRDM-2", count = 3 } },
                { { type = "BTR-60", count = 1 }, { type = "BRDM-2", count = 2 } },
                { { type = "BRDM-2", count = 1 }, { type = "BRDM-2_malyutka", count = 2 } },
            },
            Eighties = {
                { { type = "BRDM-2", count = 2 } },
                { { type = "BRDM-2", count = 3 } },
                { { type = "BTR-80", count = 1 }, { type = "BRDM-2", count = 2 } },
                { { type = "BRDM-2", count = 1 }, { type = "BRDM-2_malyutka", count = 2 } },
                { { type = "VAB_Mephisto", count = 3 } },
                { { type = "BRDM-2", count = 2 }, { type = "VAB_Mephisto", count = 2 } },
            },
            PostColdWar = {
                { { type = "BRDM-2", count = 2 } },
                { { type = "BRDM-2", count = 3 } },
                { { type = "BTR-80", count = 1 }, { type = "BRDM-2", count = 2 } },
                { { type = "VAB_Mephisto", count = 3 } },
                { { type = "BRDM-2", count = 2 }, { type = "VAB_Mephisto", count = 2 } },
            },
        },
    },

    -- Truck stops - parked logistics vehicles
    TruckStop = {
        weight = 15,
        templates = {
            Seventies = {
                { { type = "Ural-375", count = 2 } },
                { { type = "GAZ-66", count = 3 } },
                { { type = "Ural-375", count = 1 }, { type = "GAZ-66", count = 1 } },
            },
            Eighties = {
                { { type = "Ural-375", count = 2 } },
                { { type = "GAZ-66", count = 3 } },
                { { type = "Ural-375", count = 1 }, { type = "GAZ-66", count = 1 } },
                { { type = "KAMAZ Truck", count = 2 } },
            },
            PostColdWar = {
                { { type = "Ural-375", count = 2 } },
                { { type = "GAZ-66", count = 3 } },
                { { type = "Ural-375", count = 1 }, { type = "GAZ-66", count = 1 } },
                { { type = "KAMAZ Truck", count = 2 } },
            },
        },
    },

    -- MANPADS teams - infantry with portable SAMs. DCS has no Soviet MANPADS
    -- older than the Igla (1983).
    MANPADSTeam = {
        weight = 10,
        templates = {
            Eighties = {
                { { type = "SA-18 Igla manpad", count = 1 } },
                { { type = "SA-18 Igla manpad", count = 2 } },
            },
            PostColdWar = {
                { { type = "SA-18 Igla manpad", count = 1 } },
                { { type = "SA-18 Igla manpad", count = 2 } },
            },
        },
    },

    -- Fuel trucks - explosive targets
    FuelTruck = {
        weight = 5,
        templates = {
            Seventies = {
                { { type = "ATZ-10", count = 1 } },
                { { type = "ATZ-10", count = 2 } },
            },
            Eighties = {
                { { type = "ATZ-10", count = 1 } },
                { { type = "ATZ-10", count = 2 } },
            },
            PostColdWar = {
                { { type = "ATZ-10", count = 1 } },
                { { type = "ATZ-10", count = 2 } },
            },
        },
    },
}

---Pick a random patrol type of the era by weight, then a random template of
---that type.
---@param era Era
---@return TemplateEntry[] template
---@return string patrolType Key in `UnitTemplates.ScatteredPatrols`
function UnitTemplates:getRandomScatteredPatrol(era)
    -- Calculate total weight
    local totalWeight = 0
    local patrolTypes = {}
    for typeName, config in pairs(self.ScatteredPatrols) do
        if config.templates[era] then
            totalWeight = totalWeight + config.weight
            patrolTypes[#patrolTypes + 1] = { name = typeName, config = config, weight = config.weight }
        end
    end
    table.sort(patrolTypes, function(a, b)
        return a.name < b.name
    end)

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
    local templates = selectedType.config.templates[era]
    local template = templates[math.random(#templates)]

    return template, selectedType.name
end

---Road checkpoint with light defense. Every vehicle in it fits every era.
---@type TemplateEntry[]
UnitTemplates.Checkpoint = {
    { type = "BRDM-2", count = 1 },
    { type = "Ural-375 ZU-23", count = 1 },
    { type = "Ural-375", count = 1 },
}

---Heavier armored patrols for approach routes, by era.
---@type table<Era, TemplateEntry[][]>
UnitTemplates.ArmorPatrols = {
    Seventies = {
        { { type = "Leopard1A3", count = 2 } },
        { { type = "T-55", count = 2 } },
        { { type = "BMP-1", count = 2 }, { type = "T-55", count = 1 } },
    },
    Eighties = {
        { { type = "leopard-2A4", count = 2 } },
        { { type = "Leopard1A3", count = 2 } },
        { { type = "T-72B", count = 2 } },
        { { type = "T-80B", count = 2 } },
        { { type = "BMP-2", count = 2 }, { type = "T-72B", count = 1 } },
    },
    PostColdWar = {
        { { type = "Leclerc", count = 2 } },
        { { type = "Leopard-2", count = 2 } },
        { { type = "T-72B", count = 2 } },
        { { type = "T-80UD", count = 2 } },
        { { type = "T-72B", count = 3 } },
        { { type = "BMP-3", count = 2 }, { type = "T-72B", count = 1 } },
    },
}

---Pick a random armored patrol template for `era`.
---@param era Era
---@return TemplateEntry[]
function UnitTemplates:getRandomArmorPatrol(era)
    local templates = self.ArmorPatrols[era]
    return templates[math.random(#templates)]
end

---Equivalent unit types that can be swapped for variety. Substitution does not
---depend on the era, so a substitute must fit every era that uses the original
---type.
---@type table<string, string[]>
UnitTemplates.Substitutions = {
    -- Main Battle Tanks
    ["Leopard1A3"] = { "Leopard1A3", "T-55" },
    ["T-55"] = { "T-55", "Leopard1A3" },
    ["leopard-2A4"] = { "leopard-2A4", "Leopard1A3" },
    ["T-72B"] = { "T-72B", "T-80B" },
    ["Leclerc"] = { "Leclerc", "Leopard-2", "Leopard-2A5" },
    ["Leopard-2"] = { "Leopard-2", "Leopard-2A5", "Leclerc" },

    -- IFVs
    ["Marder"] = { "Marder", "BMP-1" },
    ["BMP-1"] = { "BMP-1", "Marder" },
    ["BMP-2"] = { "BMP-2", "BMP-1", "Marder" },
    ["BMP-3"] = { "BMP-3", "BMP-2", "Marder" },

    -- SHORAD/AAA
    ["Gepard"] = { "Gepard", "ZSU-23-4 Shilka" },
    ["2S6 Tunguska"] = { "2S6 Tunguska", "Roland ADS" },
    ["Strela-10M3"] = { "Strela-10M3", "Strela-1 9P31" },

    -- Trucks
    ["Ural-375"] = { "Ural-375", "GAZ-66" },
    ["GAZ-66"] = { "GAZ-66", "Ural-375" },
}

---Get a substitute unit type from `UnitTemplates.Substitutions`.
---@param unitType string
---@param chance? number Probability of substituting (default DEFAULT_SUBSTITUTION_CHANCE)
---@return string unitType The original type if not substituted
function UnitTemplates:getSubstitute(unitType, chance)
    local DEFAULT_SUBSTITUTION_CHANCE = 0.3

    chance = chance or DEFAULT_SUBSTITUTION_CHANCE

    -- Only substitute with given probability
    if math.random() >= chance then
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
    Tank = {
        "T-55",
        "T-72B",
        "T-80B",
        "T-80UD",
        "T-90",
        "Leclerc",
        "Leopard1A3",
        "leopard-2A4",
        "Leopard-2A5",
        "Leopard-2",
        "M-60",
        "M-1 Abrams",
    },
    IFV = { "BMP-1", "BMP-2", "BMP-3", "Marder", "M-2 Bradley" },
    APC = { "BTR-60", "BTR-70", "BTR-80", "MTLB", "TPZ", "M-113" },
    Scout = { "BRDM-2" },
    ATGM = { "BRDM-2_malyutka", "VAB_Mephisto" },
    Inf = { "Soldier AK", "Infantry AK" },
    MANPADS = { "SA-18 Igla manpad" },
    AAA = {
        "ZSU-23-4 Shilka",
        "ZSU_57_2",
        "Gepard",
        "Vulcan",
        "Ural-375 ZU-23",
        "ZU-23 Emplacement",
        "ZU-23 Emplacement Closed",
        "S-60_Type59_Artillery",
    },
    SAM = {
        "Strela-10M3",
        "Strela-1 9P31",
        "Osa 9A33 ln",
        "Tor 9A331",
        "2S6 Tunguska",
        "Roland ADS",
        "M6 Linebacker",
    },
    SR = { "p-19 s-125 sr", "P14_SR", "SA-11 Buk SR 9S18M1", "S-300PS 64H6E sr", "S-300PS 40B6MD sr" },
    TR = { "snr s-125 tr", "SNR_75V", "RPC_5N62V", "S-300PS 40B6M tr" },
    STR = { "Kub 1S91 str" },
    LN = {
        "5p73 s-125 ln",
        "S_75M_Volhov",
        "S-200_Launcher",
        "Kub 2P25 ln",
        "SA-11 Buk LN 9A310M1",
        "S-300PS 5P85C ln",
        "S-300PS 5P85D ln",
    },
    CP = { "SA-11 Buk CC 9S470M1", "S-300PS 54K6 cp", "ZIL-131 KUNG" },
    EWR = { "1L13 EWR", "55G6 EWR" },
    Arty = { "SAU Akatsia", "SAU Msta", "SAU Gvozdika" },
    MLRS = { "Grad-URAL", "Uragan_BM-27", "Smerch_HE" },
    Truck = { "Ural-375", "Ural-4320T", "GAZ-66", "KAMAZ Truck", "M 818", "CHAP_M1083" },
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

---Check whether a ground unit type has a radar. Includes vehicles of short-range
---SAMs, most of which have one.
---@param unitType string
---@return boolean
function UnitTemplates:hasRadar(unitType)
    local RADAR_ROLES = { SAM = true, SR = true, TR = true, STR = true, EWR = true }
    -- Each Buk launcher has its own fire control radar
    local RADAR_LAUNCHER = "SA-11 Buk LN 9A310M1"
    return RADAR_ROLES[self:getRoleTag(unitType)] == true or unitType == RADAR_LAUNCHER
end

---@alias FighterRole "frontline"|"longRange"|"all"

---Get the fighter types of a role. "all" is both lists without duplicates.
---@param era Era
---@param role FighterRole
---@return string[] types
function UnitTemplates:getFighterTypes(era, role)
    local config = self.Fighters[era]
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

---Get the air-to-air payload for a fighter type in an era.
---@param era Era
---@param aircraftType string
---@return FighterPayload? payload nil if the type has no entry in `UnitTemplates.EraFighterPayloads` or `UnitTemplates.FighterPayloads`
function UnitTemplates:getFighterPayload(era, aircraftType)
    local eraPayloads = self.EraFighterPayloads[era]
    if eraPayloads and eraPayloads[aircraftType] then
        return eraPayloads[aircraftType]
    end
    return self.FighterPayloads[aircraftType]
end

---Pick a random livery for a flight of Erusean fighters.
---@param aircraftType string
---@return string liveryID "default" if the type has no entry in `UnitTemplates.FighterLiveries`
function UnitTemplates:getRandomFighterLivery(aircraftType)
    local liveries = self.FighterLiveries[aircraftType]
    if not liveries then
        return "default"
    end
    return liveries[math.random(#liveries)]
end

---Pick a random pilot skill for an interceptor flight.
---@return string skill
function UnitTemplates:getRandomSkill()
    return self.FighterSkills[math.random(#self.FighterSkills)]
end

Logging:create("UnitTemplates").info("script loaded")
