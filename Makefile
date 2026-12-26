# `make release` reads the signing identity and notary profile from
# release-identity.json:
# {
#   "signingIdentity": "Developer ID Application: ...",
#   "notaryProfile": "..."
# }

.PHONY: install test format release

install:
	swift build --package-path FireballServer -c release

# Set SCRATCH to build the tests somewhere other than .build.
SCRATCH :=

test:
	swift test --package-path FireballServer \
		$(if $(SCRATCH),--scratch-path "$(SCRATCH)")
	node --test tests/*.test.mjs

format:
	swiftformat .

# Set VERBOSE (e.g., `make release VERBOSE=1`) to show each step's output.
VERBOSE :=

# Extra fireball-release flags go in ARGS, e.g. `make release ARGS=--dry-run`.
# Build and run separately, not with `swift run` because `swiftly` may set env
# vars that mess with xcodebuild.
release:
	@swift build $(if $(VERBOSE),,--quiet) --package-path FireballRelease
	@$$(swift build --package-path FireballRelease --show-bin-path)/fireball-release \
		$(if $(VERBOSE),--verbose) $(ARGS)
