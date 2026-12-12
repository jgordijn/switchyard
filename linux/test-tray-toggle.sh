#!/bin/bash
# Exercise the packaged widget's real handlers without restarting the live shell.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" USER=tester PATH="$tmp:$PATH"
cat > "$tmp/omarchy" <<'STUB'
#!/bin/bash
set -eu
case "$*" in
    "plugin clone omarchy.tray")
        dir="$HOME/.config/omarchy/plugins/$USER.tray"
        mkdir -p "$dir"
        cp /usr/share/omarchy/shell/plugins/bar/widgets/Tray.qml "$dir/"
        echo '{"omarchy":{"clonedFrom":"omarchy.tray"}}' > "$dir/manifest.json"
        ;;
    "restart shell") echo restart >> "$HOME/restarts" ;;
    *) exit 1 ;;
esac
STUB
chmod +x "$tmp/omarchy"
./install-tray-toggle.sh
./install-tray-toggle.sh
[[ $(cat "$tmp/restarts") == restart ]]
# Upgrade a widget with only the original click patch, then repeat.
widget="$HOME/.config/omarchy/plugins/$USER.tray/Tray.qml"
cp "$widget" "$tmp/expected"
patch -s -R -F0 "$widget" < tray-tooltip.diff
./install-tray-toggle.sh
./install-tray-toggle.sh
cmp "$widget" "$tmp/expected"
[[ $(wc -l < "$tmp/restarts") == 2 ]]
cd "$tmp"
python - <<'PY'
from pathlib import Path
src=(Path.home()/'.config/omarchy/plugins/tester.tray/Tray.qml').read_text()
methods=src[src.index('  function close()'):src.index('  function trayIconSource')]
clicks=src[src.index('      onEntered:',src.index('  component TrayItem:')):src.index('      onWheel: function(wheel)')]
hover=src[src.index('    readonly property bool tooltipHovered:',src.index('  component TrayItem:')):src.rindex('  }')]
Path('tst_menu.qml').write_text('''import QtQuick
import QtTest
Item {
 id: root
 width:100; height:100
 property var bar: root
 property bool tooltipShown: false
 function trayTooltip(item) { return item.id }
 function showTooltip(anchor, text) { tooltipShown=true }
 function hideTooltip(anchor) { tooltipShown=false }
 property bool trayMenuOpen:false
 property bool managePopupOpen:false
 property var activeTrayItem:null
 property var activeTrayAnchor:null
 function resetTrayMenu() {}
''' + methods + '''
 Item {
 id:trayItemRoot
 anchors.fill:parent
 property var modelData: ({id:"switchyard",onlyMenu:true,menu:true,hasMenu:true})
 function displayMenu(mouse) { root.openTrayMenu(modelData,trayItemRoot,mouse) }
 MouseArea {
 id: mouseArea
 anchors.fill:parent
 acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
 hoverEnabled:true
''' + clicks + '''
 }
''' + hover + '''
 }
 TestCase {
 name:"Switchyard"
 when:windowShown
 function init() {
 root.close()
 trayItemRoot.modelData={id:"switchyard",onlyMenu:true,menu:true,hasMenu:true}
 }
 // The offscreen backend does not reliably dispatch hover events.
 // Emit the MouseArea signals directly to exercise the installed handlers.
 function test_tooltip_data() {
 return [{tag:"left",button:Qt.LeftButton},{tag:"right",button:Qt.RightButton}]
 }
 function test_tooltip(data) {
 mouseArea.exited()
 verify(!root.tooltipShown)
 mouseArea.entered()
 verify(!root.tooltipShown)
 mouseClick(mouseArea,10,10,data.button)
 verify(root.trayMenuOpen)
 verify(!root.tooltipShown)
 mouseArea.exited()
 mouseArea.entered()
 verify(!root.tooltipShown)
 root.close()
 verify(!root.tooltipShown)
 mouseArea.exited()
 verify(!root.tooltipShown)
 }
 function test_other_icon() {
 mouseArea.exited()
 trayItemRoot.modelData={id:"other"}
 mouseArea.entered()
 verify(root.tooltipShown)
 mouseArea.exited()
 verify(!root.tooltipShown)
 }
 function test_left() {
 mouseClick(mouseArea,10,10)
 verify(root.trayMenuOpen)
 mouseClick(mouseArea,10,10)
 verify(!root.trayMenuOpen)
 mouseClick(mouseArea,10,10)
 verify(root.trayMenuOpen)
 }
 function test_right() {
 mouseClick(mouseArea,10,10,Qt.RightButton)
 verify(root.trayMenuOpen)
 mouseClick(mouseArea,10,10,Qt.RightButton)
 verify(!root.trayMenuOpen)
 }
 function test_double() {
 mouseDoubleClickSequence(mouseArea,10,10)
 verify(!root.trayMenuOpen)
 }
 }
}''')
PY
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input .
