# AI Enums

This page lists the values used in AI skill settings, tasks, commands, and options.

## AI.Skill

The `AI.Skill` enum defines the skill level constants used in unit definitions when spawning groups dynamically.

```lua
AI.Skill = {
    PLAYER = "Player",
    CLIENT = "Client",
    AVERAGE = "Average",
    GOOD = "Good",
    HIGH = "High",
    EXCELLENT = "Excellent"
}
```

## Task Enums

These enums set parameters of [AI tasks](../ai/tasks.md).

### AI.Task.OrbitPattern

```lua
AI.Task.OrbitPattern = {
    RACE_TRACK = "Race-Track",
    CIRCLE = "Circle"
}
```

The "Anchored" pattern is also valid but is not included in this enum. See [Orbit](../ai/tasks.md#orbit) for its parameters.

### AI.Task.WeaponExpend

```lua
AI.Task.WeaponExpend = {
    ONE = "One",
    TWO = "Two",
    FOUR = "Four",
    QUARTER = "Quarter",
    HALF = "Half",
    ALL = "All"
}
```

### AI.Task.Designation

```lua
AI.Task.Designation = {
    NO = "No",
    WP = "WP",
    IR_POINTER = "IR-Pointer",
    LASER = "Laser",
    AUTO = "Auto"
}
```

### AI.Task.AltitudeType

The `AI.Task.AltitudeType` enum defines altitude reference types. The `RADIO` value indicates altitude above ground level (AGL). The `BARO` value indicates altitude above mean sea level (MSL).

```lua
AI.Task.AltitudeType = {
    RADIO = "RADIO",
    BARO = "BARO"
}
```

### AI.Task.TurnMethod

```lua
AI.Task.TurnMethod = {
    FLY_OVER_POINT = "Fly Over Point",
    FIN_POINT = "Fin Point"
}
```

### AI.Task.VehicleFormation

```lua
AI.Task.VehicleFormation = {
    VEE = "Vee",
    ECHELON_RIGHT = "EchelonR",
    ECHELON_LEFT = "EchelonL",
    OFF_ROAD = "Off Road",
    RANK = "Rank",
    ON_ROAD = "On Road",
    CONE = "Cone",
    DIAMOND = "Diamond"
}
```

### AI.Task.WaypointType

```lua
AI.Task.WaypointType = {
    TAKEOFF = "TakeOff",
    TAKEOFF_PARKING = "TakeOffParking",
    TAKEOFF_PARKING_HOT = "TakeOffParkingHot",
    TURNING_POINT = "Turning Point",
    LAND = "Land"
}
```

## Beacon Types

Beacon types set the `type` field of the [`ActivateBeacon`](../ai/commands.md#activatebeacon) command. These constants are not defined in the mission scripting environment, so pass the numbers directly.

```lua
BEACON_TYPE_NULL = 0
BEACON_TYPE_VOR = 1
BEACON_TYPE_DME = 2
BEACON_TYPE_VOR_DME = 3
BEACON_TYPE_TACAN = 4
BEACON_TYPE_VORTAC = 5
BEACON_TYPE_HOMER = 8
BEACON_TYPE_RSBN = 128
BEACON_TYPE_BROADCAST_STATION = 1024
BEACON_TYPE_AIRPORT_HOMER = 4104
BEACON_TYPE_AIRPORT_HOMER_WITH_MARKER = 4136
BEACON_TYPE_ILS_FAR_HOMER = 16408
BEACON_TYPE_ILS_NEAR_HOMER = 16424
BEACON_TYPE_ILS_LOCALIZER = 16640
BEACON_TYPE_ILS_GLIDESLOPE = 16896
BEACON_TYPE_PRMG_LOCALIZER = 33024
BEACON_TYPE_PRMG_GLIDESLOPE = 33280
BEACON_TYPE_NAUTICAL_HOMER = 65536
BEACON_TYPE_ICLS_LOCALIZER = 131328
BEACON_TYPE_ICLS_GLIDESLOPE = 131584
BEACON_TYPE_TACAN_RANGE = 262144
```

## Beacon Systems

Beacon systems set the `system` field of the [`ActivateBeacon`](../ai/commands.md#activatebeacon) command. `SystemName` is not defined in the mission scripting environment, so pass the numbers directly.

```lua
SystemName = {
    PAR_10 = 1,
    RSBN_4H = 2,
    TACAN = 3,
    TACAN_TANKER_MODE_X = 4,
    TACAN_TANKER_MODE_Y = 5,
    VOR = 6,
    ILS_LOCALIZER = 7,
    ILS_GLIDESLOPE = 8,
    PRMG_LOCALIZER = 9,
    PRMG_GLIDESLOPE = 10,
    BROADCAST_STATION = 11,
    VORTAC = 12,
    TACAN_AA_MODE_X = 13,
    TACAN_AA_MODE_Y = 14,
    VORDME = 15,
    ICLS_LOCALIZER = 16,
    ICLS_GLIDESLOPE = 17,
    TACAN_MOBILE_MODE_X = 18,
    TACAN_MOBILE_MODE_Y = 19,
    TACAN_AA_MODE_X_AND_BRG = 20, -- "future provision" in the source
    TACAN_AA_MODE_Y_AND_BRG = 21, -- "future provision" in the source
}
```

## Weapon Flags

A weapon flags value is a number that selects one or more classes of weapon. It is a bitmask: each bit is one weapon class, and a broader category is the sum of the bits of its classes. The `weaponType` field of attack tasks and the [`RTB_ON_OUT_OF_AMMO`](../ai/options.md#rtb_on_out_of_ammo) option take a weapon flags value.

The `Weapon.flag` table contains constants for weapon flags values. For example, `Weapon.flag.AnyASM` is `4161536`, which selects all air-to-surface missiles.

Each bit is one weapon class:

| Bit | Hex            | Constant                                | Weapon Class                            |
| --- | -------------- | --------------------------------------- | --------------------------------------- |
| 0   | `0x0000000001` | None                                    | Unnamed; included in All                |
| 1   | `0x0000000002` | `Weapon.flag.LGB`                       | Laser-guided bombs                      |
| 2   | `0x0000000004` | `Weapon.flag.TvGB`                      | TV-guided bombs                         |
| 3   | `0x0000000008` | `Weapon.flag.SNSGB`                     | Satellite-guided bombs                  |
| 4   | `0x0000000010` | `Weapon.flag.HEBomb`                    | High-explosive bombs                    |
| 5   | `0x0000000020` | `Weapon.flag.Penetrator`                | Penetrator bombs                        |
| 6   | `0x0000000040` | `Weapon.flag.NapalmBomb`                | Napalm bombs                            |
| 7   | `0x0000000080` | `Weapon.flag.FAEBomb`                   | Fuel-air explosive bombs                |
| 8   | `0x0000000100` | `Weapon.flag.ClusterBomb`               | Cluster bombs                           |
| 9   | `0x0000000200` | `Weapon.flag.Dispencer`                 | Dispensers                              |
| 10  | `0x0000000400` | `Weapon.flag.CandleBomb`                | Candle (illumination) bombs             |
| 11  | `0x0000000800` | `Weapon.flag.LightRocket`               | Light rockets                           |
| 12  | `0x0000001000` | `Weapon.flag.MarkerRocket`              | Smoke rockets                           |
| 13  | `0x0000002000` | `Weapon.flag.CandleRocket`              | Candle (illumination) rockets           |
| 14  | `0x0000004000` | `Weapon.flag.HeavyRocket`               | Heavy rockets                           |
| 15  | `0x0000008000` | `Weapon.flag.AntiRadarMissile`          | Anti-radiation missiles (ARM)           |
| 16  | `0x0000010000` | `Weapon.flag.AntiShipMissile`           | Antiship missiles                       |
| 17  | `0x0000020000` | `Weapon.flag.AntiTankMissile`           | Anti-tank guided missiles (ATGM)        |
| 18  | `0x0000040000` | `Weapon.flag.FireAndForgetASM`          | Fire-and-forget air-to-surface missiles |
| 19  | `0x0000080000` | `Weapon.flag.LaserASM`                  | Laser-guided air-to-surface missiles    |
| 20  | `0x0000100000` | `Weapon.flag.TeleASM`                   | Remotely guided air-to-surface missiles |
| 21  | `0x0000200000` | `Weapon.flag.CruiseMissile`             | Cruise missiles                         |
| 22  | `0x0000400000` | `Weapon.flag.SRAAM`                     | Short-range air-to-air missiles         |
| 23  | `0x0000800000` | `Weapon.flag.MRAAM`                     | Medium-range air-to-air missiles        |
| 24  | `0x0001000000` | `Weapon.flag.LRAAM`                     | Long-range air-to-air missiles          |
| 25  | `0x0002000000` | `Weapon.flag.IR_AAM`                    | Infrared air-to-air missiles            |
| 26  | `0x0004000000` | `Weapon.flag.SAR_AAM`                   | Semi-active radar air-to-air missiles   |
| 27  | `0x0008000000` | `Weapon.flag.AR_AAM`                    | Active radar air-to-air missiles        |
| 28  | `0x0010000000` | `Weapon.flag.GUN_POD`                   | Gun pods                                |
| 29  | `0x0020000000` | `Weapon.flag.BuiltInCannon`             | Built-in cannons                        |
| 30  | `0x0040000000` | `Weapon.flag.AntiRadarMissile2`         | Second class of anti-radiation missiles |
| 31  | `0x0080000000` | `Weapon.flag.ParachuteBomb`             | Parachute bombs                         |
| 32  | `0x0100000000` | `Weapon.flag.Torpedo`                   | Torpedoes                               |
| 33  | `0x0200000000` | `Weapon.flag.Decoys`                    | Decoys                                  |
| 34  | `0x0400000000` | `Weapon.flag.SmokeShell`                | Smoke shells                            |
| 35  | `0x0800000000` | `Weapon.flag.IlluminationShell`         | Illumination shells                     |
| 36  | `0x1000000000` | `Weapon.flag.SubmunitionDispenserShell` | Submunition dispenser shells            |
| 37  | `0x2000000000` | `Weapon.flag.GuidedShell`               | Guided shells                           |

> ℹ️ The constant name `Dispencer` is a misspelling of "dispenser" in DCS. Scripts must use the misspelled name.

The categories below combine these bits. Where the Constant column is "None", no `Weapon.flag` constant has exactly that value:

| Category            | Constant                        | Value         | Hex            | Bits         | Includes                                                      |
| ------------------- | ------------------------------- | ------------- | -------------- | ------------ | ------------------------------------------------------------- |
| No weapon           | `Weapon.flag.NoWeapon`          | `0`           | `0x0000000000` | None         | Nothing                                                       |
| All                 | None                            | `4294967295`  | `0x00FFFFFFFF` | 0-31         | Everything except torpedoes, decoys, and shells in bits 34-37 |
| Unguided            | None                            | `805339120`   | `0x0030007FF0` | 4-14, 28-29  | Cannons, rockets, bombs                                       |
| Cannons             | `Weapon.flag.Cannons`           | `805306368`   | `0x0030000000` | 28-29        | Guns                                                          |
| Shells              | None                            | `52344913920` | `0x0C30000000` | 28-29, 34-35 | Cannons, smoke shells, illumination shells                    |
| Smoke shells        | `Weapon.flag.SmokeShell`        | `17179869184` | `0x0400000000` | 34           |                                                               |
| Illumination shells | `Weapon.flag.IlluminationShell` | `34359738368` | `0x0800000000` | 35           |                                                               |
| Rockets             | `Weapon.flag.AnyRocket`         | `30720`       | `0x0000007800` | 11-14        | All rockets                                                   |
| Light rockets       | `Weapon.flag.LightRocket`       | `2048`        | `0x0000000800` | 11           |                                                               |
| Smoke rockets       | `Weapon.flag.MarkerRocket`      | `4096`        | `0x0000001000` | 12           |                                                               |
| Candle rockets      | `Weapon.flag.CandleRocket`      | `8192`        | `0x0000002000` | 13           | Illumination rockets                                          |
| Heavy rockets       | `Weapon.flag.HeavyRocket`       | `16384`       | `0x0000004000` | 14           |                                                               |
| Bombs               | None                            | `2032`        | `0x00000007F0` | 4-10         | Iron, cluster, and candle bombs                               |
| Iron bombs          | None                            | `240`         | `0x00000000F0` | 4-7          |                                                               |
| Cluster bombs       | None                            | `768`         | `0x0000000300` | 8-9          |                                                               |
| Candle bombs        | `Weapon.flag.CandleBomb`        | `1024`        | `0x0000000400` | 10           | Illumination bombs                                            |
| Torpedoes           | `Weapon.flag.Torpedo`           | `4294967296`  | `0x0100000000` | 32           |                                                               |
| Guided              | None                            | `268402702`   | `0x000FFF800E` | 1-3, 15-27   | Guided bombs and missiles                                     |
| Guided bombs        | `Weapon.flag.GuidedBomb`        | `14`          | `0x000000000E` | 1-3          |                                                               |
| Missiles            | `Weapon.flag.AnyMissile`        | `268402688`   | `0x000FFF8000` | 15-27        | ASM and AAM                                                   |
| ASM                 | `Weapon.flag.AnyASM`            | `4161536`     | `0x00003F8000` | 15-21        | All air-to-surface missiles                                   |
| ARM                 | `Weapon.flag.AntiRadarMissile`  | `32768`       | `0x0000008000` | 15           | Anti-radiation missiles                                       |
| Antiship missiles   | `Weapon.flag.AntiShipMissile`   | `65536`       | `0x0000010000` | 16           |                                                               |
| ATGM                | `Weapon.flag.AntiTankMissile`   | `131072`      | `0x0000020000` | 17           | Anti-tank guided missiles                                     |
| Standard ASM        | `Weapon.flag.TacticASM`         | `1835008`     | `0x00001C0000` | 18-20        |                                                               |
| Cruise missiles     | `Weapon.flag.CruiseMissile`     | `2097152`     | `0x0000200000` | 21           |                                                               |
| AAM                 | `Weapon.flag.AnyAAM`            | `264241152`   | `0x000FC00000` | 22-27        | All air-to-air missiles                                       |
| SR AAM              | `Weapon.flag.SRAAM`             | `4194304`     | `0x0000400000` | 22           | Short-range air-to-air missiles                               |
| MR AAM              | `Weapon.flag.MRAAM`             | `8388608`     | `0x0000800000` | 23           | Medium-range air-to-air missiles                              |
| LR AAM              | `Weapon.flag.LRAAM`             | `16777216`    | `0x0001000000` | 24           | Long-range air-to-air missiles                                |
| Decoys              | `Weapon.flag.Decoys`            | `8589934592`  | `0x0200000000` | 33           |                                                               |

Some `Weapon.flag` constants are similar to a category above but include more bits:

| Constant                      | Value          | Hex            | Difference                                                  |
| ----------------------------- | -------------- | -------------- | ----------------------------------------------------------- |
| `Weapon.flag.AnyUnguidedBomb` | `2147485680`   | `0x00800007F0` | Bombs, plus parachute bombs                                 |
| `Weapon.flag.UnguidedWeapon`  | `2952822768`   | `0x00B0007FF0` | Unguided, plus parachute bombs                              |
| `Weapon.flag.GuidedWeapon`    | `137707356174` | `0x200FFF800E` | Guided, plus guided shells                                  |
| `Weapon.flag.AnyShell`        | `258503344128` | `0x3C30000000` | Shells, plus submunition dispenser shells and guided shells |

The Bombs and Unguided categories leave out parachute bombs. Use the constants to include them. The Hoggit Wiki lists a different value for `GuidedWeapon`, so the values of constants may change between DCS versions. Use the constant instead of copying its number.[^weapon-flag]

A category's value is the sum of its members' bits. For example, Bombs (`0x7F0`, bits 4-10) is Iron bombs (`0xF0`) + Cluster bombs (`0x300`) + Candle bombs (`0x400`). To allow several classes that do not overlap, add their values: Guided bombs + ASM is `14 + 4161536 = 4161550` (`0x3F800E`). Use addition rather than bitwise operators, because [Lua](https://www.lua.org/about.html) 5.1 has no bitwise operators and some values do not fit in 32 bits.

`RTB_ON_OUT_OF_AMMO` accepts every category in the table of categories except Decoys and the shell values.

## See Also

- [AI Tasks](../ai/tasks.md) - Task definitions using these enums
- [AI Commands](../ai/commands.md) - Command definitions using beacon enums
- [AI Options](../ai/options.md) - Option definitions

[^weapon-flag]: The Hoggit Wiki's [DCS enum weapon flag](https://wiki.hoggitworld.com/view/DCS_enum_weapon_flag) page lists a smaller `GuidedWeapon` value, without guided shells.
