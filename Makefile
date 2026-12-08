# MadReader — build helpers (works with Command Line Tools, no Xcode needed)
APP      := MadReader
CONFIG   ?= Debug
BUILDDIR ?= build
APPBUNDLE := $(BUILDDIR)/$(APP).app
DMG      := $(BUILDDIR)/MadReader.dmg

# Version lives in one place: Config/Version.xcconfig (shared with XcodeGen).
VERSION_FILE := Config/Version.xcconfig
VERSION      := $(shell awk -F= '/^MARKETING_VERSION/ {gsub(/[ \t\r]/, "", $$2); print $$2}' $(VERSION_FILE) 2>/dev/null)
BUILD_NUMBER := $(shell awk -F= '/^CURRENT_PROJECT_VERSION/ {gsub(/[ \t\r]/, "", $$2); print $$2}' $(VERSION_FILE) 2>/dev/null)
ifeq ($(strip $(VERSION)),)
VERSION := 0.0.0
endif
ifeq ($(strip $(BUILD_NUMBER)),)
BUILD_NUMBER := 1
endif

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

# Unit tests: Foundation-only sources + the Tests/ harness and suites
# (no XCTest / full Xcode required).
TESTSRCS := $(SRC)/Models/FileNode.swift \
            $(SRC)/Models/FileTreeLoader.swift \
            $(SRC)/Models/TreeNavigation.swift \
            $(SRC)/Models/ReadingPositionStore.swift \
            $(SRC)/Models/RecentFilesStore.swift \
            $(SRC)/Models/FuzzyMatcher.swift \
            $(SRC)/Models/Frontmatter.swift \
            $(SRC)/Models/QuickOpenIndex.swift \
            $(SRC)/Models/ReaderAppearance.swift \
            $(SRC)/Models/DocumentLoader.swift \
            $(SRC)/Models/BookmarkStore.swift \
            $(SRC)/Features/Reader/MarkdownRenderer.swift \
            $(SRC)/Models/Wikilinks.swift
TESTBIN  := $(BUILDDIR)/MadReaderTests

.PHONY: all gen build run test ci icon icon-check dmg clean resources help probe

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
	     -e 's/$$(CURRENT_PROJECT_VERSION)/$(BUILD_NUMBER)/g' \
	     -e 's/$$(MARKETING_VERSION)/$(VERSION)/g' \
	     -e 's/$$(MACOSX_DEPLOYMENT_TARGET)/14.0/g' \
	     "$(SRC)/Info.plist" > "$(APPBUNDLE)/Contents/Info.plist"
	@# Copy JS/CSS resources into the bundle
	@cp $(RESOURCES)/js/*.js "$(APPBUNDLE)/Contents/Resources/" 2>/dev/null || true
	@cp $(RESOURCES)/css/*.css "$(APPBUNDLE)/Contents/Resources/" 2>/dev/null || true
	@# Asset catalog (compiled by the resources target when actool exists).
	@cp $(BUILDDIR)/assets/Assets.car "$(APPBUNDLE)/Contents/Resources/" 2>/dev/null || true
	@cp $(BUILDDIR)/assets/AppIcon.icns "$(APPBUNDLE)/Contents/Resources/" 2>/dev/null || true
	@echo "Built: $(APPBUNDLE)"

# Compile assets to .car (best-effort; needs full Xcode's actool — skip if unavailable).
resources:
	@if actool --version >/dev/null 2>&1; then \
		mkdir -p $(BUILDDIR)/assets; \
		actool --output-format human-readable-text --notices --warnings \
			--platform macosx --target-device mac \
			--minimum-deployment-target 14.0 \
			--app-icon AppIcon \
			--output-partial-info-plist $(BUILDDIR)/assets.plist \
			--compile $(BUILDDIR)/assets "$(ASSETS)" || \
			echo "(actool failed — skipping Assets.car; app still runs)"; \
	else echo "(actool unavailable — skipping Assets.car; app still runs)"; fi

# Regenerate the AppIcon asset set from the vector brand mark.
icon:
	@swift Scripts/GenerateAppIcon.swift MadReader/Assets.xcassets/AppIcon.appiconset

# Fail when the checked-in AppIcon no longer matches the generator output
# (stale icons would ship silently otherwise). Runs in CI. PNG bytes are not
# compared — raster output may legitimately differ across macOS versions;
# the structural contract (file set, pixel sizes, Contents.json) is checked.
# For a byte-exact local check: `make icon && git diff`.
icon-check:
	@tmp=$$(mktemp -d); \
	swift Scripts/GenerateAppIcon.swift "$$tmp" >/dev/null || { rm -rf "$$tmp"; exit 1; }; \
	cmp -s "$$tmp/Contents.json" MadReader/Assets.xcassets/AppIcon.appiconset/Contents.json \
		|| { echo "AppIcon Contents.json out of date — run make icon"; rm -rf "$$tmp"; exit 1; }; \
	for f in "$$tmp"/*.png; do \
		name=$$(basename "$$f"); \
		ref="MadReader/Assets.xcassets/AppIcon.appiconset/$$name"; \
		[ -f "$$ref" ] || { echo "AppIcon missing: $$name — run make icon"; rm -rf "$$tmp"; exit 1; }; \
		[ "$$(sips -g pixelWidth -g pixelHeight "$$f" | awk 'NR>1{print $$2}' | tr '\n' 'x')" = \
		  "$$(sips -g pixelWidth -g pixelHeight "$$ref" | awk 'NR>1{print $$2}' | tr '\n' 'x')" ] \
			|| { echo "AppIcon size mismatch: $$name — run make icon"; rm -rf "$$tmp"; exit 1; }; \
	done; \
	rm -rf "$$tmp"; echo "AppIcon consistent"

# Open the built app
run: build
	@open "$(APPBUNDLE)"

# Unit tests: compile the Foundation-only sources with the Tests/ harness.
test:
	@mkdir -p $(BUILDDIR)
	@echo "==> Compiling tests…"
	@$(SWIFTC) -target arm64-apple-macos14 -sdk "$(SDK)" \
		$(TESTSRCS) $(wildcard Tests/*.swift) -o $(TESTBIN)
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

clean:
	@rm -rf $(BUILDDIR) $(APP).xcodeproj *.xcworkspace
	@echo "cleaned"

help:
	@echo "Targets: gen | build | run | test | ci | icon | icon-check | dmg | clean | probe"
	@echo "  build      — compile via swiftc into $(APPBUNDLE) (no Xcode required)"
	@echo "  run        — build + open"
	@echo "  test       — compile + run unit tests (no Xcode required)"
	@echo "  ci         — build + test (same gates as CI)"
	@echo "  icon       — regenerate AppIcon PNGs from the vector mark"
	@echo "  icon-check — fail if the checked-in AppIcon is stale"
	@echo "  dmg    — build + ad-hoc sign + package .dmg (local share)"
