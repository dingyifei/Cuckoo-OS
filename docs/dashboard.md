# Dashboard: arranging the glasses' home page

Cuckoo › Glasses › Dashboard ("仪表盘") arranges the home page of the glasses: Main in the middle, up to three pages on each side of it, what each page shows or opens, what lies past the last page, and what a long press does. You arrange a layout on the phone and send it. The glasses store it and use it without the phone.

It needs phone build C43 and firmware 1.0.7.22.1 or newer. "Now playing" on Main needs C44 and firmware 1.0.7.22.2. With older firmware the page opens and you can arrange a layout, but it says "Needs newer firmware" ("需要更新的固件") and can't send. Without a layout of yours the glasses use the built-in one, which is described in the [project README](../README.md#dashboard-board).

Labels are quoted in English, with the Chinese ones in tables or in parentheses. The names of tiles and pages in the app are the words that the glasses draw.

## On the glasses

- **Pages.** The glasses open on Main. One detent of the knob turns one page.
- **Click on Main:** the app list opens.
- **Click on another page:** a mark appears on a column of its blocks (a row on a 4 × 2 page, a single block on a 2 × 2 page). Turn to move it and click to go in, then turn and click again to open a block. If the page has only one block to pick, the click opens it at once. A 1 s hold goes back one step.
- **The ends.** One step past the last page shows what is there. Keep turning to dim or brighten, or to open the app. Recorder, Captions, Assist and Lifelog start work when they open, so there they open only with a click. Without a key the page comes back after 3 s.
- **"Did not open"** ("未能打开") shows for 2 s when an app doesn't come up after a click. Nothing else happens; try again.

## Arranging a layout

The first page shows a picture of the page that you are looking at; swipe it to see the others. The app draws it the way the glasses do, with example events and to-dos. The clock styles Solid, Thin and Hollow use a font that the phone doesn't have, so they are approximate, and the line under the picture says so.

Every change is kept on the phone at once and changes nothing on the glasses until you send it. The phone keeps one layout for each pair of glasses. It is not part of the phone's backups.

### Pages

- **Add page** ("添加页面") asks for the side and makes an empty 2 × 4 page. Each side holds three pages.
- **Edit** ("编辑") lets you drag pages to another place, also to the other side of Main, and delete them. Main stays.
- **Grid** ("网格"), on a page: the number of rows × columns. Lists take less room when a block would have no place otherwise. When some blocks still have none in the new grid, the app says how many would be removed, and asks first.
- **Name** ("名称"): None, Tools, Today, Quick, Apps, Media, Work, Home or More (无, 工具, 今天, 常用, 应用, 媒体, 工作, 家庭, 更多). It stands at the top left, and the time at the top right.

| Grid | Name and time | Tiles | A list needs |
|---|---|---|---|
| 1 × 2 | Yes | Icon and name | 1 × 1 |
| 2 × 1, 2 × 2 | Yes | Icon and name | 2 × 1 |
| 2 × 4 | Yes | Icon and name | 2 × 2 |
| 4 × 2 | No | Icon and name | 4 × 1 |
| 3 × 3 | No | Icon and name | 3 × 2 |
| 4 × 4 | Yes | Icon only; the name of the selected tile shows at the top left | 4 × 2 |

### Blocks

Tap a cell to choose what it holds. Tap a block to replace it, to change its size, or to choose "Empty" ("空"). A block that has no room says what it needs, such as "Needs 2 × 2 empty cells". Apps and actions take one cell; information can take more.

**Apps** ("应用") open with a click.

| Block | 中文 | What it opens |
|---|---|---|
| Recorder, Captions, Assist | 录音, 字幕, 助手 | RayNeo's app. It starts work as soon as it opens; the list says "Starts at once" ("打开后立即开始") |
| Prompter, To-do, Maps | 提词, 待办, 地图 | RayNeo's teleprompter, to-do list and navigation |
| Focus, Navigate, Music, Camera, My apps | 专注, 导航, 音乐, 相机, 我的应用 | The page of Cuckoo OS |
| Lifelog | 全天智记 | Switches RayNeo's All-day Lifelog on or off, at once. It shows no recordings. Up to TMG28 this tile was called Memory |
| Apps | 应用 | The app list |

**Actions** ("操作"): Dimmer ("调暗") and Brighter ("调亮") change the brightness by one of its 17 levels with each click.

**Information** ("信息"):

| Block | 中文 | What it shows | A click opens |
|---|---|---|---|
| Clock | 时钟 | The time, in Main's style ("As Main", "与主页面相同") or one of its own. A style that is too large for the block says "Needs a larger block" ("需要更大的内容块") | Can't be picked |
| Date | 日期 | Weekday, day and month; in a narrow cell the day and month only | Can't be picked |
| Battery | 电量 | The charge of the glasses, and whether they are charging | Can't be picked |
| Next event | 下一个日程 | Start time and title of the first event that has not ended, a running one included. "tmrw" ("明日") stands before tomorrow's. A whole-day event has no time | The schedule's list |
| Top to-do | 首个待办 | The first to-do; in a large enough block also how many there are ("18+" when the glasses' list is full) | To-do |
| To-do list | 待办列表 | How many to-dos there are, and the first three | To-do |
| Schedule | 日程 | How many events there are, and the first three | The schedule's list |
| Weather | 天气 | An icon and the temperature, in the glasses' own unit; "--" without weather | Can't be picked |

The schedule's list has all events, four at a time; turn the knob to go through them and hold it to go back.

### Main

Main arranges itself from what applies at the moment, so it has settings and no cells. Under the picture, Idle, Busy and On route ("空闲", "忙碌", "导航中") show it with little, much or a trip going on. "No room in this example" ("此示例中放不下") on a row means that the picture has no place for it.

**Clock** ("时钟")

| Setting | 中文 | Choices |
|---|---|---|
| Show clock | 显示时钟 | On or off |
| Style | 样式 | Pixel, Solid, Thin, Hollow, Segment, Dots, Analog (像素, 实心, 纤细, 空心, 数码管, 点阵, 指针) |
| Size | 大小 | Medium, Large, Extra large (中, 大, 特大). Hollow and Analog have no Medium. Pixel takes Extra large only at the bottom or in the center |
| Position | 位置 | Bottom, Center, Left, the four corners, or "Top, small" (底部, 居中, 左侧, 左上, 右上, 左下, 右下, 顶部小号). At the top the clock is always a small pixel one |
| 24-hour time | 24 小时制 | Off: 12 hours, for Main's clock and the clock blocks. AM or PM stands only beside Main's clock, not at "Top, small", and only where there is room. The other times, such as those of events, stay in 24 hours |

When a style or position can't take the size, the size changes with it, and the row says "Changed to fit" ("已自动调整").

**Shown when there is something** ("有内容时显示")

| Item | 中文 | When it shows |
|---|---|---|
| Date | 日期 | Always |
| Battery | 电量 | Always. Switched off, it still shows at 20 % and below |
| Next event | 下一个日程 | While an event has not ended |
| Top to-do | 首个待办 | While a to-do is open |
| Next turn | 下一个转弯 | During a trip in Navigation. It then stands alone: the event, the to-do and the timer wait |
| Focus timer | 专注计时 | While the timer runs or is paused |
| Now playing | 正在播放 | While a song plays on the iPhone, in any app: its title. It is off in the built-in layout. On glasses with older firmware the row says "Needs newer firmware" |
| Recording | 录音 | While a recording runs or is paused |
| Weather | 天气 | While the glasses have weather. It is off in the built-in layout |
| Event countdown | 日程倒计时 | Off, or from 5, 15 or 30 min before an event, also while another event runs. "in 10 min" then takes the place of the event's line |

When there is not room for everything, the next turn comes first, then the timer, the countdown, the event, the to-do and the song. A mark for a lost phone link always shows and has no switch.

### Controls

| Setting | 中文 | Choices |
|---|---|---|
| Left end, Right end | 左端, 右端 | What you reach by turning past the last page on that side: Nothing, App list, Dimmer, Brighter, or one of RayNeo's apps (Recorder, Captions, Assist, Prompter, To-do, Lifelog, Maps) |
| Long press | 长按 | A 1 s hold while nothing on the page is selected. "Back to Main" ("返回主页面"), or "Last app" ("上一个应用"): the app that was open last, when you let go. That is never Recorder, Captions, Assist or Lifelog. With no app to go back to, as after a restart, it goes back to Main |

## Sending

Tap **Send to glasses** ("发送到眼镜"). The glasses must be connected, unfolded, unlocked and on their home page, and the RayNeo app must stay in front. The line above the button counts the steps, and you can cancel until it says "Checking that it was saved…" ("正在确认是否已保存…"). "Saved on the glasses" ("已保存到眼镜") means that the glasses have confirmed it. They then show Main in the new layout.

If sending fails, the glasses keep the layout that they had, and the line says why:

| It says | What to do |
|---|---|
| "Unfold and unlock the glasses, go to their home page, and keep this app open. If that doesn't help, restart the glasses." | Do that and send again |
| "The glasses are receiving a layout from another phone. Try again in two minutes." | Wait |
| "Not while a firmware update is under way" | Wait until the update has ended |
| "An install was started. …" or "The install stopped. …" | Do what the text says |
| "Couldn't save your changes on this phone. Check its free storage." | Make room on the phone |
| "The glasses can't use …" with the name of a page or a setting | Change that page or setting. A page that is meant has "The glasses can't use this" on its row |
| "The glasses didn't say whether the layout was saved." | Tap **Check again** ("再次确认"): the app reads the layout back |
| "The layout is stored, but the glasses still use the built-in one. Send it again." | Tap **Send again** ("再次发送") |

While there is something to send, the Dashboard row on the Glasses page says "Not sent yet" ("尚未发送"). **Undo changes** ("撤销更改") goes back to the layout on the glasses.

## Two different layouts

The app reads the layout when you open the page. If you have changed nothing on this phone, it takes over what the glasses hold. If the glasses have lost your layout, the phone keeps its copy, and you can send it again. If the glasses hold a layout that another phone sent, and this phone has changes that were not sent, it asks: "The glasses have another layout" ("眼镜上是另一份布局").

- **Use the glasses' layout** ("使用眼镜上的布局"): the changes on this phone are gone.
- **Keep this phone's** ("保留手机上的布局"): nothing is sent yet. Send to glasses then replaces the other layout.

A layout that a newer version of the app has made can't be shown. Sending asks before it replaces it: "Replace the layout on the glasses?" ("替换眼镜上的布局？").

## Reset

**Reset layout** ("恢复内置布局") removes your layout from the glasses and from this phone; the glasses go back to the built-in one. It can't be undone. When it can't be used, the row says why, for example "Nothing to reset" ("无需恢复") while the glasses use the built-in layout.

## After repeated restarts

The glasses count starts that end in a restart within 15 minutes. A layout of yours is the first thing they give up:

| Starts in a row that ended early | What the glasses do | The Dashboard page says |
|---|---|---|
| Three, with a layout of yours in use | They set it aside and use the built-in layout. All else stays on | "The glasses kept restarting, so they went back to the built-in layout" |
| One more | They show RayNeo's own dashboard, and [other Cuckoo OS functions](../README.md#if-something-goes-wrong) are off as well | "The glasses kept restarting, so they switched this dashboard off and show RayNeo's instead" |

- **Set aside:** your layout is kept on the glasses and on the phone. **Send to glasses** puts it back into use. If you have changed nothing since, it first asks "Send your layout again?" ("再次发送你的布局？"). The glasses don't know why they restarted: three short starts for another reason set a good layout aside too.
- **Switched off:** the glasses try again by themselves, with the built-in layout, after three starts that each last 15 minutes with at least 3 minutes of phone connection, and at most twice for each firmware version. To bring the dashboard back sooner, tap **Reset layout**: "This dashboard comes back when the glasses next start." It gets one try; if that start ends early too, the dashboard is off again. You can't send a layout while it is off.
- With the built-in layout, three such starts switch the dashboard off at once.
- A fault in the glasses' storage can switch it off as well. The page then says "The glasses switched this dashboard off and show RayNeo's instead", and Reset layout is the way back here too.

After a firmware update the count begins anew, and a stored layout is used again, also one that was set aside. TMG28 and older firmware, and RayNeo's own, don't read a stored layout and leave it on the glasses.

## Limits

- **Events and to-dos** reach the glasses only while the schedule and the to-do widget are on in RayNeo's dashboard settings. Cuckoo OS doesn't change those settings. When one is off, the page says so: "Events won't show: …" or "To-dos won't show: …".
- **Without the phone** the layout works, but events, to-dos and weather come from the phone. After a start without it they can be missing.
- **The song that plays** comes over the iPhone's Bluetooth link. After a restart of the glasses it appears once RayNeo AI has connected; sometimes, and after a first pairing, only with the next notification. It goes about 3 seconds after a pause.
- **With firmware 1.0.7.22.1** the countdown waits until a running event has ended, and "Now playing" can't be turned on.
- **Lists** show three rows. A smaller list is not offered.
- **Right after a start** the home page can appear in RayNeo's smooth letters. About a second after the pixel fonts are ready it is drawn again in pixel letters. Only the letters change: the page and a selection stay.
- **The first 30 seconds** or so after a start the glasses take no layout: "The glasses can't say yet whether they use your layout. Try again in a minute."
- **Parts that the app can't change,** in a layout that something else has made, are kept, and the page says so: "This layout has parts this app can't change. They are kept."

How the glasses store a layout and what stops a send in detail is in the [firmware README](../firmware/README.md#the-stored-home-page-layout). The phone side is in the [addon README](../ios-addon/README.md#the-glasses-settings), under Dashboard.
