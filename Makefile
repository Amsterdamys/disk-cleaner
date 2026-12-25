.PHONY: check check-app run build

check: ## analyze and test at the same time; fails if either fails
	@flutter pub get >/dev/null
	@flutter analyze --no-pub & a=$$!; flutter test --no-pub & t=$$!; \
	r=0; wait $$a || r=1; wait $$t || r=1; exit $$r

check-app: build ## the built app: its scan process, then removal over folders made for it
	flutter test --no-pub test_app
	flutter test --no-pub integration_test/clean_test.dart -d macos

run:
	flutter run -d macos

build:
	flutter build macos
