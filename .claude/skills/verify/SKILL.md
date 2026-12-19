---
name: verify
description: Look at the changed screen in demo mode before merging a change the user will see. Use after the build checks pass and before merging a visible change.
---

A green build only proves the code compiles. For any change the user will see, look at the real screen before merging.

1. Pick what you changed. Mac / Apple TV: no cloud screenshots (use `scripts/tv-screens.sh` on Sunny's Mac via Remote Control,
   one Apple build at a time) or say "not device-tested". iPhone/iPad: `gh workflow run ios-screens.yml --ref <your branch>`.
   Android (phone and TV): `gh workflow run screenshots.yml --ref <your branch>`.
2. Wait for the run (`gh run list --workflow <file> --branch <your branch>`; iPhone ~10 min, Android ~20 min). Don't start it
   twice, and don't run it for text-only or non-visual changes.
3. The pictures are saved on a branch that every run overwrites, so look promptly: iPhone → branch `screenshots`
   (`home`, `sport`, `game`, `epg`, `settings` for iPhone and iPad); Android → branch `tipofftv-screenshots` (`phone/` and `tv/`).
   `git fetch origin <branch> && git checkout origin/<branch> -- <file>` into a scratch folder outside the repo, then Read the PNGs.
4. Check the screen you changed (and one neighbour). Things that went wrong before: cut-off text, dark panels, wrong spacing, missing rows.
5. In your report say which screens you looked at, or that the change is "not device-tested". Fix what you see before merging.

Demo login on any build: server, username and password all `demo`. Apple builds also take `-demo -screen home|sport|game|epg|settings`.
