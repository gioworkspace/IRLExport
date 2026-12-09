# From Windows to your iPhone, step by step

No Mac, no Git and no paid accounts are needed. Total time the first time: about 45–60 minutes.

- Part 1: Create a free GitHub account
- Part 2: Upload the project in your browser
- Part 3: Let GitHub build the app, download the IPA
- Part 4: Prepare Windows for Sideloadly
- Part 5: Install with Sideloadly
- Part 6: Developer Mode, trust, and the 7-day renewal
- If the build fails

---

## Part 1: Create a free GitHub account

1. Go to <https://github.com/signup> in Chrome or Edge.
2. Enter an email, a password and a username. Complete the puzzle and type the code GitHub emails you.
3. When asked for a plan, choose **Free**. Do **not** add a payment method. Without one, GitHub cannot charge you: when free usage runs out, builds are simply blocked until next month.
4. (Recommended) Turn on two-factor authentication under *Settings › Password and authentication*.

## Part 2: Upload the project in your browser

### 2.1 Unzip the project on Windows

1. Download `IRLExport.zip` from the Claude project's files.
2. Right-click it › **Extract All…** › Extract. You now have a folder `IRLExport` containing `.github`, `Docs`, `IRL Export`, `IRLExport.xcodeproj`, `IRLExportTests`, `tools` and `README.md`.
3. Open that folder and check that **`.github`** is there. (Windows does not hide folders that start with a dot, so you should see it. If you do not, in File Explorer choose *View › Show › Hidden items*.)

> Why the zip: zip files keep the `.github` folder and the Xcode project's internal folders exactly as they are. GitHub's website does **not** unzip uploads, so you upload the extracted contents, not the zip itself.

### 2.2 Create the repository

1. On GitHub, click **+** (top right) › **New repository**.
2. Repository name: `IRLExport`.
3. Visibility:
   - **Public** (recommended for this project): GitHub-hosted runners are free without a minute limit for public repositories. The project contains no personal data, but anyone could see the code.
   - **Private**: only you can see it. Builds then use your free plan's monthly included usage; macOS minutes are expensive (about $0.062/min against $12 included), which allows roughly 20 builds a month. Without a payment method you are never charged.
4. Leave *Add a README*, *.gitignore* and *license* **unticked** (an empty repository makes the upload page simpler).
5. Click **Create repository**.

### 2.3 Upload everything (keeps folders and `.github`)

1. On the new, empty repository page, click the link **uploading an existing file**. (On a non-empty repository: **Add file › Upload files**.)
2. In File Explorer, open the extracted `IRLExport` folder, press **Ctrl+A** to select *everything inside it* (including `.github`), and **drag** the selection onto the upload area in Chrome or Edge.
   - Drag the *contents*, not the outer `IRLExport` folder itself, so `README.md` ends up at the top of the repository.
   - Use drag-and-drop. The *choose your files* dialog cannot pick folders.
3. Wait until every file is listed (about 120 files, most of them small images in IRLHardware.xcassets). Scroll the list and confirm you can see paths starting with `.github/workflows/`, `IRLExport.xcodeproj/` and `IRLExport.xcodeproj/xcshareddata/xcschemes/`.
4. Commit message: `Initial upload`. Choose **Commit directly to the main branch**. Click **Commit changes**.

### 2.4 Check the upload

On the repository's main page you must see these at the top level:

```
.github/
Docs/
IRLExport/
IRLExport.xcodeproj/
IRLExportTests/
tools/
README.md
```

Then click into `.github › workflows` and confirm `build-ios.yml` is there, and into `IRLExport.xcodeproj` and confirm `project.pbxproj` and `xcshareddata` are there.

### 2.5 If the browser upload is missing something

Option A: **Create the missing file by hand.** For the workflow: *Add file › Create new file*, type the name `.github/workflows/build-ios.yml` (typing the `/` creates the folders), paste the file's contents from your extracted copy (open it with Notepad), and commit.

Option B: **github.dev, the browser editor (no installation).** On the repository page press the **.** (full stop) key. A VS Code editor opens in the browser. Drag the missing folders from File Explorer into its Explorer pane, then open the *Source Control* icon on the left, type a message and click **Commit & Push**. Hidden folders are preserved.

Option C: **GitHub Desktop** (free app from <https://desktop.github.com>, includes everything it needs; no separate Git install). *File › Clone repository*, copy the extracted files into the cloned folder, then *Commit to main* and *Push origin*.

## Part 3: Build the app in the cloud and download the IPA

1. Open the **Actions** tab of your repository. If GitHub asks, click **I understand my workflows, go ahead and enable them**.
2. The upload already started a run named **Build iOS**. If you see none, click **Build iOS** on the left › **Run workflow** › **Run workflow**.
3. Click the run to watch it. It typically takes 5–15 minutes. Steps:
   - *Build app for generic iOS device (unsigned)*: the real compile check.
   - *Package unsigned IPA*: builds `Payload/IRLExport.app` and zips it into an `.ipa`.
   - *Run unit tests on iOS Simulator*: the XCTest suite.
4. When it shows a green tick, scroll to **Artifacts** at the bottom of the run summary and click **IRLExport-unsigned-ipa**. A zip downloads.
5. Extract it. Inside is **`IRLExport-unsigned.ipa`**. That is the file Sideloadly installs.

Artifacts are kept for 14 days; you can rerun the workflow any time to get a fresh one.

## Part 4: Prepare Windows for Sideloadly

Sideloadly talks to the iPhone through Apple's Windows drivers, which come with iTunes and iCloud **from Apple's website**, not the Microsoft Store versions.

1. If iTunes or iCloud from the Microsoft Store is installed, uninstall it (*Settings › Apps*).
2. Install **iTunes for Windows (64-bit)** from Apple's download page: <https://www.apple.com/itunes/download/win64> (*Looking for other versions?* on <https://www.apple.com/itunes/> links to it as well).
3. Install **iCloud for Windows** from Apple's site, if Sideloadly reports it missing. You do not have to sign in to it.
4. Download and install **Sideloadly** from its official site, <https://sideloadly.io> (free). Only use that site.
5. Restart the PC.

## Part 5: Install IRL Export with Sideloadly

1. Connect the iPhone with a USB cable and unlock it. Tap **Trust** on the iPhone and enter your passcode. (iTunes may also ask to trust the device.)
2. Open Sideloadly. Your iPhone appears in the device list at the top.
3. Drag `IRLExport-unsigned.ipa` onto the IPA icon in Sideloadly.
4. Enter your **Apple ID** email. (Using a secondary Apple ID is fine and common for sideloading.)
5. Click **Start**. Enter your Apple ID password when asked, and the two-factor code your devices show.
6. Wait for **Done**.

Keep the Sideloadly settings the same every time (in particular, do not change the bundle ID between installs). That is what lets a reinstall keep your models.

## Part 6: Developer Mode, trust, and renewal

### First launch

1. **Developer Mode** (required on iOS 16 and later): *Settings › Privacy & Security › Developer Mode* › on › **Restart**. After the restart, confirm **Turn On** and enter your passcode. (The Developer Mode switch appears after the first sideload attempt.)
2. **Trust your Apple ID's developer profile:** *Settings › General › VPN & Device Management* › your Apple ID under *Developer App* › **Trust**.
3. Open IRL Export and allow camera access when asked.

### The 7-day limit (free Apple ID)

- Apps signed with a free Apple ID stop opening after **7 days**. The data inside is not deleted.
- To renew, reinstall the **same IPA with the same Apple ID** in Sideloadly (Part 5). This overwrites the app in place and **keeps your models and settings**. Do **not** delete the app from the iPhone first: deleting it deletes its models.
- **Automatic renewal:** Sideloadly can refresh apps for you while your PC is on. In Sideloadly enable automatic refresh for IRL Export (the *Automatically refresh* / daemon option). Requirements per Sideloadly's FAQ: the PC is on and running the Sideloadly daemon, and the iPhone is detected by USB, or by Wi-Fi on the same network with the screen on. For Wi-Fi detection, enable *Sync with this iPhone over Wi-Fi* in iTunes once while connected by cable.
- Free Apple IDs can have **3 sideloaded apps** active at a time and can create **10 App IDs per 7 days**.
- Before letting the app expire for a long time, export important models (Export or Save USDZ on the model screen).

### Why a free Apple ID is enough

IRL Export requests no special entitlements: no iCloud, push notifications, app groups, HealthKit, background modes or increased-memory entitlement. Camera access and file sharing are plain Info.plist settings. Everything therefore works with free personal signing.

## If the build fails

The first build is the first time this code meets Apple's compiler, so a failure is possible and fixable.

1. Open the failed run on the Actions tab.
2. The run **Summary** page shows a section **App build diagnostics** with the compiler errors. Copy that whole block.
3. Also download the **build-logs** artifact at the bottom of the run (it contains `xcodebuild-app.log` and, if it ran, `xcodebuild-tests.log`).
4. Paste the errors (or attach the log) in the Claude project thread and ask for fixes. You will get corrected files to upload.
5. To upload fixed files, open the file on GitHub, click the pencil icon, paste the new content and commit, or use *Add file › Upload files* with the same folder structure (uploading a file with the same path replaces it). Each commit to `main` starts a new build. Older, still-running builds are cancelled automatically.

If only the *unit tests* step fails, the IPA was still built and uploaded before the tests ran, so you can install it. Report the test failure too.
