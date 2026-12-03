A sheet that confirms one consequential action at the moment it is taken, such as an install, a reset, a send that can't be undone, or turning on something that records people.

**Consumer provides:** a question title (`title3`) that names the action and its object, a short message (`subheadline`, `label-secondary`) with the consequence and any warning that belongs to this moment (consent, what leaves the phone), the action's verb, and whether the action destroys something.

**Build with:** `TIOConfirm()` (`TIOConfirm.m`). The sheet is a `UISheetPresentationController` with one custom detent as tall as its content (under half the screen at the usual text sizes; at the largest sizes it grows and its content scrolls) and the grabber visible, on `bg-raised`. It follows the system appearance (`TIOConfirm.m` sets no `overrideUserInterfaceStyle`). Like an alert, it waits for an earlier alert or sheet to go away before it is shown, and the caller's work runs once the sheet has gone.

**Rules**
- The action button repeats the title's verb ("Save Lifelog text?" / "Save text"), never "OK", "Yes" or "Confirm".
- The action is the primary `accent-fill` button, or the filled `status-danger` button when it destroys something. Cancel is the secondary `accent-soft` button below it. Swiping down also cancels.
- A warning about the action goes in the message, not in a footer or an info page.
- Use it for one decision only. Use the OTA wizard for multi-step flows.
