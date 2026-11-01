# Build 9 native review

The release retains MargaretTheme and the existing flat shared components. Reviewed the native voice/review fixtures, actual light UI journeys, and light/dark maximum-text renders for call setup, memory and conversations. Selected images are indexed in index.json, final-keyboard-index.json and the contact sheets.

The full native run passed business selection, written enquiry/note recovery, maximum text, delayed note saves and welcome orientation. The newly added memory journey first exposed missing membership refresh after account creation and missing keyboard/close affordances. The final source refreshes verified memberships, shares focus with the page Done action, gives the correction sheet a distinct close label, and passes that journey. No assertions were removed. Native UI test files were split to keep the existing file and type limits.

Final learning keyboard, correction sheet, disabled controls and unavailable-service states were reviewed from /tmp/margaret-release-9-native-ready.xcresult. At maximum text the menus expand instead of clipping their selected values. Long content scrolls while primary call actions stay pinned. Voice job confirmation and loading keep their measured space.

Real provider voice was tested separately through WebRTC and the frozen production Worker running in local workerd with private SQLite. Screenshots with fixture media do not establish iPhone microphone, Bluetooth, earpiece or physical-device acceptance. Automatic learning and text generation remain disabled in production.
