# Livery Appearance

[`liveries.csv`](liveries.csv) describes how each vehicle livery in DCS World looks. It leaves out cockpits, weapons, and static objects. [livery-export](../../tools/livery-export/README.md#livery-appearance) generates it from the texture files.

<!-- BEGIN GENERATED SUMMARY -->

DCS World version: 2.9.34.31370. Liveries: 4,000 (1,591 ground, 2,253 air, and 156 sea).

<!-- END GENERATED SUMMARY -->

## Columns

| Column          | Description                                                                                  |
| --------------- | -------------------------------------------------------------------------------------------- |
| `domain`        | `ground`, `air`, or `sea`                                                                    |
| `livery_folder` | Folder that holds the unit's liveries                                                        |
| `unit_types`    | Unit type names that use the folder, separated by `;`. Empty if no current unit type matches |
| `livery_id`     | Livery folder or archive name                                                                |
| `display_name`  | Name shown in the Mission Editor. Empty if the livery does not set one                       |
| `scheme`        | Overall look. See [Schemes](#schemes)                                                        |
| `tone`          | `light`, `medium`, or `dark`                                                                 |
| `colors`        | Main colors, separated by `;`, largest area first                                            |
| `average_color` | Average texture color as a hex code. Empty for black liveries                                |
| `description`   | The scheme, tone, and colors as a sentence                                                   |
| `countries`     | Country codes that the livery is limited to, separated by `;`. Empty if it is not limited    |
| `notes`         | Why the look is unknown, how it differs from the name, and whether the scheme is unreviewed  |

Look up a unit by `unit_types`, not `livery_folder`. The two often differ: `Grad-URAL` uses the folder `bm-21-40`.

## Schemes

| Scheme            | Meaning                                                                                           |
| ----------------- | ------------------------------------------------------------------------------------------------- |
| `desert`          | Sand, tan, khaki, or brown                                                                        |
| `woodland`        | Green, olive, or green and brown camouflage                                                       |
| `winter`          | Snow or whitewash over another scheme                                                             |
| `green and tan`   | Green and tan together, with neither clearly dominant                                             |
| `gray`            | Light or medium gray, including low-visibility gray aircraft                                      |
| `dark gray`       | Dark gray                                                                                         |
| `blue`            | Blue or blue-gray, including blue camouflage                                                      |
| `naval gray`      | Warship paint                                                                                     |
| `white`           | Mostly white, such as United Nations vehicles and airliners                                       |
| `black`           | Mostly black                                                                                      |
| `bare metal`      | Unpainted or silver aircraft                                                                      |
| `high-visibility` | Full-color markings of operational military units, such as Navy squadrons on a carrier deployment |
| `display`         | Aerobatic teams, display aircraft, and commemorative paint                                        |
| `trainer`         | Bright paint of training units and target drones                                                  |
| `civilian`        | Bright civil paint: cars, trucks, trains, ships, and civil aircraft                               |
| `coast guard`     | Coast guard colors                                                                                |
| `emergency`       | Police, fire, and rescue colors                                                                   |
| `racing`          | Air racing and speed record colors                                                                |
| `factory`         | Bright paint of a manufacturer, prototype, or test unit, including captured aircraft under test   |
| `placeholder`     | Test texture. Do not use                                                                          |
| `unknown`         | Not determined. `notes` has the reason                                                            |

The scheme describes the paint, not who uses the vehicle. For example, a camouflaged ambulance is `woodland`, and a plain gray coast guard helicopter is `dark gray`. Search `livery_id` and `display_name` to find every livery of an operator.

## Limits

- The colors come from the texture files, not from the vehicle in the game. Lighting changes how light or dark a vehicle looks.
- Textures include undersides and small parts, so `colors` can list a color that is hard to see on the vehicle.
- `colors` leaves out small areas. A gray aircraft with a red tail can be `high-visibility` without red in `colors`.
- A livery's name does not always match its look. Some ground liveries are named for winter but show little or no snow. The F-15E liveries named "High Vis" are plain gray.
- Some liveries use material names that the unit's current model does not have, so they may have no effect. `notes` marks them.
