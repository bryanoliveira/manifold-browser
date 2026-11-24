# Manifold: this fork of Search

Manifold is [Search](https://github.com/driceroland/Search), a WebKit browser for the Mac, with a few additions.
Everything outside this folder is upstream's code. This page covers what the fork changes, how to release it,
and how to bring in upstream's updates.

## What the fork adds

Checked against upstream's code at 1.0.20 (24 Nov 2026). Where upstream has something close, the entry says what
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
  costs twice. It is greyed out while this is on.
- **Pins at the top, the same in every space.** The squares at the top of the column are each profile's, as Arc's
  favourites are: every space of a profile shows the same ones, and each is one page across the spaces that share
  the profile's sign-ins, so Gmail pinned there loads once. A space with sign-ins of its own keeps a page of its
  own for them. A page pinned as a square is shared at once; Only in This Space makes a square a row of that space,
  since the pinned rows stay each space's own. Turned on, the squares your spaces already had become one set, a
  page pinned in several spaces kept once: an import from Zen or Arc gives every space its own copy of the
  favourites, and this merges them. On by default, in Settings › Spaces & Pins › Pins at the top, the same in every
  space; it needs Spaces on. It builds on upstream's Keep in Every Space, which shares one pin when asked and gives
  each space a tab of its own for it. What is the fork's: every square shared without asking, the squares merged
  once, and one page across the spaces.
- **A long row of tabs stays smooth.** Past 100 rows the column builds only the rows in sight, loose, in a group or
  pinned, as Zen and Firefox lay out only the tabs that show. With 1,700 tabs in one space, selecting a tab held
  the window for 370–460 ms and now 24; in 10 open groups, 393–433 ms and now 54–82 (`Tests/many_tabs.py`, with
  `--groups` for the second, three runs of each).
- **A big space costs only what changes.** Three costs grew with every tab in the space, whatever showed.
  - After every change of layout, AppKit works out which parts of the title bar the content covers. SwiftUI
    answers by walking every view in the window. With 1,700 rows drawn this was about half of the main thread's
    work. Keeping the window unmovable while in use skipped it, but with groups made folders (folded rows aren't
    drawn) it saved nothing measurable, and it made scrolling a small space slightly worse. It was taken out.
  - The column asked for the tab in front, the pins and each group's tabs dozens of times a drawing. Each answer
    walked the whole row. They are now worked out once a change (`ColumnMemo.swift`).
  - The extensions' record of the row compared every tab with every other on each change. It looks them up in
    sets now.

  Measured on a copy of a real space of 1,681 tabs in 10 groups, three launches of each build:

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
  Moving, pinning and grouping it are refused, since only the row on screen does those. While no extension is
  loaded nothing follows the tabs at all. Setting `manifold.extensionSpaces`, on by default, read at launch
  (`ExtensionSpaces.swift`).
- **Tab groups made folders of pinned rows**, as Zen keeps its folders: a group's menu has Pin Group as Folder and
  Pin Every Group as a Folder. The tabs become pinned rows in a folder of the group's name, folded as it was, and
  can then be carried among the pinned rows. Nothing closes or loads (`GroupToFolder.swift`).
- **Several picked tabs, beyond upstream's menu for them.** Upstream's menu for tabs picked with ⌘- or ⇧-click acts
  on all of them, and a drag into a group or a folder takes them all. Here the menu bar's Pin Tab and Unpin Tab do the
  same when the tab on screen is picked, a drag across the line between pins and tabs takes them all, in their order,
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
- **A pin is closed by a second click.** The first click on a pin's cross, or with the middle button, puts it down
  as upstream does. A second one, on the pin put down, unpins and closes it. Upstream drew no cross on a pin put
  down. A pin put down out of sight leaves you on the tab you're on (`Browser.closeTab`, `TabCloseTests`).
- **Closing a tab with nothing to go back to opens a new tab**, as in Arc and Zen. Upstream landed on the tab beside
  it, a page you weren't reading, which woke and loaded for nothing. Its Split View partner, the tab before it when
  upstream goes back there, and the tab whose link opened it still come first. An empty tab closed still lands
  beside it (Settings › Tabs › Closing a tab with nothing to go back to opens a new tab, on by default;
  `CloseToNewTab.swift`, `Tests/close_to_new_tab.py`). Upstream's "Leave a new tab when the last tab closes" covers
  only the last tab.
- **A little more room under the column's top row.**
- **Each window opens on a new tab at launch**, the others asleep, first among the tabs with new tabs at the top
  (Settings › Spaces & Pins › Open on a new tab, on by default; `ManifoldLaunch.swift`). Upstream's "Start with a
  fresh window" also opens on an empty tab, but it lets go of last time's tabs.
- **Tabs holding no page are grey and faint**, always, so what costs nothing is seen to. Upstream's "Dim sleeping
  tabs" (off by default) fades only the title, and only until the pointer is on it.
- **The row that makes new tabs at the top** of the tabs, under the pins. Upstream has New tab position: Top; here it
  is the default, and the New tab row moves up with it.
- **Pinning makes a row**: Pin Tab pins a row, Pin Tab as Square a square (the squares are each profile's). Upstream
  has both commands, the other way round.
- **Folders anywhere among the pinned rows**, between single pins as in Zen and Arc: a folder's heading is
  carried like a row, and a folder keeps its place when the pin it follows goes (`PinOrder.swift`).
- **The column's mode by the traffic lights**: a button that goes from titles to icons only to hidden until the
  edge; back, forward and reload at the column's far end, as in Arc and Zen. Upstream's sidebar button (off by
  default) only hides and shows the column, and keeps back, forward and reload by the lights.
- **Full screen stays full screen across profiles.** With profiles in one window, choosing a space of another
  profile brings that profile's window over this one. In full screen upstream took this window out of full screen
  and put the other into it, so the screen went to the desktop and back. Here the full-screen window stays and
  shows the other profile's browser instead, and the window out of sight takes the browser that was on screen.
  Nothing reloads. Out of full screen nothing changes (`FullScreenProfiles.swift`, `Tests/fullscreen_profiles.py`).
- **Every profile's spaces at the column's foot.** Upstream's One button per space (on by default here) gives each of
  the window's spaces a button. Here, with Profiles in one window, every profile's spaces have one, in the order of
  the space menu, and a click goes to that space, whichever profile it is in. A right-click opens a space's menu. The
  menu has Profile, as in Arc: choosing another profile moves the space there with its tabs, pins and folders. A
  profile's first space stays in it (`SpaceStrip.swift`, `Tests/space_strip.py`).

- **Manifold's own defaults.** Where this fork's owner sets things differently from upstream, those are the
  defaults: Spaces on, with every profile's spaces in one window; pinned rows under the icons, and pins drawn as
  their sites' icons; downloads in a popover; links from other apps in a small window; the title on the tab you're
  on rather than its address; new tabs at the top of the tabs, with the row that makes them; one button per space; a
  new tab left when the last one closes; reading time shown;
  reading mode following light and dark; what plays in another tab at the column's foot; lighter motion; passwords
  left to the keychain; the column 273.5 points wide. `ManifoldDefaults.swift` lists them. They are registered
  with macOS, never written, so a setting changed in Settings keeps its choice, and a test run keeps upstream's.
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
- **Google Scholar PDF Reader: two repairs.** WebKit ignores the manifest's sandbox for the reader's loader frame and
  pauses drawing in it, so the package is mended as it is prepared (`ScholarReader.swift`). WebKit also stops an
  idle extension worker after half a minute, and a worker started again while one of its extension's pages is
  framed in a website's tab has no extension APIs. A framed extension page now tells its worker every 15 seconds
  that it is there (`FramedWorkerKeepalive.swift`). `Tests/scholar_reader.py`, which needs the network, passes.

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
- each unit-test run in a world of its own that goes when it ends. `TestWorldSweep.swift` still clears what runs
  that crashed left behind.

## Roadmap

Everything planned so far is built.

## Keeping up with upstream

The fork adds new files rather than editing upstream's. Upstream files carry only small hooks:

- `Updater.swift`: two lines in `check` that hand a found release to `ManifoldUpdates.swift`;
- `build.sh`: the name people see, Manifold, in four lines, and the mark copied into the app; `Icon/icon.swift`: the
  mark from `Fork/mark.svg` when it is there;
- for the name and mark inside the app (`Brand.swift`): two lines in `Design.swift` for the mark, and about ten
  strings in `App.swift`, `WindowTitle.swift`, `Settings.swift` and `Welcome.swift`; one line in `Links.swift` for
  feedback, and two in `SettingsIndex.swift` that hide the install switch;
- for Manifold's defaults (`ManifoldDefaults.swift`): one line in `Store.swift` that registers them, and one in
  `Prefs.swift` for the pins' glyph, which can't be registered (a value there tells upstream the app ran before);
- `build.sh`: five lines that sign with the Apple Development certificate when there is no Developer ID;
- for pins at the top (`SharedPins.swift`): three lines in `reconcilePins` in `Browser.swift` (a shared pin's tab
  taken from another space, and left open while another space holds it), the same check in the two lines of
  `Spaces.swift` that put a space's row away, one line in `Links.swift` that starts it at launch, and its switch in
  `SettingsIndex.swift` and `Settings.swift`;
- for one page in every window (`SharedPages.swift`): in `Browser.swift`, the row's three setters tell it of a
  change, `restoreSession` and `loadRow` take the row another window has, `readRow` and `writeRow` use the space's
  file, and closing a window leaves tabs another window holds; in `Spaces.swift`, coming back to a space takes the
  live row, and putting a space away leaves tabs held elsewhere; `Stage.swift` asks before taking a page from
  another window and keeps the picture; `Windows.swift` tells it which window came to the front; `Sleep.swift` and
  `Closing.swift` keep awake and open a tab another window shows; `Extensions.swift` tells extensions of a tab in
  one window; its switch is in `SettingsIndex.swift` and `Settings.swift`. Every hook does nothing with the switch
  off;
- for long rows (`LongLists.swift`): four stacks in `Side.swift` made lazy past 100 rows;
- for the column's lists worked out once a change (`ColumnMemo.swift`): `active`, `displayedTabs`, `squarePins`,
  `listedPins` and the grouping behind `tabs(in:)`, `shownTabs` and `tabShortcutTargets` in `Browser.swift` go
  through it; the row, its groups, its pairs and `activeID` say they changed in their `didSet`, as do a tab's `pin`,
  `listed` and `groupID` in `Tab.swift`; the column's loose tabs, its height and its animation's key in
  `Side.swift`. Its switch is the setting `manifold.columnMemo`;
- for the extensions' record of the row: `follow` in `Extensions.swift` looks tabs up in sets, always (no switch;
  it does the same as before);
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
- for tabs holding no page: grey in `Icons.swift` (Mark), the row's dimming in `Side.swift`, and `Tab.pending`
  published so rows redraw;
- for new tabs at the top: the row that makes them placed by the setting in `Side.swift`, under the line that keeps
  the pins and groups apart;
- for a new tab at launch: one condition in `restoreSession` in `Browser.swift`, and its switch in
  `SettingsIndex.swift` and `Settings.swift`;
- for groups made folders: two items in the group's menu in `TabGroups.swift`;
- for pinning rows first (`ManifoldDefaults.pinsRows`): the pin items in `App.swift`, `TabBar.swift` and
  `Shortcuts.swift`;
- for the New Tab row (`NewTabRow.swift`): `Side.swift` draws `newTabOrLit` in the New Tab row's place, leaves the
  empty tab out of the rows and counts moves among all the tabs, `SideRow.closable` leaves out the cross, the
  button calls `newTab`; one line at the start of `Browser.close`; the setting in `SettingsIndex.swift` and
  `Settings.swift`;
- for groups as folders (`GroupsAsFolders.swift`): `Prefs.usesTabGroups` starts from its setting in `Prefs.swift`;
  `tabGroups`' `didSet` in `Browser.swift` calls it; the groups note's detail and its entry in `SettingsIndex.swift`,
  its switch in `Settings.swift`;
- for pins sleeping (`PinSleep.swift`): one line in `awake(because:)` in `Sleep.swift`; its entry and switch beside
  the one above;
- for a pin closed by a second click: `Browser.closeTab`, the guard on `leave` where a pin is put down in
  `Browser.close`, and in `Side.swift` the square's middle click, the row's `closable` and its cross;
- for closing to a new tab (`CloseToNewTab.swift`): the line in `Browser.close` that picks the tab to land on; the
  setting in `SettingsIndex.swift` and `Settings.swift`;
- 6 points under the top row in `Side.swift`;
- for full screen across profiles (`FullScreenProfiles.swift`): one call in `Browsers.bring` in `OneWindow.swift`;
  `SceneSlot.browser` and `Browsers.frames` in `Windows.swift` no longer private; `Lights.forget` in `Lights.swift`;
- for the picked tabs (`PickedActions.swift`): the pin items in `App.swift` and `Shortcuts.swift` and the column's
  `land` in `Side.swift` call `…Picked`; in `TabBar.swift`, "Unpin N Tabs" goes last first;
- for folders among the pinned rows (`PinOrder.swift`): a field on `PinFolder` and the level's walk in
  `PinFolders.swift`, `pinRowLines` in `BrowserPinFolders.swift`, one line in `movePins` in `MovePicked.swift`, the
  one line each in `SyncMerge.swift` and `ICloudSync.swift` that keep a folder's place when a sync rebuilds it;
- for the column's mode (`SidebarModes.swift`): the top of the column in `Side.swift`;
- for the Scholar reader and framed workers (`ScholarReader.swift`, `FramedWorkerKeepalive.swift`): in
  `ExtensionShims.swift`, one line in `prepare`, the keepalive added to the shim in `shim(for:)`, and `preparation`
  set to a value of the fork's own ("8+manifold.1"), so it never equals one upstream uses;
- for every profile's spaces on the buttons (`SpaceStrip.swift`): in `Spaces.swift`, `SpaceButtons` lists
  `SpaceStrip.listed` and counts `SpaceStrip.count`, `SpaceButton` takes a right-click, and the space menu's Profile
  item; one line in `Bench.swift` that hands the fork's own test actions to `ForkBench.swift`;
- for the switches' keychain mark: one line in `SwitchMark.given` in `PageHands.swift`;
- for one page in every window beside upstream's "Same tabs in every window": that setting is greyed out in
  `SettingsIndex.swift` while ours is on, so only one of the two rewrites the rows;
- for the column's lists worked out once a change: `looseRow` in `Spaces.swift` goes through `ColumnMemo`.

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
update it, quit Manifold, then:

```
ditto build/Manifold.app /Applications/Manifold.app
```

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
- "Let a script drive Manifold" and "Let coding agents use Manifold" turn off again at every launch, with a line
  saying they were turned on outside Settings, since Manifold has no keychain place to remember them in.
- Below about 216 points wide, the column's content stops narrowing with the window (upstream's
  `NarrowColumnTests` fails); the fork's own top bar is the likely cause.
- Google Scholar PDF Reader still fails in daily use (a blank reader, no sign-in), although its test passes in a
  hidden probe. The cause is not found yet.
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
