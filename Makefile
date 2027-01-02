# Spotlight skips folders ending in .noindex, so only the installed app shows up in search.
APP := build.noindex/Floe.app
BIN := $(APP)/Contents/MacOS/Floe
VERSION := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
ZIP := build.noindex/Floe-$(VERSION).zip
ID := io.github.cyberice2077.floe
KC := $(HOME)/Library/Keychains/floe-signing.keychain-db
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# macOS ties permissions to the signature. Ad-hoc ("-") changes every build, so `make cert` once
# creates a local "Floe Developer" identity that keeps Accessibility and Screen Recording across rebuilds.
ifneq ($(wildcard $(KC)),)
SIGN ?= Floe Developer
endif
SIGN ?= -

# Tracks the binary, not the bundle folder: the folder's timestamp never changes, so make would rebuild every time.
# The keychain is listed so `make cert` re-signs a build that was signed ad-hoc.
$(BIN): Sources/*.swift Info.plist Resources/AppIcon.icns Resources/Eva.icns $(wildcard $(KC))
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	swiftc -O -swift-version 5 -target arm64-apple-macos14 Sources/*.swift -o $(BIN)
	cp Info.plist $(APP)/Contents/
	cp Resources/AppIcon.icns Resources/Eva.icns $(APP)/Contents/Resources/
	@[ "$(SIGN)" != "Floe Developer" ] || security unlock-keychain -p floe $(KC)
	codesign --force --sign "$(SIGN)" $(if $(filter Floe,$(SIGN)),--keychain $(KC)) $(APP)
	@# Keep the build copy out of macOS's app registry, so the installed app is the one that opens.
	-@$(LSREGISTER) -u $(APP) 2>/dev/null

# Permissions survive as long as the signature's requirement stays the same; reset them only when it changes.
install: $(BIN)
	-pkill -x Floe
	@old=$$(codesign -d -r- /Applications/Floe.app 2>&1 | grep designated); \
	new=$$(codesign -d -r- $(APP) 2>&1 | grep designated); \
	if [ "$$old" != "$$new" ]; then \
		tccutil reset Accessibility $(ID); tccutil reset ScreenCapture $(ID); \
	fi; true
	rm -rf /Applications/Floe.app
	cp -R $(APP) /Applications/
	open /Applications/Floe.app

# The zip the Homebrew cask downloads. Every release must carry the same signature, or users lose their permissions.
release: $(BIN)
	@[ "$(SIGN)" = "Floe Developer" ] || { echo "Releases need the Floe Developer identity: run make cert first."; exit 1; }
	rm -f build.noindex/Floe-*.zip # GitHub keeps the old ones
	ditto -c -k --keepParent $(APP) $(ZIP)
	@shasum -a 256 $(ZIP)

cert:
	@[ ! -e $(KC) ] || { echo "Signing identity already set up."; exit 0; }; \
	d=$$(mktemp -d); trap 'rm -rf $$d' EXIT; \
	openssl req -x509 -newkey rsa:2048 -nodes -keyout $$d/k.pem -out $$d/c.pem -days 3650 -subj "/CN=Floe Developer" \
		-addext "extendedKeyUsage=codeSigning" -addext "keyUsage=critical,digitalSignature" 2>/dev/null && \
	openssl pkcs12 -export -inkey $$d/k.pem -in $$d/c.pem -out $$d/f.p12 -passout pass:floe -name "Floe Developer" \
		-keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 && \
	security create-keychain -p floe $(KC) && security set-keychain-settings $(KC) && \
	security import $$d/f.p12 -k $(KC) -P floe -T /usr/bin/codesign >/dev/null && \
	security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k floe $(KC) >/dev/null && \
	echo "Created the Floe Developer signing identity."

clean:
	rm -rf build.noindex

.PHONY: install release cert clean
