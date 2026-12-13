# Proc

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-2F5FE3?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/msdosconsole/proc/releases/download/v1.0.3/Proc-1.0.3-macOS-universal.zip)

[Русский](README.md)

Proc is an open-source utility from codewright.cc for viewing and quitting processes. It supports macOS 14 and later on Apple Silicon and Intel, with English and Russian interfaces.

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

Open Proc, choose **Edit Widgets** on the desktop, and look for Proc. **Quit All** opens the app and requests a normal quit for eligible processes while respecting your exclusions. **Force Quit…** opens the target list for confirmation.

## Build and test

Open `Proc.xcodeproj` in Xcode 27 or later, select the **Proc** scheme, and click **Run**. To test the interactive widget, select your development team in **Signing & Capabilities** for both the app and widget. If you need your own bundle identifiers, set the app ID and the matching widget ID in `project.yml`, then run `xcodegen generate`.

To make a universal build for local testing:

```sh
xcodebuild -scheme Proc -configuration Release -destination 'generic/platform=macOS' \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- build
```

`Tests/smoke.sh` starts temporary processes to test discovery, stale PID protection, exclusions, normal and forced quits, and the widget command before the app loads its process list. The tests only act on their own processes.

## Distributing your own builds

This section is for developers distributing a build they made. Developer ID identifies the signer, and notarization lets Gatekeeper verify the build at first launch. In Xcode, use **Product → Archive → Distribute App → Developer ID**. Hardened Runtime is already enabled for the app and widget. To install the ZIP above, follow the first-launch steps. [Apple developer documentation](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

The Mac App Store requires App Sandbox, which restricts quitting other apps. Proc’s full build relies on this capability for normal and forced quits. [App Review guideline 2.4.5](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility) [App Sandbox restrictions](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox)

## License

[MIT](LICENSE).
