.PHONY: build run test app install clean

build:
	swift build -c release

run:
	swift run

test:
	bash scripts/test.sh

app:
	bash scripts/make_app.sh

install: app
	rm -rf /Applications/CopilotGauge.app
	cp -R CopilotGauge.app /Applications/

clean:
	rm -rf .build CopilotGauge.app
