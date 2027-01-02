# T3 Usage Monitor Widget

Today's usage and your limits per provider, always visible in the sidebar of [T3 Code](https://github.com/pingdotgg/t3code). For Windows and Mac.

| Dark | Light |
| --- | --- |
| ![Dark](screenshots/card-dark.png) | ![Light](screenshots/card-light.png) |

*Example data.* Click a percentage to switch between the percentage, the time until reset and the weekly limit. The striped part of a bar is a forecast: it runs to where you end up at the reset if you keep this pace. A warning such as "runs out › 5h → 15:15" appears when a limit would run out well before its reset.

## Install

You only need T3 Code Desktop, version 0.1.18 or newer. The installer downloads about 11 MB and uses about 34 MB of disk space.

**[Download the latest version](../../releases/latest)**

### Windows

1. Open `T3-Usage-Monitor-Widget-Setup.exe`. Windows may warn you because the app is not signed: choose **More info → Run anyway**.
2. Choose a folder and click **Install**.
3. In T3 Code, press **Alt**, choose **View → Use Custom Frontend…**, paste the copied path and choose **Trust and Use**.

### Mac (macOS 13 or newer)

1. Open `T3-Usage-Monitor-Widget.dmg`, drag the app to **Applications** and open it.
2. macOS blocks it the first time because the app is not notarized by Apple. Go to **System Settings → Privacy & Security** and choose **Open Anyway**.
3. Click **Install**.
4. In T3 Code, choose **View → Use Custom Frontend…**, paste the copied path and choose **Trust and Use**.

## Updates

Every 15 minutes the widget checks whether T3 Code was updated, and then downloads the matching card. T3 Code reloads its window afterwards. If there is no card for a new version yet, the previous one stays. GitHub builds the card for new stable versions and the latest nightlies.

## Disk space

T3 Code can only load a complete interface, not a single extra part. The widget therefore downloads just the files that the card changes and takes the rest from the T3 Code installation on your computer. The largest files are shared with T3 Code and take no extra space; the others are stored compressed.

- File Explorer and Finder count the shared files too, so they show about 160 MB.
- Sharing only works when the widget is on the same drive as T3 Code. On another drive it uses about 120 MB.
- After a T3 Code update, the old shared files take up to 87 MB until the widget has updated as well.

## Uninstall

First choose **View → Restore Bundled Frontend** in T3 Code.

- **Windows:** Settings → Apps → T3 Usage Monitor Widget → Uninstall.
- **Mac:** open the app, click **Uninstall** and move the app to the Trash.

## Security

A custom frontend runs with T3 Code's permissions: it can read your conversations and run commands. Only install it if you trust its maker. The widget itself does not send any data elsewhere. GitHub Actions builds everything in public from the code in this repository.

## For developers

| Folder | Contents |
| --- | --- |
| `card/` | The card, and the script that adds it to T3 Code |
| `scripts/` | Builds the frontend for one T3 Code version |
| `tests/` | Clicks through the card in a browser |
| `windows/`, `mac/` | The installers and their tests |

A change in `card/` on `main` is built automatically and reaches everyone who has the widget. If a build fails, GitHub opens an issue. Close that issue to try again.

## License

[MIT](LICENSE). Based on [t3-usage-card](https://github.com/augiefra/t3-usage-card) by Eric Cologni. Not affiliated with T3 Tools.
