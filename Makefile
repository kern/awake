APP := build/Awake.app
SOURCES := $(wildcard Sources/*.swift)

.PHONY: build test install uninstall clean
build: $(APP)

$(APP): $(SOURCES) Sources/PrivateDisplay.h Resources/Info.plist build/Awake.icns Makefile
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	swiftc -O -swift-version 5 -parse-as-library -target $(shell uname -m)-apple-macos14.0 \
		-import-objc-header Sources/PrivateDisplay.h $(SOURCES) -o $(APP)/Contents/MacOS/Awake
	cp Resources/Info.plist $(APP)/Contents/
	cp build/Awake.icns $(APP)/Contents/Resources/
	codesign --force --sign - $(APP)

build/Awake.icns: Sources/EyeIcon.swift scripts/make-icon/main.swift
	mkdir -p build
	swiftc $^ -o build/make-icon
	build/make-icon build/Awake.iconset
	iconutil -c icns build/Awake.iconset -o $@

# Uses a fake pmset, so your real sleep setting is never touched.
test:
	mkdir -p build
	swiftc -swift-version 5 Sources/SleepLock.swift Sources/Policy.swift Tests/main.swift -o build/tests
	build/tests

install: build
	-pkill -x Awake && sleep 1
	rm -rf /Applications/Awake.app
	cp -R $(APP) /Applications/
	open /Applications/Awake.app

# Removes the app and its sudo rule. Turn off "Open at login" first.
uninstall:
	-pkill -x Awake && sleep 1
	rm -rf /Applications/Awake.app
	sudo rm -f /etc/sudoers.d/awake

clean:
	rm -rf build
