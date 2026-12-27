# Squad3 · develop-mt · protocol 162

Development happens on `main` for Windows x64, Anomaly 1.5.3 and GAMMA 0.9.5.1. Use the same build and mod set on the host and all peers. Keep the stable protocol 153 campaign separate. The root launcher follows published v1 releases. Start this build with `build\mt\Play-MT.cmd`. See [release policy](../RELEASING.md).

## Player launcher

Players need [Squad3.exe](https://github.com/DarkSunRise/gamma-squad3/releases/download/v2.0.0-beta.10/Squad3.exe). See [setup instructions](PLAY-MT.txt). For the tested sources, check out `v2.0.0-beta.10`. The launcher uses Windows PowerShell 5.1, the Windows .NET Framework and curl. [Dependencies.ps1](Dependencies.ps1) keeps Python and 7zr private to the installation. Microsoft runtime installers require valid publisher signatures and can prompt for UAC.

Maintainers can package a tested DX11-AVX stage from the repository root on Windows. Use the original [Slim](https://github.com/Riabkov/xray-monolith-xrRazom/releases/download/v1.5/xrRazom-1.5-Slim.zip) and [pinned source ZIP](https://codeload.github.com/Riabkov/xray-monolith-xrRazom/zip/626d741b8158306c595da129830ec9a41f2f2cfa).

```powershell
python -B mt/package.py build/mt/engine/_build/_stage xrRazom-1.5-Slim.zip xrRazom.zip build/player.zip build/mt/Game
powershell -NoProfile -ExecutionPolicy Bypass -File mt/launcher/Build.ps1 -Payload build/player.zip -Online build/Squad3-Online.zip -Output build/Squad3.exe
powershell -NoProfile -ExecutionPolicy Bypass -File tests/Test-MtLauncher.ps1 -Launcher build/Squad3.exe
```

The internal ZIP contains an allowlisted file set, runtime manifest and two MSDelta patches. Publish only the EXE and checksum. If the engine of the co-op game did not change, `python -B mt/refresh.py previous/player.zip build/player.zip` takes the checked deltas from the last release instead.

`Squad3-Online.zip` is the client of the online world, made in the [server fork](https://github.com/DarkSunRise/xray-monolith-xrRazom/tree/prototype/dedicated-server/tools/squad_server) by `provision.py GAME build/Squad3-Online --role player` without `--address`. The launcher unpacks it on the first **Играть онлайн** and after its own update, into `build\mt\Squad3-Online` beside the co-op game. The address and the name are kept in `.s3\online.txt`. The address is never built in: players paste it, or [the download page](../docs/index.html) puts it on the clipboard as `squad3:ADDRESS` when the link to the page ends in `#ADDRESS`. Installers verify both engine downloads and all 465 restored files. Packaging compares the staged files with a clean prepared Game to identify the 448 files that take priority over GAMMA. The installer preserves GAMMA's graphics archive cache for the optional grass shaders. To test the same backend without a GUI, use `Start-Process .\build\Squad3.exe -ArgumentList '--install D:\S3Test --gamma D:\GAMMA' -Wait -PassThru`. Omit `--gamma D:\GAMMA` to download the whole base. Use a new folder. Logs are in `.s3\setup.log`.

The launcher polls published GitHub releases matching `v2.X.Y` or `v2.X.Y-beta.N`. It checks the fixed asset URL, size and API SHA-256 before handing off to the downloaded EXE. Compatible releases download one launcher and reuse validated local archives. [update.py](update.py) replaces changed managed files, backing up old versions under `build\mt\backups`. It leaves appdata, peer saves, MCM settings and shared resource links intact. A failed verification after replacement restores the files from the transaction. Updates assume the same GAMMA profile and overlay hashes. Changes to base dependencies, removed files or protocol require an explicit migration or a separate release channel. Keep incompatible builds outside v2. Rebuilds can differ in timestamps and hashes.

## Reproduce the build

Use a short checkout path without spaces on NTFS. Install Git for Windows, Python 3.11 or newer, [7-Zip](https://www.7-zip.org/), and VS 2026 or its Build Tools with Desktop C++, MSVC v145 and Windows SDK 10.0.26100.0. The reference machine uses MSVC 14.52.37025. Obtain [Steamworks SDK 1.64 from Valve](https://partner.steamgames.com/downloads/list) and keep the original ZIP outside the repository. SDK 1.65 has a different networking interface.

Run from PowerShell. For ongoing development clone the default branch. The [original tested snapshot](https://github.com/DarkSunRise/gamma-squad3/tree/mt-626d741-squad3.1) predates the move of the development plugin to `mt/coop`. To reproduce that baseline, add `--branch mt-626d741-squad3.1` to the clone command.

```powershell
git clone https://github.com/DarkSunRise/gamma-squad3.git D:\S3
Set-Location D:\S3
git switch -c my-mt-work
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Build.ps1 -Sdk D:\SDK\steamworks_sdk_164.zip
```

The script downloads the locked xrRazom commit, initializes Optick, applies [the SDK patch](steamworks164.patch), verifies xAGNA and stages DX11-AVX under `build\mt\engine\_build\_stage`. The two type fixes concern ODE's signed int8 and the Steam networking callback. Only GameNetworkingSockets.dll comes from the checked 1.5 Slim ZIP. You can pass the original archive via `-Slim D:\SDK\xrRazom-1.5-Slim.zip`. Rebuilding verifies the source against the pinned tree plus this patch using a temporary Git index. Intentional engine changes require updating that check and the patch. Give incompatible experiments a new build identifier.

### Prepare GAMMA

Choose **one** source. With an existing matching GAMMA installation, specify the directory containing `Anomaly`, `MO2` and either `cache` or `.squad3\cache`. Keep the two original graphics archives listed in [lock.json](lock.json). Close the game and MO2 first.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Prepare.ps1 -GammaRoot D:\Squad3
```

For a new base, the following command invokes the pinned GAMMA CLI, checks Microsoft runtimes, installs missing runtimes and downloads the mod data into `build\mt\Base`. Allow 170 GiB for installation plus space for the compiler, sources and build. Downloads depend on the availability of the authors' mirrors.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Prepare.ps1 -InstallBase
```

Preparation creates a new, flattened `build\mt\Game`. The enabled order comes from [profile/modlist.txt](../profile/modlist.txt), excluding the two old Squad3/xrRazom entries. The plugin and locale files come from [mt/coop](coop). Three checked deltas reconstruct the default MCM settings, technician repair and dialogue changes. The engine scripts, xAGNA and GAMMA-specific positioning fixes come from the new stage. GAMMA's normal SSS 24 files provide the menu, postprocess and six after-upscaling shaders. The grass option comes from **Atmospherics 2.69 Hotfix 1**, since the earlier [PR 166](https://github.com/Riabkov/xray-monolith-xrRazom/pull/166) files referenced a missing grass constant with this archive.

The default uses NTFS hard links for heavy resources and db archives. Treat those files as read-only. Editing their contents in place changes the source installation too. Use `-CopyAssets` for independent files or different volumes. Scripts, configuration, saves and shader caches are separate. Existing games are never refreshed in place. Keep your saves and use a new checkout for another baseline.

### Test without a live campaign

Run these commands from the repository root. The optional second copy uses hard links unless you add `--copy`. Create it **before** enabling QA. QA temporarily installs the development runner, saves the game settings and uses separate `qa-*` save roots. Keep normal play closed during QA.

```powershell
python mt/prepare.py verify
python mt/prepare.py peer
python mt/prepare.py qa
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Test.ps1 -Role render
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Test.ps1 -Role field
```

For loopback, start the first command in one terminal, then the second in another about 15 seconds later. Wait for both to exit. If a timeout occurs, close the test processes before cleanup.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Test.ps1 -Role host
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Test.ps1 -Role peer
```

For the [combat test](combat.lua), start another pair the same way after the previous processes have exited. Run only on a disposable character. The host clears nearby hostile squads from the test campaign and spawns one opponent at a time. Both roles must report PASS.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Test.ps1 -Role combat-host
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Test.ps1 -Role combat-peer
```

In the default run the guest sends a small scripted hit to each enemy through its local mirror. The host checks target IDs and GAMMA hit attribution. The guest measures actual HP loss inside GAMMA's damage handler for that exact enemy, since the handler consumes hit power. Add `-Passive` to **both** commands for a separate encounter in which the guest moves in front of a bandit without attacking. Neither mode forces a target. Sight lines, intervening NPCs and weapon choice can change results. Review both logs and the guest screenshots on failure.

### Campaign checks

Use the same two QA profiles. With the game closed, refresh an older test runner with `python mt/prepare.py clean-qa` and `python mt/prepare.py qa`. In two PowerShell terminals, run the host first and start the peer about 15 seconds later. Wait for both to exit before selecting another scenario.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Test.ps1 -Role host -Scenario save
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\Test.ps1 -Role peer -Scenario save
```

Replace `save` on both lines for each subsequent pair. The `resume` pair depends on the preceding `save` pair. All other scenarios use fresh characters.

| Scenario | What it exercises |
|---|---|
| `save` | Give each player different progress and PM wear. Write reference values outside the save and save the host world as `s3_cold`. Verify that the world and peer files are fresh. |
| `resume` | Start new processes, reload that world and compare each player's cash, rank, reputation, level, pistol count, condition, part name and wear. Keep the two QA logs folders and LAN identities between runs. |
| `quest` | Sidorovich's six-patch order. Pass one item to a teammate and check shared completion, consumption and one real payment per wallet. The offer and turn-in use the game's task API. |
| `travel` | Group ChangeLevel calls from Cordon to Garbage and back. Verify money, item counts, proximity and both completion markers across Lua VM resets. |
| `trade` | Pick up, gift and race for the same item on one PC. Check server ownership and individual counts. |
| `rescue` | Observe a weakened guest, a hostile dog and the native rescue hold. A separate scripted hit sequence tests the death backpack. |

### Five local players

After closing all other game processes, prepare the five disposable `Group0` through `Group4` installations once on NTFS. These use hard links for heavy resources, separate profiles and identities, reduced graphics settings and loopback port 28747. Each process runs [gamma-smoke.lua](gamma-smoke.lua). The launcher staggers starts and checks memory before launching each instance. If a launch fails, close its remaining QA processes before retrying.

```powershell
python -B mt/group.py
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\group.ps1 -CheckOnly
powershell -NoProfile -ExecutionPolicy Bypass -File .\mt\group.ps1
```

The Group directories have their own test runners. Keep them out of normal play and release archives. The following cleanup only applies to Game and Peer.

### Cleanup

After the tests, including any failed runs, restore the normal game settings and remove the test runner.

```powershell
python mt/prepare.py clean-qa
python mt/prepare.py verify
```

The render test checks the menu after Apply and two world frames. The field test exercises manual saving on base, in the field and on return. The network test checks the preset, technician billing, scripted death and distinct backpacks verified by the host. It uses 127.0.0.1 and port 28746. See the [MT release checklist](RELEASE-CHECKLIST.md) for remaining tests. Logs can contain local paths and Steam IDs. Keep them private.

## Reference run for mt-626d741-squad3.1

The DX11-AVX build used a clean xrRazom checkout and an existing GAMMA base via `-GammaRoot`. The full mirror download via `-InstallBase` was not repeated for this tag. The host passed 21 checks and the peer passed 18 on the same PC. The menu after Apply, two Cordon frames and both network screenshots each passed the 48-tile image check.

The field test passed all four checks. The save callback allowed manual saving at the starting base, rejected it 124 metres away and allowed it again on return.

MSBuild reported 0 errors and 827 warnings. One to investigate separately is C4789 in [jcapimin.c](https://github.com/Riabkov/xray-monolith-xrRazom/blob/626d741b8158306c595da129830ec9a41f2f2cfa/sdk/include/jpeg/jcapimin.c#L51). MSVC reports a 520-byte write for a 504-byte buffer in the JPEG encoder. These tests use PNG and do not establish whether the JPEG path is affected at runtime.

## Source revisions

| Component | Pinned input |
|---|---|
| Squad3 baseline | [2b978c7112e93847c97156ac895576fb6926e932](https://github.com/DarkSunRise/gamma-squad3/commit/2b978c7112e93847c97156ac895576fb6926e932) |
| xrRazom | [626d741b8158306c595da129830ec9a41f2f2cfa](https://github.com/Riabkov/xray-monolith-xrRazom/commit/626d741b8158306c595da129830ec9a41f2f2cfa) |
| Optick | [8abd28dee1a4034c973a3d32cd1777118e72df7e](https://github.com/bombomby/optick/commit/8abd28dee1a4034c973a3d32cd1777118e72df7e) |
| xAGNA | [1e224207369ddfd5e156f42855ac506d6612c8a3](https://github.com/chemzs-stalker/xAGNA/commit/1e224207369ddfd5e156f42855ac506d6612c8a3) |
| GAMMA | [91ad3917ee9d13ddc43e734fc85c4c895206ad21](https://github.com/Grokitach/Stalker_GAMMA/commit/91ad3917ee9d13ddc43e734fc85c4c895206ad21) |
| GAMMA CLI 1.52.0 | [b8d08f11aeb4ad6122e0f2583265e3f880438444](https://github.com/FaithBeam/stalker-gamma-cli/commit/b8d08f11aeb4ad6122e0f2583265e3f880438444) |

[versions.json](../versions.json) also pins gamma_setup, gamma_large_files_v2, teivaz_anomaly_gunslinger, the CLI archive, mod lists and deltas. [lock.json](lock.json) pins that manifest and the MT inputs. The build reproduces source versions and checks selected assets. Compiler and linker versions can produce different executable hashes. An existing GAMMA folder can also contain unrelated local edits.

## AI warning on this revision

The [xrRazom rule](https://github.com/Riabkov/xray-monolith-xrRazom/blob/626d741b8158306c595da129830ec9a41f2f2cfa/xrRazom/gamedata/configs/xrr_rewrites/xrr_gamma_ai.ltx#L52-L59) searches for a host-only hit check in `schemes_ai_gamma.script`. The pinned file resets `verification_npc[npc:id()]` without checking the attacker's ID. Its only other occurrence is the table declaration. The failed text substitution therefore leaves no host-only check in that callback. Separately, Useful Idiots supplies a zero-argument `scheme_cover` returning false. [xrRazom intentionally skips that stub](https://github.com/Riabkov/xray-monolith-xrRazom/blob/626d741b8158306c595da129830ec9a41f2f2cfa/xrRazom/gamedata/scripts/mod_patches/xrr_patch_ai_rework.script#L16-L21). Other AI functions can still react to players. These observations are specific to the two file hashes checked by `prepare.py verify`. Reinspect both when changing GAMMA.
