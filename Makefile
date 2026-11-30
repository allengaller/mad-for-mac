# MadReader — build helpers (works with Command Line Tools, no Xcode needed)
APP      := MadReader
CONFIG   ?= Debug
BUILDDIR ?= build
APPBUNDLE := $(BUILDDIR)/$(APP).app
DMG      := $(BUILDDIR)/MadReader.dmg

# Source layout
SRC      := MadReader
RESOURCES := $(SRC)/Resources
ASSETS   := $(SRC)/Assets.xcassets

# Toolchain
SDK      := $(shell xcrun --sdk macosx --show-sdk-path)
SWIFTC   := swiftc

# CLT's macOS 26+ SDK implements SwiftUI property wrappers as macros, but CLT
# doesn't ship the SwiftUIMacros plugin (full Xcode does) → build fails with
# "plugin for module 'SwiftUIMacros' not found". The 15.2 SDK still has plain
# property wrappers, so prefer it when present.
LEGACY_SDK := /Library/Developer/CommandLineTools/SDKs/MacOSX15.2.sdk
ifneq ($(wildcard $(LEGACY_SDK)),)
  SDK := $(LEGACY_SDK)
endif

# All Swift sources
SWIFTSRC := $(shell find $(SRC) -name '*.swift')

# Unit tests: Foundation-only sources + plain-Swift assertion runner
# (no XCTest / full Xcode required).
TESTSRCS := $(SRC)/Models/FileNode.swift \
            $(SRC)/Models/FileTreeLoader.swift \
            $(SRC)/Models/DocumentLoader.swift \
            $(SRC)/Features/Reader/MarkdownRenderer.swift
TESTBIN  := $(BUILDDIR)/MadReaderTests

# Signed installers (fill in your own identity names; see APP_STORE_CN.md)
DIST_SIGN ?= Apple Distribution
INST_SIGN ?= 3rd Party Mac Developer Installer
PROFILE   ?= MadReader.provisionprofile
ENTITLEMENTS := MadReader.entitlements
MASPKG    := $(BUILDDIR)/MadReader-mas.pkg

.PHONY: all gen build run test ci dmg mas clean resources help probe

all: gen build

# Generate the Xcode project (for editing in Xcode; not required to build here)
gen:
	@if command -v xcodegen >/dev/null 2>&1; then xcodegen generate; \
	else echo "xcodegen not installed — skipping (not required for direct build)"; fi

# Probe: list framework availability (diagnostic)
probe:
	@echo "SDK: $(SDK)"; \
	ls "$(SDK)/System/Library/Frameworks/SwiftUI.framework" >/dev/null 2>&1 && echo "SwiftUI: YES" || echo "SwiftUI: NO"

# Compile the Swift sources and assemble a .app bundle directly via swiftc.
build: resources
	@mkdir -p $(BUILDDIR)
	@echo "==> Compiling $(words $(SWIFTSRC)) Swift files ($(CONFIG))…"
	@OPT=$$(if [ "$(CONFIG)" = "Release" ]; then echo "-O"; else echo "-Onone"; fi); \
	$(SWIFTC) \
		-target arm64-apple-macos14 \
		-sdk "$(SDK)" \
		-parse-as-library \
		-module-name $(APP) \
		$$OPT \
		$(SWIFTSRC) \
		-o $(BUILDDIR)/$(APP) \
		-framework SwiftUI -framework WebKit -framework AppKit \
		-Xlinker -rpath -Xlinker @executable_path/../Frameworks
	@echo "==> Assembling $(APPBUNDLE)"
	@mkdir -p "$(APPBUNDLE)/Contents/MacOS" "$(APPBUNDLE)/Contents/Resources"
	@cp $(BUILDDIR)/$(APP) "$(APPBUNDLE)/Contents/MacOS/$(APP)"
	@# Resolve Xcode build-variable placeholders in Info.plist (we bypass xcodebuild).
	@sed -e 's/$$(EXECUTABLE_NAME)/$(APP)/g' \
	     -e 's/$$(PRODUCT_BUNDLE_IDENTIFIER)/com.madreader.app/g' \
	     -e 's/$$(CURRENT_PROJECT_VERSION)/1/g' \
	     -e 's/$$(MARKETING_VERSION)/1.0.0/g' \
	     -e 's/$$(MACOSX_DEPLOYMENT_TARGET)/14.0/g' \
	     "$(SRC)/Info.plist" > "$(APPBUNDLE)/Contents/Info.plist"
	@# Copy JS/CSS resources into the bundle
	@cp $(RESOURCES)/js/*.js "$(APPBUNDLE)/Contents/Resources/" 2>/dev/null || true
	@cp $(RESOURCES)/css/*.css "$(APPBUNDLE)/Contents/Resources/" 2>/dev/null || true
	@echo "Built: $(APPBUNDLE)"

# Compile assets to .car (best-effort; needs full Xcode's actool — skip if unavailable).
resources:
	@if actool --version >/dev/null 2>&1; then \
		mkdir -p $(BUILDDIR)/assets; \
		actool --output-format human-readable-text --notices --warnings \
			--platform macosx --target-device mac \
			--minimum-deployment-target 14.0 \
			--output-partial-info-plist $(BUILDDIR)/assets.plist \
			--compile $(BUILDDIR)/assets "$(ASSETS)" || \
			echo "(actool failed — skipping Assets.car; app still runs)"; \
	else echo "(actool unavailable — skipping Assets.car; app still runs)"; fi

# Open the built app
run: build
	@open "$(APPBUNDLE)"

# Unit tests: compile the Foundation-only sources with the assertion runner.
test:
	@mkdir -p $(BUILDDIR)
	@echo "==> Compiling tests…"
	@$(SWIFTC) -target arm64-apple-macos14 -sdk "$(SDK)" \
		$(TESTSRCS) Tests/main.swift -o $(TESTBIN)
	@$(TESTBIN)

# Same gates as CI: build + test.
ci: build test

# Package a distributable .dmg
dmg: build
	@rm -f $(DMG)
	@# Ad-hoc re-sign: arm64 bundles moved to another Mac are rejected as
	@# "damaged" by Gatekeeper when unsigned, even though they run locally.
	@codesign --force --sign - "$(APPBUNDLE)"
	@hdiutil create -volname "$(APP)" -srcfolder "$(APPBUNDLE)" -ov -format UDZO $(DMG) 2>/dev/null
	@echo "Built: $(DMG)"

# Sign + package for Mac App Store. Prerequisites (see APP_STORE_CN.md):
#   - Apple Distribution & 3rd Party Mac Developer Installer certificates in keychain
#   - $(PROFILE) downloaded from the developer portal (Mac App Store profile)
#   make mas DIST_SIGN="Apple Distribution: YOUR NAME (TEAMID)" \
#            INST_SIGN="3rd Party Mac Developer Installer: YOUR NAME (TEAMID)"
mas: build
	@test -f "$(PROFILE)" || { echo "Missing $(PROFILE) — download the Mac App Store provisioning profile first."; exit 1; }
	@cp "$(PROFILE)" "$(APPBUNDLE)/Contents/embedded.provisionprofile"
	codesign -f -s "$(DIST_SIGN)" --entitlements "$(ENTITLEMENTS)" --timestamp "$(APPBUNDLE)"
	codesign --verify --verbose=2 "$(APPBUNDLE)"
	productbuild --component "$(APPBUNDLE)" /Applications \
		--sign "$(INST_SIGN)" "$(MASPKG)"
	@echo "Built: $(MASPKG) — upload via Transporter."

clean:
	@rm -rf $(BUILDDIR) $(APP).xcodeproj *.xcworkspace
	@echo "cleaned"

help:
	@echo "Targets: gen | build | run | test | ci | dmg | mas | clean | probe"
	@echo "  build  — compile via swiftc into $(APPBUNDLE) (no Xcode required)"
	@echo "  run    — build + open"
	@echo "  test   — compile + run unit tests (no Xcode required)"
	@echo "  ci     — build + test (same gates as CI)"
	@echo "  dmg    — build + package .dmg (direct distribution)"
	@echo "  mas    — build + sign + package .pkg for Mac App Store (see APP_STORE_CN.md)"
