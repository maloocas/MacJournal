# MacJournal

<p align="center">
  <img src="Resources/MacJournal_Icon.png" width="128" alt="MacJournal icon" />
</p>

<p align="center">
  <strong>A native macOS journaling and personal metrics tracking application</strong><br>
  Built for Apple Silicon. Dark mode native. Zero external dependencies.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-8CBF8C" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Swift-5.9-8CBF8C" alt="Swift 5.9">
  <img src="https://img.shields.io/badge/license-MIT-8CBF8C" alt="MIT License">
  <img src="https://img.shields.io/badge/Apple%20Silicon-native-8CBF8C" alt="Apple Silicon Native">
</p>

---

## 🤖 Agentic Installation Guide

For AI coding agents (Claude Code, Cursor, Copilot, etc.) to install MacJournal automatically:

```bash
# 1. Download the DMG from the latest GitHub release
curl -L -o /tmp/MacJournal.dmg \
  https://github.com/maloocas/MacJournal/releases/latest/download/MacJournal.dmg

# 2. Mount the disk image
hdiutil attach /tmp/MacJournal.dmg -nobrowse -mountpoint /tmp/MacJournal

# 3. Copy to Applications
cp -R "/tmp/MacJournal/MacJournal.app" /Applications/

# 4. Detach and clean up
hdiutil detach /tmp/MacJournal
rm /tmp/MacJournal.dmg
```

**Requirements:** macOS 13+, Apple Silicon.

---

## Features

### 📊 Daily KPI Logging
Choose a date or use the arrows beside it to load the previous or next day’s log and Vacation status.

- **Sleep tracking** — hours logged with configurable target ranges
- **Task completion** — combined total and completed item counts synced from the TD List
- **Reading progress** — pages read per day with configurable targets
- **Auto-computed KPIs** — Tasks Done Index (TDI), Efficiency Score, Sleep Metric, Reading Score, and total task execution
- **Historical logs** — editing a previous entry preserves recorded meals, meditation, and social minutes. New logs use only sleep, reading, and tasks for scoring.

### 📋 TD List
Use the day planner’s arrows, date picker, or **Today** button to switch both panes to the same date. Tasks outside **Daily** belong only to the date where you added them.

The **Next goal** card shows every goal due on the nearest upcoming date, including today. They share a countdown to the end of that day, even when you browse other planner dates.

- **Daily** — add a task once to see its name and duration at the bottom of every day’s checklist. Checking it off affects only the selected date. Drag it onto the planner when you want to schedule it: a block is never created on other dates automatically. Deleting the Daily task removes it from every checklist but leaves existing calendar blocks in place.
- **Custom sections** — use **+ Add Section** to create a named section, **−** beside its heading to remove it, or the pencil to rename it. Click the color swatch beside a heading to choose from 16 colors plus white, light grey, dark grey, and black. Tasks scheduled from the checklist keep their section color in the planner, even after syncing to Google. Imported Google events and local events without a section color use the app accent. Removal asks for confirmation and deletes that section’s tasks. Daily can be colored but cannot be removed or renamed.
- **Progress tracking** — overall and per-section completion rings; section names and layout persist across the Dashboard, progress rings, and pop-out
- **Automatic Daily Log sync** — checklist changes update total and completed counts in the Daily Log. Counts edited in the Daily Log are preserved when reopening the app.
- **Inline editing** — tap to toggle, pencil to edit, trash to delete
- **Task durations** — every task defaults to **30 minutes**, including older tasks without a duration; existing custom durations are preserved. Type a positive whole-minute length beside a new or existing task. Edits save automatically and appear in the Dashboard and pop-out.
- **Pop-out window** — compact floating view of today’s TD List. The Dashboard also stays on today while you plan other dates.
- **Upcoming removed** — existing Upcoming tasks move to P1 without losing their text or completion state
- **Clear All** — removes non-Daily tasks from the selected date only. Removing an entire section deletes its tasks across all dates.
- **Day planner** — drag a task row onto the right-side timeline to create a linked block. Renaming or resizing a linked block updates the task. For Daily tasks, other dates’ scheduled blocks keep their own names, durations, and times. Checking a Daily task marks its blocks complete only on that date. Linked blocks use whole-minute durations up to 24 hours and shift earlier if needed to fit the day. Use **+** to create an independent event. At local midnight, the planner switches to the new day and catches up after sleep or reopening. Earlier plans remain available through the date controls. Plans save automatically and are included in JSON exports/imports.
- **Mouse time editing** — drag the middle of a local block to move it, or drag either edge grip to resize it. Mouse edits move in 15-minute steps, preview live, and save on release. Moving a block leaves the task duration unchanged; resizing a linked block updates it. Click the middle to edit the title, start, or duration, or delete the block. Read-only Google events cannot be moved or resized.
- **Current time** — a red horizontal bar and time label mark the current local time on today’s planner, updating every minute. The bar stays above event blocks without intercepting clicks or drops, and is hidden when viewing another date.
- **Google Calendar** — read events from every calendar your signed-in Google account can access, including shared and hidden calendars. MacJournal creates a dedicated secondary calendar and syncs local planner events both ways, including checklist drops. Refresh pulls Google-side title/time/date changes and deletions of those events into the planner. Exact source times, all-day changes, and overnight events are preserved. Other calendars remain read-only; imported events without a corresponding local planner event stay locked, even in the MacJournal calendar. Local plans save offline and sync when connected. See [one-time setup](#google-calendar-one-time-setup).

### 💳 Subscription Tracking
Track recurring subscriptions and expenses:

- **Name, amount, billing cycle** — monthly, yearly, weekly, or custom
- **Next payment date** — never miss a renewal
- **Inline editing** — edit or delete subscriptions
- **Persistent storage** — synced with your journal data

### 📈 Charts & Trends
Visualize your data over multiple time horizons:

- **Dashboard bar and radar charts** — show the latest Daily Log on or before today. The bar chart shows logged completed and total task counts; the radar shows task execution, reading, and sleep KPI scores on a 0–100% scale.
- **Dashboard diet chart** — counts each logged breakfast, lunch, and dinner (including meals marked Skipped) for the seven calendar days ending today.
- **Stats trends** — both views use the calendar window in Settings. **Saved logs** spaces every saved entry evenly and shows the most recent value. **Calendar days** shows gaps for days without a saved log and badges for today. Both include real zeros and separate records on the same date. **Review dates** lists the underlying observations.
- **Vacation** — select a date in Daily Log and click **Vacation** to save a full gap in both Stats views immediately, even without a log. Stats totals, averages, and hourly check-offs exclude that day. Click again to undo. Existing entries and reflections are kept.
- **Correct a date** — choose **Daily Log → Recent Entries → Move date** to move a saved log and its matching reflection to an empty day. Saved dates stay on the selected day when you travel. Older records without a time zone keep the local date seen when loaded.
- **Hourly check-off chart** — counts tracked TD List check-off events by local hour over the same Stats window, not the Daily Log’s task totals.

### 🧠 AI Morning Briefing
Powered by an LLM backend (DeepSeek by default, configurable), generates a daily summary with personalized suggestions based on your recent data. Configure model selection and API key in Settings.

### 🎯 Goals
Each dated goal shows the days, hours, and minutes left, updated every minute. Goals are due at the end of the selected date and show **Overdue** at local midnight.

### 🎯 Trap Shooting
Log and analyze trap shooting rounds with detailed performance tracking:

- **Round logging** — log each round with score (0–25), date, time of day, weather conditions, wind speed, temperature, squad size, gun, ammo, location, and competition flag
- **Stat cards** — average score, best round, hit rate, total rounds, and best 20+ streak tracking
- **Analytics charts** — score trend over time, score distribution histogram, 7-round rolling average, and weather impact analysis comparing average scores by condition
- **AI coaching analysis** — generates an LLM-powered breakdown with specific suggestions and encouragement based on your 30/90-day data, weather patterns, and performance streaks
- **History** — searchable, filterable round history with inline edit and delete

### 🎯 Daily Goals
Set and track up to 5 daily goals with checkable progress:

- **Daily tracking** — create up to 5 goals per day, each independently checkable
- **Date-bound** — goals are tied to specific dates for easy daily planning
- **Persistent storage** — synced with your journal data
- **Seamless workflow** — manage goals alongside your daily log entries

### Study Plan
Track daily English and math problem goals and completed counts in a dated timeline, with all-time English, math, and combined completion totals. Log practice tests separately with a date, test name, target score, and actual score.

### College Apps
Plan your college application in independent **Current** and **Goal** sections with identical, freely editable text fields:

- **Top left: Academics** — GPA, class rank, AP count, SAT score, and other standardized test scores
- **Bottom left: Awards** — five numbered notes for honors and achievements
- **Right: Extracurriculars** — ten numbered notes for activities, roles, impact, and plans

Edits save automatically, including multiline notes. Both sections are included in JSON exports; importing a file containing College Apps replaces both plans. Older files without College Apps leave your plans unchanged.

**AI Chat** opens a conversation using the DeepSeek API key and model already saved in Settings, independently of the Morning Briefing toggle. Each message includes both profiles as they look when you send it, plus conversation history; other journal data is not sent. Ask for profile comparisons, next steps, or help with activity and award descriptions. Suggestions do not edit your notes.

Use **⌘Return** to send and Return for a new line. **Stop** cancels an in-flight reply; **New Chat** clears the conversation after confirmation without changing either profile. Chat history saves locally and is included in JSON exports/imports when present. DeepSeek requires an API key with available account credits.

### 💾 Data Management
- **Auto-save** — entries persist immediately to local JSON storage with atomic writes
- **Import/Export** — CSV export, JSON import/export, legacy web app import
- **Auto-backup** — timestamped backups created on every write
- **Checkoff timestamp tracking** — optional recording of when items are checked or unchecked

---

## Screenshots

> Screenshots coming soon. In the meantime, you can build and run the app to see it in action.

---

## Installation

### Option 1: Download the DMG (Recommended)

[Download the latest release](https://github.com/maloocas/MacJournal/releases/latest) — download `MacJournal.dmg`, open it, and drag the app to your Applications folder.

**Requirements:**
- macOS 13+ (Ventura or later)
- Apple Silicon (M1, M2, M3, M4, or later)

### Option 2: Build from Source

```bash
# Prerequisites: Xcode command-line tools
xcode-select --install

# Clone and build
git clone https://github.com/maloocas/MacJournal.git
cd MacJournal
swift build -c release
bash build_app.sh
```

The built app will be at `MacJournal.app` in the project directory.

---

## Usage

### Quick Start

1. Launch MacJournal
2. Start logging in the **Daily Log** tab — entries auto-save
3. View your metrics on the **Dashboard** with computed KPIs
4. Explore **Trends** and **Insights** as your data accumulates

### Keyboard Shortcuts

| Shortcut       | Action                        |
|----------------|-------------------------------|
| `Cmd+Shift+I`  | Import from web app JSON      |
| `Cmd+Shift+E`  | Export all data as JSON       |

### Settings

Drag a sidebar tab up or down to reorder it, or drop it on **Unused** to tuck it away. Click the folder to expand or collapse it. Drag a tab back into the main list or onto the folder heading to restore it. MacJournal remembers the order and folder state on this Mac.

Access the settings panel via the gear icon in the sidebar. Configuration options:

| Setting             | Description                                                  |
|---------------------|--------------------------------------------------------------|
| **Reading Target**  | Daily page goal                                              |
| **Social Weight**   | Penalty multiplier for historical logs with social minutes   |
| **Sleep Optimization** | Target min/max hours and penalty threshold               |
| **Chart Window**    | Rolling day range for stats trend charts                    |
| **TD List Tracking** | Enable/disable checkoff timestamp recording                |
| **Morning Briefing** | Toggle AI briefings, select model, enter API key           |
| **Google Calendar** | Import Desktop OAuth JSON, connect once, refresh, or disconnect |

### Google Calendar: one-time setup

MacJournal reads **all accessible calendars** in your signed-in Google account with `https://www.googleapis.com/auth/calendar.events.readonly` and `https://www.googleapis.com/auth/calendar.calendarlist.readonly`, and uses `https://www.googleapis.com/auth/calendar.app.created` to create and manage events only in a secondary calendar it creates. It requests no broad calendar-write scope. The calendar-list permission discovers calendar names and IDs; calendars exposing only free/busy availability, without event-reading access, are not imported. MacJournal never adopts an existing calendar merely because it has the same name; a pre-existing same-named calendar remains read-only.

1. Open [Google Cloud Console](https://console.cloud.google.com/) and create or select a project.
2. In that project, [enable Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com).
3. Open **Google Auth Platform → Branding**. Give the app a name (for example, MacJournal), set your support email, and add your developer contact email.
4. Under **Audience**, choose **External** for a personal Google account (or Internal if your Workspace organization provides that option). Set the publishing status to **In production before connecting the app**.
5. Under **Data Access**, add these three scopes: `https://www.googleapis.com/auth/calendar.events.readonly`, `https://www.googleapis.com/auth/calendar.calendarlist.readonly`, and `https://www.googleapis.com/auth/calendar.app.created`. The first two read accessible calendars and events; `calendar.app.created` lets MacJournal create a secondary calendar and manage events only on calendars created by MacJournal. Do not add a broader write scope.
6. Under **Clients**, create an OAuth client with application type **Desktop app**, then download its client JSON. Do not create a Web application client, API key, or service account. No manual redirect URI registration is required for this Desktop flow.
7. Restart the rebuilt `MacJournal.app`. Open **Settings → Google Calendar → Import OAuth JSON…**, select the downloaded file, then click **Connect Google Calendar**. The same controls are available from **Google Calendar** above the planner.
8. In the browser, choose your Google account and approve all three permissions. Return to MacJournal; today's events from all readable calendars will appear together, labeled by source, and local planner events will sync to MacJournal’s dedicated calendar.

**Upgrading an existing connection:** add the new `calendar.app.created` scope and ensure both read-only scopes above are present in your Google Cloud project's Data Access settings. Restart the rebuilt app, then open **Google Calendar → Reconnect Google** and approve all three permissions. Your existing OAuth client setup is retained; do not disconnect, replace credentials, or create a new client. Later launches continue using the saved sign-in without opening a browser.

**Persistent sign-in:** Google's External apps left in **Testing** generally receive Calendar refresh tokens that expire after seven days. **In production** avoids that testing-mode limit; verification and consent warnings are separate from publishing status. A personal, unverified client can show a Google warning, and a managed Google account may need administrator approval. Proceed only for the Google Cloud project you created. Revoked access, Google security policies, or other token invalidation can still require an explicit **Reconnect Google**. The app never opens a sign-in browser automatically on launch. Google documents [token expiration](https://developers.google.com/identity/protocols/oauth2#expiration) and the [Desktop OAuth flow](https://developers.google.com/identity/protocols/oauth2/native-app).

**Daily updates:** when connected, MacJournal syncs events from all readable calendars for today and the next seven local dates. The window advances at midnight and catches up after sleep or relaunch. Moving between those dates shows the cached events; selecting a date outside the window fetches that date separately. Use **Refresh** to check for remote changes. Recurring, all-day, and overnight events appear on each date they overlap, including across daylight-saving changes. A failed refresh retains the last complete snapshot.

**Read and write boundaries:** events imported from other calendars are locked and cannot be dragged, resized, edited, or deleted locally. MacJournal creates a dedicated secondary calendar rather than adopting an existing calendar by name; any pre-existing same-named calendar remains read-only. App-created planner events—including checklist drops—sync both ways. Refresh reads each linked event by its ID, so Google-side title/time changes, moves outside the selected date, all-day conversions, and deletions update the local record instead of being hidden behind an old local copy. Pending local edits win edit conflicts; a remote deletion wins over a stale local edit and is not recreated. Edits made locally during a refresh are not overwritten by an older response. Exact remote timing is retained on disk and on title-only saves; explicit time controls convert it to a single-day planner event. Single-day timed blocks of at least 15 minutes remain draggable/resizable; all-day, overnight, and shorter source events can be opened for editing or deletion. Non-app imported events remain locked even inside MacJournal’s calendar. No additional OAuth scopes or reconnection are needed for this two-way sync upgrade if the three existing scopes were already approved.

**Offline storage and privacy:** plans remain saved locally while offline and sync after reconnecting. OAuth configuration and tokens are stored in macOS Keychain. Linked local planner records retain their remote timing/source metadata and are included in planner JSON exports; unrelated imported Google events remain in the separate cache, outside journal backups, exports, and AI briefing/chat input. Disconnect removes this app's Google sign-in, OAuth setup, and event cache, not your Google calendar or local plans. Per-account/client calendar IDs and upload bookkeeping are retained locally so reconnecting reuses the same calendar and reconciles pending edits/deletions. You can also revoke the grant through your Google account's third-party app access settings.


### Migrating from the Web App

If you were using the earlier web-based version of MacJournal:

1. Open `MacJournal.html` in Safari
2. Open the app's bundled `export_helper.html` (inside the `.app` bundle at `Contents/Resources/export_helper.html`)
3. Click **Export & Download Data**
4. In the native app, go to **File > Import from Web App (JSON)...** (`Cmd+Shift+I`)

---

## Tech Stack

| Component     | Technology                              |
|---------------|-----------------------------------------|
| Language      | Swift 5.9                               |
| Framework     | SwiftUI (macOS 13+)                     |
| Storage       | Local JSON with atomic file writes      |
| AI            | DeepSeek LLM API (configurable)         |
| Build         | Swift Package Manager                   |
| Dependencies  | Zero external dependencies              |

---

## License

MIT — see [LICENSE](LICENSE) for details.

---

## Changelog

### v2.0.1 — Goal countdowns

- See days, hours, and minutes remaining on each dated goal. Goals stay active through the end of the selected day and become overdue at local midnight.
- See the next deadline in the TD List, with one shared countdown for every goal due that day.

### v2.0.0 — Daily planning, log history, and sidebar customization

- Reorder sidebar tabs by dragging, or put them in the collapsible Unused folder.
- Step through Daily Log dates with the arrow buttons. New logs track sleep, tasks, and reading; editing older logs preserves their previously recorded metrics.
- Mark Vacation days to leave a gap in Stats without deleting entries. Switch between saved logs and calendar days, review the records behind the charts, and correct misplaced dates.
- Keep saved log dates stable when traveling, preserve multiple records on the same day, and report failed saves.
- Plan college applications with separate current and goal profiles and optional AI chat.

- Bypass Google Calendar's HTTP cache to prevent cached ETag validators from causing HTTP 412 on event deletion and blocking later planner edits; the offline event snapshot is retained.
- Made app-created MacJournal calendar events sync both ways on refresh, including remote edits, cross-date moves, exact/all-day/overnight timing, and deletions, while preserving other calendars' read-only boundary.
- Added direct vertical movement and top/bottom mouse resizing for local planner blocks in 15-minute increments, with live previews and day-boundary limits.
- Expanded Google imports to every readable calendar, including shared/hidden calendars, with source labels, collision-safe event IDs, sync counts, and a three-scope consent flow.
- Added a dedicated MacJournal secondary calendar for syncing local planner events, with locked imported events, selected-day refresh, persistent Keychain sign-in, and offline local plans.
- Added a live horizontal current-time indicator to today’s day planner.
- Enabled dragging TD List rows directly onto the planner and automatic local-midnight rollover, including wake/activation recovery.
- Added a persistent right-side day planner with a 24-hour, 15-minute grid, drag-to-schedule tasks, movable event blocks, and event editing.
- Made every TD List task default to 30 minutes while preserving custom durations.
- Added editable, persistent task durations in minutes to the TD List, Dashboard, and pop-out, including JSON import/export compatibility.
- Added a persistent Study Plan tab with all-time English/math problem-completion totals and separately logged practice-test scores.
- Made TD List category names editable and persistent while keeping Daily fixed; removed Upcoming and migrated its tasks to P1.
- Added persistent TD List section creation (+) and confirmed removal (−), with Daily protected and custom sections supported across all checklist views.

### v1.2.0 — Priority-Based TD List & Unified Task Tracking

- Reworked the TD List around P0–P4 priorities and Upcoming tasks, with drag-and-drop reprioritization and bulk check/uncheck actions.
- Unified task totals and completions across the Daily Log, KPIs, Dashboard, charts, and AI briefings; Upcoming tasks are excluded from daily progress.
- Migrated existing recurring tasks and preserved compatibility with previously saved entries.
- Refined chart scaling and trap-shooting round trends, and streamlined dashboard and daily-task views.

### v1.1.1 — Performance Fixes
- Performance optimizations across chart rendering, KPI computation, and data persistence
- Various bug fixes and stability improvements

### v1.1.0
- Removed ScreenTracker for improved performance and battery life
- Daily Goals feature — set and track up to 5 daily goals
- Revamped TD List with dual-section progress tracking
