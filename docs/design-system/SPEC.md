# Cuckoo OS design system: implementation spec

This folder is the spec for phone and glasses UI work. If the code and this spec disagree, the spec wins.

## Live artifacts
- Design System: https://claude.ai/artifact/99kxGzdKLKrS28m5CpQicc
- Screens: https://claude.ai/artifact/RtT8N4DackV69GwPwbSAT1

## Phone structure

Cuckoo OS opens from the floating Cuckoo button over the RayNeo app. It has three places, each with one job, and a Developer page.

| Place | Opened from | What it holds |
|---|---|---|
| Home (titled Cuckoo) | Cuckoo | What the glasses are doing and what you can start: the status card, a running strip for each thing that runs (a trip, the focus timer, a long Hermes task, questions that wait for Hermes), and six tiles: Navigation, Camera remote, Focus timer, Music, Live captions, Recordings |
| Glasses | The status card | The device and everything stored on it: Glasses firmware; Menu and wheel, Dashboard, My apps, Reminders, Text size; Glasses lock, Charge limit; Battery details |
| Settings | The gear on Home | The phone app and the assistant: the groups Assistant, Voice, Privacy and data and App, then About Cuckoo OS, Font licenses and Developer |
| Developer | The last row of Settings | The groups Logs, Status, Tests, Labs and Tools |

Every row, its page and its group are one table, `Rows[]` in `ios-addon/ResearchCatalog.m` (groups: `TIOHubGroup` in `ResearchCatalog.h`), and `TIOPanel` in `ios-addon/Addon.m` draws every place from it. The card, the strips and the tiles are `TIOKitGlassesCard`, `TIOKitRunningStack` and `TIOKitTileGrid` in `ios-addon/TIOKit.h`. The download-only host keeps one plain list (Stock firmware export, Language, and Wire log in a wire-log build) and no other page.

**Where a new thing goes.**
- It starts or stops something: a tile on Home, and a running strip while it runs.
- It changes the glasses or shows their state: Glasses.
- It changes the phone app or the assistant: Settings.
- It matters only while one feature is in use: that feature's own page, in its Options group.
- It is a test, a lab, a log, a counter or read-only status (System prompt, Model tools, Hook status, Language status), or it shows internal codes or protocol names: Developer.

## One way to show and change a setting

A setting is a row: its name on the left and its current value on the right. What the user changes decides the control. Each kind is a helper in `ios-addon/TIOKit.h`; the gallery `TIOPreviewKitController` in `ios-addon/preview/PreviewFixtures.m` shows each one.

- **On or off:** a switch in the row. It takes effect at once. `TIOKitSwitchRow`; on a form page `+[TIOKitFormItem switchItemWithTitle:on:changed:]`.
- **One of a few choices:** a value row that shows the choice and opens a list page with one line per option and a checkmark on the current one. `TIOKitValueRow` and `TIOKitChoiceController`. Segments are only for two or three words that switch what the same page shows (Walk, Cycle, Drive; Audio, Text, Lifelog).
- **A number in a range:** a stepper in the row with the value beside it. It saves once the user stops tapping (0.6 s). `TIOKitStepperRow`.
- **Typed text, a key or a PIN:** a form page with labelled fields, an error line under the field and Save in the bar. A failed save keeps what was typed. `TIOKitFormController`.
- **A setting stored on the glasses:** it saves on change, and its row says Sending…, Saved on the glasses, or Not saved with Retry. A list the user reorders keeps one Save button. `TIOKitRowSetSaveState`. A layout of several pages (Dashboard) is arranged on the phone as a draft and goes over with one Send button.
- **Not available now:** the row stays, greyed, and its value says why ("Not connected", "Needs newer firmware"). `TIOKitUnavailableRow`. A whole page that cannot work shows `TIOKitUnavailableView`, built on `TIODesignEmptyState` (the EmptyState component).
- **Destructive:** a red button at the bottom of the page it belongs to, whose confirm names what is lost. `TIOKitDestructiveRow`, or `+[TIOKitFormItem destructiveItemWithTitle:run:]`, then `TIOConfirm`.

A command that is not a setting ("Test voice", "Charge to full this time") is an accent row with no value and no chevron (`TIOKitActionRow`). Each row is one VoiceOver element that reads title, value, state (`TIOKitModel.h`).

## Text budget

- **Row title:** up to three words, a noun ("Charge limit", "Voice speed").
- **Row value:** the current state ("Off", "80%", "Not set"), never a description. A second fact goes on the line under the title (`TIOKitRowSetDetail`, "5 items per turn").
- **Group footer:** at most one sentence, and only for a consequence: what leaves the phone, or what changes on the glasses ("Search terms go to TinyFish, so it is not for sensitive searches.").
- **The page's (i):** everything longer, with headings, for that page only. `TIOAttachInfo` in `ios-addon/TIOConfirm.h`.
- **Warnings:** in the confirm at the moment of the action (consent, what is lost), not in a footer. `TIOConfirm`.
- **Internal codes and protocol names** (TNV1, TBL1, "chat-response domain"): on Developer pages only, such as Feature codes.

## Files
- `tokens.json`: phone colors (light and dark), type, spacing, radius and size; the lens intensity ramp, type roles and geometry; `lensFirmware`, the glasses constants only the firmware uses. `ios-addon/TIODesignTests.m` checks the phone tables against it and `firmware/tests/tio_tokens_test.py` checks `firmware/src/common-v1/tio_ui.h`.
- `README.md`: the principles and rules.
- `components/<Name>/README.md`: per-component rules. `preview.html` holds the visual reference.
- `screens/*.dc.html`: one board per screen, with current and proposed. Phone boards show the proposal in light and dark. Glasses boards draw the lens at 2× scale, so halve every px value to get device pixels. Where a phone board differs from the phone structure, the setting controls or the text budget above, the text above is right. The Hub board shows one list; the app has Home, Glasses and Settings instead.
- `screens/canvas.json`: the canvas layout and the sticky notes per board, listing what changes and why and which release shipped it. Boards for removed features are on the Archived page.
- `card/`: the dashboard card layout (`proposed.svg`, which `card.c` follows) and the brightness of the old and new card (`metrics.json`).

`support.js` and the screenshot images are not included. The boards depend on them only for rendering; every layout value is in the markup.
