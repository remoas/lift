# Lift · Voice food log

Draft by CDO, 28 Nov 2026, after Ben’s 10:29am Bermuda-time yes: “Yes, have CDO and the iOS Developer design and scope the voice food log for Lift, no build or paid AI yet.” Drafts only. Nothing ships, goes to TestFlight or is published without Ben’s own yes. No branch or PR from CDO.

Tokens are from `DESIGN.md`. Engineering scope (speech paths, USDA table, models, effort) is in `design/voice-food-log-scope.md`. This file is the UI: states, copy, and acceptance criteria 124–138, numbered after AC 123 in `delta-live-activity-bodyweight.md`.

Mocks: **current frames are in `design/redesign-v2/`** (`F1-food` … `F11-permission`, light and dark, on `board.png` there), after Ben moved food to its own tab at 12:38pm. The older frames in this folder (`01-today` … `08-preparing`) show food on Log and are **superseded**; they are kept for the record only. Inter stands in for SF Pro.

---

## Decisions, 28 Nov 2026

Closed 12:27pm AST (Bermuda, UTC-4), 28 Nov 2026, Ben via Grok Bot: “Yes, use your picks for the food log: gate on older iPhones, label estimates, Health off by default, protein goal, Watch later, English only.”

The same 12:27pm relay also asked that the mic be the obvious action, and that “Type a meal” be demoted to a small link so it does not read as the mic’s label.

1. Lift keeps the iOS 17 minimum. Voice (mic, Preparing, Listening) is iOS 26+ only (SpeechAnalyzer + SpeechTranscriber + AssetInventory). There is no SFSpeechRecognizer fallback in v1. On iOS 17–25 — and on an iOS 26 device where SpeechTranscriber is unavailable — the mic is hidden and only Type a meal remains (`F3-food-no-mic`), as a proper secondary button. There is no voice entry on those devices.
2. Figures are always labelled “about”; a range is not shown unless Ben asks later.
3. HealthKit dietary write (protein and energy) is in v1 as a Settings opt-in, off by default. Do not prompt at first meal save.
4. The protein goal is optional and off by default, as designed above. `F2-food-goal` is the goal-on state.
5. Apple Watch dictation is out of v1; later.
6. Speech is English (en-US) only at launch.
7. **Food is its own tab.** Ben, 12:38pm AST (Bermuda, UTC-4), 28 Nov 2026, relayed by Grok Bot: “I think the food log should be a seperate tab to the exercise log”. The tab bar is **Log / Food / History** (Food in the middle, `fork.knife`). Protein, meals and the mic are removed from Log; Log is exercise-only again. On the Food tab the mic is the one primary action (Ember fill), since there is no competing workout primary there. After the 12:57pm redesign approval and the scope review, the mic is an in-content 56 pt Ember button (“Say what you ate”) under the protein card — not a floating pill — so it never collides with the rest accessory (`tabViewBottomAccessory` on iOS 26, a docked pill on iOS 17–25). The iOS 26 tab bar is the system glass bar. Toasts sit above the accessory. Everything else above is unchanged: voice iOS 26+ with Lift still on iOS 17, figures always “about”, Health off by default, protein goal optional and off, Watch later, en-US only, and Not sure uses the USDA default portion.

---

## 1. What it is

One mic on the Food tab on iOS 26+. You speak a meal (“two eggs, toast and a protein shake”). Lift shows rough calories and protein, asks at most one or two follow-up questions with tappable chips, and keeps a daily protein total on the Food tab, separate from the workout log. There is always a type-it-instead path that does not need speech or a model: a manual form for a food name plus optional calories and protein, not a typed sentence sent through the USDA matcher.

Speech stays on the iPhone. Automatic estimates come only from a bundled USDA FoodData Central table, never from a language model. A model, when available, may extract names and portions; it must not invent kcal or protein. Listening does not wait on Apple Intelligence; keyword matching can still produce USDA estimates when Foundation Models are missing. Every figure the user sees is labelled as an estimate (“about”), including values they type or edit.

## 2. Food tab (its own tab, Ben 12:38pm)

Food is the middle tab of **Log / Food / History** (`fork.knife`). Log carries no protein, meals or mic. Styling follows `design/redesign-v2/spec.md` (warm canvas, raised cards, SF Pro Rounded numbers). Frames: `F1-food`, `F2-food-goal`, `F3-food-no-mic`, `F4-food-empty` in `design/redesign-v2/renders/`.

Layout, top to bottom: a date eyebrow (“Saturday 28 November”), the title **Food** (`largeTitle`), a protein card, **Meals today**, and the small Type a meal link. No routines, no Next up, no workout content.

**Protein card, no goal (default)** (`F1-food`): label “Protein today”, then “about **96** g” (“about” in `textSecondary`, the number in 56 pt SF Pro Rounded heavy, tabular), then a caption “About 1,280 kcal across 3 meals.” No progress line.

**Goal on** (`F2-food-goal`): “about **96** of 160 g”, a 6 pt `textPrimary` progress line on a `bgSunken` track (never Ember), and “About 64 g to go. Change the goal in Settings.” Past the goal the line is full and the copy stays “{n} of {goal} g”: no danger colour, no shaming. The goal is optional and off by default; it is set in Settings › Food › Protein goal.

**Empty day** (`F4-food-empty`): “0 g”, “Nothing logged yet today.”, a short example (“Two eggs, toast and a protein shake.”), “Stays on your iPhone.”, the in-content mic, and Type a meal.

**iOS 26+**: the mic is the obvious, primary meal action: an in-content Ember-filled 56 pt button, **Say what you ate**, with a mic glyph, placed under the protein card (or under the empty-day lede). It is not a floating pill. Accessible label “Log a meal by voice”. **Type a meal** is a small `textSecondary` text link (15 pt, 44 pt hit target) directly under the Meals today list, well away from the mic so it cannot be read as the mic’s label. It is not Ember.

**iOS 17–25, and iOS 26 when SpeechTranscriber is unavailable** (`F3-food-no-mic`): the mic button is hidden. **Type a meal** is a proper secondary button: full width, 56 pt, `bgRaised` with card elevation, `textPrimary`, under the protein card and above Meals today. It is the only meal entry and is not Ember fill.

Meals are 58 pt rows inside one card: name, “{time} · about {kcal} kcal”, and “about **{n}** g” trailing. Tap a row to edit.

The daily total is the sum of Lift’s own meal entries for the local calendar day, not a HealthKit read.

## 3. Listening and preparing

The mic, Listening, and Preparing are iOS 26+ only (SpeechAnalyzer + SpeechTranscriber + AssetInventory). Tapping the mic requests microphone permission only then, using the usage string in the engineering scope. There is no SFSpeechRecognizer fallback in v1. Because voice is gated to iOS 26, Preparing can use AssetInventory’s determinate progress bar; that bar does not have to be faked on older iOS.

**Preparing** (`F6-preparing`; formerly `08-preparing`) is the speech-locale download, not Foundation Models or Apple Intelligence. First use may download the en-US speech asset through AssetInventory. Same sheet as Listening: “Getting ready to listen”, “A one-time speech download. Stays on your iPhone.”, a quiet 3 pt `textPrimary` determinate progress line, and Type instead. Listening must not wait on Apple Intelligence being downloaded or enabled; keyword matching can estimate without it. If the speech download fails (offline or otherwise), do not dead-end: use the error pattern in §6, “Connect to the internet and try again, or type the meal instead.”

**Listening** (`F5-listening`; formerly `02-listening`): a sheet over the Food tab. Eyebrow “Listening”, a muted line **“Stays on your iPhone”**, a live transcript with a `textPrimary` caret, a 64 pt Ember filled **Stop** (the one primary of this state), and **Type instead**. Reduce Motion: no pulse or scale; `fadeReduced` only.

**After Stop** (no new full frame): the same sheet shows a short wait — a one-line **“Estimating…”** in `textSecondary`, in place of the Stop control — then continues to follow-up or the parsed result. No pulse or scale; Reduce Motion uses `fadeReduced` only. Do not invent a separate estimating screen.

## 4. Follow-up

At most one or two questions, and only when confidence is low (missing portion, cooking oil, ambiguous name). Prefer chips (`F7-follow-up`; formerly `04-follow-up`). Fixture: “How big was the shake?” with **1 scoop** and **2 scoops**. The selected chip is Ember fill with `onAccent` text (selection). Unselected chips are `textPrimary` on `bgSunken`. **Not sure** is `textSecondary`, not Ember. Tapping **Not sure** uses the USDA default household portion for that food, still marked “about”. “Type an amount” is always available. No third question; if it is still unclear after the allowed questions, use the same USDA default portion, marked “about”. Chip morph uses `springBanner`. Answering a chip continues to the parsed result; no extra Continue.

## 5. Parsed result, edit, save

**Parsed** (`F8-parsed`; formerly `03-parsed`): “This meal”, then the total in the form **“About 640 kcal, 52 g protein”**. Each item uses the same wording (“about 150 kcal, 12 g protein”). The word **about** is required on every estimated total and item line, including typed or edited values. A caption, “Estimates, based on what you said.” A quiet source line: **“Source: USDA FoodData Central”**, only when at least one figure on the sheet came from the bundled table. Hide that line when every value was typed or edited by hand. Each row has a 44 pt **Edit**. **Save** is the Ember filled primary of this state.

If nothing in the table matches, show the transcript and let the user pick or type; do not invent numbers.

**Edit item** (`F10-edit`; formerly `06-edit`): name, calories, protein, and an optional note. Fields show the raw values (340 kcal, 34 g). Lists and totals still say “about”. Helper: “These are still estimates.” Repeat the USDA source line only if this item still has a USDA-derived figure; hide it when the values are typed or fully edited. **Done** is the Ember text primary. **Delete item** is `danger` text, 44 pt. Sheets swipe to dismiss.

**Saved** (`F9-saved`; formerly `05-saved`): the meal is added, the protein total updates (fixture: “about 148 g”), and the new meal row is briefly tinted `accentSoft`, and a 5 s toast “Meal saved · **Undo**” sits above the rest accessory if one is showing, otherwise above the Log / Food / History tab bar, same pattern as workout discard. Undo removes the meal, restores the total, and deletes any HealthKit sample if one was written. No confirm popups. User-edited values remain estimates in lists and totals.

Full USDA citation (for Settings or legal copy, not the in-screen line): “U.S. Department of Agriculture, Agricultural Research Service. FoodData Central, 2026. fdc.nal.usda.gov.”

## 6. Type-it path and errors

A type-it path is available from the Food tab on every supported iOS version, and on iOS 26+ also from Listening, Preparing, follow-up, and every error. It is a **manual form**, not a typed equivalent of speech: a food name plus optional calories and protein numbers, then **Add meal** (Ember filled primary of that state). Typed figures are not looked up in USDA; they are stored as entered and still labelled “about” in lists and totals. The form works with no model and no mic. Do not imply that typing a sentence such as “two eggs, toast and a protein shake” will be parsed against the table.

**Mic permission denied** (`F11-permission`, formerly `07-permission`, iOS 26+): “Couldn’t use the mic.” “Lift doesn’t have permission to hear you. You can turn this on in Settings, or type the meal instead.” **Open Settings** is an Ember text link. The manual type form is on the same sheet (food name, optional calories, optional protein). The same layout is used for recognition or estimation failures, with plain-language copy (“Couldn’t hear that”, “Couldn’t estimate this meal”). No dead end.

## 7. Ember, type, motion

Ember is used on: the in-content mic button on the Food tab (fill; the tab’s one primary), Listening Stop (fill), Save meal / Add meal / Done when that is the state’s primary, selected chips, Open Settings as a text link, and the selected Food tab. Never on protein numbers, the progress or download line, estimates, “Not sure”, “Type a meal” (link or secondary button), “Type instead”, or the “Estimating…” wait.

Sentence case. SF Pro (Inter in the mocks). Tabular numerals. No uppercase labels, no generic card grids, no stat strips. Contrast holds to WCAG AA on the `DESIGN.md` tokens and the redesign-v2 delta. Hit targets are 44 pt (the mic button is 56 pt; Stop is 64 pt, matching the stepper token). Sheets use a 28 pt top radius (redesign-v2) and swipe to dismiss.

## Acceptance criteria (124–138)

124. Food is its own tab, the middle of **Log / Food / History** (`fork.knife`) (Ben, 12:38pm AST, 28 Nov 2026). Log shows no protein, meals or mic. The Food tab shows the day’s protein in a card: “about {n} g” with no goal (the default) and no progress line; with a goal, “about {n} of {goal} g” with a 6 pt `textPrimary` progress line on `bgSunken`. Past the goal the line is full and the copy is unchanged; no danger colour. An empty day shows “0 g”, “Nothing logged yet today.” and an example sentence (`F4-food-empty`).

125. On iOS 26+, the Food tab’s one primary is the mic: an in-content Ember-filled 56 pt button “Say what you ate” with a mic glyph, accessible label “Log a meal by voice”, under the protein card. It does not float, so it does not collide with the rest accessory. “Type a meal” is a small `textSecondary` text link (44 pt hit target) under the Meals today list, not adjacent to the mic. On iOS 17–25 — and when SpeechTranscriber is unavailable — the mic is hidden and “Type a meal” is a proper secondary button (`F3-food-no-mic`): 56 pt, full width, `bgRaised`, `textPrimary`, not Ember fill. Logged meals sit under “Meals today”.

126. On iOS 26+, Listening shows a live transcript, the muted line “Stays on your iPhone”, a 64 pt Ember Stop, and Type instead. Speech is on-device (SpeechAnalyzer, en-US). Reduce Motion uses `fadeReduced` only; no pulse or scale.

127. On iOS 26+, first use that needs a speech-locale model shows Preparing: “Getting ready to listen”, “A one-time speech download. Stays on your iPhone.”, a determinate AssetInventory progress line, and Type instead. Preparing is the speech asset, not Foundation Models or Apple Intelligence, and is not shown on iOS 17–25. Listening does not wait on Apple Intelligence. A failed download uses the §6 error pattern and the type path.

128. After speech, at most one or two follow-up questions appear, and only when confidence is low. Chips are 44 pt; the selected chip is Ember fill. “Not sure” is `textSecondary`. A type-an-amount path is available. There is no third question.

129. Automatic estimates come only from the bundled USDA table, never from a language model. The parsed meal and each item label every figure as an estimate, in the form “about {kcal} kcal, {n} g protein”, including values the user types or edits. The source line “Source: USDA FoodData Central” appears on the parsed sheet and the edit sheet only when at least one figure on that sheet still came from the table; hide it when nothing did. Save is the Ember filled primary. Every item is editable.

130. Edit can change name, calories, protein, or note, or delete the item. Lists and totals still say “about”. Delete and Save use a 5 s Undo toast, the same pattern as workout discard. No confirm popups.

131. Saving adds the meal, updates the day’s protein total, and shows “Meal saved · Undo” for 5 s. Undo removes the meal, restores the total, and deletes any HealthKit sample if one was written. HealthKit write is a Settings opt-in, off by default.

132. A type-it path is available from the Food tab on every supported iOS version, and on iOS 26+ also from Listening, Preparing, follow-up, and error states. It is a manual form — a food name plus optional kcal and protein, then Add meal — not a sentence parsed against USDA. It works with no mic and no model. Typed figures are stored as entered and still labelled “about”.

133. If mic permission is denied, or recognition, estimation, or the one-time speech download fails, the type path is presented with a plain-language reason and, when relevant, Open Settings. If nothing matches the table, the transcript is shown and the user can pick or type. No dead end.

134. Ember is limited to the rules in §7. Protein numbers, the progress and download lines, estimates, “Not sure”, “Type a meal”, and “Estimating…” never use Ember.

135. Contrast meets WCAG AA on `DESIGN.md` tokens plus the `redesign-v2/spec.md` token delta (including `accentText` for orange text). Hit targets are 44 pt (mic button 56 pt, Stop 64 pt). Sentence case, tabular figures, no uppercase labels, no generic card grids, no stat strips. Sheets use a 28 pt top radius and swipe to dismiss.

136. Visual QA of the Food tab frames `F1-food` … `F11-permission` in `design/redesign-v2/renders/` in light and dark, including `F2-food-goal`, `F3-food-no-mic`, `F4-food-empty` and `F6-preparing`, plus `design/redesign-v2/board.png`. The older `design/food-log/` frames are superseded. Drafts only: no paid AI, no API key, no branch, PR, or build in this pass. Nothing goes to TestFlight without Ben’s own yes.

137. After Stop, the Listening sheet shows a short in-sheet wait (“Estimating…”) and then follow-up or the parsed result. There is no separate estimating screen. Listening and Preparing do not block on Foundation Models; keyword matching can produce USDA estimates without them.

138. Tapping “Not sure” (and any case still unclear after the allowed questions) uses the USDA default household portion for that food, still labelled “about”.

## Frames

Current frames (Food tab, after Ben’s 12:38pm move) are in `design/redesign-v2/renders/`, `-light.png` and `-dark.png`; source `design/redesign-v2/mock.html`; overview `design/redesign-v2/board.png`.

| Current (redesign-v2) | State | Supersedes (this folder) |
|---|---|---|
| `F1-food` | Food tab, iOS 26+, no goal: “about 96 g”, in-content “Say what you ate”, Type a meal link under the meals | `01-today` |
| `F2-food-goal` | Goal on: “about 96 of 160 g”, neutral progress line | `01b-today-goal` |
| `F3-food-no-mic` | iOS 17–25 / no SpeechTranscriber: no mic, Type a meal secondary button | `01c-today-no-mic` |
| `F4-food-empty` | Empty day: “0 g”, example sentence, in-content mic | (new) |
| `F5-listening` | Live transcript, Stays on your iPhone, 64 pt Stop, Type instead | `02-listening` |
| `F6-preparing` | One-time speech download, determinate line, Type instead | `08-preparing` |
| `F7-follow-up` | Question 1 of 2, chips, Not sure (USDA default portion), Type an amount | `04-follow-up` |
| `F8-parsed` | “about 52 g protein · 640 kcal”, items, USDA source, Save meal | `03-parsed` |
| `F9-saved` | “about 148 g”, new meal tinted, Meal saved · Undo | `05-saved` |
| `F10-edit` | Edit fields, still-estimates note, USDA source, Delete item | `06-edit` |
| `F11-permission` | Mic denied, Open Settings, manual form, Add meal | `07-permission` |

The files in this folder (`01-today` … `08-preparing`, `mock.html`, `board.png`) are kept for the record and show the superseded food-on-Log layout.
