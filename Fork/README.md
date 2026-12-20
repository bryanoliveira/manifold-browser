# Manifold: this fork of Search

Manifold is [Search](https://github.com/driceroland/Search), a WebKit browser for the Mac, with a few additions.
Everything outside this folder is upstream's code. This page covers what the fork changes, how to release it,
and how to bring in upstream's updates.

## Philosophy

Manifold exists for one person's daily browsing, on many tabs and many spaces, as Arc and Zen made it. Search is a
good browser that grows fast, and every feature it adds costs a little: memory, time on the main thread, and code
to keep merged. So the fork follows a few rules, in this order.

1. **Fast and efficient first.** A change that makes the browser feel slower, or holds more pages in memory, is
   wrong whatever it adds. Work grows with what is on screen and what changed, never with every tab you own:
   a space of 1,700 tabs must cost what a space of 20 does. Measure before and after (`Tests/many_tabs.py`,
   `Tests/extension_spaces.py --measure`), on a copy of a real profile when it matters.
2. **Change as little of upstream's code as possible.** The fork lives in its own files, with one-line hooks into
   upstream's, each marked `// Manifold`. A hook is only added to simplify or to make something faster. A fork
   feature that upstream comes to do as well is dropped for upstream's version, keeping on top only what
   upstream's lacks; the audit of 24 Nov 2026 below says which is which.
3. **Turn off before deleting.** A feature of upstream's that isn't wanted is switched off by a default rather than
   taken out: deleted code conflicts at every merge. "Candidates to drop" lists what would go if Search grows
   heavier than it is worth.
4. **Defaults are the owner's.** Manifold starts with the settings its owner uses (`ManifoldDefaults.swift`), taken
   from the owner's Mac at every commit. A test run keeps upstream's, so upstream's tests stay meaningful.
5. **Nothing of ours in between.** No server and no account. Sync goes through a folder you choose (iCloud Drive),
   and Manifold never installs upstream's builds.
6. **One place for each fact.** Behaviour is described once, in the file that does it; this page says what the
   fork adds and why, and points there.

## What the fork adds

Checked against upstream's code at 1.0.29 and its main branch of 19 Dec 2026. Where upstream has something close, the entry says what
it does and what is left that only the fork does.

- **News of upstream releases, without installing them.** Search checks officecommun.com at launch and every hour
  for a newer version, and installs it on its own. Manifold still checks. When upstream is ahead, a line at the foot
  of the window says "Upstream released Search 1.0.15. Pull it into your copy to update." Nothing is downloaded or
  installed, because upstream's build would replace this fork with plain Search. Versions are compared by number.
  Upstream compares build times, and any build made here after upstream's release would hide that release. The
  Settings switch "Install updates on its own" has no effect in Manifold.

- **One page in every window.** On by default; Settings › Tabs › One page in every window turns it off, from the
  next launch. A
  space's tabs belong to the space, so two windows showing a space show the same tabs, and each page is in memory
  once. The window in front holds a page live. Another window showing the same page draws a picture of it, four
  times a second, and takes the page itself, with no reload, when it comes to the front. Split View's pages do the
  same, the picture blurred and taken once by default, as in Arc, until you go to that window (Settings › Tabs ›
  Keep it live in the other window brings back the live picture). Opening, closing, moving and grouping tabs in
  one window happen in the other. Closing a window keeps its
  tabs with their space, as in Arc. A window that comes back to a space finds what was opened there meanwhile. Off,
  each window holds its own tabs, as in upstream. Upstream's "Same tabs in every window" (off by default) shares the
  list of tabs between windows. Each window there loads its own copy of every page, so a page shown in two windows
  costs twice. Since 1.0.27 its "Move the page to the window you're using" (off by default) makes a shared tab one
  live page too; the window that gave the page away shows a still, dimmed picture with Bring here. Both are greyed
  out while this is on. The fork keeps its own: it is on by default, the picture stays live, and sleep, closing
  and extensions know a page another window holds.
- **Pins at the top, the same in every space.** The squares at the top of the column are each profile's, as Arc's
  favourites are: every space of a profile shows the same ones, and each is one page across the spaces that share
  the profile's sign-ins, so Gmail pinned there loads once. A space with sign-ins of its own keeps a page of its
  own for them. A page pinned as a square is shared at once; Only in This Space makes a square a row of that space,
  since the pinned rows stay each space's own. Turned on, the squares your spaces already had become one set, a
  page pinned in several spaces kept once: an import from Zen or Arc gives every space its own copy of the
  favourites, and this merges them. On by default, in Settings › Spaces & Pins › Pins at the top, the same in every
  space; it needs Spaces on. It builds on upstream's Keep in Every Space, which shares one pin when asked and gives
  each space a tab of its own for it. Since 1.0.25 upstream's "Use the same tab across spaces" (off by default)
  keeps one page for a shared pin too, within one window; it is greyed out while this is on. What is the fork's:
  every square shared without asking, the squares merged once, and one page across the spaces and across windows.
- **A long list of pinned rows stays smooth.** Since 1.0.22 upstream makes only the loose tabs in sight, at any
  length, and the fork uses that. Upstream still builds every pinned row, every row of an open folder and every
  row of an open group. Here, past 100 rows, those stacks build only the rows in sight (`LongLists.swift`,
  `Tests/many_tabs.py --groups`).
- **A big space costs only what changes.** Three costs grew with every tab in the space, whatever showed.
  - After every change of layout, AppKit works out which parts of the title bar the content covers. SwiftUI
    answers by walking every view in the window. With 1,700 rows drawn this was about half of the main thread's
    work. Keeping the window unmovable while in use skipped it, but with groups made folders (folded rows aren't
    drawn) it saved nothing measurable, and it made scrolling a small space slightly worse. It was taken out.
  - The column asked for the pins, the tabs on show and the loose tabs dozens of times a drawing. Each answer
    walked the whole row. They are now worked out once a change (`ColumnMemo.swift`). Upstream now keeps the tab
    in front and each group's tabs the same way, so the fork no longer does those two.
  - The extensions' record of the row compared every tab with every other on each change. Upstream looks them
    up in sets now, and the fork uses that.

  Measured at 1.0.20, before upstream's own work on the column, on a copy of a real space of 1,681 tabs in 10
  groups, three launches of each build:

  | What you do | Before | After |
  |---|---|---|
  | Come back to the space: main thread time | 671–723 ms | 546–664 ms |
  | Come back to the space: frames over 16 ms | 5–12 | 1–4 |
  | Select a tab: worst frame | 48–57 ms | 32–37 ms |
  | Close a tab: main thread time | 247–256 ms | 204–237 ms |

  Hovering and scrolling cost the same as before. `Tests/many_tabs.py --groups` measures a made-up space of the
  same size.
- **Extensions see the open pages of every space.** To an extension, a window's tabs are the tabs holding a page,
  the pins outside folders and the one on screen, from all its spaces: in the order of the strip, each space's tabs in their order. Upstream
  shows them the whole space on screen, asleep tabs too, which cost twice over in a big space.
  - A switch told every extension that each tab of the space left had closed and each tab of the space entered had
    opened. With 10 extensions and a space of 1,700 tabs, the window stood still for 8.4–13.9 s after each switch.
    Now a switch opens and closes nothing for them; they hear only that another tab is in front. Coming back into
    that space answers again after 144–150 ms (`Tests/extension_spaces.py --measure`).
  - Each time an extension asks for tabs, WebKit checks every tab of the window and, for each one, asks for the
    window's whole list again: the cost grows with the square of the tabs. Shown every space's 1,700 tabs, 10
    extensions that ask at each load held the window for 12–108 s over six clicks and three page loads in a small
    space. Shown the open pages, the same takes 471–488 ms, as with upstream in a small space
    (`Tests/extension_spaces.py --steady`).

  A tab that sleeps is closed for extensions and opened again when it wakes, with its id. An extension asking for
  every tab doesn't see the sleeping ones, which Chrome lists as discarded. A tab of another space that an
  extension makes active brings its space on screen. One it closes leaves its space, and a pin there is put down.
  Moving, pinning and grouping it are refused, since only the row on screen does those.

  An extension kept to some sites (Settings › Extensions › Runs on: Some sites or On click), and without the
  "tabs" permission that tab managers hold, sees only the open pages on its sites and the tab on screen in each
  window. Whether a page is on its sites is worked out once per tab and address, when the tab first shows and when
  its address changes, so a space switch costs nothing more. A page that comes onto its sites opens for it, and
  one that leaves closes. While no extension is
  loaded nothing follows the tabs at all. Setting `manifold.extensionSpaces`, on by default, read at launch
  (`ExtensionSpaces.swift`).
- **Tab groups made folders of pinned rows**, as Zen keeps its folders: a group's menu has Pin Group as Folder and
  Pin Every Group as a Folder. The tabs become pinned rows in a folder of the group's name, folded as it was, and
  can then be carried among the pinned rows. Nothing closes or loads (`GroupToFolder.swift`).
- **Several picked tabs, beyond upstream's menu for them.** Upstream's menu for tabs picked with ⌘- or ⇧-click acts
  on all of them, a drag into a group or a folder takes them all, and since 1.0.27 the menu bar's Pin Tab pins them
  all. Here the menu bar's Unpin Tab does the same when the tab on screen is picked, a drag across the line between pins and tabs takes them all, in their order,
  and upstream's "Unpin 3 Tabs" keeps their order (`PickedActions.swift`, `Tests/picked_tabs.py`).
- **The New Tab row is the new tab**, as in Arc and Zen. With new tabs at the top, an empty tab has no row of its own:
  the New Tab row stands for it, lit while you're on it, and takes what you type. It has no cross and can't be
  carried. A page opened from it gets its own row, first under it. ⌘W on it with no other tab beside it leaves it
  there, where upstream closed the window (Settings › Tabs › The New Tab row is the new tab, on by default;
  `NewTabRow.swift`, `Tests/new_tab_row.py`). Upstream's "Keep the window when its last tab closes" (off by default)
  does the ⌘W part only, and not while a pin is open.
- **Tab groups are folders**, as in Arc and Zen. Upstream has groups of ordinary tabs and folders of pinned rows. A
  folder does all a group does, so groups are off, and a space's groups become folders of pinned rows the first time
  the space is on screen: same name, same order, folded if the group was. Nothing is closed or loaded (Settings ›
  Tabs › Tab groups become folders, on by default; `GroupsAsFolders.swift`, `Tests/groups_as_folders.py`).
- **Pins sleep like other tabs.** Upstream keeps every pin in the space on screen awake. Here each pin follows the
  tab sleep timer, as any tab does, unless its site may send notifications. To keep one running, use upstream's Keep
  This Site Awake in its Site Information card. Settings › Tabs › Pins sleep like other tabs, on by default; off is
  upstream's rule (`PinSleep.swift`).
- **Tabs keep their wait in Low Power Mode.** Upstream's Save power in Low Power Mode both simplifies motion and cuts
  the tabs' wait to ten minutes, so lighter animations on battery came with tabs sleeping twelve times sooner than a
  two-hour choice. Here the shorter wait has its own switch, Settings › Tabs › Sleep tabs sooner in Low Power Mode, off
  by default; on is upstream's rule (`LowPowerSleep.swift`, `Tests/low_power_sleep.py`).
- **Short memory cuts the tabs' wait only if you say so.** When macOS says memory is short, upstream cuts the wait
  to five minutes, and to nothing when it is critical, whatever was chosen. A Mac kept at the warning line by other
  apps then slept every tab after five minutes with two hours chosen. Settings › Tabs › Sleep tabs sooner when
  memory is short chooses when: At a warning (upstream's rule), When critical, or Never, Manifold's default
  (`MemorySleep.swift`, `Tests/memory_sleep.py`).
- **A pin is closed by a second click.** The first click on a pin's cross, or with the middle button, puts it down
  as upstream does. A second one, on the pin put down, unpins and closes it. Upstream draws no cross on a pin put
  down, unless its "A pinned row's cross deletes the pin" is on, which deletes at the first click and only for
  rows. The same goes for pins drawn as rows (`Browser.closeTab`, `TabCloseTests`, `Tests/pin_row_close.py`).
- **Closing a tab with nothing to go back to opens a new tab**, as in Arc and Zen. Upstream landed on the tab beside
  it, a page you weren't reading, which woke and loaded for nothing. Its Split View partner, the tab before it when
  upstream goes back there, and the tab whose link opened it still come first. An empty tab closed still lands
  beside it (Settings › Tabs › Closing a tab with nothing to go back to opens a new tab, on by default;
  `CloseToNewTab.swift`, `Tests/close_to_new_tab.py`). Upstream's "Leave a new tab when the last tab closes" covers
  only the last tab.
- **The column scrolls while you carry a tab near its top or bottom.** Upstream's carry moves a row among the rows
  in sight and never scrolls, so in a long space a tab couldn't be taken to the top of the list in one go. A clock
  runs only while a row or square is held, and moves the list under the pointer, faster the nearer the end
  (`DragScroll.swift`, `DragScrollTests`; not yet tried by hand).
- **Links that come together open together.** With upstream's Ask which space for links from other apps on, each
  link was asked about in turn: ten links sent from an iPhone by AirDrop were ten panels. The links that reach
  Manifold within a second and a half of each other all go to the space chosen for the first, each in a tab, and
  the panel says how many more came. A link that comes later is asked about on its own (Settings › Spaces › Links
  that come together open in the same space, on by default; `LinkBatch.swift`, `Tests/link_batch.py`).
- **Two of upstream's settings are on here**: a pin not opened since launch is dimmed like any sleeping tab
  (Dim pins not opened since launch), and in full screen the menu bar comes down over the page (Menu bar over the
  page in full screen), both in `ManifoldDefaults.swift`.
- **Air between the last tab and the buttons at the column's foot**, 8 points, so the rows don't run into them.
- **A shadow from the page into the column**, with the page edge to edge (cards off), in place of upstream's light
  hairline, which read as a white border on a column of colour (`PageShadow.swift`). Upstream now leaves its
  hairline out on glass and over a Home background; the shadow is left out there too. The side panel beside
  the page gets a seam of shadow for the same reason: upstream's near-white hairline read as a white border beside a
  dark page or panel.
- **The column and the side panel are whole points wide.** WebKit sizes a page in whole points: a page 2,417.5
  points wide is drawn 2,417 wide, and its last pixel shows the white ground under it, a white line down the
  window's right side. A column dragged to 264.5 points left every page that way. The widths are rounded where they
  are drawn and where the page is laid out, while an edge is held too, so the column, the page and the panel still
  meet (`Tests/whole_points.py`).
- **Move to Space reaches other profiles' spaces**, under each profile's name. The page reopens there at its
  address, with that profile's cookies and sign-ins, as upstream reopens a page moved to a space with other sign-ins;
  the tab left behind closes, so ⇧⌘T brings it back. It lands in the window showing the space, in the row a window
  holds aside for it, or at the end of the space's file. Pins and private tabs stay (`CrossProfileMove.swift`,
  `Tests/cross_profile_move.py`).
- **The field offers open tabs of every space**, not only the one on screen: ⌘K and "⌘T finds your open tabs" list up
  to three more under the space's own, each saying its space, and picking one goes to that space and tab. Upstream's
  offered a page open in another space as a place to load, opening it twice. A space no window holds is read from
  its file. The pages are gathered on the first key and kept while typing goes on: with 2,000 tabs in eight other
  spaces, a key takes 1.7 ms against 1.3 ms without, the first key of a search 8 ms (`OtherSpaceTabs.swift`,
  `Tests/other_space_tabs.py`).
- **Each window opens on a new tab at launch**, the others asleep, first among the tabs with new tabs at the top
  (Settings › Spaces & Pins › Open on a new tab, on by default; `ManifoldLaunch.swift`). Upstream's "Start with a
  fresh window" also opens on an empty tab, but it lets go of last time's tabs. A window opened with ⌘N opens on the
  space's empty tab, or a new one, as upstream means it to: with one page in every window it joined the row on the
  tab in front of the window it came from, and took that page from it, a call included (`Tests/new_window_blank.py`).
- **A dimmed tab's icon is grey too.** Upstream's "Dim sleeping tabs" (on by default here) fades a sleeping tab's
  title and icon until the pointer is on it. Here the icon also loses its colour while it is dimmed.
- **New tabs at the top** of the tabs, under the pins, by default. It is upstream's New tab position: Top, which
  since 1.0.25 moves the New tab row up too.
- **Pinning makes a row**: Pin Tab pins a row, Pin Tab as Square a square (the squares are each profile's). Upstream
  has both commands, the other way round.
- **Folders anywhere among the pinned rows**, between single pins as in Zen and Arc: a folder's heading is
  carried like a row, and a folder keeps its place when the pin it follows goes (`PinOrder.swift`).
- **Every profile's spaces at the column's foot.** Upstream's One button per space (on by default here) gives each of
  the window's spaces a button. Here, with Profiles in one window, every profile's spaces have one, in the order of
  the space menu, and a click goes to that space, whichever profile it is in. A right-click opens that space's menu (upstream's opens the
  menu of the space you're in). Upstream's drag of a button to reorder the spaces works while the buttons are one
  profile's. The
  menu has Profile, as in Arc: choosing another profile moves the space there with its tabs, pins and folders. A
  profile's first space stays in it (`SpaceStrip.swift`, `Tests/space_strip.py`).

- **Manifold's own defaults are its owner's settings.** Before every commit, `Fork/owner-defaults.py` reads the
  settings of the Manifold on the owner's Mac and writes the ones that are preferences into
  `ManifoldOwnerDefaults.swift`; the hook is `Fork/hooks/pre-commit`, turned on once with
  `git config core.hooksPath Fork/hooks`. The repository is public, so any setting holding an address, a path or
  an email stays out, and so do the switches listed in the script's `DENY`. `ManifoldDefaults.swift` adds the
  fork's own switches. All of them are registered with macOS, never written, so a setting changed in Settings
  keeps its choice, and a test run keeps upstream's.
- **Manifold's name, icon and identity.** The app is `Manifold.app`, with the bundle id `io.szero.manifold`, its
  data in `~/Library/Application Support/Manifold`, and Manifold's name everywhere the app names itself: menus,
  Settings, messages, the AppleScript dictionary. The icon is a lowercase m drawn as one ribbon, `Fork/mark.svg`.
  Builds are signed with your Apple Development certificate (your team in Xcode) when there is no Developer ID, so
  each build has the same identity for the keychain and macOS's privacy settings. Search as a verb or a feature
  ("Search Tabs…", "Search with Google") keeps its word, and so do the parts that check upstream's own signed
  files. The rename is not a hand edit: `Fork/rebrand.py` holds it as rules (see "Keeping up with upstream").
  `Fork/migrate-from-search.sh` copies a Search's data, settings, sign-ins and cookies to Manifold's places, once.
  Without Search's provisioning profile, upstream's check that "Let a script drive" and "Let coding agents use"
  were turned on in Settings found no keychain mark and took that as yes, so any program could turn them on with a
  defaults write. Here no mark means no: each holds for the session it is turned on in (`PageHands.swift`).
- **Your Mac's open tabs, triaged from the iPhone.** Manifold for iPhone syncs through the same folder as the Macs,
  whose format leaves open tabs out. So each Mac also writes the folder a list of its open tabs and pins, every
  space of every profile, and carries out what the iPhone asks: close a tab, unpin a pin. A request is carried
  out on the next pass, a moment after it arrives, only if the tab still shows that address and isn't busy
  (playing sound, on a call, downloading). Its outcome goes back to the iPhone. With 3,000 tabs, putting the list
  together costs under a millisecond a pass, and it is written only when it changed, at most every 25 seconds
  (`RemoteTabs.swift`, `Tests/remote_tabs.py`; the iPhone's side is in manifold-browser-iOS).
- **Google Scholar PDF Reader: two repairs.** The reader draws a paper inside a loader frame of its own, with
  PDF.js. In WebKit, PDF.js can't start its worker in that frame, and WebKit pauses drawing there. So the package is
  mended as it is prepared: the worker's script is loaded into the frame, and a timer stands in for drawing callbacks
  (`ScholarReader.swift`). Version 0.5.4 of the extension builds the frame's sandbox differently, so the mends were
  skipped and every PDF showed "Failed to load PDF document". The package is now recognised in either form, and the
  reader's own reason for a failure goes to the extension's errors. WebKit also stops an idle extension worker after
  half a minute, and a worker started again while one of its extension's pages is framed in a website's tab has no
  extension APIs. A framed extension page now tells its worker every 15 seconds that it is there
  (`FramedWorkerKeepalive.swift`). `Tests/scholar_reader.py`, which needs the network, passes only when page 1 of a
  small PDF and of a real 2 MB arXiv paper is drawn in the reader; the bench's `frames` action reads inside the
  reader's frame for it (`ForkBench.swift`).

## Taken from upstream

The fork once had its own version of these. Upstream now has them, so the fork uses upstream's:

- the Zen import (spaces, pinned tabs, folders, Essentials and open tabs), since upstream 1.0.16;
- Handoff, both ways (Settings › General);
- where each extension runs (Settings › Extensions, an extension's Runs on menu). A choice saved the fork's way is
  carried over once, at launch (`ManifoldDefaults.carryOverExtensionSites`). Upstream has no list of sites an
  extension never runs on;
- the menu for several picked tabs;
- the column's greys taking a space's colour;
- Keep This Site Awake, in place of the fork's Keep This Pin Awake;
- the buttons for spaces, in place of the fork's own row of them (the fork keeps the parts above);
- a folder carried by its heading;
- the sidebar button by the window's buttons, in place of the fork's own, which went from titles to icons only to
  hidden;
- "Dim sleeping tabs", in place of the fork's grey tabs (the fork keeps the grey icon);
- the middle button or a ⌘-click on Back and Forward, since 1.0.25;
- full screen kept across profiles, the two profiles trading windows, since 1.0.25;
- only the loose tabs in sight made, since 1.0.22 (the fork keeps its own for pinned and grouped rows);
- the New tab row moved to the top with New tab position: Top, since 1.0.25;
- a pin put down out of sight leaving you on the tab you're on;
- the extensions' record of the row looked up in sets;
- each unit-test run in a world of its own that goes when it ends. `TestWorldSweep.swift` still clears what runs
  that crashed left behind.

## Roadmap

Everything planned so far is built.

## Candidates to drop

Parts of upstream this fork's owner doesn't use. Nothing is removed yet: deleted code conflicts at every merge, so
each stays switched off until Search grows heavy enough that carrying it costs more than the merges do. Sizes
are lines of Swift at 1.0.20, beside the browser's 126,600.

| What | Where | Size | Off today by |
|---|---|---|---|
| Developer Tools Full, Chrome's developer tools as an optional package (Web Inspector stays) | `Sources/DevToolsFull`, `DevToolsShared`, `DevToolsLite`, `DevToolsPackages.swift` | 73,700 | not installed |
| The column of icons only, and tabs across the top | `TabBar.swift` and branches in 23 files | 2,600+ | not chosen |
| Passwords and Apple Passwords (1Password does this) | `ApplePasswords*.swift`, `Passkey*.swift`, `Passwords*.swift`, the forms script in `Tab.swift` | 3,200 | `passwords.save`, `passwords.fill` off |
| The bridge for coding agents | `Agent*.swift`, `search-mcp` | 2,400 | off; turns off at each launch here |
| Sync with iCloud (needs upstream's team) and Sync through a folder's iCloud half | `ICloud*.swift` | 1,400 | can't run in Manifold |
| The AI assistant (Summarize Page, Ask About This Page) | `AI*.swift` | 2,200 | held back by upstream since 1.0.5 |
| Welcome, What's New and the iPhone beta prompts | `Welcome.swift`, `WhatsNew.swift`, `IPhone*.swift` | 1,800 | shown once |
| Translate | `Translate.swift` | 1,150 | used on demand |
| Reader | `Reader.swift` | 620 | used on demand |
| Themes for the blank tab (the floating address field is used instead) | `HomeTheme.swift`, `Theme*.swift` | 770 | none chosen |
| Small windows for links from other apps | `Little*.swift` | 670 | `links.little` off |
| A peek for links from pinned tabs | `Peek*.swift` | 470 | `pins.linksNewTab` on |
| Live folders (a pin folder filled from a site's feed, as Arc's) | `LiveFolders.swift` | 390 | none made |
| Recall and Archive (history and kept pages in one panel; the tabs Search closed by itself) | `Recall.swift`, `Archive.swift` | 950 | used on demand |
| Glass and the Liquid Glass tab | `Glass*.swift`, `Liquid*.swift` | 430 | chosen today |
| Upstream's "Same tabs in every window", which One page in every window replaces | `Twins.swift` | 485 | kept off |

## Keeping up with upstream

The fork adds new files rather than editing upstream's. Upstream files carry only small hooks:

- `Updater.swift`: two lines in `check` that hand a found release to `ManifoldUpdates.swift`;
- `build.sh`: the name people see, Manifold, in four lines, and the mark copied into the app; `Icon/icon.swift`: the
  mark from `Fork/mark.svg` when it is there;
- for the name and mark inside the app (`Brand.swift`): two lines in `Design.swift` for the mark, and about ten
  strings in `App.swift`, `WindowTitle.swift`, `Settings.swift` and `Welcome.swift`; one line in `Links.swift` for
  feedback, and two in `SettingsIndex.swift` that hide the install switch;
- for Manifold's defaults (`ManifoldDefaults.swift`, `ManifoldOwnerDefaults.swift`): one line in `Store.swift`
  that registers them, and one in `Prefs.swift` for the pins' glyph, which can't be registered (a value there tells
  upstream the app ran before);
- `build.sh`: five lines that sign with the Apple Development certificate when there is no Developer ID;
- for pins at the top (`SharedPins.swift`): three lines in `reconcilePins` in `Browser.swift` (a shared pin's tab
  taken from another space, and left open while another space holds it), the same check in the two lines of
  `Spaces.swift` that put a space's row away, one line in `Links.swift` that starts it at launch, and its switch in
  `SettingsIndex.swift` and `Settings.swift`;
- for one page in every window (`SharedPages.swift`): in `Browser.swift`, the row's three setters tell it of a
  change, `restoreSession` and `loadRow` take the row another window has, `readRow` and `writeRow` use the space's
  file, and closing a window leaves tabs another window holds, seen until then; in `Spaces.swift`, coming back to a space takes the
  live row, and putting a space away leaves tabs held elsewhere; `Stage.swift` asks before taking a page from
  another window and keeps the picture; `Windows.swift` tells it which window came to the front; `Sleep.swift` and
  `Closing.swift` keep awake and open a tab another window shows or is busy with; `Extensions.swift` tells extensions of a tab in
  one window; its switch is in `SettingsIndex.swift` and `Settings.swift`. Every hook does nothing with the switch
  off;
- for long lists of pinned rows (`LongLists.swift`): three stacks in `Side.swift` made lazy past 100 rows (the pinned
  rows, a folder's lines, a group's rows);
- for the column's lists worked out once a change (`ColumnMemo.swift`): `displayedTabs`, `squarePins`,
  `listedPins` and `visibleTabs(in:)` in `Browser.swift` go through it; the row, its groups, its pairs and
  `activeID` say they changed in their `didSet`, as do a tab's `pin`, `listed` and `groupID` in `Tab.swift`; the
  column's animation's key in `Side.swift`. Its switch is the setting `manifold.columnMemo`;
- for extensions seeing the open pages of every space (`ExtensionSpaces.swift`): in `Extensions.swift`, `visibleTabs(of:for:)`,
  `browser(of:)`, `indexInWindow` and the window's check for private tabs read its lists; `follow`, `activated` and
  `detach` hand over to it; `attach` tells it the windows changed; `load` and `revive` tell it before WebKit reads
  the windows, and `unload` when the last extension goes; `close` lets it close a tab of another space, and
  `setPinned`, `loadURL` into an extension's page and `windows.create` refuse one; seven members are no longer
  private. In `Browser.swift`, the row's and the parked rows' setters say they changed, and `activateForExtension`
  brings the tab's space first. In `ExtensionShims.swift`, `listedGroups` and a tab's group are every space's, and
  `tabs.move`, `tabs.group`, `tabs.ungroup` and `tabGroups.update` refuse another space's. `ForkBench.swift`
  reports what is followed. In `Tab.swift`, `built`'s `didSet` says when a tab gains or loses its page, and in
  `Browser.swift` so does `activeID`'s. Its switch is the setting `manifold.extensionSpaces`;
- in the tests: `PROBE_ON=key,key` in `Tests/split_view.py` turns those settings on in any suite's world.
- for tests that leave nothing behind (`TestWorldSweep.swift`): `Store.world` hands it the world a unit-test run
  lives in. When that world is named after the run's own process, its folder and settings file go when the run
  ends, and each run clears the worlds of earlier runs whose process is gone. `wipe` in `Tests/split_view.py` and
  the wipe in `Tests/bench_mcp.py` also remove the world's window place, which AppKit keeps in the real app's
  settings (`NSWindow Frame search (<world>)`), and its emptied settings file;
- for a dimmed icon in grey: one line in `Mark` in `Icons.swift`;
- for a new tab at launch and with ⌘N: one condition in `restoreSession` in `Browser.swift`, ⌘N's window made through
  `ManifoldLaunch.fresh` in `Browsers.newWindow` (`Windows.swift`), and its switch in `SettingsIndex.swift` and
  `Settings.swift`;
- for groups made folders: two items in the group's menu in `TabGroups.swift`;
- for pinning rows first (`ManifoldDefaults.pinsRows`): the pin items in `App.swift`, `TabBar.swift` and
  `Shortcuts.swift`;
- for the New Tab row (`NewTabRow.swift`): in `Side.swift`, `looseTabs` leaves the empty tab out of the rows,
  `columnPlan` and `columnUnit` draw `newTabOrLit` in the New Tab row's place, `looseRow`'s move and `land` count
  among all the tabs, `SideRow.closable` leaves out the cross, the button calls `newTab`; one line at the start of
  `Browser.close`; the setting in `SettingsIndex.swift` and `Settings.swift`;
- for groups as folders (`GroupsAsFolders.swift`): `Prefs.usesTabGroups` starts from its setting in `Prefs.swift`;
  `tabGroups`' `didSet` in `Browser.swift` calls it; the groups note's detail and its entry in `SettingsIndex.swift`,
  its switch in `Settings.swift`;
- for pins sleeping (`PinSleep.swift`): one line in `awake(because:)` in `Sleep.swift`; its entry and switch beside
  the one above;
- for the shorter wait in Low Power Mode (`LowPowerSleep.swift`): one line in `Browser.sleepAfter` in `Sleep.swift`;
- for the wait when memory is short (`MemorySleep.swift`): the line in `watchForSleep` in `Sleep.swift` that answers
  macOS's memory events, and its row in `SettingsIndex.swift` and `Settings.swift`;
  the Save power entry's detail, its own entry and its switch in `SettingsIndex.swift` and `Settings.swift`;
- for a pin closed by a second click: `Browser.closeTab`, and in `Side.swift` the square's middle click, the row's `closable` and its cross, and the
  close given to pinned rows, in the pins' list and in their folders;
- for closing to a new tab (`CloseToNewTab.swift`): the line in `Browser.close` that picks the tab to land on; the
  setting in `SettingsIndex.swift` and `Settings.swift`;
- for scrolling while a tab is carried (`DragScroll.swift`): the line in `CarryGuard.open` in `TabBar.swift`;
- for links that come together (`LinkBatch.swift`): in `LinkChooserPanel.swift`, two lines in `ask`, the address's
  line in `start` and one line in `open`; the setting in `SettingsIndex.swift` and `Settings.swift`;
- the air above the foot: `footHeight` in `Side.swift`;
- for the shadow from the page: the hairline's line in `Side.swift`, and the side panel's in `SidePanel.swift`;
- for whole-point widths: `sideWidth` and `panelWidth` in `App.swift`, and the column's `width` in `Side.swift`;
- for other spaces' tabs in the field (`OtherSpaceTabs.swift`): in `Browser.swift`, the end of `tabOffers`, ⌘K's line in
  `guess`, and the tab looked up in `submit` and `take`;
- for moving tabs to other profiles' spaces (`CrossProfileMove.swift`): one line in each of the two Move to Space menus
  in `TabBar.swift`;
- for the picked tabs (`PickedActions.swift`): the pin items in `App.swift` and `Shortcuts.swift` and the column's
  `land` in `Side.swift` call `…Picked`; in `TabBar.swift`, "Unpin N Tabs" goes last first;
- for folders among the pinned rows (`PinOrder.swift`): a field on `PinFolder` and the level's walk in
  `PinFolders.swift`, `pinRowLines` in `BrowserPinFolders.swift`, one line in `movePins` in `MovePicked.swift`, the
  one line each in `SyncMerge.swift` and `ICloudSync.swift` that keep a folder's place when a sync rebuilds it;
- for the Scholar reader and framed workers (`ScholarReader.swift`, `FramedWorkerKeepalive.swift`): in
  `ExtensionShims.swift`, one line in `prepare`, the keepalive added to the shim in `shim(for:)`, and `preparation`
  set to a value of the fork's own ("8+manifold.2"), so it never equals one upstream uses;
- for every profile's spaces on the buttons (`SpaceStrip.swift`): in `Spaces.swift`, `SpaceButtons` lists
  `SpaceStrip.listed`, counts `SpaceStrip.count` and drags only one profile's row, `SpaceButton`'s right-click opens
  that space's menu, and the space menu's Profile item; one line in `Bench.swift` that hands the fork's own test actions to `ForkBench.swift`;
- for the switches' keychain mark: one line in `SwitchMark.given` in `PageHands.swift`;
- for open tabs for the iPhone (`RemoteTabs.swift`): one line at the end of `Sync.pass`'s task and one in `Sync.turnOff`;
- for one page in every window beside upstream's "Same tabs in every window": that setting is greyed out in
  `SettingsIndex.swift` while ours is on, and read as off in `Prefs.swift`, so only one of the two rewrites the rows;
- for extensions kept to their sites (`ExtensionSpaces.swift`): in `Extensions.swift`, `seen(_:for:)`,
  `visibleTabs`, `indexInWindow` and the address watch in `watch`; one line each in `apply` and `grantClick` in
  `ExtensionSiteAccess.swift`;
- for the column's lists worked out once a change: `looseRow` in `Spaces.swift` goes through `ColumnMemo`;
- for upstream's "Use the same tab across spaces" beside Pins at the top: read as off in `Prefs.swift`
  (`reusesSharedPins`) and greyed out in `SettingsIndex.swift` while ours is on.

The rename from Search to Manifold is the exception: it touches about 400 lines of upstream's files, and it is
kept as rules in `Fork/rebrand.py` rather than as edits. After a merge, the script settles every conflict where
our side is upstream's old line renamed, by taking upstream's new line and renaming it, and renames whatever new
lines upstream added. Conflicts that are more than the rename are left for a person.

To bring in upstream's changes, when Manifold says upstream released a new version:

```
git fetch upstream
git merge upstream/main               # stops if anything conflicts
python3 Fork/rebrand.py resolve       # settles the conflicts that are only the rename (run it first: it
                                      # resets every file still unmerged, so `git add` each one you settle)
python3 Fork/rebrand.py apply         # renames what upstream added
git status                            # what is left is a real conflict: fix it by hand
swift build && swift test && ./build.sh \
  && python3 Tests/space_strip.py && python3 Tests/shared_pages.py && python3 Tests/shared_pins.py \
  && python3 Tests/extension_spaces.py && python3 Tests/picked_tabs.py
git commit
```

`python3 Fork/rebrand.py check` shows what `apply` would change, and `python3 Fork/rebrand.py test` runs the rules'
own checks. A new string upstream adds where Search is the verb ("Search the page") would be renamed by mistake;
the `check` output is where that shows, and a pattern in `KEEP` is the fix.

## Installing and updating your own copy

`./build.sh` makes `build/Manifold.app`; the browser you use is a copy of it in `/Applications`. To install or
update it, run `Fork/install.sh`. It swaps the new build in without quitting a running Manifold, which opens as
the new build next time.

Your tabs, settings and sign-ins live outside the app, so they stay. The tests launch `build/Manifold.app`, each in
a hidden test world of its own, and never touch your browser or its data. Choose Manifold once in System Settings ›
Desktop & Dock › Default web browser.

## Limitations

- With pins at the top shared, moving a square to another space, or dropping one into a space, leaves it where it
  was: it is in every space already. A test run starts with the switch off, so upstream's own tests check
  upstream's pins; the fork's tests turn it on.
- Upstream's `Tests/pin_tiers.py` has one check that fails on upstream's own code too, "Clear reuses your empty tab
  in a group".

- One page in every window takes effect at the next launch, both when turned on and off.
- Extensions seeing every space takes effect at the next launch. With two windows of one profile and One page in
  every window, a tab is shown to extensions in the window that has its space on screen, so a switch in one of them
  can still move tabs from one window to the other for extensions.
- A click on a page's picture brings its window to the front. The page takes the click after that.
- A picture is redrawn four times a second, so a video seen in it moves in steps.
- A worker that WebKit stops for another reason while one of its extension's pages is framed in a website's tab,
  such as a crash of its process, still can't start again until that tab is reloaded or closed.
- After you sign in from Scholar PDF Reader, the Scholar tab it opened stays open; in Chrome it closes itself.
- Google Scholar PDF Reader draws papers in a hidden probe, where nobody is signed in to Scholar. Whether its
  signed-in features work in daily use is not yet checked.
- "Let a script drive Manifold" and "Let coding agents use Manifold" turn off again at every launch, with a line
  saying they were turned on outside Settings, since Manifold has no keychain place to remember them in.
- Below about 216 points wide, the column's content stops narrowing with the window (upstream's
  `NarrowColumnTests` fails); the fork's own top bar is the likely cause.
- 1Password doesn't connect to its desktop app in Manifold, while it does in upstream's Search. 1Password's log
  says it doesn't recognise the browser. Manifold is signed with an Apple Development certificate and Search with a
  Developer ID, which is the likely difference; it is not confirmed.

## Releasing

`Fork/release.sh` builds with upstream's `build.sh` and renames the app to Manifold. It signs the app ad hoc,
packs a disk image and a ZIP, tags the commit and publishes a GitHub release. The tag is upstream's version plus
a counter, such as `v1.0.14-manifold.1`. `Fork/release.sh --dry-run` builds and packs into `build/manifold/`
without publishing anything.

The release keeps Search's bundle id and data folders, so it uses the settings, tabs and sign-ins of any Search
already on the Mac. Because it has no Team ID, upstream's updater never replaces it with upstream's Search.
