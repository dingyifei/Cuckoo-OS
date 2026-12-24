The navigation page's primary block: a turn arrow, the distance and the maneuver in band B, with the road being passed in T, trip detail in M and the map in the right column.

**Consumer provides:** maneuver icon (`TN_RIGHT` …), distance, short maneuver text, the target road, the road being passed, and remaining distance, time and ETA.

**Rules**
- **Band B, left to right:** the arrow (64×56, 7px stroke, from the left inset on), distance in `lens-primary`, the maneuver in `lens-title`, and the target road in `lens-min` under them. A maneuver too wide for its slot at 16px stands in two 16px rows beside the distance. A maneuver, road or second row that still doesn't fit ends in "…".
- **Band M:** "1.2 km · 10 min · 10:10" in `lens-body`/`lens-high`. ETA replaces the separate "Now 10:00 - ETA 10:10" clock footer.
- **Band T:** the Passing line (`lens-label`/`lens-mid`). It keeps the TMG6 fitting logic (18 → 16 → ellipsis), but 14 is dropped.
- **Map:** 148×144, right column x 372–520, bottom-anchored (y 28–172). The route is `lens-full`; the other roads are dimmer by class, from level 140 down to 56 of 255 (`nav_map.c`).
- **Fixed slots.** Updates at 1 Hz change text only, never positions.
