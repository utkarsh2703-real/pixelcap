VERSION ?= 0.0.0

.PHONY: build test app dmg update

build:
	swift build

test:
	swift test --enable-code-coverage
	@xcrun llvm-cov report "$$(swift build --show-bin-path)/PixelCapPackageTests.xctest/Contents/MacOS/PixelCapPackageTests" \
		-instr-profile "$$(swift build --show-bin-path)/codecov/default.profdata" Sources/PixelCapCore

app:
	Scripts/make-app.sh "$(VERSION)"

dmg: app
	Scripts/make-dmg.sh "$(VERSION)"

update: app
	Scripts/make-update.sh "$(VERSION)"
