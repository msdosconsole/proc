# Proc

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-2F5FE3?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/msdosconsole/proc/releases/download/v1.0.4/Proc-1.0.4-macOS-universal.zip)

[Русский](README.md)

Proc is an open-source utility from codewright.cc for viewing and quitting processes. It supports macOS 14 and later on Apple Silicon and Intel, with English and Russian interfaces.

![Proc's process list and CPU graph with sample data](docs/media/proc-en.png)

<details>
<summary>See how to quit processes in batches with exclusions (GIF)</summary>

![Proc quits seven sample processes and keeps Focus Timer running](docs/media/proc-en.gif)

</details>

## First launch

1. Unzip the download, move **Proc** to **Applications**, and try opening it.
2. If macOS blocks the app because it cannot verify the developer, open **System Settings → Privacy & Security**.
3. Click **Open Anyway** next to the message about Proc and confirm. [Apple Support](https://support.apple.com/en-us/102445)

Proc uses your macOS language by default. To change it for this app, open **System Settings → General → Language & Region → Applications**, select Proc, and reopen it. [Change an app’s language](https://support.apple.com/guide/mac-help/change-the-system-language-mh26684/mac)

## Using Proc

- Use the sidebar to view all processes, application processes, standalone processes, or exclusions. Press ⌘F to search by name or PID. Click a column header to sort.
- The **Process CPU** graph shows combined CPU usage for the processes Proc monitors. One fully occupied core equals 100%. The first reading requires two samples.
- Hold ⌘ or ⇧ to select multiple rows. **Quit Selected** sends a quit request to the selection. **Quit All…** shows eligible processes from the full list, including those outside the current search or filter, and applies your exclusions.
- Add exclusions through **Actions** or the row’s context menu. Proc saves each exclusion by app bundle ID or executable path. To remove an exclusion for a process that has already quit, open **Exclusions → Manage…**.
- Force quitting always asks you to review the target list first. The report shows which processes remain and which executables appear to have relaunched.
- A lock marks processes you can inspect. Proc hides processes from macOS system directories. Third-party commands such as those installed with Homebrew can still appear.

## Widget

Open Proc, choose **Edit Widgets** on the desktop, and look for Proc. In the GitHub build, **Quit All…** shows the processes eligible to quit and skips your exclusions. Click **Quit** to send a normal quit request. **Force Quit…** shows the list for confirmation before force quitting.

## Build and test

Open `Proc.xcodeproj` in Xcode 27 or later, select the **Proc** scheme, and click **Run**. To test the interactive widget, select your development team in **Signing & Capabilities** for both the app and widget. If you need your own bundle identifiers, set the app ID and the matching widget ID in `project.yml`, then run `xcodegen generate`.

To make a universal build for local testing:

```sh
xcodebuild -scheme Proc -configuration Release -destination 'generic/platform=macOS' \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- build
```

`Tests/smoke.sh` starts temporary processes to test discovery, stale PID protection, exclusions, normal and forced quits, and the widget command before the app loads its process list. The tests only act on their own processes.

## License

[MIT](LICENSE).
