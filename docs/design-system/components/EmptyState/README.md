The centred message shown when a screen has nothing to show yet, or can't work until something else happens.

**Consumer provides:** an SF Symbol, a `title3` title that names the situation, a `subheadline` sentence that says how to fix it, and an optional single action.

**Rules**
- Name the cause and the fix, without apologizing. "Glasses not connected" plus what to do, never "Something went wrong".
- At most one action, styled as an `accent` text button.
- Built by `TIODesignEmptyState`; the older `TIOEmptyState(symbol, title, detail)` forwards to it.

**Unavailable pages.** A Cuckoo OS page that cannot work without the glasses or on their firmware shows `TIOKitUnavailableView` in place of its controls, with one of two causes and the same words on every page:
- Glasses not connected: "Turn them on and keep them near this phone.", with Try again, which reads the glasses again.
- Needs newer firmware: "Update the glasses firmware, then open this page again.", with Update firmware, which opens Glasses firmware where the host has that page.

No release or feature code appears on these pages: the glasses show none to compare with. A feature that only some firmware has stays on its page as a greyed row whose value is "Needs newer firmware" (or "Not connected").
