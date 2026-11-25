# Manifold

Manifold is a fork of Search, a WebKit browser for the Mac. Read `Fork/README.md` first: its Philosophy section
says why the fork exists and how it should change, and the rest says what the fork adds and where it hooks into
upstream's code. What follows is how to work here, in the order of that philosophy.

## Fast and efficient first

- Work must grow with what is on screen or what changed, never with every tab, space or pin. Think of a space of
  1,700 tabs and 10 extensions when you touch the column, sleep, extensions or sync.
- A change that could cost time or memory is measured before and after, on the hidden probes
  (`Tests/many_tabs.py`, `Tests/extension_spaces.py --measure` and `--steady`), and the numbers go in the commit.

## Change as little of upstream's code as possible

- Fork code goes in new files under `Sources/Search/`. An upstream file gets a one-line hook marked `// Manifold`,
  and the hook is listed in `Fork/README.md` › Keeping up with upstream.
- Before building something, check whether upstream already has it (`git fetch upstream`, then grep
  `upstream/main`). When upstream comes to do what a fork feature does, take upstream's and keep on top only what it
  lacks.
- Don't delete upstream features: switch them off with a default. `Fork/README.md` › Candidates to drop lists them.
- Merging upstream follows `Fork/README.md` › Keeping up with upstream (`Fork/rebrand.py resolve` first). After a
  merge, compare each fork feature with upstream's code again.

## Defaults are the owner's

- Every commit runs `Fork/hooks/pre-commit`, which writes the owner's current settings into
  `Sources/Search/ManifoldOwnerDefaults.swift` (`Fork/owner-defaults.py`). Turn the hook on once with
  `git config core.hooksPath Fork/hooks`. Never edit that file by hand. The repository is public: if a new setting
  holds anything personal, add it to the script's `DENY`.

## Safety

- Never quit, kill or relaunch the owner's running `/Applications/Manifold.app`, and never write to its data in
  `~/Library/Application Support/Manifold` or its settings domain `io.szero.manifold` (reading is fine).
- Tests run in hidden probes with worlds of their own (`Tests/split_view.py`). Run them from this checkout only
  while no Manifold runs from `build/`.
- To install a build, `Fork/install.sh` swaps it into `/Applications` without quitting the running app. Only when
  the owner asks.

## Commits

- Commit only when asked, in logical commits, with no `Co-Authored-By` trailer and no "Generated with" line.
- Writing (README, comments, commit messages) follows the owner's style: plain words, short sentences, say why
  before what, explain a term before using it.
