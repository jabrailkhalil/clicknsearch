<div align="center">
  <h1>Click’n’Search</h1>
  <a href="https://github.com/jabrailkhalil/clicknsearch/actions/workflows/windows.yml"><img src="https://github.com/jabrailkhalil/clicknsearch/actions/workflows/windows.yml/badge.svg" alt="Windows checks"></a>
  <p><strong>Find a file, jump to its folder or launch an app from one Windows search box.</strong></p>
  <p>Windows 11 x64 &nbsp;·&nbsp; Single EXE &nbsp;·&nbsp; Local index &nbsp;·&nbsp; Six languages</p>
  <p><a href="#build-and-run">Build and run</a> &nbsp;·&nbsp; <a href="#search-recipes">Search recipes</a> &nbsp;·&nbsp; <a href="README.ru.md">Русский</a> &nbsp;·&nbsp; <a href="https://github.com/jabrailkhalil/clicknwin">cliknwin</a></p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/search-dark.png">
    <img alt="Three PDFs found by name in a sample Studio folder" src="docs/search-light.png" width="760">
  </picture>
</div>

Type `*.pdf`, narrow the search to a project folder and press **Enter** to reveal a match in File Explorer. Looking for a program? Filter by **Apps**, type its name and press **Enter** to open it.

[Click’n’Search](https://github.com/jabrailkhalil/clicknsearch) is the independent edition of the search tool in [cliknwin](https://github.com/jabrailkhalil/clicknwin). The search engine, interface, translations and artwork are included here. It runs without a separate service, installer or account.

## Windows download

For [v0.23.0](https://github.com/jabrailkhalil/clicknsearch/releases/tag/v0.23.0), download `ClickNSearch-windows-x64.zip` and `ClickNSearch-windows-x64.zip.sha256`. Compare the output of `Get-FileHash .\ClickNSearch-windows-x64.zip -Algorithm SHA256` with the checksum in the second file. If they match, extract the archive and open `ClickNSearch.exe`.

The Windows preview workflow uses a temporary self-signed Authenticode certificate. Windows may show an unknown publisher warning. **Do not install the certificate or add it to a trust store.** A self-signed signature does not establish a trusted publisher.

## Build and run

Use 64-bit Windows PowerShell 5.1 on Windows 11 x64 with .NET Framework 4.8 or later. Open the repository folder in PowerShell and run the following commands.

```powershell
.\Build.ps1
.\build\ClickNSearch.exe
```

The script uses the .NET Framework compiler, WPF and Windows metadata installed on the PC. It does not download tools or packages. The output is a single unsigned `ClickNSearch.exe`. To build in a different folder, pass `-Destination` to `Build.ps1`.

**Keep it one click away.** Move the executable to its permanent folder first. Choose **Desktop shortcut** to add it to your desktop. **Pin to taskbar** creates a Start menu shortcut and asks Windows to pin it. If the Windows prompt is unavailable, Search reveals the shortcut in Explorer for manual pinning.

## Search recipes

| Type this | Find |
| --- | --- |
| `report budget` | Names containing both words, in any order |
| `"annual report" !draft` | The phrase “annual report” with draft names excluded |
| `*.pdf` | Files ending in `.pdf`, including uppercase variants |
| `"!test.iso"` | Names containing the literal text `!test.iso`, including the exclamation mark |
| `photo-?.jpg` | One Unicode code point, such as the rocket in `photo-🚀.jpg` |
| `photo-??.jpg` | Names with exactly two characters between `photo-` and `.jpg` |
| `ext:docx;pdf !archive` | Word documents and PDFs whose names omit “archive” |
| `Design\20??\*.png` | PNG files under a matching year folder inside Design |
| `"D:\My Files\*.pdf" !draft` | PDF names under an absolute path that contains spaces |

Use **All**, **Files**, **Folders** or **Apps** to narrow results. The drive menu selects a single drive or folder. With an empty query, choose **Files** to see file types and common folders. The **Apps** filter searches names registered with Windows, so a portable executable may appear only under **Files**.

| Shortcut | Action |
| --- | --- |
| **Ctrl+F** | Select the query |
| **Ctrl+Shift+F** | Toggle compact mode and the filter bar |
| **Ctrl+T** | Keep the search window on top or return to normal |
| **↑** / **↓** | Move through results |
| **Enter** | Reveal a file or folder in Explorer, or open the selected application |
| **Ctrl+C** | Copy the result path when no query text is selected |
| **F5** | Refresh the index or the app list |
| **Esc** | Clear the query, dismiss open choices, then close the window |

## How indexing works

The first launch starts with ready, fixed local drives. You can type while the scan runs. Search matches **names and paths**. It does not read document text, upload queries or save search history. File searches show up to 200 rows and report the full match count. Narrow the scope or add another term to see more relevant matches.

- **Normal use** reads directory metadata and listens for changes. Choose a smaller folder to reduce initial work and memory use.
- **NTFS** can use the Master File Table and the existing USN change journal when an elevated process can read a whole fixed volume. The app starts with your existing permissions. It never creates a journal or requests elevation to search.
- **Coverage** depends on drive access. Unreadable locations, reparse points, offline placeholders and network paths can be skipped. Hover over the status for details. Press **F5** if live updates are unavailable.

The standalone process keeps its index in memory until you close it. It follows the Windows display language and app theme at startup. Optional UTF-8 text files in `%LOCALAPPDATA%\clicknsearch` override these defaults.

| File | One value |
| --- | --- |
| `language.txt` | `system`, `en`, `ru`, `zh`, `de`, `fr` or `es` |
| `theme.txt` | `system`, `dark` or `light` |
| `search-layout.txt` | `compact` or `full` |

Put an empty `portable.txt` beside the executable to use a sibling `Data` folder instead. Shortcut icons also live in that preferences folder. Shortcuts and pins requested from Windows remain outside it.

### Alongside cliknwin

The standalone executable accepts `--find` and `--pin-search`. Launching it again reuses a compatible search window in the same folder and Windows account. Copies in different folders run independently. Keep `ClickNSearch.exe` in its own folder, separate from the suite’s `cliknwin.Search.exe`.

## Verify the build

From the project folder, run each check in a fresh 64-bit Windows PowerShell process. Use a local test directory. The UI check needs a signed-in Windows desktop.

```powershell
powershell.exe -NoProfile -File .\Checks\Test-Search.ps1
powershell.exe -NoProfile -File .\Checks\Test-UI.ps1
```

Both scripts accept `-Exe` for a custom build and `-Work` for a scratch directory. The default scratch directory is the Windows temporary folder.

- [Engine checks](Checks/Test-Search.ps1) exercise the compiled app with synthetic files, Unicode, path boundaries, cancellation and live moves. [Additional tests](Checks/EngineTests.cs) compare wildcard matches to a regular expression oracle and validate sample NTFS records and journal cursors in memory.
- [UI checks](Checks/Test-UI.ps1) render real WPF windows on a private desktop and save screenshots in a new scratch folder. They exercise six languages, right-to-left layout, both themes, keyboard navigation, menus at screen edges, temporary shortcuts and isolated single-window activation. They do not pin anything or launch a user application.

The fixtures do not test physical-volume MFT reads, a live USN journal, a Windows pin confirmation, physical multi-monitor DPI changes or third-party app launches. The sample screenshots above come from the UI check.

### Optional desktop check

To investigate repeated app-list refreshes, run this check in a fresh Windows PowerShell process with a populated Start menu.

```powershell
powershell.exe -STA -NoProfile -File .\Checks\Test-AppCatalogMemory.ps1 -Exe .\build\ClickNSearch.exe
```

The check reads registered apps, verifies early cancellation, then measures retained managed memory and elapsed time over repeated scans. It reports aggregate results and never launches a listed app. Keep the list of installed apps stable during the check. For comparisons, use the same machine and Windows account. This test measures application discovery only.

## Maintain the shared code

`Source/Shared` is a checked-in snapshot. `Source/Sources.psd1` lists the shared modules and standalone adapters. The internal `Clicknwin` namespace is intentional. Building and testing this repository require no other checkout.

To compare against an existing cliknwin checkout, supply its root directory. Omit `-Check` only when you want to update the shared files.

```powershell
.\Tools\Sync-FromClickNWin.ps1 -Checkout C:\src\clicknwin -Check
.\Tools\Sync-FromClickNWin.ps1 -Checkout C:\src\clicknwin
```

The sync script copies only the listed C# files, theme and search icon. It extracts the referenced translations from the larger dictionaries. It leaves local adapters and the parent checkout unchanged. Review the diff, rebuild and rerun both checks. Coordinate changes to the shell identity and activation protocol with the parent project.

## Credits and source terms

Created by [jabrailkhalil](https://github.com/jabrailkhalil). See [source provenance and component notices](THIRD_PARTY.md) for the status of the code, artwork and Windows dependencies.
