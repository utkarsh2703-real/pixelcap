VERSION ?= 0.0.0

# Command Line Tools 27.3's SDK can't expand SwiftUI's macros (2026-12-17); use 26.5 where it's installed.
SDK_26_5 := /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
ifneq ($(wildcard $(SDK_26_5)),)
export SDKROOT := $(SDK_26_5)
endif

.PHONY: build test app dmg update

build:
	swift build

test:
	swift test --enable-code-coverage
	@# Older SwiftPM makes one test bundle, newer one per target.
	@bin="$$(swift build --show-bin-path)"; \
	objects=$$(for b in "$$bin"/*.xctest; do echo "-object $$b/Contents/MacOS/$$(basename $$b .xctest)"; done); \
	xcrun llvm-cov report $${objects#-object } -instr-profile "$$bin/codecov/default.profdata" Sources/PixelCapCore

app:
	Scripts/make-app.sh "$(VERSION)"

dmg: app
	Scripts/make-dmg.sh "$(VERSION)"

update: app
	Scripts/make-update.sh "$(VERSION)"
