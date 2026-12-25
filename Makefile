.PHONY: check run build

check: ## analyze and test at the same time; fails if either fails
	@flutter pub get >/dev/null
	@flutter analyze --no-pub & a=$$!; flutter test --no-pub & t=$$!; \
	r=0; wait $$a || r=1; wait $$t || r=1; exit $$r

run:
	flutter run -d macos

build:
	flutter build macos
