The inset-grouped list row used by every Cuckoo OS screen: a title, the current value trailing it, an optional line under the title, and one accessory.

**Consumer provides:** title (`body`), the current value, and an accessory: disclosure chevron, switch, stepper or none. For a setting, use the row helpers in `ios-addon/TIOKit.h` (`TIOKitValueRow`, `TIOKitSwitchRow`, `TIOKitStepperRow`, `TIOKitUnavailableRow`, `TIOKitActionRow`, `TIOKitDestructiveRow`); [SPEC.md](../../SPEC.md#one-way-to-show-and-change-a-setting) says which kind fits.

**Build with:** the row helpers above. A page that makes its own cells uses the cell's own labels and calls `TIODesignStyleRow` (`TIOStyleResearchCell` does the same), which sets `bg-raised`, the fonts and colors, and layout margins of `space-3` × `space-4`. Use `accessoryType` for the chevron, and don't add a second label hierarchy inside such a cell.

**Rules**
- The value trails the title and states the current state ("Ready to check", "25 min", "RayNeo assistant"), never a description. The line under the title (`TIOKitRowSetDetail`) is only for a second fact ("5 items per turn") or, for a setting stored on the glasses, its save state.
- Toggle rows have no chevron, and the whole row is one VoiceOver element: "Show on glasses, switch button, on".
- Setting rows on Glasses, Settings and Developer carry no icon. Where a row on a feature page has an icon tile, the tile is decorative (`accessibilityElementsHidden`).
- Text wraps to any number of lines. At AX sizes the trailing value moves under the title (`update` in `TIOKit.m`).
- Developer-only rows live on the Developer page, never mixed into feature pages.
