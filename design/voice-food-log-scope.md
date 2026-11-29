# Voice food log — scope

Draft only. Ben approved scoping at 10:29am AST, 28 Nov 2026: “design and scope the voice food log for Lift, no build or paid AI yet.” No code merged, no API signups, no spend.

UI is CDO’s pass: the current frames are `F1-food` … `F11-permission` in [`design/redesign-v2/renders/`](redesign-v2/renders/) (each `-light` / `-dark`), after Ben moved food to its own tab at 12:38pm AST; the older `design/food-log/` frames (`01-today` … `08-preparing`) show food on Log and are superseded. States, copy, and acceptance criteria **124–138** are in [`food-log/spec.md`](food-log/spec.md). This file is the engineering scope; it follows those screens and does not invent new ones.

## Decisions

Closed 12:27pm AST, 28 Nov 2026, Ben via Grok Bot: “Yes, use your picks for the food log: gate on older iPhones, label estimates, Health off by default, protein goal, Watch later, English only.”

1. **iOS 17 minimum stays; voice is gated to iOS 26.** The mic, Preparing, and Listening use SpeechAnalyzer + SpeechTranscriber and AssetInventory’s determinate progress bar. On iOS 17–25 — and on an iOS 26 device where SpeechTranscriber is unavailable — **hide the mic** and keep the manual type-it path, protein total, meals, edit, optional goal, and Health toggle. The mic is never shown next to Type a meal: on iOS 26+ it is the Food tab’s “Say what you ate” pill above the tab bar, with Type a meal as a small link under Meals today; without voice, Type a meal is a full-width secondary button and the only entry (`F3-food-no-mic`, ACs 125 and 132). There is no SFSpeechRecognizer fallback in v1.
2. **Estimates are always labelled “about.”** Parsed total and each item use “about {kcal} kcal, {n} g protein” (fixture: “About 640 kcal, 52 g protein”). Meal rows use “about {n} g”. Edit fields show raw values with the helper “These are still estimates.” No range unless Ben asks later.
3. **HealthKit dietary write is in v1**, as a Settings opt-in, **off by default.**
4. **Protein goal is optional and off by default.** Default Food tab (`F1-food`): protein card “about {n} g”, no progress line. Once set (`F2-food-goal`): “about {n} of {goal} g” and a quiet `textPrimary` progress line — never Ember. Past the goal, the line is full and the copy is unchanged. Set in Settings › Food › Protein goal.
5. **Watch dictation is out of v1;** later, system dictation parsed on the iPhone.
6. **Speech is English (en-US) only** at launch. Type-it accepts whatever the user types.

## Summary for CDO (~10 lines)

Food is its own tab, the middle of Log / Food / History (Ben, 12:38pm AST, 28 Nov 2026); Log is exercise-only again. One mic on the Food tab (iOS 26+, the “Say what you ate” pill), you speak a meal in English (en-US), Lift shows rough calories and protein labelled “about”, asks at most 1–2 follow-up chips, and keeps the day’s protein total in a card at the top of the Food tab. The protein goal is optional and off by default (`F1-food` vs `F2-food-goal` in `design/redesign-v2/renders/`). Speech is on-device SpeechAnalyzer + SpeechTranscriber: first use may show **Preparing** `F6-preparing` (AssetInventory determinate bar), then **Listening** `F5-listening` works offline, with a live transcript. Lift’s deployment target stays iOS 17; on older iPhones the mic is hidden and only **Type a meal** remains. A type-it path is also available from Listening, Preparing, follow-up, and errors (`F11-permission`) and works with no mic and no model. Watch is later. Parsing stays free: Foundation Models (iOS 26+, Apple Intelligence on, 4,096-token context) extract names and portions when available, then a keyword matcher looks up numbers in a bundled USDA FoodData Central table (CC0 1.0; measured 28 Nov 2026 at 13,631 foods, 1.69 MiB JSON; the built table on branch `food-log` keeps the 13,598 foods with both energy and protein, 1.6 MB TSV). The language model must not invent kcal or protein. SwiftData: MealEntry and FoodItem, plus Settings for the optional protein goal and the HealthKit opt-in (off by default). In-app totals come from Lift’s own entries. Hardest parts: matching speech to the right food and portion, and falling back to keyword matching when Apple Intelligence is missing. Effort: about 12–15 engineering days for an iPhone MVP covering ACs 124–138. All of Ben’s food-log questions are closed (12:27pm AST, 28 Nov 2026).

## Screens and flow

Log is the current home from `delta-quick-log.md` (ACs 62–68), not the old routine-based Today. Tabs are Log and History only.

| Frame | State |
|---|---|
| `F1-food` (was `01-today`) | Food tab, no goal: protein card “about 96 g”, Meals today, small Type a meal link under the list, “Say what you ate” mic pill above the tab bar (hidden on iOS 17–25, where `F3-food-no-mic` shows Type a meal as a secondary button instead) |
| `F2-food-goal` (was `01b-today-goal`) | Goal set: “about 96 of 160 g” and the quiet progress line |
| `F3-food-no-mic` | iOS 17–25 or no SpeechTranscriber: no mic; Type a meal is a full-width secondary button and the only entry |
| `F4-food-empty` | Empty day: “0 g”, “Nothing logged yet today.”, example sentence, mic pill |
| `F6-preparing` (was `08-preparing`) | iOS 26+ first-use locale-model download: “Getting ready to listen”, “A one-time speech download. Stays on your iPhone.”, determinate progress line, Type instead |
| `F5-listening` (was `02-listening`) | iOS 26+: “Listening”, “Stays on your iPhone”, live transcript + caret, 64 pt Ember Stop, Type instead |
| `F7-follow-up` (was `04-follow-up`) | At most 1–2 chip questions when confidence is low (fixture: “How big was the shake?”) |
| `F8-parsed` (was `03-parsed`) | “This meal”, “About 640 kcal, 52 g protein”, item lines, USDA source, Save |
| `F10-edit` (was `06-edit`) | Name, calories, protein, optional note; raw field values; “These are still estimates.”; USDA source; Delete item |
| `F11-permission` (was `07-permission`) | Mic denied on iOS 26+ (same layout for other failures): reason, Open Settings, type form, Add meal |
| `F9-saved` (was `05-saved`) | Total updates (fixture: “about 148 g”), 5 s “Meal saved · Undo” toast above the mic pill and the Log / Food / History tab bar |
| `board.png` | Contact sheet of the frames |

**Flow (iOS 26+).** Mic → Preparing only if a speech locale model must be downloaded → Listening → optional Follow-up → Parsed → Save (or Edit, then back to Parsed or a saved row). Type a meal / Type instead can be taken from the Food tab, Listening, Preparing, follow-up, and every error, and lands on the type form (name + optional kcal and protein, Add meal). Failed download, denied mic, or recognition/estimation failure uses the §6 / AC 133 error pattern; no dead end. If nothing in the USDA table matches, show the transcript and let the user pick or type; do not invent numbers.

**Flow (iOS 17–25).** No mic, Preparing, or Listening. Type a meal on the Food tab (a full-width secondary button, the only entry) opens the same manual form. Protein total, meals, edit, save, undo, optional goal, and the Health opt-in all work.

## Capture

Lift’s deployment target stays iOS 17 / watchOS 10 (`project.yml`) with the iOS 26 SDK. Do not raise the minimum. Voice is compiled and shown only where SpeechAnalyzer + SpeechTranscriber are available (iOS 26+).

**SpeechAnalyzer + SpeechTranscriber (iOS 26, the only voice path in v1).** Apple documents that transcriber modules do not send the user’s voice to Apple’s servers. Locale is **en-US** only at launch. Locale models install through AssetInventory: network may be required once, then the model persists, is shared with other apps, and works offline. That first-use wait is **Preparing** (`F6-preparing`, AC 127) with a determinate progress bar. Volatile results drive the live transcript in **Listening** (`F5-listening`, AC 126); a finalized result follows after a little more context. Reduce Motion: `fadeReduced` only; no pulse or scale. If SpeechTranscriber is unavailable on a given iOS 26 device, hide the mic and keep type-it (same as iOS 17–25), rather than adding a second speech stack. DictationTranscriber and SFSpeechRecognizer are out of v1.

**iOS 17–25.** Hide the mic pill. **Type a meal** becomes the full-width secondary button under the protein card, plus the protein total, “Meals today”, edit, optional goal, and Health toggle. Do not show Preparing, Listening, or the mic-permission error as a voice failure (there is no voice to fail).

**Watch.** Out of v1. SpeechTranscriber is not documented on watchOS. A later path would be system dictation, parsed on the iPhone.

Request microphone permission only when the user taps the mic (iOS 26+):

- `NSMicrophoneUsageDescription`: “Lift listens when you tap the mic so you can log a meal by speaking.”

`NSSpeechRecognitionUsageDescription` is not needed in v1, because that authorization flow is for SFSpeechRecognizer, which we are not shipping.

Sources, 28 Nov 2026: [Asking Permission to Use Speech Recognition](https://developer.apple.com/documentation/speech/asking-permission-to-use-speech-recognition), [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber), [AssetInventory](https://developer.apple.com/documentation/speech/assetinventory), [WWDC25 277](https://developer.apple.com/videos/play/wwdc2025/277/).

## Estimating (no paid AI)

**Hybrid, with USDA as the only automatic source of numbers.** On iOS 26+, parse the transcript into foods, amounts, and cooking cues with Apple Foundation Models (`@Generable`) when `SystemLanguageModel.default` is `.available`. If the model is unavailable (device not eligible, Apple Intelligence off, or model not ready) or the result is unusable, fall back to keyword / unit parsing. Look up each food in the bundled table (FNDDS first, then Foundation, then SR Legacy) and scale kcal and protein from per-100 g values. Never let the language model invent kcal or protein.

User-typed or user-edited kcal and protein are allowed (type form and `F10-edit`) and still labelled “about” in lists and totals. They are not USDA-derived; do not pretend they are (see Conflicts).

Foundation Models are free and private, but limited: Apple Intelligence must be on, the device must be eligible, and the session context is 4,096 tokens. A short meal parse fits. Do not block Listening or Preparing on Foundation Models being ready — keyword matching can estimate without them. Preparing is only for the *speech* locale model.

The slim USDA table was built 28 Nov 2026 from official [FoodData Central downloads](https://fdc.nal.usda.gov/download-datasets/): Foundation Foods Oct 2026 (407 foods), SR Legacy Apr 2018 (7,793), FNDDS 2021–2023 (5,431) — **13,631 foods**, each with fdcId, type, name, kcal/100 g, protein g/100 g, and a default household portion when USDA provides one. Slim JSON is **1.69 MiB** (0.26 MiB gzip); vacuumed SQLite is **1.91 MiB**. Do not ship the raw archives (Foundation JSON 9 MB, SR Legacy JSON 205 MB / CSV 54 MB, FNDDS JSON 64 MB, Branded 3 GB). USDA publishes the data in the public domain under [CC0 1.0](https://fdc.nal.usda.gov/api-guide/) and asks for a citation. In-screen line (AC 129): “Source: USDA FoodData Central.” Full citation, for Settings or legal copy: “U.S. Department of Agriculture, Agricultural Research Service. FoodData Central, 2026. fdc.nal.usda.gov.”

Sources, 28 Nov 2026: [Foundation Models](https://developer.apple.com/documentation/FoundationModels/generating-content-and-performing-tasks-with-foundation-models), [TN3193](https://developer.apple.com/documentation/technotes/tn3193-managing-the-on-device-foundation-model-s-context-window).

## Follow-up, save, and the type path

Follow CDO copy and Ember rules in `food-log/spec.md` §§3–7 (ACs 124–135). Sheets use `radiusBanner` 18 at the top and swipe to dismiss. Numerals are tabular (`.monospacedDigit()`). Follow-up chips use the Arnab morph (`springBanner`). No confirm popups.

- **Follow-up** (`F7-follow-up`, AC 128): at most 1–2 questions, only when confidence is low. Selected chip is Ember fill; “Not sure” is `textSecondary`; “Type an amount” is always available. A chip answer goes straight to Parsed; no extra Continue. No third question. “Not sure”, and anything still unclear after the allowed questions, uses the USDA default household portion for that food, marked “about” (AC 138).
- **Parsed** (`F8-parsed`, AC 129): required “about” wording on the total and every item, caption “Estimates, based on what you said.”, USDA source line (only while a figure on the sheet still came from the table), 44 pt Edit per row, Ember Save.
- **Edit** (`F10-edit`, AC 130): name, calories, protein, optional note; Done is the Ember text primary; Delete item is `danger` text. Lists and totals still say “about”.
- **Saved** (`F9-saved`, AC 131): meal added, day’s protein total updates, 5 s toast “Meal saved · Undo” above the mic pill and tab bar, same pattern as workout discard. Undo removes the meal, restores the total, and deletes any HealthKit sample if one was written.
- **Type-it** (AC 132): available from the Food tab on every iOS version Lift supports, and on iOS 26+ also from Listening, Preparing, follow-up, and errors. Works with no mic and no model: meal name and optional calories and protein, then Ember **Add meal**. **Permission / error** (`F11-permission`, AC 133) is an iOS 26+ voice-path sheet: that form plus a plain-language reason and, when relevant, Ember text **Open Settings**.

## Data model and HealthKit

Follow CloudKit-backed SwiftData rules in `Models.swift`: defaults on every property, no unique constraints, optional relationships with inverses.

- **MealEntry:** `id`, `loggedAt`, `transcript` (nil if typed), `source` (`voice` / `typed`; `watchDictation` reserved for later), `confidence` (0–1, optional), `wasEdited`, denormalized `energyKcal` and `proteinGrams`, optional `healthKitFoodUUID` for undo, timestamps, items.
- **FoodItem:** `id`, optional `meal`, `name`, optional `fdcId` and USDA data type, `quantity` + `unit`, canonical `grams`, `energyKcal`, `proteinGrams`, `confidence`, `matchMethod` (`usdaKeyword` / `foundationModel` / `userPicked` / `manual`), `wasEdited`, optional `note`, and pre-edit kcal/protein.
- **Settings:** optional `proteinGoalGrams` (nil = off, the default) and `writeMealsToHealth` (false by default). No CDO Settings frames yet; keep both controls quiet and consistent with existing Settings.

The Log protein total is the sum of `MealEntry` rows for the local calendar day, not a HealthKit read.

**HealthKit write-back is in v1**, extending `HealthService` (today it only writes strength-training workouts). If the user turns the opt-in on and authorizes it, save an `HKCorrelation` of type food with `dietaryEnergyConsumed` (kcal) and `dietaryProtein` (g). Undo deletes it. Update `NSHealthUpdateUsageDescription`, e.g. “Lift saves finished workouts to Apple Health as Traditional Strength Training, and can save the protein and calories from meals you log.” Do not write values the user has not seen. Off by default; do not prompt at first meal save.

Sources, 28 Nov 2026: [Nutrition Type Identifiers](https://developer.apple.com/documentation/healthkit/nutrition-type-identifiers).

## Effort and risks

| Phase | Days | Scope |
|---|---|---|
| **MVP (iPhone, no paid AI)** | **12–15** | ACs 124–136, with voice gated to iOS 26 (SpeechAnalyzer + determinate Preparing only; no SFSpeechRecognizer path). Type-it, protein total, optional goal, and Health opt-in on iOS 17–26. Follow-up, parsed/edit/save, 5 s undo toast, en-US only, fixtures/QA. Gating removes the older-iOS speech work; the HealthKit Settings toggle is now in v1. |
| Later | 1–2 | Watch dictation → phone parse. |
| Later | 3–5 | Branded / restaurant foods, or a paid cloud parse. Other speech locales. |

**Risks.** Matching names and portions is the work that can slip. The keyword path must be solid, because Foundation Models will be missing when Apple Intelligence is off, even on iOS 26. First-run speech-model download can fail offline (AC 127 already sends people to the type path). Branded foods are out of the slim table. A second HealthKit prompt, if the user turns the opt-in on, may feel like permission fatigue. Older iPhones never see the mic; `F3-food-no-mic` shows that state.

## Conflicts and gaps

1. **Preparing is the speech locale model, not Foundation Models.** `F6-preparing` / AC 127 maps to AssetInventory for SpeechAnalyzer. Lift must not block listening on Apple Intelligence being downloaded or enabled; keyword matching can still produce USDA estimates. The frame caption “on-device language download” should be read as the speech asset, which matches the on-screen copy (“Getting ready to listen”).
2. **~~iOS 17–25 may not get a determinate Preparing bar.~~ Resolved.** Voice is not offered below iOS 26, so v1 does not have to fake AssetInventory progress on SFSpeechRecognizer. Older iPhones get type-it only (Decision 1). `food-log/spec.md` AC 125 and §2 hide the mic there; `F3-food-no-mic` is the frame.
3. **No “estimating” frame.** After Stop, parse + USDA lookup is not instant. The mocks go Listening → Follow-up or Parsed. Use a brief in-sheet wait (skeleton or a one-line “Estimating…”) that stays on the same sheet language; do not invent a new screen. Not a blocker, just missing from this pass.
4. **The type-it path is a manual form, not a typed equivalent of speech.** AC 132 and `F11-permission` are a name plus optional kcal and protein, then Add meal. They do not say that typing “two eggs, toast and a protein shake” will be parsed against USDA. “Type instead” on Listening can be read either way. MVP should ship the manual form as drawn. Running the matcher on a typed sentence would be an extension (still no invented numbers if nothing matches). This is the only meal-entry path on iOS 17–25.
5. **AC 129’s “Numbers come only from the bundled USDA table”** applies to automatic estimates, not to values the user types or edits. Those stay labelled “about” (AC 130). Related: the “Source: USDA FoodData Central” line is specified on both Parsed and Edit. If every figure on the sheet has been edited or was typed by hand, that line would be misleading — hide it, or say so, when no remaining value is USDA-derived.
6. **~~“Not sure” → midpoint estimate is undefined.~~ Resolved (AC 138).** “Not sure” uses the USDA default household portion for that food, still marked “about”.

None of these require paid AI, a new API signup, or a reopening of Ben’s decisions.

## Later: paid cloud (do not start now)

Costs use a fixed assumption: **580 input + 200 output tokens** per meal (short instructions, schema, and transcript; USDA stays on device). Volume: 1,000 or 10,000 MAU × 3 meals/day × 30 days = 90,000 or 900,000 meals/month. Prices checked **28 Nov 2026**. If a cloud parse is ever added, still look up kcal and protein in USDA (or a licensed database).

| Option | Official rate | / meal | 1k MAU / mo | 10k MAU / mo | Source (28 Nov 2026) |
|---|---|---|---|---|---|
| OpenAI `gpt-5-nano` | $0.05 in / $0.40 out per 1M tokens | **$0.000109** | $9.81 | $98.10 | [OpenAI pricing](https://developers.openai.com/api/docs/pricing) |
| Gemini 2.5 Flash-Lite | $0.10 / $0.40 | **$0.000138** | $12.42 | $124.20 | [Gemini pricing](https://ai.google.dev/gemini-api/docs/pricing) |
| Claude Haiku 5.5 (≤100k prompt) | $0.10 / $0.50 | **$0.000158** | $14.22 | $142.20 | [Anthropic pricing](https://platform.claude.com/docs/en/about-claude/pricing) |
| Gemini 3.1 Flash-Lite | $0.25 / $1.50 | **$0.000445** | $40.05 | $400.50 | [Gemini pricing](https://ai.google.dev/gemini-api/docs/pricing) |
| xAI `grok-4.3` (cheapest text model listed) | $1.25 / $2.50 | **$0.001225** | $110.25 | $1,102.50 | [xAI models](https://docs.x.ai/docs/models) |
| Edamam Nutrition Analysis, Enterprise Core | $299/month, 100,000 text-analysis lines; commercial; attribution required | **~$0.0033** at 1k MAU if under the cap | $299 (90k fits) | Cap exceeded (900k); Unlimited has no public price | [Edamam](https://developer.edamam.com/edamam-nutrition-api) |
| Edamam Enterprise Basic ($29, 10k lines) | Commercial use listed as “no”; 1k MAU already exceeds 10k lines | — | — | — | Same page |
| Nutritionix API | No self-serve price; partner / sales only | — | — | — | [Nutritionix](https://www.nutritionix.com/business/api) |
| USDA FDC API | Free; 1,000 requests/hour; needs a data.gov key (no signup now) | $0 | $0, but 10k MAU can exceed the hourly cap | Same | [FDC API](https://fdc.nal.usda.gov/api-guide/), [api.data.gov](https://api.data.gov/docs/developer-manual/) |

## Questions for Ben

All closed 12:27pm AST, 28 Nov 2026, Ben via Grok Bot (see Decisions). Nothing left open on gating, estimate labels, HealthKit, the protein goal, Watch, or launch language.
