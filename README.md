# TheSlopMachine's Scoop bucket

Automatically updated [Scoop](https://scoop.sh) bucket.

## Usage

```powershell
scoop bucket add slop https://github.com/TheSlopMachine/scoop-bucket
scoop install <app>
```

## Apps

| App | Description | Upstream |
|---|---|---|
| `brave` | Privacy-focused Chromium browser with portable profile persistence | [brave/brave-browser](https://github.com/brave/brave-browser) |
| `chrome` | Google Chrome for Testing distributed as a portable ZIP | [Google Chrome for Testing](https://googlechromelabs.github.io/chrome-for-testing/) |
| `chromium` | Open-source Chromium browser snapshot with portable profile persistence | [Chromium](https://www.chromium.org/) |
| `clank` | Minimal CLI AI agent for the terminal (any OpenAI-compatible API) | [duckyouryan/clank](https://github.com/duckyouryan/clank) |
| `contextmenueditor` | Native Windows tool for editing Explorer's right-click menu entries | [TheSlopMachine/ContextMenuEditor](https://github.com/TheSlopMachine/ContextMenuEditor) |
| `fileassocmanager` | Native Windows tool to batch-set default apps for ~440 file formats (Windows 10/11) | [TheSlopMachine/FileAssocManager](https://github.com/TheSlopMachine/FileAssocManager) |
| `firefox` | Privacy-focused web browser with portable profile persistence | [mozilla-firefox](https://www.mozilla.org/firefox/) |
| `freesmlauncher` | Prism Launcher fork with offline and Ely.by account support | [FreesmTeam/FreesmLauncher](https://github.com/FreesmTeam/FreesmLauncher) |
| `imageviewer` | Simple, cross-platform Qt image viewer inspired by GPicView | [AlienCowEatCake/ImageViewer](https://github.com/AlienCowEatCake/ImageViewer) |
| `killerpdf` | Free and open-source PDF editor for Windows with a built-in PDF 2.0 engine | [SteveTheKiller/KillerPDF](https://github.com/SteveTheKiller/KillerPDF) |
| `opera` | Opera web browser with portable profile persistence | [Opera](https://www.opera.com/) |
| `opera-gx` | Opera GX gaming browser with portable profile persistence | [Opera GX](https://www.opera.com/gx) |
| `paexec` | PsExec-compatible remote program execution utility (freely redistributable) | [poweradminllc/PAExec](https://github.com/poweradminllc/PAExec) |
| `pineconemc` | Prism Launcher fork with Ely.by support (discontinued; see `freesmlauncher`) | [ElyPrismLauncher/Launcher](https://github.com/ElyPrismLauncher/Launcher) |
| `thorium` | Fast Chromium fork with portable profile persistence | [Alex313031/Thorium-Win](https://github.com/Alex313031/Thorium-Win) |
| `thorium-avx` | Fast Chromium fork compiled with AVX support and portable profile persistence | [Alex313031/Thorium-Win](https://github.com/Alex313031/Thorium-Win) |
| `vivaldi` | Customizable Chromium-based web browser with portable profile persistence | [Vivaldi](https://vivaldi.com/) |
| `waterfox` | Privacy-focused Firefox-based browser with portable profile persistence | [BrowserWorks/Waterfox](https://github.com/BrowserWorks/Waterfox) |
| `workshopdl` | Standalone Steam Workshop downloader GUI (1000+ games, collections) | [imwaitingnow/WorkshopDL](https://github.com/imwaitingnow/WorkshopDL) |
| `zen-browser` | Privacy-focused Firefox-based web browser with vertical tabs and portable profile persistence | [zen-browser/desktop](https://github.com/zen-browser/desktop) |

Apps update automatically when their upstream projects publish new releases.

## Default browser registration

Browsers installed from this bucket automatically register themselves per-user (`HKCU`, no administrator rights required) as `<Name> (Scoop)` entries on `scoop install` and unregister on `scoop uninstall`. Each registration points to Scoop's `current` executable path and includes the browser's persisted `$persist_dir\profile` flags, so links and files opened through Windows use your Scoop profile instead of a bare browser EXE.

To register already-installed browsers or manage registrations manually:

```powershell
# Register all supported browsers currently installed in Scoop
.\scripts\Register-Browser.ps1 -All

# Register or unregister a single browser
.\scripts\Register-Browser.ps1 -AppId chromium
.\scripts\Register-Browser.ps1 -Unregister -AppId chromium

# Remove all Scoop browser registrations
.\scripts\Register-Browser.ps1 -Unregister -All

# Show install status, registration status, and registered open commands
.\scripts\Register-Browser.ps1 -List
```

Windows 10/11 protects `UserChoice` with a hash, so registration never changes your active default browser automatically. Pick the `<Name> (Scoop)` entry in **Settings → Apps → Default apps** (avoid using each browser's built-in "Set as default" button, which registers the plain EXE without the Scoop profile flags).
