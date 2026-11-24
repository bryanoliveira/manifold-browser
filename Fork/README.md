# Manifold: this fork of Search

Manifold is [Search](https://github.com/driceroland/Search), a WebKit browser for the Mac, with a few additions.
Everything outside this folder is upstream's code. This page covers what the fork changes, how to release it,
and how to bring in upstream's updates.

## What the fork adds

- **Zen's spaces and profiles.** Settings › Import, then Zen, brings over Zen's workspaces as spaces. Each space
  keeps its pinned tabs, nested folders and open tabs. Essentials become pins, and containers become profiles.
  The next section says how each part maps.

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
  each window holds its own tabs, as in upstream.
- **Pins at the top, the same in every space.** The squares at the top of the column are each profile's, as Arc's
  favourites are: every space of a profile shows the same ones, and each is one page across the spaces that share
  the profile's sign-ins, so Gmail pinned there loads once. A space with sign-ins of its own keeps a page of its
  own for them. A page pinned as a square is shared at once; Only in This Space makes a square a row of that space,
  since the pinned rows stay each space's own. Turned on, the squares your spaces already had become one set, a
  page pinned in several spaces kept once: an import from Zen or Arc gives every space its own copy of the
  favourites, and this merges them. On by default, in Settings › Spaces & Pins › Pins at the top, the same in every
  space; it needs Spaces on.
- **A long row of tabs stays smooth.** Past 100 rows the column builds only the rows in sight, loose, in a group or
  pinned, as Zen and Firefox lay out only the tabs that show. With 1,700 tabs in one space, selecting a tab held
  the window for 370–460 ms and now 24; in 10 open groups, 393–433 ms and now 54–82 (`Tests/many_tabs.py`, with
  `--groups` for the second, three runs of each). A Zen folder brought over folded stays folded.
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
- **A menu opened on one of several picked tabs acts on all of them.** Tabs picked with ⌘- or ⇧-click are pinned,
  unpinned, made rows or squares, put in a folder, shared with every space, moved to a space or a window (one new
  window for all), duplicated, muted and put to sleep together, and the item says how many ("Pin 3 Tabs"). New
  Folder pins the picked tabs not yet pinned and puts them all in it. Carried onto the pinned rows, among the folders
  or back to the tabs, all the picked tabs go together, in their order. The menu bar's Pin Tab does the same when
  the tab on screen is picked. Upstream already carried them in a drag, into a
  group, into Split View and when closing (`PickedActions.swift`, `Tests/picked_tabs.py`).
- **The New Tab row is the new tab**, as in Arc and Zen. With new tabs at the top, an empty tab has no row of its own:
  the New Tab row stands for it, lit while you're on it, and takes what you type. It has no cross and can't be
  carried. A page opened from it gets its own row, first under it. ⌘W on it with no other tab beside it leaves it
  there, where upstream closed the window (Settings › Tabs › The New Tab row is the new tab, on by default;
  `NewTabRow.swift`, `Tests/new_tab_row.py`).
- **Tab groups are folders**, as in Arc and Zen. Upstream has groups of ordinary tabs and folders of pinned rows. A
  folder does all a group does, so groups are off, and a space's groups become folders of pinned rows the first time
  the space is on screen: same name, same order, folded if the group was. Nothing is closed or loaded (Settings ›
  Tabs › Tab groups become folders, on by default; `GroupsAsFolders.swift`, `Tests/groups_as_folders.py`).
- **Keep one pin awake.** Right-click a pinned row or square and select **Keep This Pin Awake**. A coffee cup
  marks it across windows and spaces. Other idle pins follow the tab sleep timer. Settings › Tabs › Pinned rows
  in folders sleep still controls whether folder rows in the current space can sleep.
- **Closing a tab with nothing to go back to opens a new tab**, as in Arc and Zen. Upstream landed on the tab beside
  it, a page you weren't reading, which woke and loaded for nothing. Its Split View partner, the tab before it when
  upstream goes back there, and the tab whose link opened it still come first. An empty tab closed still lands
  beside it (Settings › Tabs › Closing a tab with nothing to go back to opens a new tab, on by default;
  `CloseToNewTab.swift`, `Tests/close_to_new_tab.py`).
- **Tabs wear their space's colour.** In a space with a colour, the live tab, the tab under the pointer, the pinned
  squares and the live square take the same faint share of it as the column does, so they keep their contrast
  without turning grey in every space (`TintedGreys.swift`). The column has a little more room under its top row.
- **Each window opens on a new tab at launch**, the others asleep, first among the tabs with new tabs at the top
  (Settings › Spaces & Pins › Open on a new tab, on by default; `ManifoldLaunch.swift`).
- **Tabs holding no page are grey and faint**, so what costs nothing is seen to.
- **New tabs at the top** of the tabs, under the pins, with the row that makes them there too (Settings › Tabs ›
  New tab position: Top, the default).
- **Pinning makes a row**: Pin Tab pins a row, Pin Tab as Square a square (the squares are each profile's).
- **Folders anywhere among the pinned rows**, between single pins as in Zen and Arc: a folder's heading is
  carried like a row, and a folder keeps its place when the pin it follows goes (`PinOrder.swift`).
- **The column's mode by the traffic lights**: a button that goes from titles to icons only to hidden until the
  edge; back, forward and reload at the column's far end, as in Arc and Zen.
- **Full screen stays full screen across profiles.** With profiles in one window, choosing a space of another
  profile brings that profile's window over this one. In full screen upstream took this window out of full screen
  and put the other into it, so the screen went to the desktop and back. Here the full-screen window stays and
  shows the other profile's browser instead, and the window out of sight takes the browser that was on screen.
  Nothing reloads. Out of full screen nothing changes (`FullScreenProfiles.swift`, `Tests/fullscreen_profiles.py`).
- **Spaces at the foot of the column, as in Arc and Zen.** Every space is an icon in a row under the tabs, and
  one click goes to it, whichever profile it is in. A right-click opens the space's menu. The row stands in for
  the single space button and the profile badge. A space's profile is chosen in its own menu, under Profile, as in
  Arc: choosing another moves the space there with its tabs, pins and folders. A profile's first space stays in
  it. Listing every profile's spaces needs Settings › Profiles in one window, which the row turns on once. The row
  has its own switch in Settings › Spaces & Pins, on by default. With the column showing icons only, the single
  space button stays.

- **Manifold's own defaults.** Where this fork's owner sets things differently from upstream, those are the
  defaults: Spaces on, with every profile's spaces in one window; pinned rows under the icons, and pins drawn as
  their sites' icons; downloads in a popover; links from other apps in a small window; the title on the tab you're
  on rather than its address; new tabs at the top of the tabs, with the row that makes them; links opened in front
  beside their page; a new tab left when the last one closes; reading time shown;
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
- **Where each extension runs.** As Chrome's "Site access" and Safari's per-website permissions. In Settings ›
  Extensions, the arrow beside an extension (or Site Access… in its … menu) unfolds three choices. On all sites runs
  it everywhere its manifest asks, as before, and is the default. On specific sites runs it only on the sites you
  list; youtube.com covers its subdomains too. A listed site the extension never asked for is marked, since it can't
  run there. When you click it runs it on a page only after you click its button there, for that tab until it goes to
  another site; sites you list still run without a click. A list of sites it never runs on beats all three. A
  right-click on its toolbar button offers Allow on and Don't Allow on the site in front, which reloads the page, and
  Site Access…. Open pages keep what a script already did until they reload, and the panel offers to reload the ones
  a change applies to. Saved per extension under `manifold.extensionSites.<id>`, kept across updates and reloads,
  forgotten when the extension is removed. `Tests/extension_sites.py` checks every choice on two hosts.
- **1Password unlocks with its desktop app**, and Touch ID with it. 1Password's helper program, which Manifold
  starts for the extension, refuses a browser it can't find above itself in its process group. Foundation's
  `Process` starts every child in a group of its own, so the helper refused Manifold every time and the extension
  never reached the app. Manifold now starts native messaging hosts in its own group, as Chrome does
  (`HostProcess.swift`, `Tests/SearchTests/HostProcessTests.swift`). 1Password also has to trust the browser once:
  in 1Password, Settings › Browser › Add Browser, then Manifold in Applications.
- **Google Scholar PDF Reader draws papers, also after a pause.** It had two problems. First, WebKit ignores the
  manifest's sandbox for the reader's loader frame and pauses drawing in it, so the package is mended as it is
  prepared (`ScholarReader.swift`). Second, WebKit stops an idle extension worker after half a minute, and a worker
  started again while one of its extension's pages is framed in a website's tab has no extension APIs. The reader
  is such a page in every PDF's tab, so after a pause the worker was dead: every PDF opened came up blank, and
  signing in got no answer. A framed extension page now tells its worker every 15 seconds that it is there, which
  keeps the worker running until the last such tab closes or sleeps (`FramedWorkerKeepalive.swift`,
  `Tests/scholar_reader.py`, which needs the network).
- **Handoff from Safari on iPhone and iPad.** A page open in Safari on your iPhone shows at the end of the Mac's
  Dock under Manifold, when Manifold is the Mac's default browser, and a click opens it here as a link from another
  app would. Both devices need the same Apple Account, Bluetooth and Wi-Fi on, and Handoff allowed (Mac: System
  Settings › General › AirDrop & Handoff; iPhone: Settings › General › AirPlay & Continuity). Apple's iCloud sync
  of tabs and bookmarks is closed to other apps; Handoff is the part of it a browser can take.

## Roadmap

Everything planned so far is built. Possible next steps, none started:

- Handoff to the iPhone, which Apple allows only for apps signed with a developer team.

## How Zen maps onto Search

Zen keeps its spaces, tabs and folders in `zen-sessions.jsonlz4`, inside each Firefox profile folder. That file is
JSON compressed with LZ4 behind an 8-byte `mozLz40` header. Zen lists its containers in `containers.json`. A
container is a cookie jar of its own, so a site you sign in to in one container is signed out in another. Search
calls the same thing a profile.

| In Zen | In Search |
|---|---|
| A workspace | A space with the same name. Its emoji picks the nearest of Search's space icons. |
| The container most of your workspaces open in | The profile you already have. No new profile is made for it. |
| Any other container a workspace opens in | A new profile with the container's name, holding that workspace |
| Essentials | Pins in every space, or only in their container's spaces when Zen keeps Essentials apart by container |
| A pinned tab | A pin at the address it was pinned at, which is where Zen takes it back to |
| A folder, nested or not | A tab group, or a folder of pinned rows when Settings › Spaces & Pins › Folders in pinned rows is on. The import sheet offers to turn that on. |
| An open tab | An asleep tab at the end of its space's row |

Glance tabs, the empty placeholders Zen keeps in empty folders, live-folder items and non-web pages stay behind.
A page pinned twice in one space comes in once. Running the import again adds only what is missing.

Zen's bookmarks, history and saved passwords were already imported by upstream, through its Firefox reader.

`python3 Tests/zen_spaces.py --from "<a Zen profile folder>"` imports a copy of a real profile into a throwaway
test world and prints what came over. Your own browser data is never touched. On the Zen profile this was built
against, it brought 6 spaces, 2 new profiles, about 1,950 pins and 71 open tabs.

## Keeping up with upstream

The fork adds new files rather than editing upstream's. The Zen import lives in `Sources/Search/ImportZen.swift`. Its
tests are `Tests/SearchTests/ImportZenTests.swift` and `Tests/zen_spaces.py`. Upstream files carry only small hooks:

- `ImportArc.swift`: two optional fields on the sidebar model, and a fallback to Zen in the two functions that ask
  for Arc's sidebar;
- `Browser.swift`: in `takeArc`, profile names taken from the sidebar, and a space's open tabs added after its
  pinned ones;
- `ImportPanel.swift`: three strings that said "Arc" now say the browser's name;
- `Updater.swift`: two lines in `check` that hand a found release to `ManifoldUpdates.swift`;
- `build.sh`: the name people see, Manifold, in four lines, and the mark copied into the app; `Icon/icon.swift`: the
  mark from `Fork/mark.svg` when it is there;
- for the name and mark inside the app (`Brand.swift`): two lines in `Design.swift` for the mark, and about ten
  strings in `App.swift`, `WindowTitle.swift`, `Settings.swift` and `Welcome.swift`; one line in `Links.swift` for
  feedback, and two in `SettingsIndex.swift` that hide the install switch;
- for Manifold's defaults (`ManifoldDefaults.swift`): one line in `Store.swift` that registers them, and one in
  `Prefs.swift` for the pins' glyph, which can't be registered (a value there tells upstream the app ran before);
- `build.sh`: one plist key, NSUserActivityTypes, for Handoff (`Handoff.swift`), and five lines that sign with the
  Apple Development certificate when there is no Developer ID;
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
- for rows in folders sleeping (`FolderPinSleep.swift`): one condition in `awake(because:)` in `Sleep.swift`; its
  entry and switch beside the one above;
- for closing to a new tab (`CloseToNewTab.swift`): the line in `Browser.close` that picks the tab to land on; the
  setting in `SettingsIndex.swift` and `Settings.swift`;
- for the tinted greys (`TintedGreys.swift`): `SideBar.greys` in `Side.swift`, and 6 points under the top row;
- for full screen across profiles (`FullScreenProfiles.swift`): one call in `Browsers.bring` in `OneWindow.swift`;
  `SceneSlot.browser` and `Browsers.frames` in `Windows.swift` no longer private; `Lights.forget` in `Lights.swift`;
- for the picked tabs (`PickedActions.swift`): the items of the tab menu in `TabBar.swift` (`TabMenu`) call
  `…Picked` instead of the one-tab call, as do the pin items in `App.swift` and `Shortcuts.swift`, and the column's
  `land` and `folderLand` in `Side.swift`;
- for folders among the pinned rows (`PinOrder.swift`): a field on `PinFolder` and the level's walk in
  `PinFolders.swift`, `pinRowLines` and `movePin` in `BrowserPinFolders.swift`, and the heading carried in
  `Side.swift`; Zen's folded state in `ImportArc.swift`, `ImportZen.swift` and `PinFolders.swift`;
- for the column's mode (`SidebarModes.swift`): the top of the column in `Side.swift`;
- for where each extension runs (`ExtensionSites.swift`): in `Extensions.swift`, one line in `grantSites` that grants
  only the sites you allow, a `defer` at the top of `fence` that lays the never-list down after every grant, one line
  in `remove`, and one line in the toolbar button's menu (`ExtensionActions`); in `ExtensionsUI.swift`, the panel
  under each extension's line, its arrow, a Site Access… item and the summary in its detail; a find-only entry and
  its group in `SettingsIndex.swift`; test actions in `ForkBench.swift`;
- for native messaging hosts (`HostProcess.swift`): one line in `ExtensionNative.swift`, the type of HostPipe's
  `process`;
- for the Scholar reader and framed workers (`ScholarReader.swift`, `FramedWorkerKeepalive.swift`): in
  `ExtensionShims.swift`, one line in `prepare`, the keepalive added to the shim in `shim(for:)`, and `preparation`
  raised;
- for the row of spaces (`SpaceStrip.swift`): the foot of the column in `Side.swift` (the row in place of the
  space button and the badge, and the room it takes from pinned extensions), the space menu's Profile item in
  `Spaces.swift`, its switch in `SettingsIndex.swift` and `Settings.swift`, and one line in `Bench.swift` that
  hands the fork's own test actions to it.

The rename from Search to Manifold is the exception: it touches about 400 lines of upstream's files, and it is
kept as rules in `Fork/rebrand.py` rather than as edits. After a merge, the script settles every conflict where
our side is upstream's old line renamed, by taking upstream's new line and renaming it, and renames whatever new
lines upstream added. Conflicts that are more than the rename are left for a person.

To bring in upstream's changes, when Manifold says upstream released a new version:

```
git fetch upstream
git merge upstream/main               # stops if anything conflicts
python3 Fork/rebrand.py resolve       # settles the conflicts that are only the rename
python3 Fork/rebrand.py apply         # renames what upstream added
git status                            # what is left is a real conflict: fix it by hand
swift build && swift test && ./build.sh \
  && python3 Tests/space_strip.py && python3 Tests/shared_pages.py && python3 Tests/shared_pins.py \
  && python3 Tests/zen_spaces.py && python3 Tests/extension_sites.py && python3 Tests/extension_spaces.py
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
- An extension set to run when you click it gets WebKit's activeTab permission for as long as that is chosen, even
  when its manifest didn't ask for it, because WebKit only grants a clicked page to an extension holding it. A site
  given at run time through permissions.request is kept with On all sites and taken back by the other two choices.
- A worker that WebKit stops for another reason while one of its extension's pages is framed in a website's tab,
  such as a crash of its process, still can't start again until that tab is reloaded or closed.
- After you sign in from Scholar PDF Reader, the Scholar tab it opened stays open; in Chrome it closes itself.
- Handoff from the iPhone was built from Apple's documentation and checked as far as the app's own side goes. It
  has not been tried with a real iPhone yet.

## Releasing

`Fork/release.sh` builds with upstream's `build.sh` and renames the app to Manifold. It signs the app ad hoc,
packs a disk image and a ZIP, tags the commit and publishes a GitHub release. The tag is upstream's version plus
a counter, such as `v1.0.14-manifold.1`. `Fork/release.sh --dry-run` builds and packs into `build/manifold/`
without publishing anything.

The release keeps Search's bundle id and data folders, so it uses the settings, tabs and sign-ins of any Search
already on the Mac. Because it has no Team ID, upstream's updater never replaces it with upstream's Search.
