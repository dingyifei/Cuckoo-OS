#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
started=$SECONDS
inputs=${TURBO_INPUTS:-"$HOME/projects/personal/turboio-inputs"}
mkdir -p "$inputs/locks" "$inputs/baseline"
lock="$inputs/locks/sim.lock"
until mkdir "$lock" 2>/dev/null; do sleep 5; done
trap 'rmdir "$lock"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

bundle=io.turboio.preview
app="$PWD/build/preview/TurboPreview.app"
shots="$PWD/build/preview-shots"
[[ -x "$app/TurboPreview" ]] || { echo 'PREVIEW SHOOT FAIL: build preview first' >&2; exit 1; }
mkdir -p "$shots"
one_pass=0
if [[ ${1:-} == --one-pass ]]; then one_pass=1; shift; fi
screens=("$@")
[[ ${#screens[@]} -gt 0 ]] || screens=(hub hub-running glasses settings settings-unset settings-nokey push-mode push-mode-unset push-mode-nokey push-ttsSpeed push-language push-language-rayneo push-api push-api-saved push-search push-search-saved push-aboutMe push-aboutMe-saved developer ota music music-timeout music-controls tiles tiles-v2 tiles-v3 tiles-v4 tiles-unread tiles-kept tiles-leave tiles-restore layout layout-tmg7 layout-failed layout-unread runtime runtime-backup runtime-backup-missing runtime-backup-incomplete runtime-backup-unchecked runtime-backup-older runtime-backup-unreported runtime-spare-bluetooth runtime-current push-diagnosticsRuntime flashcopy-new flashcopy-older flashcopy-first flashcopy-refused flashcopy-outdated flashcopy-again flashcopy-running flashcopy-finished flashcopy-installing flashcopy-other flashcopy-temperature flashcopy-installer-a flashcopy-installer-b flashcopy-noanswer flashcopy-transfer shell-idle shell-refused shell-result shell-error heading-idle heading-running heading-marks heading-uncalibrated heading-rejected heading-details heading-neutral heading-silent heading-refused heading-trip knob knob-tmg9 knob-tmg9-confirmed knob-tmg9-failed knob-tmg9-sending knob-tmg9-left knob-tmg8 lock-off lock-unlocked lock-locked lock-wrong lock-saved lock-failed lock-unread lock-update lock-nomotion lock-unsupported lock-none battery-ok battery-tmg18 battery-holding battery-recording battery-limit battery-right-unreadable battery-unsupported battery-none battery-lab-none battery-lab battery-readings battery-limit-choice battery-limit-off battery-lab-tmg18 battery-lab-right-unreadable battery-readings-right-unreadable battery-closed battery-closed-background voice nav nav-active captions knowledge-agent knowledge-legacy push-focus focus-custom focus-minutes focus-shortened focus-paused push-camera camera-running camera-stopped camera-linklost camera-quality push-developerApps push-dashboardEditor editor-draft editor-ai editor-crop editor-component push-recordings recordings-text recordings-lifelog recordings-files recordings-lifelog-files recordings-lifelog-busy push-subtitleHUD push-imageRXLab push-clenchLab push-testBench bench-lyrics bench-song bench-card bench-timer kit-home kit-settings kit-choice kit-form confirm-capture confirm-capture-answered confirm-capture-cancelled info-settings info-clenchLab info-knowledge info-menuLayout info-flashDump info-diagnosticsRuntime)
# The Menu and wheel page on Strix OS 1.0.7.22, and on glasses the phone no longer knows after a dropped link.
menu10722=(layout-10722 layout-10722-rows layout-unknown)
[[ $# -gt 0 ]] || screens+=("${menu10722[@]}")
# The recovery backup with a refresh state.
[[ $# -gt 0 ]] || screens+=(runtime-backup-verified runtime-backup-running runtime-backup-previous)
[[ $# -gt 0 ]] || screens+=(push-notifCounts push-notifCounts-saved)   # Notification counts: empty, and with made-up arrivals
[[ $# -gt 0 ]] || screens+=(knob-fast knob-fast-saved knob-fast-late)
[[ $# -gt 0 ]] || screens+=(reminders-ask reminders-off reminders-lists reminders-on reminders-clearing reminders-failed)
# The Hermes page without and with a connection, its form, made-up tasks, a permission question, and the page's (i).
hermes=(push-hermes push-hermes-saved hermes-connection hermes-tasks hermes-permission info-hermes)
[[ $# -gt 0 ]] || screens+=("${hermes[@]}")
# Glasses › Dashboard in the states of its first page, the pages under it, its (i), and the font licenses in Settings.
board=(board board-changed board-sending board-failed board-firmware push-board board-conflict board-aside board-off board-kept board-edit board-main board-main-busy board-page board-page-list board-block board-ends push-fontLicenses info-board board-reset)
[[ $# -gt 0 ]] || screens+=("${board[@]}")
# Developer › Glasses screenshot in its states, and its (i).
shot=(screenshot-ready screenshot-firmware screenshot-off screenshot-taken screenshot-earlier screenshot-counting info-glassesShot)
[[ $# -gt 0 ]] || screens+=("${shot[@]}")
for screen in "${screens[@]}"; do
  case "$screen" in knob-fast|knob-fast-saved|knob-fast-late) continue;; esac   # fast knob turns on Menu and wheel
  case "$screen" in reminders-ask|reminders-off|reminders-lists|reminders-on|reminders-clearing|reminders-failed) continue ;; esac
  [[ " ${menu10722[*]} ${hermes[*]} ${board[*]} ${shot[*]} " == *" $screen "* ]] && continue
  case "$screen" in hub|hub-running|glasses|settings|settings-unset|settings-nokey|developer|ota|music|music-timeout|music-controls|tiles|tiles-v2|tiles-v3|tiles-v4|tiles-unread|tiles-kept|tiles-leave|tiles-restore|focus-custom|focus-minutes|focus-shortened|focus-paused|layout|layout-tmg7|layout-failed|layout-unread|runtime|runtime-*|flashcopy-*|shell-idle|shell-refused|shell-result|shell-error|heading-idle|heading-running|heading-marks|heading-uncalibrated|heading-rejected|heading-details|heading-neutral|heading-silent|heading-refused|heading-trip|knob|knob-tmg9|knob-tmg9-confirmed|knob-tmg9-failed|knob-tmg9-sending|knob-tmg9-left|knob-tmg8|lock-off|lock-unlocked|lock-locked|lock-wrong|lock-saved|lock-failed|lock-unread|lock-update|lock-nomotion|lock-unsupported|lock-none|battery-ok|battery-tmg18|battery-holding|battery-recording|battery-limit|battery-right-unreadable|battery-unsupported|battery-none|battery-lab-none|battery-lab|battery-readings|battery-limit-choice|battery-limit-off|battery-lab-tmg18|battery-lab-right-unreadable|battery-readings-right-unreadable|battery-closed|battery-closed-background|voice|nav|nav-active|captions|knowledge-agent|knowledge-legacy|tokens|push-*|recordings-*|camera-running|camera-stopped|camera-linklost|camera-quality|editor-*|bench-*|kit-home|kit-settings|kit-choice|kit-form|confirm-capture|confirm-capture-answered|confirm-capture-cancelled|info-settings|info-clenchLab|info-knowledge|info-menuLayout|info-flashDump|info-diagnosticsRuntime) ;; *) echo "Unknown preview screen: $screen" >&2; exit 2;; esac
done

# The matrix every screen is shot in (tmg4-check.py asserts the same one):
#   en and zh-Hans x light and dark at the default text size, then one accessibility
#   content-size pass (en, light, accessibility-extra-extra-extra-large).
# --one-pass (the release gate) opens each screen once: en, light, at the default text size.
# Stems: <screen>-<lang>-<appearance> and <screen>-en-light-ax.
appearances=(light dark)
languages=(en zh-Hans)
if [[ $one_pass == 1 ]]; then appearances=(light); languages=(en); fi
standard_size=large
ax_size=accessibility-extra-extra-extra-large

udid_file="$inputs/preview-sim.udid"
[[ -s "$udid_file" ]] || { echo 'PREVIEW SHOOT FAIL: missing pinned simulator' >&2; exit 1; }
udid=$(cat "$udid_file")
[[ "$udid" =~ ^[0-9A-Fa-f-]{36}$ ]] || { echo 'PREVIEW SHOOT FAIL: invalid pinned simulator' >&2; exit 1; }

boot_started=$SECONDS
xcrun simctl bootstatus "$udid" -b
printf 'preview-first-boot real %s\n' "$((SECONDS-boot_started))" >> "$inputs/baseline/timings.txt"

# Appearance and text size are simulator-wide: remember them and put them back when done.
orig_appearance=$(xcrun simctl ui "$udid" appearance 2>/dev/null || true)
orig_size=$(xcrun simctl ui "$udid" content_size 2>/dev/null || true)
restore_ui() {
  [[ "$orig_appearance" =~ ^(light|dark)$ ]] && xcrun simctl ui "$udid" appearance "$orig_appearance" >/dev/null 2>&1 || true
  [[ -n "$orig_size" && "$orig_size" != "unsupported" ]] && xcrun simctl ui "$udid" content_size "$orig_size" >/dev/null 2>&1 || true
}
cleanup() { restore_ui; rmdir "$lock"; }
trap cleanup EXIT

xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100
xcrun simctl install "$udid" "$app"
# The navigation panel asks for location on appear; grant it so no system alert covers the shot.
xcrun simctl privacy "$udid" grant location "$bundle"
container=$(xcrun simctl get_app_container "$udid" "$bundle" data)

shoot() { # screen lang stem
  local screen=$1 lang=$2 stem=$3 locale settle=0.5 waited
  case "$lang" in en) locale=en_US;; zh-Hans) locale=zh_CN;; esac
  case "$screen" in nav|nav-active) settle=5;; esac # map tiles load after the report
  : > "$stem.out"
  : > "$stem.err"
  # Remove the prior image so this run cannot pass using a stale screenshot.
  if [[ -e "$stem.png" ]]; then
    mv -f "$stem.png" "$stem.previous.png"
  fi
  rm -f "$container/Documents/ui-report.json"
  xcrun simctl launch --terminate-running-process \
    --stdout="$stem.out" --stderr="$stem.err" "$udid" "$bundle" \
    --screen "$screen" --report -AppleLanguages "($lang)" -AppleLocale "$locale"
  # The app writes ui-report.json (atomically) 1.5 s after PREVIEW_READY, after the screen's own scrolling and
  # selection (0.5 to 0.7 s): wait for it, up to 34 s as before on a loaded machine, then settle briefly.
  for waited in $(seq 1 170); do [[ -s "$container/Documents/ui-report.json" ]] && break; sleep 0.2; done
  sleep "$settle"
  xcrun simctl io "$udid" screenshot "$stem.png"
  cp "$container/Documents/ui-report.json" "$stem.json"
  if [[ ! -f "$stem.png" ]] || [[ $(stat -f %z "$stem.png") -le 20000 ]]; then
    echo "BAD_SCREENSHOT $stem" >&2; exit 1
  fi
  if ! xcrun simctl spawn "$udid" launchctl list | grep -F -- "$bundle" >/dev/null; then
    echo "CRASH $stem" >&2; exit 1
  fi
  if ! grep -q -- "PREVIEW_READY $screen " "$stem.err"; then
    echo "NOT_READY $stem" >&2
    tail -20 "$stem.err" >&2
    exit 1
  fi
}

# Shots from before the appearance axis used <screen>-<lang>; drop them so none is mistaken for current.
for screen in "${screens[@]}"; do rm -f "$shots/$screen-en".* "$shots/$screen-zh-Hans".*; done
xcrun simctl ui "$udid" content_size "$standard_size"
for appearance in "${appearances[@]}"; do
  xcrun simctl ui "$udid" appearance "$appearance"
  for screen in "${screens[@]}"; do
    for lang in "${languages[@]}"; do
      shoot "$screen" "$lang" "$shots/$screen-$lang-$appearance"
    done
  done
done
xcrun simctl ui "$udid" appearance light
check_args=()
if [[ $one_pass == 1 ]]; then
  check_args=(--one-pass)
else
  xcrun simctl ui "$udid" content_size "$ax_size"
  for screen in "${screens[@]}"; do
    shoot "$screen" en "$shots/$screen-en-light-ax"
  done
  xcrun simctl ui "$udid" content_size "$standard_size"
fi

python3 preview/tmg4-check.py ${check_args[@]+"${check_args[@]}"} "$shots" "${screens[@]}"
xcrun simctl terminate "$udid" "$bundle"
restore_ui
# The lifecycle regression acquires the same lock for its own simulator calls.
rmdir "$lock"
trap - EXIT
bash preview/wp5-confirm-test.sh
printf 'preview-shoot real %s\n' "$((SECONDS-started))" >> "$inputs/baseline/timings.txt"
printf 'PREVIEW SHOOT PASS: %s\n' "$shots"
