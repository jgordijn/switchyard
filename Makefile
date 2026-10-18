APP := build/Switchyard.app
ICON := build/AppIcon.icns
ZIP := build/Switchyard.app.zip
INSTALL_DIR := $(HOME)/Applications
# Universal binary, so the app runs on both Apple Silicon and Intel Macs.
SWIFT_BUILD := swift build -c release --arch arm64 --arch x86_64 --product Switchyard
# Optional, e.g. `make release VERSION=0.2.0`; stamped into Info.plist.
VERSION ?=

.PHONY: build app release install run test clean

build:
	$(SWIFT_BUILD)

$(ICON): scripts/make-icon.swift
	rm -rf build/AppIcon.iconset
	swift scripts/make-icon.swift build/AppIcon.iconset
	iconutil -c icns build/AppIcon.iconset -o $(ICON)

app: build $(ICON)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp "$$($(SWIFT_BUILD) --show-bin-path)/Switchyard" $(APP)/Contents/MacOS/Switchyard
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	$(if $(VERSION),/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" $(APP)/Contents/Info.plist)
	cp $(ICON) $(APP)/Contents/Resources/AppIcon.icns
	codesign --force --sign - $(APP)

release: app
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)

install: app
	-pkill -x Switchyard
	mkdir -p $(INSTALL_DIR)
	rm -rf $(INSTALL_DIR)/Switchyard.app
	cp -R $(APP) $(INSTALL_DIR)/
	/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f $(INSTALL_DIR)/Switchyard.app
	open $(INSTALL_DIR)/Switchyard.app

run: app
	-pkill -x Switchyard
	open $(APP)

test:
	swift test

clean:
	rm -rf .build build
