#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
mode=${1:-embedded}
bundle=${2:-com.rayneo.venus.pub}
if [[ ! "$bundle" =~ ^[A-Za-z0-9][A-Za-z0-9.-]+\.[A-Za-z0-9.-]+$ ]]; then
  echo 'Invalid explicit target Bundle ID' >&2; exit 2
fi
case "$mode" in
  jailbreak) output=build/TurboIOPrivateAddon.dylib; install_name=/var/jb/usr/lib/TweakInject/TurboIOPrivateAddon.dylib ;;
  embedded) output=build/embedded/TurboIOPrivateAddon.dylib; install_name=@rpath/TurboIOPrivateAddon.dylib; mkdir -p build/embedded ;;
  *) echo 'Usage: build.sh [jailbreak|embedded] [target.bundle.id]' >&2; exit 2 ;;
esac
[[ ${TIO_DEV:-0} != 1 ]] || export TIO_IMAGE_RX_LAB=1
[[ ${TIO_MAPKIT_ENABLED:-0} != 1 ]] || export TIO_DISPLAY_PHONE=1
diag=${TIO_DEV:-${TIO_IMAGE_RX_LAB:-0}}
[[ ${TIO_AMAP_ENABLED:-0} != 1 ]] || { echo 'AMap navigation was removed; use TIO_MAPKIT_ENABLED=1' >&2; exit 2; }
nav_options=()
sdk_path=$(xcrun --sdk iphoneos --show-sdk-path)
link_options=()
if [[ ${TIO_OTA_FLASH_ENABLED:-0} == 1 ]]; then
  [[ "$mode" == embedded ]] || { echo 'Flash gate requires separate embedded build' >&2; exit 2; }
  link_options+=(-DTIO_OTA_FLASH_ENABLED=1 -DTIO_OTA_FEED_ARMING_ENABLED=1)
fi
# TIO_RELEASE=cN selects that release's block of FirmwarePins.h (releases.json; turbo-package.sh --release cN).
# Unset, FirmwarePins.h selects the only release when releases.json has one, and fails to compile when it has several.
# TIO_PINS_DIR=/folder takes FirmwarePins.h from there and not from this folder: the pins of a release whose firmware is built
# from the tree (phone_pins.py --tree --release --out). It is included first, so its include guard keeps this folder's out.
pins_header=FirmwarePins.h
if [[ -n ${TIO_PINS_DIR:-} ]]; then
  pins_header=$TIO_PINS_DIR/FirmwarePins.h
  [[ $TIO_PINS_DIR == /* && -f $pins_header && -n ${TIO_RELEASE:-} ]] || { echo 'TIO_PINS_DIR needs TIO_RELEASE=cN and the full path of a folder with a FirmwarePins.h' >&2; exit 2; }
  link_options+=(-include "$pins_header")
fi
if [[ -n ${TIO_RELEASE:-} ]]; then
  release_macro=TIO_RELEASE_$(printf '%s' "$TIO_RELEASE" | tr '[:lower:]' '[:upper:]')
  [[ $TIO_RELEASE =~ ^c[0-9]+$ && ${TIO_OTA_FLASH_ENABLED:-0} == 1 ]] || { echo 'TIO_RELEASE=cN needs TIO_OTA_FLASH_ENABLED=1' >&2; exit 2; }
  grep -Fq "#if defined($release_macro)" "$pins_header" || grep -Fq "#elif defined($release_macro)" "$pins_header" || { echo "Unknown release $TIO_RELEASE" >&2; exit 2; }
  link_options+=("-D$release_macro=1")
fi
# Opt-in diagnostic for the iOS 16 jailbreak injector's chained-fixup stall.
image_options=()
if [[ ${TIO_IMAGE_RX_LAB:-0} == 1 ]]; then
  [[ "$mode" == embedded ]] || { echo 'Image RX lab is private embedded only' >&2; exit 2; }
  output=build/image-rx-lab/TurboIOPrivateAddon.dylib
  mkdir -p build/image-rx-lab
  image_options=(-DTIO_IMAGE_RX_LAB=1 \
  -framework PhotosUI \
  -framework ImageIO \
  -framework CoreGraphics \
  ImageUpload.m \
  ImageUploadTransport.m \
  ImageUploadNative.m \
  ImageUploadUI.m \
  ClenchLab.m \
  ClenchLabUI.m)
  [[ ${TIO_IMAGE_RX_WIDE:-0} != 1 ]] || image_options+=(-DTIO_IMAGE_RX_WIDE=1)
  # Clench Lab manifests record the build commit: short SHA plus -dirty, else unknown.
  # A git checkout of this repository reads it from git. Only this repository's own
  # git counts, so an export unpacked inside some other checkout never picks up that
  # checkout's HEAD. An export (git archive, or a forge tarball) has no git; it reads
  # BUILD_COMMIT, which export-subst fills with the full commit hash. Both ways give
  # the same 12 characters for the same commit, so the dylib is the same either way.
  clench_commit=''
  repo_root=$(cd .. && pwd -P)
  if [[ $(git -C "$repo_root" rev-parse --show-toplevel 2>/dev/null || true) == "$repo_root" ]]; then
    clench_commit=$(git -C "$repo_root" rev-parse --short=12 HEAD 2>/dev/null || true)
    if [[ -n "$clench_commit" && -n "$(git -C "$repo_root" status --porcelain 2>/dev/null | head -n 1)" ]]; then clench_commit="$clench_commit-dirty"; fi
  elif [[ -f BUILD_COMMIT ]]; then
    clench_commit=$(head -c 40 BUILD_COMMIT | cut -c 1-12)
  fi
  [[ "$clench_commit" =~ ^[0-9a-f]{7,40}(-dirty)?$ ]] || clench_commit=unknown
  image_options+=("-DTIO_BUILD_COMMIT=\"$clench_commit\"")
fi
# Opt-in diagnostic for the iOS 16 jailbreak injector's chained-fixup stall.
# Keep the normal embedded build unchanged until the device comparison passes.
if [[ ${TIO_DISPLAY_PHONE:-0} == 1 ]]; then
  [[ "$mode" == embedded ]] || { echo 'Display phone core is embedded only' >&2; exit 2; }
  image_options+=(-DTIO_DISPLAY_PHONE=1 \
  -DTIO_DISPLAY_DIAGNOSTICS=$diag \
  -DTIO_NATIVE_NAV=1 \
  nav_runtime.c \
  RoadMap.m \
  NativeNavigation.m \
  TNVTransport.m \
  NativeNavigationUI.m \
  display_runtime.c \
  display_client.c \
  display_carrier.c \
  DisplayDelta.c \
  DisplayNavigation.m \
  DisplayHUDRenderer.m \
  DisplayReplyObserver.m \
  DisplayPhoneSession.m \
  DisplayPhoneTransport.m \
  DisplayPhoneUI.m \
  DisplayDiagnostics.m)
fi
if [[ ${TIO_DISPLAY_FLASH:-0} == 1 ]]; then
  [[ ${TIO_DISPLAY_PHONE:-0} == 1 && ${TIO_OTA_FLASH_ENABLED:-0} == 1 && "$mode" == embedded ]] || exit 2
  link_options+=(-DTIO_DISPLAY_FLASH=1)
fi
# Apple Maps navigation panel.
if [[ ${TIO_MAPKIT_ENABLED:-0} == 1 ]]; then
  [[ "$mode" == embedded && ${TIO_DISPLAY_PHONE:-0} == 1 ]] || { echo 'MapKit navigation requires embedded mode and TIO_DISPLAY_PHONE=1' >&2; exit 2; }
  output=build/mapkit/TurboIOPrivateAddon.dylib
  mkdir -p build/mapkit
  nav_options=(-DTIO_MAPKIT_ENABLED=1 \
  -framework MapKit \
  NavigationGuidance.m \
  NavigationService.m \
  NavigationTrace.m \
  MapKitNavigationUI.m \
  RoadTiles.m \
  near_roads.c)
fi
if [[ ${TIO_CLASSIC_BINDINGS:-0} == 1 ]]; then
  link_options+=(-Wl,-no_fixup_chains)
fi
apple_options=()
if [[ ${TIO_APPLE_AI:-0} == 1 ]]; then
  [[ "$mode" == embedded ]] || { echo 'Apple AI bridge is embedded only' >&2; exit 2; }
  apple_options=(-DTIO_APPLE_AI=1 -framework Speech AppleAICore.m AppleAI.m AppleAIPanel.m RecordingTranscribe.m NoNetworkTurn.m NoNetworkTurnHost.m -framework Network)
fi
wire_options=()
if [[ ${TIO_WIRE_LOG:-0} == 1 ]]; then
  wire_options=(-DTIO_WIRE_LOG=1 WireLog.m WireLogUI.m)
fi
echo "TurboIO profile: $([[ ${TIO_IMAGE_RX_LAB:-0} == 1 ]] && echo dev || echo daily)" >&2
xcrun --sdk iphoneos clang -arch arm64 -isysroot "$sdk_path" -miphoneos-version-min=16.0 \
  -fobjc-arc \
  -fmodules \
  -dynamiclib \
  -Wall \
  -Wextra \
  -Wno-unused-parameter \
  -Wno-incompatible-pointer-types \
  lang_flag.c \
  media_codec.c \
  lang_store.c \
  knob_calibration.c \
  AppPresence.m \
  LanguageFlag.m \
  LanguageFlagRuntime.m \
  MenuLayout.m \
  MenuLayoutUI.m \
  BoardRecord.c \
  BoardDraft.m \
  BoardLink.m \
  BoardWidgets.m \
  BoardSend.m \
  FeatureList.m \
  GlassesKnown.m \
  GlassesLock.m \
  GlassesLockUI.m \
  lock_codec.c \
  BatteryInfo.m \
  BatteryLog.m \
  BatteryInfoUI.m \
  battery_codec.c \
  MenuLens.m \
  MenuPicture.m \
  BoardLens.c \
  ../firmware/src/common-v1/tio_text.c \
  BoardFontLicenses.c \
  BoardEdit.m \
  BoardWords.m \
  BoardLensView.m \
  BoardUI.m \
  menu_config.c \
  tile_models.c \
  tile_model_v1.c \
  tile_model_v2.c \
  tile_model_v3.c \
  tile_model_v4.c \
  Brightness.m \
  BrightnessCodec.m \
  camera-v1/camera.c \
  camera-v1/CameraLink.m \
  camera-v1/CameraImage.m \
  camera-v1/CameraUI.m \
  camera-v1/CameraProfiles.c \
  camera-v1/CameraCapture.m \
  -framework Photos \
  -framework Foundation \
  -framework NaturalLanguage \
  -framework UIKit \
  -framework Security \
  -framework UserNotifications \
  -framework UniformTypeIdentifiers \
  -framework CoreLocation \
  -framework CoreMotion \
  -framework AVFAudio \
  LocalTranslationEntry.m \
  ExperimentalOTA.m \
  ExperimentalOTAGuard.m \
  ExperimentalOTAFlash.m \
  ExperimentalOTAFeed.m \
  ExperimentalOTAUI.m \
  ProtocolContext.m \
  GlassesVersion.m \
  FirmwareNames.m \
  ${nav_options[@]+"${nav_options[@]}"} \
  ${image_options[@]+"${image_options[@]}"} \
  ${apple_options[@]+"${apple_options[@]}"} \
  ${wire_options[@]+"${wire_options[@]}"} \
  "-DTIO_TARGET_BUNDLE_ID=\"$bundle\"" -install_name "$install_name" ${link_options[@]+"${link_options[@]}"} \
  -I. \
  Core.m \
  TIOLanguage.m \
  TIOTextLanguage.m \
  Localization.m \
  KnowledgeClient.m \
  KnowledgeUI.m \
  EntryButton.m \
  OwnWindow.m \
  ResearchCatalog.m \
  TIODesign.m \
  TIOKitModel.m \
  TIOScreenHold.m \
  TIOKit.m \
  HubPages.m \
  ResearchUI.m \
  TIOConfirm.m \
  OTAWizardModel.m \
  OTAWizardLook.m \
  WebSearch.m \
  HermesTurn.c \
  HermesWire.m \
  HermesClient.m \
  HermesUI.m \
  GlassesChannelHook.m \
  TodoProtocol.m \
  TodoRuntime.m \
  TodoCodec.m \
  RemindersModel.m \
  RemindersPage.m \
  RemindersRuntime.m \
  RemindersSource.m \
  RemindersSync.m \
  RemindersUI.m \
  -framework EventKit \
  AppPackage.m \
  AppTransport.m \
  AppBridge.m \
  AppUI.m \
  app.c \
  app_command.c \
  app_runner.c \
  app_store.c \
  app_view.c \
  EditorModel.m \
  EditorCodec.m \
  EditorTransport.m \
  EditorCanvas.m \
  EditorCrop.m \
  EditorUI.m \
  EditorAI.m \
  EditorBackend.m \
  EditorBackendUI.m \
  editor.c \
  DashboardCard.m \
  DashboardPhone.m \
  GlassesBench.m \
  GlassesTestBenchUI.m \
  card.c \
  A2UIProtocol.m \
  A2UIProbe.m \
  SubtitleHUDCore.m \
  SubtitleHUD.m \
  CrashRecord.m \
  NotifLedger.m \
  NotifLedgerHook.m \
  NotifReport.m \
  NotifReportUI.m \
  GlassesLogContract.m \
  GlassesLogGate.m \
  GlassesLogProbe.m \
  SyslogPull.m \
  SyslogPullUI.m \
  FlashDump.m \
  FlashDumpUI.m \
  InstallerMark.m \
  InstallerCheck.m \
  dump_codec.c \
  GlassesShell.m \
  GlassesShellUI.m \
  GlassesShellSend.m \
  shell_codec.c \
  GlassesShot.m \
  GlassesShotUI.m \
  GlassesShotSend.m \
  HeadingProbe.m \
  HeadingProbeUI.m \
  HeadingProbeSend.m \
  heading_codec.c \
  RecordingExports.m \
  RecordingExportsUI.m \
  FirmwareExport.m \
  FirmwareExportUI.m \
  DownloadOnlySafety.m \
  RecordingText.m \
  RecordingTextUI.m \
  AlwaysOnAudioFiles.m \
  AlwaysOnOgg.m \
  AlwaysOnAudioNative.m \
  TDPhoneStore.m \
  TDPhoneRun.m \
  TDPhoneUI.m \
  TDPhoneReply.m \
  TDPhoneBridge.m \
  TIOGlassesFileTransport.m \
  diagnostics.c \
  backup_word.c \
  wear_word.c \
  command.c \
  FocusBridge.m \
  focus.c \
  -lz \
  VoiceTTS.m \
  VoiceTTSText.m \
  AssistantAudioCore.c \
  AssistantAudio.m \
  -framework CallKit \
  MusicHTTP.m \
  MusicLyrics.m \
  MusicCover.m \
  CoverLookup.m \
  MusicBridge.m \
  MusicPlayer.m \
  MediaSwitch.m \
  MediaRemote.m \
  MediaFeed.m \
  MediaRuntime.m \
  MusicUI.m \
  MusicControlsRow.m \
  music.c \
  -framework AVFoundation \
  -framework CoreImage \
  -framework ImageIO \
  Addon.m \
  -o "$output"
codesign --force --sign - "$output"
plutil -lint TurboIOPrivateAddon.plist
shasum -a 256 "$output"
