# Apple Reminders on the glasses

Cuckoo › Glasses › Reminders. The phone reads Apple Reminders and sends them to the glasses in the place of the RayNeo app's to-do list. It is off until you switch it on. The glasses firmware needs no change.

## How to use it

Open Cuckoo › Glasses › Reminders, allow access, and switch on "Show on glasses". Every list is on until you switch one off; after that, a list you make later stays off until you choose it. Ticking a row on the glasses completes the reminder, also when you ticked it while the phone was away. While the switch is on, the RayNeo app's to-dos stay off the glasses; its calendar is not affected. Switch it off, and the reminders leave the glasses and RayNeo's to-dos come back at the next connection. If the glasses are away, the page says "Removing reminders" until they are back and have answered.

## What goes to the glasses

- Open reminders of the chosen lists, at most 100, and those completed today, at most 99. The first 100 by due date go; the page says how many are left out. A reminder without a title doesn't go. It reads the reminders, and so shows numbers, only while the switch is on.
- The title, whether it is done, whether it has high priority, and two times: when it was made (with "Due-date order" a made-up time that gives the order) and when it was last changed. No notes, no list name, no due date. A title is cut at 200 characters, a long one with many emoji earlier.
- The whole list goes again when the glasses connect, when something changes in Reminders and on a new day.

The glasses sort the list: important rows first, then the newest. "Due-date order" makes them follow the due date inside each of the two groups. Their dashboard gets the first 18 rows; from 18 open rows on, its to-do number says "18+".

## Limits

- The RayNeo app and Cuckoo share one permission: iOS gives the access to Reminders to the whole app.
- A to-do of the RayNeo app that was ticked on the glasses while the phone was away, and not yet read by that app, loses the tick when the switch is turned on.
- A row ticked by mistake while the phone is away can be opened again on the glasses before the next connection, or in Reminders after it.
- A row that was already done when the phone went away, and is opened again on the glasses without it, is done again after the next connection: the glasses send no time for such a tap, so the phone does not count it. Open it in Reminders on the phone.
- When you switch it off, rows ticked while the phone was away are counted first. Without access to Reminders, or when a reminder cannot be saved, such a tick is lost.
- If iOS no longer knows any of the lists you chose (this can happen after a full sync), the page says so and the glasses keep what they have until you choose again.
- A row of a repeating reminder stands for one date. A tick completes that date, and the next one comes as a new open row with the same title; a tick on the new row completes the next date. If the date was done on the phone first, a tick on the old row does nothing. To take back a tick on such a row, use Reminders on the phone. This relies on how Reminders is expected to move such a reminder on, and is untested.
- On RayNeo AI 1.0.37 Cuckoo sends nothing to glasses it does not know yet, for example after an update. Home then says "Ask these glasses once to use Cuckoo OS functions"; the reminders go out once you have asked there, or tapped Refresh status in Glasses runtime, and the glasses answered. With the switch on, RayNeo's to-dos stay off such glasses as well.
- With two pairs of glasses, switching it off takes the reminders off one pair only: the one that is connected, or the next one to connect. To clear the other pair, connect it, switch "Show on glasses" on, wait until "Last sent" shows a time, and switch it off again.
- The RayNeo app's list on the phone does not show the reminders, and its own to-do changes reach the glasses only after the switch is off.
- Before you put RayNeo's own firmware on the glasses, switch it off and wait until "Removing reminders" is gone from the page. RayNeo's own firmware gets no messages from Cuckoo, so there the removal can't finish and RayNeo's to-dos stay off the glasses. The way out is below.
- To get RayNeo's to-dos back on glasses that already run RayNeo's own firmware, switch Reminders off, tap "Ask these glasses" when you open Cuckoo › Glasses, and wait for "No answer. That is expected with RayNeo's original firmware." Then open Cuckoo › Glasses again with "Open without the glasses", and in Reminders tap "Give the list back to RayNeo now". The last reminders may stay on the glasses until RayNeo's to-dos replace them, and the RayNeo app may first read them into its own list. That row shows only after such a question went unanswered, and goes when the glasses disconnect or the app leaves the screen; then ask again. If Cuckoo knew the glasses until that question, or got a message of its own from them since they connected, one question isn't enough: reconnect the glasses and ask once more.
- Switch it off before you go back to a build without this page. Otherwise the reminders stay on the glasses until the RayNeo app replaces the list, and that app may first read them into its own.

## How it works

`RemindersSource.m` reads and writes EventKit, `RemindersModel.m` turns reminders into rows, `TodoCodec.m` writes the messages, `RemindersSync.m` holds the rules and the order of the messages, `RemindersPage.m` and `RemindersUI.m` make the page, and `RemindersRuntime.m` joins them to the link and to the channel hook in `GlassesChannelHook.m`. The host tests are `reminders-model`, `reminders-page`, `reminders-sync`, `reminders-runtime` and `todo-codec`.

Creating a to-do by voice is a separate thing and stays off (`TIOTodoVoiceCreateAllowed`).
