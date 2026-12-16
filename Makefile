DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
XCODEBUILD := DEVELOPER_DIR=$(DEVELOPER_DIR) /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild
PROJECT := Voican.xcodeproj
SCHEME := Voican
CONFIGURATION := Debug
DESTINATION := platform=macOS,arch=arm64
BUILD_DERIVED_DATA := /tmp/VoicanBuildDerived
TEST_DERIVED_DATA := /tmp/VoicanTestDerived
APP_PATH := $(BUILD_DERIVED_DATA)/Build/Products/$(CONFIGURATION)/Voican.app
# Debug builds carry their own bundle ID so they never count as a duplicate of an installed release build.
DEV_BUNDLE_ID := io.voican.Voican.dev
STAGED_APP_DIR := $(CURDIR)/.run
STAGED_APP_PATH := $(STAGED_APP_DIR)/Voican.app
NOTARY_PROFILE ?= voican-notary

.PHONY: help build stage-app open run relaunch test kill loc notary-history

help:
	@echo "Targets:"
	@echo "  make build          Build the app"
	@echo "  make stage-app      Copy the built app to a stable local run path"
	@echo "  make open           Restart the current staged app without rebuilding"
	@echo "  make run            Build, stage, restart, and open the app"
	@echo "  make relaunch       Alias for make open"
	@echo "  make test           Run the macOS test suite"
	@echo "  make kill           Stop running dev builds (an installed Voican is left alone)"
	@echo "  make notary-history Show recent Developer ID notarization submissions"
	@echo ""
	@echo "One-time notary setup (stores App Store Connect API key in the keychain):"
	@echo "  xcrun notarytool store-credentials $(NOTARY_PROFILE) \\"
	@echo "    --key /path/to/AuthKey_XXXXXXXXXX.p8 \\"
	@echo "    --key-id XXXXXXXXXX \\"
	@echo "    --issuer 00000000-0000-0000-0000-000000000000"

build:
	$(XCODEBUILD) \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-configuration $(CONFIGURATION) \
		-destination '$(DESTINATION)' \
		-derivedDataPath $(BUILD_DERIVED_DATA) \
		CODE_SIGNING_ALLOWED=NO \
		build

stage-app: build
	mkdir -p "$(STAGED_APP_DIR)"
	rm -rf "$(STAGED_APP_PATH)"
	ditto "$(APP_PATH)" "$(STAGED_APP_PATH)"
	# Use a stable designated requirement so TCC permissions can survive local rebuilds.
	codesign --force --deep --sign - -i $(DEV_BUNDLE_ID) -r='designated => identifier "$(DEV_BUNDLE_ID)"' "$(STAGED_APP_PATH)"
	xattr -dr com.apple.provenance "$(STAGED_APP_PATH)" 2>/dev/null || true
	xattr -dr com.apple.quarantine "$(STAGED_APP_PATH)" 2>/dev/null || true

open:
	-pkill -f '$(STAGED_APP_PATH)/Contents/MacOS/Voican'
	-pkill -f '$(APP_PATH)/Contents/MacOS/Voican'
	open -n "$(STAGED_APP_PATH)" --args --show-settings-on-launch

run: stage-app open

relaunch: open

test:
	Scripts/bundle-model.sh --check
	$(XCODEBUILD) \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-destination '$(DESTINATION)' \
		-derivedDataPath $(TEST_DERIVED_DATA) \
		CODE_SIGNING_ALLOWED=NO \
		test

kill:
	-pkill -f '$(STAGED_APP_PATH)/Contents/MacOS/Voican'
	-pkill -f '$(APP_PATH)/Contents/MacOS/Voican'

loc:
	cloc . --exclude-dir=node_modules,dist,build,.git,.next,.run

notary-history:
	xcrun notarytool history --keychain-profile $(NOTARY_PROFILE)
