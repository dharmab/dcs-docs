# Mission Design Wisdom

This document collects mission design tips that don't fit into a specific recipe.

## Realism and Fun

A mission's goal is to compress the _experience_ of being a pilot into something a player can enjoy within their gaming time. A mission does not need to simulate piloting 1:1.

Gabe Newell, co-founder of Valve, described the same principle:[^newell]

> You'd be sitting in a design review and somebody'd say, that's not realistic. And you're like, okay, [...] explain to me why that's interesting. Because in the real world, I have to write up lists of stuff I have to go to the grocery store to buy. And I have never thought to myself that realism is fun. I go play games to have fun. And so we had to come up with some notion of what fun was. We knew it was an ad hoc definition, and it was the degrees to which the game recognizes and responded to the players' choices and actions, right? In behavioral science, you would say we were explicitly talking about what were reinforcers and what the reinforcement schedules were. Right? At that point in time, that was a useful way of making design decisions.
>
> The point I would make is, if I go up to a wall and shoot it, to me, it feels like the wall is ignoring me. I'm getting a narcissistic injury when the world is ignoring me. [...] Like to me, I was trying to convey to the user a sense of yes, you were making choices. Yes, you were progressing, which meant the game had to acknowledge that back [...]. If you shoot at a wall, there have to be decals. If you kill a bunch of marines, the marines have to run away from you. Right? You have to have this sense of the game acknowledging and responding to the choices and actions and progressions that you've made. Otherwise it loses any sort of impact.

## Performance Considerations

Keep total unit counts under 1000.[^unit-limits] Above this threshold, the scripting engine becomes unreliable, and somewhere before 2000 units it fails entirely, so scripts may not run at all. For large-scale battles, spawn units dynamically as players approach rather than placing everything at mission start.

Ground unit AI pathfinding is expensive on any terrain. Movement commands consume significant resources whether units are on roads or cross-country, in open fields or urban areas. Limit pathfinding to a small number of groups, and keep their routes simple.

Smoke and fire effects have a noticeable performance cost. A few burning vehicles add atmosphere, but large numbers degrade framerate.

Static objects and vehicles placed as airbase or carrier decoration add visual interest, but more than a handful reduce multiplayer performance.

## Difficulty and Balancing

Avoid requiring players to launch by a specific time. Equipment problems, software issues, and rusty startup procedures are common, especially in public servers. Time pressure works for private squadrons with regular training, but frustrates pickup groups.

Bias toward easier encounters. DCS has a steep learning curve, and even experienced players make mistakes under pressure. A SAM or beyond-visual-range missile they didn't see coming ends their session abruptly. Use older or less capable enemy equipment and lighter defenses to give players room to recover from errors.

Air-to-air combat is difficult, and most players are not particularly good at it. A handful of enemy fighters provides a meaningful challenge for the average group. Resist the urge to spawn large opposing forces. Two or four bandits will keep players busy, while a dozen will likely shoot down most of the group.

One well-designed, layered SAM site creates a more engaging Suppression or Destruction of Enemy Air Defenses (SEAD/DEAD) experience than multiple scattered batteries. A single complex site with overlapping coverage, point defense, and supporting assets requires players to identify components, plan an attack sequence, and execute it precisely. Several isolated SAM sites just mean repeating the same attack pattern in different locations, which quickly becomes tedious.

Populate target areas generously with ground vehicles. After players have fought through enemy air defenses and interceptors, destroying soft targets is their reward. A convoy of trucks, a motor pool full of armored personnel carriers (APCs), or an artillery battery provides satisfying explosions and a sense of accomplishment. Sparse target areas feel anticlimactic after a difficult ingress.

Keep objectives simple, especially for multiplayer. Complex strike requirements and success conditions become much harder to achieve as player count increases. For large groups, straightforward goals work best: destroying enemies in a target area requires no coordination beyond showing up. Reserve elaborate multi-step objectives for singleplayer or small cooperative sessions where communication is manageable.

Design missions for one class of aircraft, such as fourth-generation fighters, attack helicopters, or warbirds. An air defense network that challenges a Hornet will destroy a Huey, and a target set sized for an attack helicopter will be trivial for a jet with standoff weapons. Each class also needs its own tanker placement, waypoint distances, and timing. If you want variety, give each class its own objective area.

## Communications

Configure radio presets for all player aircraft and document a communications plan in the briefing. Players should not have to manually tune frequencies in the cockpit to coordinate with their flight or contact support assets. At minimum, provide a strike-wide common frequency for package coordination and dedicated interflight frequencies so wingmen within each flight can communicate without cluttering the main channel. Include tanker and JTAC frequencies as appropriate. A frequency card in the briefing tells players which channel to use for each kind of call.

Avoid relying on DCS's built-in ATC and AWACS. The built-in AWACS accepts requests only from the radio menu, answers with voice samples clipped together, uses incorrect brevity, and supports few requests. External tools like SkyEye[^skyeye] accept spoken requests and give ground-controlled intercept (GCI) calls in real-world brevity. For ATC, players generally coordinate takeoffs, the traffic pattern, and landing order themselves over common frequencies, or watch for other traffic and sequence themselves visually.

## AI Behavior

DCS AI aircraft are poor at fuel management. They fly at inefficient throttle settings and often run dry long before completing their assigned routes. A practical workaround is to load AI aircraft with partial fuel for realistic weight and performance, then use the [`SetUnlimitedFuel`](scripting/reference/ai/commands.md#setunlimitedfuel) command to prevent them from flaming out mid-mission.

AI pilots set to Ace skill are highly consistent, which makes them feel robotic and predictable after a few engagements. Mixing or randomizing skill levels among enemy flights makes combat less formulaic. Stick to the upper skill tiers, though. At lower skill levels, AI will sometimes stop maneuvering or make suicidal decisions mid-fight, which breaks immersion instead of making the fight easier.

## Known Crashes

Helicopter sling-loading can crash the game, especially in multiplayer.[^sling-crash] Consider a simulated alternative (hover-based loading without physics) for stability.

Missions with F-16C Block 50 aircraft using datalink have crashed dedicated servers. Re-saving the mission in the Mission Editor after any change appears to fix it.

## References

[^unit-limits]: Posters in the DCS forum thread [Maximum units for a mission?](https://forum.dcs.world/topic/132003-maximum-units-for-a-mission/) put the practical ceiling for mission stability at 800-1,000 units.

[^newell]: Gabe Newell in [Half-Life: 25th Anniversary Documentary](https://youtu.be/TbZ3HzvFEto?t=940), published by Valve on November 17, 2023, at 15:40-17:02. The quote is from the video's captions.

[^sling-crash]: DCS forum bug reports [MT Multicrew massive sling load bug](https://forum.dcs.world/topic/333203-mt-multicrew-massive-sling-load-bug) and [MP server crash when cargo destroyed whilst hooked](https://forum.dcs.world/topic/369271-mp-server-crash-when-cargo-destroy-whilst-hooked).

[^skyeye]: SkyEye is a self-hostable GCI bot that uses voice recognition and proper brevity. See the [SkyEye GitHub repository](https://github.com/dharmab/skyeye) and the [DCS Forums announcement thread](https://forum.dcs.world/topic/345389-skyeye-ai-powered-gci-bot-talk-to-your-awacs-over-srs/).
