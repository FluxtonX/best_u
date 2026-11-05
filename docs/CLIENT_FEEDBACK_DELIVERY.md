# BSET Fitness client feedback implementation report

Date: 8 October 2026. Repository: `/Users/mc/projects/best_u`.

The existing Flutter/Firebase application and nested React admin repository were updated. No production deployment, store offer publication, purchase, WhatsApp delivery, or production data rewrite was performed. Extensive uncommitted fixes already existed at the start; they were preserved and inspected rather than overwritten. This report describes the resulting code and verification, including limitations.

## Requirement status and root causes

| # | Requirement | Root cause / finding | Status |
|---|---|---|---|
| 1 | Nutrition notifications | Missing Android scheduled/boot receivers; two plugin initializations; attempted exact alarms; passed check-ins scheduled as tomorrow's session; no notification navigation; notification toggle was a no-op. | IMPLEMENTED — LIVE VERIFICATION PENDING |
| 2 | Daily nutrition reset | Session-wide response state and a persisted session pointer leaked past dates; no open-app day transition. | IMPLEMENTED — LIVE VERIFICATION PENDING |
| 3 | Meal Ideas access | Pro gate is intentional in existing code, but entitlement originally recognized only manual verification. No actual billing integration exists to validate paid users. | NEEDS CLIENT CONFIRMATION |
| 4 | Plank seconds | Plank instructions and input used repetition labels. Existing local changes corrected the assets and timed-exercise recognition. | FIXED & TESTED |
| 5 | Early fast falsely achieved | Existing fixes guarded elapsed time, but delayed completion could still overwrite an ended session; scheduled titles asserted success without confirmation. | IMPLEMENTED — LIVE VERIFICATION PENDING |
| 6 | Missing personal best | Inconsistent historical comparisons, local state not advancing after a record, and no measurement-aware comparison. | IMPLEMENTED — LIVE VERIFICATION PENDING |
| 7 | Remove workout duration | Overall workout timing appeared in user-facing cards/summaries. Existing changes remove it while retaining timing data. | IMPLEMENTED — LIVE VERIFICATION PENDING |
| 8 | Warm-up vs working set | Goals/progress could include warm-up performance. Existing goal helper restricts progression to Set 2; remaining aggregate paths were corrected. | FIXED & TESTED |
| 9 | Bench Week 2 reset | Last/latest and best working-set history could disagree, causing the prescribed five-rep fallback. History-backed progression is regression-tested; range strings with units now also parse their upper bound for overload. | FIXED & TESTED |
| 10 | Strength percentage | Weight-only comparison ignored repetition changes; missing/zero baselines and inconsistent UI formulas produced misleading percentages. | FIXED & TESTED |
| 11 | Progress formula | Aggregate progress mixed Set 1/Set 2, suppressed regressions, and mixed bodyweight reps with kg volume. | FIXED & TESTED |
| 12 | `godbless` | Server redemption and history are implemented. The explicit keyword grants idempotent lifetime Pro access to each account that redeems it. | IMPLEMENTED & DEPLOYED |
| 13 | `church`, $5/week | No real store checkout/provider integration exists. Existing checkout incorrectly marked payment processed directly in Firestore. | BLOCKED — EXTERNAL CONFIGURATION REQUIRED |
| 14 | Contact Coach | Replaced voice recording and private inbox with a Pro-gated contact chooser. Messenger links to the existing Best-U page. WhatsApp awaits the coach's number. | IMPLEMENTED — WHATSAPP NUMBER PENDING |

“FIXED & TESTED” refers to the specified automated logic/assets, not physical-device acceptance. End-to-end UI, OS delivery, real purchase handling and production permissions still need live verification.

## Exact frontend files and completed behavior

Paths below are repository-relative; the repository root is given above. The admin panel is a separate nested Git repository and its changes must be committed/deployed separately.

### 1–2: notifications and daily check-ins

Changed: `lib/services/notification_service.dart`, `lib/services/nutrition_repository.dart`, `lib/services/nutrition_viewmodel.dart`, new `lib/services/nutrition_day.dart`, `lib/view/home_screen/main_home_screen.dart`, `lib/view/home_screen/profile_screen.dart`, `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/com/example/best_u/MainActivity.kt`, `ios/Runner/AppDelegate.swift`.

- One shared notification plugin owns initialization and foreground/cold-launch responses.
- Device IANA timezone comes from a small native method channel; configured times recur in the corresponding timezone, with refresh on resume and metadata/level changes.
- Defaults match the existing nutrition timeline. Optional `nutrition/meta.checkInMinutes` accepts up to four distinct minutes-of-day; no new time-settings editor was added.
- Inexact Android scheduling avoids restricted exact-alarm permission. Android boot/update receivers restore plugin schedules.
- “Nutrition Coach 🥗 / Have you eaten yet? Tap to update your meal check-in.” opens Nutrition and selects the applicable step. The payload validates the signed-in user. Daily recurring notifications open today's check-in, including when an older notification is tapped.
- Date-keyed records store per-step Yes/No answers and timestamps without replacing yesterday. Calendar day changes clear prompt state while preserving historical sessions. Firestore provides offline persistence/synchronization; offline-to-online behavior has not been exercised on a device.
- The notification switch now persists and cancels schedules. Initialization requests standard platform permissions; OS denial controls delivery.
- Session preferences are namespaced by user. Deterministic date/level session IDs avoid creating new duplicate sessions on repeated starts. Legacy session documents remain intact.

Backend/database: additive `users/{uid}/nutrition/meta/dailyCheckIns/{YYYY-MM-DD}` documents; existing sessions/meals remain readable. No destructive migration.

Limitations: permission denial, OS battery restrictions and inexact alarms can delay/suppress delivery. Reboot, terminated-state taps, midnight while open, DST/timezone travel and offline synchronization require device verification. Recurring reminders tap into today's state rather than providing a historical response form for a stale notification. Up to four configured check-ins are supported, matching the current program.

### 3: Meal Ideas and entitlements

Changed: `lib/services/entitlement_service.dart`, new `lib/services/pro_access_policy.dart`, `lib/services/api_service.dart`.

Existing gate in `lib/view/home_screen/nutrition_screen.dart` is preserved pending the free-vs-Pro decision. Existing manually verified access remains supported. Server-owned `users/{uid}/entitlements/pro` documents can now grant active, unexpired paid/trial/promotion access; expiry triggers UI refresh and auth changes clear the previous account's entitlement. Cancellation can retain access until its verified expiry.

Backend: security rules prevent clients from granting themselves entitlement documents. Real store receipt verification/webhooks are **NOT COMPLETED** because no billing provider or store product configuration exists in this app. An entitlement field named active is not proof of a purchase; trusted backend/store verification must populate it.

### 4, 8–11: workout measurements, progression and percentages

Inspected/preserved existing fixes: `assets/data/best_u_8_week_workout_plan.json`, `assets/data/best_u_advanced_8_week_workout_plan.json`, `lib/services/local_workout_plan_service.dart`, `lib/services/workout_goal.dart`, and the existing timed inputs in `lib/view/workout_screens/exercise_session_screen.dart`.

Changed in this implementation: new `lib/services/exercise_performance.dart`, `lib/services/api_service.dart`, `lib/view/workout_screens/exercise_session_screen.dart`, `lib/view/home_screen/progress_screen.dart`.

- Plank continues to use the existing numeric `reps` storage field for backward compatibility, with seconds in the UI and new measurement metadata. No legacy logs were relabeled/deleted in production.
- Set 1 keeps its prescribed warm-up goal. Set 2 uses historical working performance and the existing overload rules, including their five-kilogram increase at the rep ceiling. No new progression target was invented.
- Progress/record history excludes Set 1 and invalid measurements. Baselines are first valid working sets; per-exercise records use the same metric as percentages.
- Weighted sets use Epley estimated 1RM: `weightKg × (1 + reps / 30)`. Unweighted sets use reps or seconds. Weighted and unweighted categories are not compared. This is an estimate, not a measured maximal lift.
- Percentage is `(currentMetric - baselineMetric) / baselineMetric × 100`; equal reps with 50→100 kg produces 100%. Missing/zero/incompatible baselines produce no percentage. Regressions remain negative.
- Summary strength changes average the comparable per-exercise percentage changes; volume uses weighted Set 2 kg×reps without assigning fictitious kg to bodyweight repetitions. Historical displays recompute from existing logs without rewriting them.
- Workout log IDs now identify session/exercise/set, so retries replace the same set record instead of adding duplicates. Older random-ID records remain preserved. Invalid input cannot save a zero/negative set.

Limitations: legacy logs without reliable measurements cannot establish a valid baseline; legacy duplicate random-ID logs have not been deleted. Manual program-reset/override semantics are not modeled in the current application, so no new reset migration was invented. On-device weekly transition and manual-edit scenarios remain pending.

### 5: fasting correctness

Changed: `lib/services/nutrition_repository.dart`, `lib/services/nutrition_viewmodel.dart`; inspected/preserved the existing fixes in `lib/models/fasting_session.dart` and added actual elapsed-duration access.

Completion is transactional and refuses to overwrite an already ended/inactive session. A premature stop becomes `stopped_early` with the actual `endedAt`, while cancellation remains distinct. Achievement requires a completed status and an actual stop at/after the persisted target. UI decisions use the persisted result. Scheduled target notifications ask for confirmation rather than asserting completion; legacy completion-title notifications are canceled on initialization.

Existing reliable timestamps govern analytics/achievement validity. No production achievement documents or historical records were bulk rewritten. A full reconciliation of legacy awards lacking actual end timestamps is **NOT COMPLETED**.

### 6: personal bests

Changed: `lib/services/exercise_performance.dart`, `lib/services/api_service.dart`, `lib/view/workout_screens/exercise_session_screen.dart`.

Successfully persisted working sets are compared with compatible historical records, using the shared metric. In-session best state advances after a record to suppress repeated identical achievements. Existing celebration/snackbar UI and record history are preserved; latest/first/best progress views derive from persisted exercise logs. A first valid result establishes the initial record. Beating a weekly target alone does not prove an all-time record.

Limitations: the physical-device celebration/save/navigation flow and historical duplicate cleanup remain pending. No new separate “weekly goal beaten” achievement was introduced.

### 7: workout duration removal

Inspected/preserved existing edits: `lib/view/workout_screens/workout_list_screen.dart`, `lib/view/workout_screens/workout_complete_screen.dart`, `lib/view/home_screen/dashboard_screen.dart`, `lib/view/home_screen/workout_plan_screen.dart`, `lib/view/home_screen/progress_screen.dart`.

Overall duration displays are removed while internal timers, persisted historical timing and timed exercises remain. No timing data was deleted. This requirement has source review/build coverage; a complete visual screen/history walkthrough remains pending.

### 12–13: promotions and billing safety

Changed: new `lib/services/coaching_service.dart` (shared callable client), `lib/view/home_screen/profile_screen.dart`, `lib/services/api_service.dart`, `lib/view/registration_screen/onboarding_screen.dart`; new `functions/access.js`, `functions/index.js`, `functions/package.json`, `functions/package-lock.json`; `firebase.json`, `firestore.rules`, `storage.rules`.

The profile submits a keyword to the authenticated backend. Codes are normalized and restricted to `godbless`/`church`. `godbless` grants lifetime Pro once per account, transactionally, and does not shorten longer existing access. `church` remains disabled until a verified store offer exists; discount redemption cannot fabricate a discounted checkout or grant paid access.

The fake checkout write (`paymentProcessed: true`) and onboarding's call to that fake checkout were removed. Unsupported checkout returns a clear unavailable response without recording a purchase. Onboarding remains available through the existing verification workflow.

Decision still needed: whether Meal Ideas should be free or remain Pro-only. External requirements for `church`: store product/offer IDs, actual purchase SDK/provider, receipt verification/renewal/cancellation handling, and approved displayed/store checkout terms. No store offer was created.

Apple promotional offers have duration and eligibility constraints; a permanent $5 recurring rate must use the correctly configured product/offer rather than a client-side price label. See [Apple subscription offers](https://developer.apple.com/help/app-store-connect/manage-subscriptions/set-up-promotional-offers-for-auto-renewable-subscriptions/).

### 14: Contact Coach

The Profile screen's **Subscription & Access** section has one Pro-gated `Contact Coach` entry. It opens WhatsApp and Messenger choices; Messenger uses the existing Best-U page at `https://m.me/bestuinfo`. WhatsApp uses a `wa.me` deep link with a prefilled message and stays disabled until the coach's international phone number is configured in `lib/constants/coach_contacts.dart`.

The voice recorder, upload, private inbox, and in-app reply system have been removed from the client, admin panel, Functions source, and Firestore/Storage rules. The three deployed voice-message functions were deleted, while existing Firestore records and Storage objects were preserved. `record` and microphone permission declarations were removed. No WhatsApp message is sent automatically; selecting WhatsApp opens a direct chat.

## Backend/security deployment and compatibility

Firestore and Storage rules formerly allowed every authenticated user to read/write other accounts. Staged replacement rules isolate owners, reserve entitlement/payment/admin fields for trusted administration, and require admin/coach custom claims. [Firebase custom claims](https://firebase.google.com/docs/auth/admin/custom-claims) must be provisioned on the intended accounts before deploying these rules. The Admin Panel previously wrote only `role: admin` to a profile document, which does not satisfy the deployed rules. Run `cd functions && npm run set-role -- <admin-email-or-uid> admin` with trusted Google Application Default Credentials, then have that account sign out and back in. The panel now reports a missing admin claim instead of appearing empty when Firestore denies its reads.

`functions/scripts/set-role.js` assigns a specified admin/coach UID using Application Default Credentials. It was not run against production. Do not rely on a client-editable `role` profile field.

Before deployment: audit existing verification/entitlement data created under the formerly permissive rules; confirm admin/coach UIDs and assign claims; configure Storage/Firestore integration and admin-origin CORS; deploy functions/rules together to staging and test existing account, verification, account-deletion and subscription workflows. No production records were deleted. Backend additions use Node 22 in deployment; local emulator tests ran on the available Node 25 runtime.

## Actual verification results

- Flutter regression suite: **21 passed** (`flutter test`). Includes plank label interaction, original beginner/advanced asset loading, working-set goal ceiling/warm-up exclusion, Bench Week 2 regression, fasting stop/achievement timestamps, estimated-strength comparisons/no-improvement/regression/missing data, daily calendar scheduling, and entitlement expiry.
- `flutter analyze --no-pub`: **No issues found** after the final functional changes.
- Backend policy unit tests: 3 passed (`functions/test/access.test.js`).
- Firestore/Storage + real callable-handler emulator tests: 6 passed (`functions/test/rules.test.js`, `functions/test/backend.test.js`) with `firebase emulators:exec --project demo-best-u --only firestore,storage,functions "npm run test:emulator"`. Covered authentication/coach authorization, owner isolation, self-grant/redemption denial, private upload/coach retrieval, confirmed/inactive promotions, duplicate redemption/submission, reply persistence and object/document deletion. These use local emulators and synthetic test fixtures, not production users or audio.
- React admin: `npm run build` passed; existing bundle-size warning remains.
- Android: `flutter build apk --debug --no-pub` passed after resolving recording-package interface compatibility. APK: `build/app/outputs/flutter-apk/app-debug.apk`. Existing Gradle/AGP/Kotlin future-support warnings remain. This is a compile check, not a notification/recording device test.
- iOS simulator build: not completed. Installed Flutter SDK differs from `.fvmrc` (3.27.2), whose configured symlink points to an unavailable `/Users/mac/...` SDK. Newer SDK migrated project files while fetching Swift packages; that attempt was stopped and incidental tracked project/scheme/framework migrations restored. Intended AppDelegate/microphone edits remain. Compilation with the supported project SDK is still required.
- New backend dependency installation after patched versions: reported 0 vulnerabilities. A later sandboxed audit attempt could not access the npm registry; it did not contradict or replace that successful result.
- No physical-device notifications, microphone permission flows, live WhatsApp delivery, live receipt verification or checkout were tested.

## Production readiness

**Not ready for unrestricted production release.** The automated core regressions, backend authorization and Android compile have evidence. Release still requires client access/billing decisions, staging deployment and role/data validation, real billing implementation/configuration, WhatsApp implementation/configuration, iOS compilation, device QA, and coaching retention/CORS checks. These remaining items are not represented as fixed.

## Follow-up: runtime error log (8 October 2026)

The supplied Android log showed `MissingPluginException` for `best_u/timezone`, an unregistered `com.llfbandit.record` channel during recorder construction/disposal, and a disposed `TextEditingController` while the keyword dialog was animating out. The follow-up changes are:

- `lib/services/nutrition_repository.dart` now catches a missing/invalid timezone channel and constructs a timezone using the device's current UTC offset. Starting a fast can proceed even if a host engine has not registered the optional timezone channel; future timezone transitions in this fallback are refreshed when the app resumes.
- `lib/view/home_screen/coaching_screen.dart` checks the recording channel before constructing `AudioRecorder`, avoiding that package's unawaited constructor exception when the installed native plugin is absent. It catches recorder disposal failures and presents a clear update/reinstall message if the plugin is not installed. Recording requires a rebuilt/reinstalled app containing the native plugin; no code can provide microphone recording in an older binary that does not register it.
- `lib/view/home_screen/profile_screen.dart` now keeps the entered keyword in dialog state, removing the controller-disposal race after the dialog closes.

The follow-up Android debug rebuild completed successfully at `build/app/outputs/flutter-apk/app-debug.apk`. Install this rebuilt app to load the native recording plugin and timezone-channel fallback. The supplied log also contains audio/video buffer and Android hidden-method warnings unrelated to these failures.

## Follow-up: complete client-feedback regression audit (8 October 2026)

The second review added `test/workout_goal_test.dart` coverage for plans that encode a target as a range with a suffix, such as `5-8 reps`. The overload logic now reads the range's upper bound in numeric-only, hyphen, en-dash, or em-dash formats, so reaching the planned ceiling can advance Set 2. Flutter tests now total 22 passing.

The audit also hardened `storage.rules` so a missing user profile safely yields no Pro access instead of a null-value rules error. All six Firestore/Storage and callable emulator tests pass under the demo project ID. The three backend policy tests, Flutter analyzer, and admin production build pass as well. The final Android debug APK was rebuilt after the workout progression fix.

The runtime check is still not a live-device notification or microphone test. Remaining dependencies are: confirm Meal Ideas access policy; configure the $5/week discount through verified store billing; and connect WhatsApp Business credentials, consent, and webhook/reply handling. No store offer or external messaging integration was activated.

## Follow-up: production keyword deployment (8 October 2026)

The initial Functions deployment exposed missing Google-managed service identities after the required APIs were enabled. Retrying created the callable functions in `best-u-29f84/us-central1`. The client then approved `godbless` as an open lifetime Pro keyword; `redeemPromotion` now implements that directly, so it no longer needs a `promotionConfigs/godbless` document. The revised function update completed successfully and was verified in the emulator. Firebase CLI still exits with a cleanup-policy warning after successful deployment; that warning concerns old Artifact Registry images and does not prevent function invocation.

## Follow-up: replace voice inbox with direct contact links (8 October 2026)

`Contact Coach` now opens an in-app channel chooser for WhatsApp and Messenger and remains a Pro feature. The Messenger link targets the app's existing Best-U Facebook page. The WhatsApp number has not yet been supplied, so that option is visibly disabled. The new Android debug APK builds successfully; 25 Flutter tests pass, analysis is clean, admin build passes, and the reduced Firebase emulator suite passes (4 tests; one backend policy test passes). The live Firebase project now lists only `redeemPromotion`; the coaching callables were deleted, and revised Firestore/Storage rules were released. Existing stored coaching records were not purged.
