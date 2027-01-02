# Rumosol for iPhone: backlog

UI/UX work that is not done. IDs are stable: never renumber. Move a finished item to a **Done** section at the end, with its pull request.

## UI/UX audit (2027-01-02)

Measured against the UI rules in this repo's agent files (`122472b` on `main`). Code was read and public pages and stored screenshots were looked at; nothing was run on a phone. Order: what blocks use or access first, then what people see, then tokens. Where a rule and `DESIGN.md` disagreed, the rule won and `DESIGN.md` was changed, so until an item here is done the code is behind the document.

| Rule | iPhone |
| --- | --- |
| Tokens only | partly |
| No starter-kit look | pass |
| Stop boxing everything | not checked |
| Cut badge and icon noise | partly |
| Typography discipline | **no** |
| Tight, specific copy | partly |
| No gratuitous gamification | pass |
| Contrast | partly |
| Native navigation | partly |
| Platform fidelity | pass |
| Safe areas and gestures | not checked |
| Ergonomics and targets | partly |
| Dynamic Type | partly |
| Glass restraint | pass |
| True dark mode | partly |
| Offline states | partly |
| Single framework era | partly |

**Not verified visually:**

- Everything: the repo holds no snapshot images and no simulator was allowed, so every iPhone verdict is from reading code
- Text at the largest accessibility sizes (AX5) on every screen
- Dark mode surfaces on a device, including whether pure black shows behind lists
- Keyboard covering the focused field or the submit button
- Swipe-back next to the horizontal scroll views on Profile and the workout card
- Safe-area insets around the coach header and the quick coach overlay
- Nested cards and tinted capsule labels on screen
- What pull request #127 changes on the screens it touches

### UIX-201 · Keep last-known content and show an offline indicator when the connection drops · L

**Needs:** #127 merged, because it changes the same code.

With no connection a tab that has not loaded shows a full-screen "did not load" message with the system error text and Try Again; no earlier content is kept between launches and there is no standing offline indicator. Android already caches Today and shows "Offline, showing HH:mm". Rule: Offline states. Severity: visible.

**Evidence:** `khepri/Features/Today/TodayScreen.swift:48`, `khepri/Features/Today/TodayScreen.swift:131`, `NorthKit/Sources/NorthAPI/APIError.swift:81`. 27 matches: `git grep -nP 'wifi\.exclamationmark' -- 'khepri/**/*.swift' 'NorthKit/Sources/**/*.swift'`.

**Done when:** With the network off, a cold start opens Today on the last saved snapshot under an "Offline" indicator with a retry, and a failed refresh keeps the content on every tab root.

### UIX-202 · Set eyebrow and section labels in sentence case · M

**Needs:** #127 merged, because it changes the same code.

Small all-caps tracked labels sit above values, cards and groups across the app: northEyebrow() uppercases every label it styles, other views uppercase by hand, and some strings are stored in capitals. Rule: Typography discipline. Severity: visible.

**Evidence:** `NorthKit/Sources/NorthKit/Theme/NorthText.swift:11`, `khepri/Features/Today/OutreachCard.swift:93`, `khepri/Features/Care/CareScreen.swift:236`, `khepri/Features/Nutrition/NutritionScreen.swift:141`, `khepri/Features/Goals/GoalsScreen.swift:113`. 31 matches: `git grep -nP '\.northEyebrow\(' -- 'khepri/**/*.swift' 'NorthKit/Sources/**/*.swift'`.

**Done when:** git grep -nP 'textCase\(\.uppercase\)' over khepri and NorthKit prints nothing, labels are no longer passed through uppercased(), and the catalog keys CARBS, PROTEIN, ENERGY, MOOD, YOURS, KG LIFTED and LB LIFTED are sentence case in all four languages.

### UIX-203 · Give the rating thumbs and the VO2 max info menu a 44 pt hit area · S

**Needs:** #127 merged, because it changes the same code.

The helpful / not helpful buttons under a coach reply are footnote-size symbols 16 pt apart with no frame, and the info menu on the VO2 max card is framed at 28 pt. Rule: Ergonomics and targets. Severity: visible.

**Evidence:** `khepri/Features/Coach/ConversationView.swift:250`, `khepri/Features/Coach/ConversationView.swift:255`, `khepri/Features/Fitness/FitnessScreen.swift:314`.

**Done when:** Each of the three controls has a 44 by 44 pt frame or contentShape; the drawn symbol may stay small.

### UIX-204 · Replace fixed font sizes on screen text with text styles · S

**Needs:** #127 merged, because it changes the same code.

The big numbers on Care, Check-ins, Nutrition, Journal and Fitness are set with .font(.system(size:)), so they stay the same size when the person raises the text size. DESIGN.md already prohibits this. Rule: Dynamic Type. Severity: visible.

**Evidence:** `khepri/Features/Care/CareScreen.swift:122`, `khepri/Features/Nutrition/NutritionScreen.swift:62`, `khepri/Features/CheckIns/CheckInsScreen.swift:88`, `khepri/Features/Mind/JournalScreen.swift:95`, `khepri/Features/Fitness/FitnessScreen.swift:194`. 10 matches: `git grep -nP '\.system\(size:' -- 'khepri/**/*.swift' ':!khepri/**/*ShareCard.swift'`.

**Done when:** The count is 0 outside the fixed-size share cards: numbers use northDisplayNumber or NorthBigValue, and symbols take a text style.

### UIX-205 · Name the action on the seven "Continue" buttons and break up middot chains · S

**Needs:** #127 merged, because it changes the same code.

Five onboarding steps, the dictation prompt and Find Contacts all say Continue, and ten strings join three or more facts with middots (for example kcal · protein · carbs · fat). Rule: Tight, specific copy. Severity: visible.

**Evidence:** `khepri/Features/Onboarding/Wizard/WizardSteps.swift:37`, `khepri/Features/Friends/FindContactsScreen.swift:67`, `khepri/Features/Dictation/DictationButton.swift:73`, `khepri/Features/Nutrition/MealPlansView.swift:185`. 7 matches: `git grep -nP '"Continue"' -- 'khepri/**/*.swift'`.

**Done when:** The count is 0 and each button names its step (for example "Set my goal", "Allow contacts"); macro lines use labelled values or a grid instead of three middots.

### UIX-206 · Put product screens on the stepped navy surfaces in Dark, not on pure black · M

**Needs:** #127 merged, because it changes the same code.

Product screens use the system backgrounds and no List hides its scroll background, so in Dark the page behind lists and cards is the system pure black, while the brand dark tokens (and the Android and web apps) step through navy. `DESIGN.md` asked for the system backgrounds until 2027-01-02 and now asks for navy. Not seen on a device; the owner may still choose the stock grey-on-black steps. Rule: True dark mode. Severity: tokens and consistency.

**Evidence:** `NorthKit/Sources/NorthKit/Theme/NorthCards.swift:12`, `khepri/Features/Coach/CoachHeader.swift:14`.

**Done when:** In Dark, tab roots and pushed screens sit on NorthColor.background with cards on NorthColor.card; no product screen shows #000000 behind content.

### UIX-207 · Decide whether the first-run spotlight tour and the "Hold to ask" hint stay · OPEN, owner

**Needs:** #127 merged, because it changes the same code.

After onboarding a three-step tour dims the screen and shows callout cards over Today, Coach and Training, and the coach orb shows a "Hold to ask" hint beside it. The rules forbid tutorial tooltips and the owner has not listed the tour as an exception. Rule: Native navigation. Severity: tokens and consistency.

**Evidence:** `khepri/Features/Tour/GuidedTour.swift:57`, `khepri/Features/Tour/TourSpotlight.swift:90`, `khepri/Features/QuickCoach/CoachOrb.swift:34`.

**Done when:** The owner has either listed the tour as an allowed exception in the rules, or it no longer starts by itself (Settings, "Show me around" only) and the hint is gone.

### UIX-208 · Use the text face, not a monospaced one, on day and axis labels · S

The Daily Post date, the plan-week weekday letters and the "Today" / "12 wk" axis labels on Horizon are set in a monospaced font although they are ordinary labels, not timers or code. Rule: Typography discipline. Severity: tokens and consistency.

**Evidence:** `khepri/Features/DailyPost/DailyPostScreen.swift:107`, `khepri/Features/Progress/InsightsDomainView.swift:274`, `khepri/Features/Horizon/HorizonScreen.swift:245`, `khepri/Features/Horizon/HorizonLiftDetailScreen.swift:209`.

**Done when:** These four labels use .north(_:) with .monospacedDigit() where digits must align; northMono stays on timers, code, URLs and tokens.

### UIX-209 · Move the sign-in screens from ObservableObject to @Observable · S

LoginViewModel is the one ObservableObject left beside 33 @Observable types, with @StateObject and @ObservedObject in four auth views. Rule: Single framework era. Severity: tokens and consistency.

**Evidence:** `khepri/Features/Auth/UI/LoginViewModel.swift:6`, `khepri/Features/Auth/UI/LoginScreen.swift:5`, `khepri/Features/Auth/UI/SignInView.swift:5`, `khepri/Features/Auth/UI/ForgotPasswordSheet.swift:5`. 5 matches: `git grep -nP '\bObservableObject\b|@(StateObject|ObservedObject|EnvironmentObject)\b' -- 'khepri/**/*.swift' 'NorthKit/Sources/**/*.swift'`.

**Done when:** The count is 0 and no @Published remains; LoginViewModel is @Observable, held with @State and passed as @Bindable.

### UIX-210 · Move literal colors into the catalog · S

The mascot plate, the body-map shell and the fallback medal build colors from RGB or hex literals, which the Catalog Rule in DESIGN.md prohibits, so they do not follow the theme file. Rule: Tokens only. Severity: tokens and consistency.

**Evidence:** `NorthKit/Sources/NorthKit/Theme/KhepriMascot.swift:22`, `khepri/Features/Day/BodyMapView.swift:284`, `NorthKit/Sources/NorthKit/Awards/Medals.swift:140`.

**Done when:** KhepriMascot.plate, the body shell and the fallback medal read named color sets written by scripts/sync-theme.py; scene lights may keep literals.

### UIX-211 · Make CI enforce the UI rules · M

`AccessibilityUITests` already audits eleven screens, but it skips itself without a seeded account and a report path, and CI does not run it. Rule: self-check. Severity: tokens and consistency.

**Done when:** CI runs `AccessibilityUITests` in light and dark against a seeded test account or a stub API, fails on a finding that is not in the saved baseline, and the baseline only gets shorter.

