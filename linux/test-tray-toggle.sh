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
cd "$tmp"
python - <<'PY'
from pathlib import Path
src=(Path.home()/'.config/omarchy/plugins/tester.tray/Tray.qml').read_text()
methods=src[src.index('  function close()'):src.index('  function trayIconSource')]
clicks=src[src.index('      onPressed: function(mouse)'):src.index('      onWheel: function(wheel)')]
Path('tst_menu.qml').write_text('''import QtQuick
import QtTest
Item {
 id: root
 width:100; height:100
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
''' + clicks + '''
 }
 }
 TestCase {
 name:"Switchyard"
 when:windowShown
 function init() {root.close()}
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
