APP := build/Switchyard.app
ICON := build/AppIcon.icns
INSTALL_DIR := $(HOME)/Applications

.PHONY: build app install run test clean

build:
	swift build -c release --product Switchyard

$(ICON): scripts/make-icon.swift
	rm -rf build/AppIcon.iconset
	swift scripts/make-icon.swift build/AppIcon.iconset
	iconutil -c icns build/AppIcon.iconset -o $(ICON)

app: build $(ICON)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp .build/release/Switchyard $(APP)/Contents/MacOS/Switchyard
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp $(ICON) $(APP)/Contents/Resources/AppIcon.icns
	codesign --force --sign - $(APP)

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
