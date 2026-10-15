APP := build/Switchyard.app
INSTALL_DIR := $(HOME)/Applications

.PHONY: build app install run test clean

build:
	swift build -c release --product Switchyard

app: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	cp .build/release/Switchyard $(APP)/Contents/MacOS/Switchyard
	cp Resources/Info.plist $(APP)/Contents/Info.plist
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
