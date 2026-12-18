<div align="center">

# Horilla HR Mobile

**The open-source HR app for your whole team: clock in, apply for leave, approve requests and keep up with the company, from your phone.**

[![CI](https://github.com/horilla/horilla-hr-mobile/actions/workflows/ci.yml/badge.svg)](https://github.com/horilla/horilla-hr-mobile/actions/workflows/ci.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.47-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Platforms](https://img.shields.io/badge/platforms-iOS%20%7C%20Android-1C1C1C)](#getting-started)
[![License: LGPL v2.1](https://img.shields.io/badge/license-LGPL%20v2.1-C43D28)](LICENSE)

<img src="docs/screenshots/hero.png" alt="Horilla HR Mobile: approvals, home and announcement screens" width="100%">

</div>

Horilla HR Mobile is the companion app for [Horilla HR](https://github.com/horilla/horilla-hr), a free and open-source HRMS. It connects to **your own Horilla server**, self-hosted or cloud, and puts the everyday parts of HR in your pocket. The whole app adapts to who signs in: employees see their own day, and managers also get an approvals inbox and a live view of their team.

## Features

**For everyone**

- **One-tap punch in and out**, with geofencing when your company uses it and, where the company turns it on, a live face check before a punch (see [Face detection](#face-detection)).
- **A live workday**: hours worked today, breaks and overtime, and a monthly hour account.
- **Leave**: balances at a glance, a calendar-based apply flow that shows holidays, judges each request by the balance of its own dates and shows the forecast working, allocation requests, and the status of every request. Files can be attached to a request.
- **Attendance corrections** for a missed or wrong punch, sent to your manager for approval.
- **My roster**: a calendar of your published shifts with their timings, on servers that have a roster.
- **Requests**: shift and work-type changes, assets and expense claims, with attachments.
- **Helpdesk**: raise a ticket, follow it, reply with attachments, and resolve or close your own tickets. Opening a ticket notification takes you straight to it.
- **Payslips**: paged and searchable, with earnings, deductions, basic pay, loss of pay and salary adjustments broken down.
- **Announcements**: the full company feed with an unread marker; opening one marks it read.
- **Notifications and a people directory.**
- **Biometric unlock**: Face ID or fingerprint to reopen the app.
- **Fresh data**: a tab or screen reloads when you open it.

**For managers**

- **Approvals inbox**: leave, allocations, shift and work-type changes, attendance fixes and expenses in one queue, with a clash warning when a leave overlaps others in the team. Approve or reject in one tap, with a few seconds to undo.
- **My team**: who has checked in, who is on leave, and which days this week the team is stretched thin.
- **Face registration approvals**: approve or decline a team member's submitted face, with a look at the photo they sent, when your company approves from the app (see [Face detection](#face-detection)).
- **Ticket handling**: with the right permission, resolve or close any ticket from the app.

### Face detection

When your company turns on face detection in Horilla, the app checks who is punching with a live face check. The server matches the face, so the phone never decides who someone is, and only a secure template is stored. Your company chooses how a new face is authorized:

- **Manager-assisted**: you scan your face, then a manager or admin verifies it on your phone with their own password or their own face, whichever the company allows.
- **Approval request**: you scan your face and the scan is sent to your manager automatically. You are registered when they approve it, in the app or on the web, wherever the company allows.

The live check asks for a slight head turn to rule out a photo held up to the camera. Managers see waiting requests in the app, and on the web under Attendance, Face Registrations. If the phone's own face detector fails, the app asks the server to find the face in the frame instead.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/home.png" width="190" alt="Home"><br><sub><b>Home</b></sub></td>
    <td align="center"><img src="docs/screenshots/attendance.png" width="190" alt="Attendance"><br><sub><b>Attendance</b></sub></td>
    <td align="center"><img src="docs/screenshots/leave.png" width="190" alt="Leave"><br><sub><b>Leave</b></sub></td>
    <td align="center"><img src="docs/screenshots/leave-apply.png" width="190" alt="Apply for leave"><br><sub><b>Apply for leave</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/roster.png" width="190" alt="My roster"><br><sub><b>My roster</b></sub></td>
    <td align="center"><img src="docs/screenshots/helpdesk.png" width="190" alt="Helpdesk"><br><sub><b>Helpdesk</b></sub></td>
    <td align="center"><img src="docs/screenshots/ticket.png" width="190" alt="Ticket"><br><sub><b>Ticket</b></sub></td>
    <td align="center"><img src="docs/screenshots/approvals.png" width="190" alt="Approvals"><br><sub><b>Approvals</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/face-registration.png" width="190" alt="Face registration"><br><sub><b>Face registration</b></sub></td>
    <td align="center"><img src="docs/screenshots/face-approvals.png" width="190" alt="Face approvals"><br><sub><b>Face approvals</b></sub></td>
    <td align="center"><img src="docs/screenshots/team.png" width="190" alt="My team"><br><sub><b>My team</b></sub></td>
    <td align="center"><img src="docs/screenshots/announcements.png" width="190" alt="Announcements"><br><sub><b>Announcements</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/announcement.png" width="190" alt="Announcement"><br><sub><b>Announcement</b></sub></td>
    <td align="center"><img src="docs/screenshots/notifications.png" width="190" alt="Notifications"><br><sub><b>Notifications</b></sub></td>
    <td align="center"><img src="docs/screenshots/me.png" width="190" alt="Me"><br><sub><b>Me</b></sub></td>
    <td></td>
  </tr>
</table>

<sub>The screenshots use sample data and are generated from the code. See <a href="#screenshots-are-code">Screenshots are code</a>.</sub>

## Getting started

### Using the app

The app works with **Horilla HR 1.4 and later**, including every Horilla 2 release. It signs in with your normal Horilla username and password.

Servers older than Horilla 2.1.8 lack the API the app was designed around, so the app adapts. On those servers:

- **Sign-in expires** when the server's token does (30 days on Horilla 1), and you sign in again. There is no silent renewal.
- **Leave rejection happens on the web.** Horilla 1's reject endpoint updates the wrong person's leave balance, so the app does not call it. Approving works.
- **Break time isn't shown**, because those servers don't report it.
- Your role and permissions are read from the server's permission checks rather than a single manifest, and the home screen is assembled from several requests.

Newer features only appear where the server has them, and an older server never sees an error for what it lacks:

- **Face detection** reads as off when the server has no face endpoints, and punching works as before. A server from before scan-first verification keeps its own flow: a manager signs in on the phone before you scan, or you send a request first. Approving shows no photo there.
- **Helpdesk** is shown only when the server reports the module. Resolve and Close appear only on tickets whose server says you may use them.
- **My roster** is hidden on a server with no roster.

Horilla 1.6.0 can't be used because of a sign-in bug in that release; update it to 1.6.1. Horilla 1.3 and earlier aren't supported.

1. Open the app and enter your server's address, for example `hr.yourcompany.com`.
2. Sign in.

`https://` is the default. Plain `http://` is accepted only for private network addresses, such as a server on your office LAN, and the app warns you when a connection isn't encrypted.

### Running from source

Requirements: [Flutter](https://docs.flutter.dev/get-started/install) 3.47 or later, plus Xcode for iOS or Android Studio for Android.

```bash
git clone https://github.com/horilla/horilla-hr-mobile.git
cd horilla-hr-mobile/horilla_mobile
flutter pub get
flutter run
```

Don't have a Horilla server handy? Run the **preview build**. It runs the real app on sample data, with no server or sign-in:

```bash
flutter run -t lib/main_preview.dart
```

## How it's built

| | |
|---|---|
| **State** | [Riverpod](https://riverpod.dev) with plain providers, no code generation |
| **Navigation** | [go_router](https://pub.dev/packages/go_router), where each tab keeps its own stack |
| **Networking** | [dio](https://pub.dev/packages/dio): one client whose interceptors handle token refresh, retries and error mapping |
| **Storage** | Tokens in the Keychain / Keystore via `flutter_secure_storage`, bound to the server that issued them |
| **Design** | A small token-based design system (`lib/core/theme`) and shared widgets; no Material cards or navigation bars |
| **i18n** | Every string goes through `flutter_localizations` (English for now; translations welcome) |

```
horilla_mobile/lib/
├── core/        # API client, auth/session, router, theme tokens
├── shared/      # reusable widgets (cards, buttons, top bar, toasts)
└── features/    # one folder per area; each has data/ (API + models) and ui/
    ├── home/  attendance/  punch/  leave/  requests/  roster/  payroll/
    ├── approvals/  team/  announcements/  notifications/  helpdesk/
    └── employee/  facedetection/  auth/  shell/
```

The app talks to Horilla's REST API at `/api/v1/` on Horilla 2.1.8 and later, and at the unversioned `/api/` on older servers. It decides which at sign-in from `/health/` and stores that choice with the session (`ServerMode`). Screens never branch on it; only the data layer does. Parsing is deliberately defensive, because real servers vary: fields go missing, blanks arrive where nulls were expected, and older versions lack some endpoints. Where an endpoint may not exist on an older server, the app falls back instead of failing: face detection reads as off, the roster and helpdesk entries are hidden, and face registration keeps the older sign-in and request flows.

### Checks

```bash
dart format lib test tool
flutter analyze
flutter test
```

CI runs all three on every pull request.

### Screenshots are code

The images above are rendered from the code, on the preview build's sample data, by a script that needs no device, server or sign-in:

```bash
flutter test tool/readme_screenshots.dart   # writes ../docs/screenshots/*.png
```

Add a screen to the `_shots` list in that script, give the preview build sample data for it in `lib/main_preview.dart`, and run the script again. The banner at the top is composed from three of the images.

Want the same pictures from a real server instead? `tool/demo_screenshots.dart` signs in for real and only reads (never writes) before capturing each screen:

```bash
DEMO_HOST=https://hr.demo.horilla.com DEMO_USERNAME=... DEMO_PASSWORD=... \
flutter test tool/demo_screenshots.dart
```

That script covers the screens a stock demo server has, so face detection, helpdesk and the roster come from the sample-data script.

## Contributing

Contributions are welcome: bug reports, fixes, translations and new screens.

1. Fork the repo and create a branch from `master`.
2. Make your change, with a test if it touches logic (parsers, API handling, state).
3. Run the three checks above.
4. Open a pull request describing what changed and why.

For larger features, please open an issue first so we can agree on the approach. Server-side changes belong in [horilla/horilla-hr](https://github.com/horilla/horilla-hr).

**Security issues:** please don't open a public issue. Report them through [GitHub security advisories](https://github.com/horilla/horilla-hr-mobile/security/advisories/new).

## The previous app

This is a ground-up rewrite. The original app is preserved at the [`v1-legacy`](https://github.com/horilla/horilla-hr-mobile/tree/v1-legacy) tag.

## License

[LGPL-2.1](LICENSE), the same as Horilla HR.

<div align="center"><sub>Made by the <a href="https://www.horilla.com">Horilla</a> team and contributors.</sub></div>
