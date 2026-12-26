.PHONY: install test format

install:
	swift build --package-path FireballServer -c release

# Set SCRATCH to build the tests somewhere other than .build.
SCRATCH :=

test:
	swift test --package-path FireballServer \
		$(if $(SCRATCH),--scratch-path "$(SCRATCH)")
	node --check FireballServer/Sources/FireballCore/public/app.js

format:
	swiftformat .
