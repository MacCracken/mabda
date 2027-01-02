# Makefile for mabda
#
# Most commands delegate to the `cyrius` CLI, which reads cyrius.cyml.
# The wgpu integration programs (programs/phase0.cyr and the rest of
# WGPU_GATES) are built here because they link against wgpu-native through
# a C launcher (deps/wgpu_main.c).
#
# Quick reference:
#   make test           — CPU-only tests (globs tests/tcyr/*.tcyr domain suites)
#   make bench          — CPU-only benchmarks
#   make fuzz           — invariant harnesses under fuzz/*.fcyr (logs: build/fuzz-logs/)
#   make check-fuzz-logs — self-test of the fuzz recipe's per-harness logs (no compiler)
#   make check-make-dry-run — self-test: `make -n/-t/-q` stops every $(MAKE) recipe (no compiler)
#   make check-lib-wiring-guard — self-test: check-lib-wiring refuses a symlinked lib/ or a symlink in it
#   make check-buffer-sizing — static gate: the compiler's scratch buffers are big enough
#   make check-stack-array-sizing — static gate: no write past a `var buf[N]` (+ its self-test)
#   make check-program-write-lengths — static gate: no hand-counted write lengths / pass tallies
#   make check-count-script — self-test of scripts/count-test-assertions.sh
#   make check-fixtures — generated test fixtures match their sources (ranga, f64, control flow)
#   make check-spirv-sim — what both native SPIR-V compilers make, run on two simulated cards (+ self-test)
#   make check-gate-rollups — every GPU gate target is in a roll-up below (+ the roll-up self-test)
#   make check-doc-claims — the living docs repeat no claim the code has retired
#   make check-workflows — CI workflow hygiene (pinned installer, read-only token, no persisted creds)
#   make check-dangerous-patterns — CI's security scan: src/ and programs/ start no process (+ self-test)
#   make check-kernel-log — seat-closeout.sh and soak.sh refuse a kernel log they cannot read, and
#                         seat-closeout.sh a desktop / ssh shell or an active display manager (stubs)
#   make version-check  — VERSION vs CHANGELOG, README, the [deps.mabda] tags, the guides' stamps
#   make check-bundles  — every dist/ bundle compiles alone; dist/mabda-blocks.cyr for Linux and Windows
#   make build-texture-threads — the compressors' cold-thread test for aarch64 and riscv64 (qemu runs it)
#   make build-gpu-programs — compile-check every programs/*.cyr (cyrius check; nothing runs)
#   make lint-deferrals — cyrius lint --strict-deferrals over every linted file
#   make example-link   — build examples/stdlib-consumer, never run it (link step needs wgpu-native)
#   make check-build-rules — program rules list PROG_DEPS; make dist covers every bundle; every
#                         prerequisite has a rule or a file, every program a build rule (no compiler)
#   make build          — link-check the library (programs/smoke.cyr)
#   make dist           — regenerate every bundle (dist/mabda{,-wlclient,-blocks}.cyr): distlib --all
#   make dist-check     — CI's dist gate locally: name any stale bundle, change nothing (distlib --check)
#   make test-gpu       — every headless wgpu gate, tallied (= test-wgpu-all; requires wgpu-native)
#   make test-native-all / test-nvidia-all — every native AMD / NVIDIA gate, tallied (needs the GPU)
#   make test-phase0    — GPU integration test (requires wgpu-native)
#   make test-native-enum — v3 Phase B.1 DRM probe (requires DRM hardware)
#   make test-native-gem-roundtrip — v3 Phase B.2 GEM BO round-trip (requires DRM hardware)
#   make test-native-submit-setup — v3 Phase B.3.a ctx/BO-list/VA setup (requires DRM hardware)
#   make test-all       — version-check + doc claims + workflow hygiene + dangerous patterns + lint
#                         + fmt-check + vet + static gates + build-rule check + deferral lint + dist
#                         regen + the bundles on their own + DCE smoke build + CPU tests + the threads
#                         test for two other processors + self-tests + fuzz + fixture checks +
#                         simulated kernels + program compile check + example link: CI's gates but
#                         the bench (no GPU)
#   make lint / fmt-check / vet  — quality gates (also in test-all)
#   make clean          — scrub build/

CYRIUS     ?= cyrius
# The Cyrius C-backend object compiler. Renamed cc5 -> cycc in cyrius 6.1
# (6.0.x shipped cc5/cc5_aarch64/cc5_win; 6.1+ ship cycc/cycc_aarch64/
# cycc_win). The wgpu integration programs link against deps/wgpu_main.c
# and build via this object-mode path. Override with CYCC=... if needed.
#
# 4.3.0: the PINNED toolchain's cycc when it is installed. `cyrius` is a version
# manager — its wrapper runs the manifest pin — but a bare `cycc` from PATH is the
# `current` version, which on a box whose current is older than the pin compiled
# this tree's lib/ with the wrong compiler (docs/development/2026-04-30-toolchain-
# issues.md E4, found on the NVIDIA test host). Falls back to `cycc` from PATH.
CYRIUS_PIN := $(shell sed -n 's/^cyrius = "\(.*\)"/\1/p' cyrius.cyml | head -1)
CYCC_PINNED := $(HOME)/.cyrius/versions/$(CYRIUS_PIN)/bin/cycc
CYCC       ?= $(if $(wildcard $(CYCC_PINNED)),$(CYCC_PINNED),cycc)
GCC        ?= gcc
WGPU_DIR   ?= deps/wgpu-native

# What every programs/*.cyr binary and object is built from besides its own source: the
# library (src/*.cyr), the stdlib leaves `cyrius deps` resolved into lib/, and cyrius.cyml,
# whose pin picks the toolchain (and so CYCC), whose [features] defaults pick what compiles and
# whose [deps.<name>] tags pin the git-dep bundles; plus the pinned compiler itself, for a
# same-version reinstall. Until 4.5.3 the program rules named src/*.cyr alone, so after a pin
# bump or a deps refresh every HW-gate binary counted as up to date, and test-native-all, the
# seat closeout and the soak ran what the old toolchain built
# (docs/archive/issues/2026-06-01-soak-stale-binary.md, "Residual gap").
#
# lib/ goes through $(wildcard): a fresh clone has no lib/ until `cyrius deps` (or the first
# `cyrius build`) fills it, and a bare lib/*.cyr that matches nothing is a missing file to make.
# A stdlib leaf is rewritten only when its bytes change, so it costs a rebuild only then. The
# git-dep bundles (GITDEP_LIBS: lib/<name>.cyr and lib/<name>_* for each [deps.<name>], today
# lib/samvada.cyr and lib/chitra.cyr) are left out: before cyrius 6.8.0 every compile, `cyrius test`
# and `cyrius check` included, unlinked and re-copied them, the same bytes under a new mtime
# (docs/development/2026-04-30-toolchain-issues.md E6), so listing them made each
# `cyrius build` in a roll-up turn every binary built before it stale. Their tags in cyrius.cyml
# stand for them (cyrius.lock refuses a repointed tag). That leaves two cases to you: build/%.o
# compiles lib/ as it stands (cycc resolves nothing), so after a [deps.*] tag bump run
# `cyrius deps` before make; and a [deps.*] pointed at a local `path =` checkout is not tracked
# (`make -B` after editing it).
# `make check-build-rules` proves every program rule lists exactly these.
GITDEP_NAMES := $(shell sed -n 's/^[[:space:]]*\[deps\.\([A-Za-z0-9_-]*\)\].*/\1/p' cyrius.cyml)
GITDEP_LIBS = $(foreach d,$(GITDEP_NAMES),lib/$(d).cyr lib/$(d)_%)
PROG_DEPS = src/*.cyr $(filter-out $(GITDEP_LIBS),$(wildcard lib/*.cyr)) cyrius.cyml \
            $(wildcard $(CYCC_PINNED))

# ---------------------------------------------------------------------------
# Lib-wiring guard — refuses to build if lib/, or anything inside it, is a symlink
# (to a cyrius checkout, a toolchain snapshot, anywhere). See CLAUDE.md "Dependency
# wiring": an agent working in mabda that edits lib/*.cyr writes through the link into
# the tree it points at. Until 4.5.3 only lib/ itself was checked, so a link in place of
# one file (`ln -s ~/Repos/cyrius/lib/dynlib.cyr lib/`) passed, and `cyrius deps` refuses
# such a link only when its bytes differ from the pin's snapshot (its identical-content
# skip runs before its symlink check): the first write went through. find(1) does not
# follow links, so a symlinked subdirectory is named, not entered, and a dangling link
# counts. `make check-lib-wiring-guard` proves each case.
# ---------------------------------------------------------------------------
.PHONY: check-lib-wiring
check-lib-wiring:
	@if [ -L lib ]; then \
		echo "ERROR: lib/ is a symlink ($$(readlink lib))."; \
		echo "       mabda's lib/ must be a real directory populated by"; \
		echo "       'cyrius deps'. See CLAUDE.md > Dependency wiring."; \
		echo "       Fix: rm lib && mkdir lib && cyrius deps"; \
		exit 1; \
	fi; \
	links=$$(find lib -type l 2>/dev/null); \
	if [ -n "$$links" ]; then \
		printf '%s\n' "$$links" | while IFS= read -r l; do \
			echo "ERROR: $$l is a symlink ($$(readlink "$$l"))."; \
		done; \
		echo "       Every file in mabda's lib/ must be a real copy made by"; \
		echo "       'cyrius deps'. See CLAUDE.md > Dependency wiring."; \
		echo "       Fix: rm -rf lib && mkdir lib && cyrius deps"; \
		echo "       (rm -rf removes the links, never what they point at)"; \
		exit 1; \
	fi

# ---------------------------------------------------------------------------
# Library gates (no GPU needed)
# ---------------------------------------------------------------------------

.PHONY: build
build: check-lib-wiring
	@mkdir -p build
	CYRIUS_DCE=1 $(CYRIUS) build programs/smoke.cyr build/mabda_smoke
	@echo "smoke: $$(wc -c < build/mabda_smoke) bytes"

.PHONY: test
# Functionality-grouped CPU suites (v3.1 test reorg 2026-06-15): one
# file per domain under tests/tcyr/. Globbed so new domain files are
# picked up automatically; each is a standalone suite with its own main().
test: check-lib-wiring test-raw-include
	@for f in tests/tcyr/*.tcyr; do $(CYRIUS) test "$$f" || exit 1; done

# tests/tcyr/mabda_raw_include.tcyr includes ONLY dist/mabda.cyr + lib/assert.cyr. `cyrius
# test` prepends every [deps].stdlib leaf of cyrius.cyml, so under the loop above it passes
# whether or not the bundle can stand alone. Built --no-deps (no auto-prepend), only the
# bundle's own compile-verified "# Requires" block puts the stdlib in scope: the 4.1.6
# bundle, which had none, fails here on 29 undefined names. CHANGELOG [4.1.7].
.PHONY: test-raw-include
test-raw-include: check-lib-wiring
	@mkdir -p build
	$(CYRIUS) build --no-deps tests/tcyr/mabda_raw_include.tcyr build/mabda_raw_include
	./build/mabda_raw_include

# The block compressors in threads that start cold, for the two processors that may show one thread's
# stores to another in another order (4.6.0; tests/tcyr/texture_threads.tcyr says what it looks for).
# qemu runs both programs where it is installed, which proves the code, but not the order: on x86_64
# qemu keeps it. The proof is a run on a machine of each: copy build/texture_threads_aarch64 and
# build/texture_threads_riscv64 there and start each some fifty times. Each has to end with 0.
.PHONY: build-texture-threads
build-texture-threads: check-lib-wiring
	@mkdir -p build; CYRIUS="$(CYRIUS)" sh scripts/build-texture-threads.sh

.PHONY: bench
bench: check-lib-wiring
	$(CYRIUS) bench tests/bcyr/mabda.bcyr

# ---------------------------------------------------------------------------
# Recursion guard for recipes that call $(MAKE).
#
# GNU make runs a recipe line that references $(MAKE) even under -n (--dry-run),
# -t (--touch) and -q (--question), and the inner make inherits the flag. A recipe
# that loops over $(MAKE) and tallies the results then reports on work that never
# happened: under -n / -t every inner gate "passes" without running (before 4.1.3,
# `make -n test-native-all` printed "71 passed"), and under -q every one "fails".
# So every such recipe starts with $(RECURSION_GUARD): under -n / -t it prints
# "<target>: not run under make -n / -t" and succeeds; under -q it exits 1 without
# output, which is make's own -q answer for a phony target (never up to date).
# `make check-make-dry-run` proves every $(MAKE) recipe in this file does.
# ---------------------------------------------------------------------------
MAKE_MODE_FLAGS = $(firstword -$(MAKEFLAGS))
MAKE_NO_RUN     = $(or $(findstring n,$(MAKE_MODE_FLAGS)),$(findstring t,$(MAKE_MODE_FLAGS)))
RECURSION_GUARD = $(if $(findstring q,$(MAKE_MODE_FLAGS)),exit 1;)$(if $(MAKE_NO_RUN),echo "$@: not run under make -n / -t"; exit 0;)

# Fuzz harnesses — each fuzz/*.fcyr is a standalone program that
# exits 0 on pass, nonzero on invariant violation. `cyrius test`
# runs and checks the exit code. Convention matches cyrius stdlib
# (../cyrius/fuzz/*.fcyr).
#
# Each harness writes its own log, $(FUZZ_LOG_DIR)/<harness>.log, and every log
# is kept after the run (build/ is gitignored; `make clean` removes it). A FAIL row
# names its log and shows the last three lines. Until 4.1.3 every harness wrote the
# one shared /tmp/mabda-fuzz.log, so only the last harness's output survived: a
# failing harness's log was overwritten by whichever harness ran after it.
# FUZZ_LOG_DIR can point anywhere (even a shared directory like /tmp), so a run only
# removes the per-harness logs it is about to rewrite, never other *.log files.
# `make check-fuzz-logs` is the regression gate for this recipe.
#
# Each harness runs under `timeout $(FUZZ_TIMEOUT)` (seconds) where coreutils has it: a
# mutant that hangs a parser or a compiler is a finding (exit 124, a FAIL row), not a stalled
# CI job. Since 4.5.3 two harnesses feed untrusted-input parsers mutated bytes:
# spirv_compile.fcyr (both native SPIR-V compilers) and asset_parse.fcyr (DDS / KTX2).
FUZZ_LOG_DIR ?= build/fuzz-logs
FUZZ_TIMEOUT ?= 600

.PHONY: fuzz
fuzz:
	@mkdir -p "$(FUZZ_LOG_DIR)" || exit 1; \
	for f in fuzz/*.fcyr; do rm -f "$(FUZZ_LOG_DIR)/$$(basename "$$f" .fcyr).log"; done; \
	fail=0; to=""; command -v timeout > /dev/null 2>&1 && to="timeout $(FUZZ_TIMEOUT)"; \
	for f in fuzz/*.fcyr; do \
		log="$(FUZZ_LOG_DIR)/$$(basename "$$f" .fcyr).log"; \
		printf '%-48s ' "$$f"; \
		$$to $(CYRIUS) test $$f > "$$log" 2>&1; \
		rc=$$?; \
		if [ $$rc -eq 0 ]; then echo "PASS"; else \
			echo "FAIL (exit $$rc)  log: $$log"; tail -3 "$$log" | sed 's/^/      /'; fail=1; \
		fi; \
	done; \
	[ $$fail -eq 0 ] || { echo "fuzz: at least one harness failed (logs: $(FUZZ_LOG_DIR)/)"; exit 1; }

# Regression gate for the `fuzz` recipe itself — needs no compiler and no GPU. Runs
# `make fuzz` twice with a stub CYRIUS that prints one line naming the harness it was
# given, into a FUZZ_LOG_DIR that already holds an unrelated.log:
#   1. the stub fails the first harness: `make fuzz` must exit non-zero, its FAIL row
#      must name that harness's log, and every harness must leave a log holding
#      exactly its own line (the shared-log recipe this replaced fails that);
#   2. every harness passes: `make fuzz` must exit 0 and print no FAIL row (a recipe
#      that always exits 1 passed scenario 1 alone).
# Both runs must leave unrelated.log untouched (the recipe once ran `rm *.log` there).
.PHONY: check-fuzz-logs
check-fuzz-logs:
	@$(RECURSION_GUARD) \
	tmp=$$(mktemp -d -t mabda-fuzzcheck-XXXXXX) || exit 1; \
	trap 'rm -rf "$$tmp"' EXIT; \
	first=$$(ls fuzz/*.fcyr | head -1); \
	[ -n "$$first" ] || { echo "check-fuzz-logs: no fuzz/*.fcyr harnesses"; exit 1; }; \
	mkdir -p "$$tmp/logs" && echo "not a harness log" > "$$tmp/logs/unrelated.log"; \
	bad=0; \
	for scenario in one-fails all-pass; do \
		stub="$$tmp/cyrius-stub-$$scenario"; \
		failing="$$first"; [ "$$scenario" = all-pass ] && failing="(none)"; \
		printf '#!/bin/sh\necho "stub-output-for $$2"\n[ "$$2" = "%s" ] && exit 7\nexit 0\n' "$$failing" > "$$stub"; \
		chmod +x "$$stub"; \
		out=$$($(MAKE) --no-print-directory -f $(firstword $(MAKEFILE_LIST)) fuzz CYRIUS="$$stub" FUZZ_LOG_DIR="$$tmp/logs" 2>&1); rc=$$?; \
		echo "  [$$scenario]"; echo "$$out" | sed 's/^/  | /'; \
		if [ "$$scenario" = one-fails ]; then \
			if [ $$rc -eq 0 ]; then echo "check-fuzz-logs: make fuzz exited 0 with a failing harness"; bad=1; fi; \
			flog="$$tmp/logs/$$(basename "$$first" .fcyr).log"; \
			if ! echo "$$out" | grep -qF "FAIL (exit 7)  log: $$flog"; then \
				echo "check-fuzz-logs: the FAIL row does not name $$flog"; bad=1; fi; \
		else \
			if [ $$rc -ne 0 ]; then echo "check-fuzz-logs: make fuzz exited $$rc with every harness passing"; bad=1; fi; \
			if echo "$$out" | grep -q 'FAIL'; then echo "check-fuzz-logs: FAIL printed with every harness passing"; bad=1; fi; \
		fi; \
		for f in fuzz/*.fcyr; do \
			log="$$tmp/logs/$$(basename "$$f" .fcyr).log"; \
			if [ "$$(cat "$$log" 2>/dev/null)" != "stub-output-for $$f" ]; then \
				echo "check-fuzz-logs: [$$scenario] $$f has no log holding only its own output ($$log)"; bad=1; fi; \
		done; \
		if [ "$$(cat "$$tmp/logs/unrelated.log" 2>/dev/null)" != "not a harness log" ]; then \
			echo "check-fuzz-logs: [$$scenario] make fuzz removed or changed an unrelated *.log in FUZZ_LOG_DIR"; bad=1; fi; \
	done; \
	if [ $$bad -ne 0 ]; then exit 1; fi; \
	echo "check-fuzz-logs: OK (one log per harness, failure reported with its log, all-pass exits 0, other logs kept)"

# Regression gate for RECURSION_GUARD — needs no compiler and no GPU. Finds every recipe
# here that calls $(MAKE) (the roll-ups test-native-all / test-nvidia-all / test-wgpu-all,
# check-gate-rollups, check-fuzz-logs, check-lib-wiring-guard, this one) and runs each
# under -n, -t and -q (and the long spellings) with MAKE pointed at a stub: the stub must
# never be reached, -n / -t must print the guard line and exit 0, -q must exit 1 silently.
# The three roll-ups and check-fuzz-logs must be among the recipes found. The script's
# --self-test proves it catches an unguarded recipe and an -n-only guard.
.PHONY: check-make-dry-run
check-make-dry-run:
	@$(RECURSION_GUARD) \
	MAKE="$(MAKE)" sh scripts/check-make-recursion-guards.sh --self-test $(firstword $(MAKEFILE_LIST)) || exit 1; \
	MAKE="$(MAKE)" sh scripts/check-make-recursion-guards.sh $(firstword $(MAKEFILE_LIST))

# Regression gate for check-lib-wiring — needs no compiler and no GPU. Runs `make
# check-lib-wiring` from this file in throwaway trees (scripts/check-lib-wiring-guard.sh): a
# lib/ of real files and a missing lib/ must pass; lib/ itself a symlink, and a symlinked
# file, a dangling link, a symlinked file a directory down or a symlinked subdirectory inside
# it, must each fail and be named. Until 4.5.3 the guard passed the four inside lib/.
.PHONY: check-lib-wiring-guard
check-lib-wiring-guard:
	@$(RECURSION_GUARD) \
	MAKE="$(MAKE)" sh scripts/check-lib-wiring-guard.sh $(firstword $(MAKEFILE_LIST))

# Every Cyrius file the quality gates cover, CI included (.github/workflows/ci.yml).
# The consumer example is here so its source is linted and fmt-checked like the rest
# (`make example-link` compiles it; its link step needs wgpu-native).
LINT_FILES = src/*.cyr programs/*.cyr tests/tcyr/*.cyr tests/tcyr/*.tcyr tests/bcyr/*.bcyr tests/bundles/*.cyr \
             fuzz/*.fcyr examples/stdlib-consumer/src/main.cyr

.PHONY: lint
lint:
	@fail=0; \
	for f in $(LINT_FILES); do \
		[ -e "$$f" ] || continue; \
		out=$$($(CYRIUS) lint $$f 2>&1); echo "$$out"; \
		echo "$$out" | grep -qE '^\s*warn ' && fail=1; \
	done; \
	[ $$fail -eq 0 ] || { echo "lint: warnings present"; exit 1; }

# Untracked-deferral gate: `cyrius lint --strict-deferrals` over every linted file. It exits
# non-zero on an untracked deferral. Until 4.2.0 this called the pinned toolchain's cyrlint
# binary directly, because the `cyrius lint` wrapper could not forward the flag (cyrius 6.6.4;
# fixed in 6.6.5 — issues/archived/2026-09-16-cyrius-lint-drops-strict-deferrals.md). The
# wrapper resolves the toolchain from cyrius.cyml's pin.
.PHONY: lint-deferrals
lint-deferrals:
	@fail=0; n=0; \
	for f in $(LINT_FILES); do \
		[ -e "$$f" ] || continue; \
		n=$$((n + 1)); \
		if ! out=$$($(CYRIUS) lint --strict-deferrals "$$f" 2>&1); then \
			echo "$$out"; echo "untracked deferral(s): $$f"; fail=1; \
		fi; \
	done; \
	[ $$fail -eq 0 ] || { echo "lint-deferrals: untracked deferrals present"; exit 1; }; \
	echo "lint-deferrals: $$n file(s) clean under $(CYRIUS) lint --strict-deferrals"

.PHONY: fmt-check
fmt-check:
	@# cyrius 6.x's `cyrfmt --check <file>` reports formatting via the EXIT
	@# CODE only (0 = clean, non-zero = needs fmt) — it no longer echoes the
	@# formatted file to stdout the way 5.x did, so the old diff-against-stdout
	@# gate false-failed every file. Mirror CI (.github/workflows/ci.yml).
	@fail=0; \
	for f in $(LINT_FILES) dist/*.cyr; do \
		[ -e "$$f" ] || continue; \
		if ! $(CYRIUS) fmt $$f --check > /dev/null 2>&1; then \
			echo "needs fmt: $$f"; fail=1; \
		fi; \
	done; \
	[ $$fail -eq 0 ] || { echo "fmt: drift detected"; exit 1; }

# Static gate for the SPIR-V->GFX9 compiler's caller-provided scratch buffers.
# Several pipeline stages memset a full caller-declared CAPACITY into a buffer
# whose size they cannot see, so an undersized buffer silently overruns the
# caller's stack. `native_spirv_saxpy_e2e` shipped that way for four releases
# (4.0.5 -> 4.0.10). Both numbers are compile-time literals, hence a static gate.
.PHONY: check-buffer-sizing
check-buffer-sizing:
	@./scripts/check-compiler-buffer-sizing.py

# Static gate: no write may land past a `var buf[N]` (N BYTES for a local) or a scalar
# local. Resolves memset/memcpy/storeNN/read/ioctl writes and every helper that writes
# through a parameter, transitively. tests/tcyr/texture.tcyr and queue.tcyr memset
# BACKEND_SIZE (328) into `var be[256]` / `var be[248]` until 4.1.3 — the 72 B overrun
# was the suite's old "leading NUL byte" — and programs/native_array_sample_e2e.cyr /
# wgpu_texture_sample_e2e.cyr wrote 32 B into [20] and 24 B into [3]. Reads lib/, so it
# needs `cyrius deps` first. The self-test proves every detection path on fixtures.
.PHONY: check-stack-array-sizing
check-stack-array-sizing: check-lib-wiring
	@python3 scripts/check-stack-array-sizing.py --self-test > /dev/null || python3 scripts/check-stack-array-sizing.py --self-test
	@python3 scripts/check-stack-array-sizing.py

# Static gate: programs/ never write a string literal with a hand-counted length and never
# print a hand-typed "N passed" tally (21 wrong counts and 10 stale tallies until 4.1.3);
# elsewhere a literal+length write must be the literal's exact byte length.
.PHONY: check-program-write-lengths
check-program-write-lengths:
	@python3 scripts/check-program-write-lengths.py --self-test > /dev/null || python3 scripts/check-program-write-lengths.py --self-test
	@python3 scripts/check-program-write-lengths.py

# Self-test of scripts/count-test-assertions.sh against a stand-in `cyrius`: a crashing,
# summary-less or failing suite must be a named FAIL, a NUL-prefixed summary must count, and
# one failing suite must not hide another (every suite runs; the run ends FAILED: <names>).
.PHONY: check-count-script
check-count-script:
	@./scripts/count-test-assertions.sh --self-test

.PHONY: vet
vet:
	$(CYRIUS) vet programs/smoke.cyr

# Every bundle cyrius.cyml declares: dist/mabda.cyr ([lib]) and each [lib.<name>] profile, today
# dist/mabda-wlclient.cyr (4.5.1) and dist/mabda-blocks.cyr (4.6.0), with their .deps sidecars. A
# bare `cyrius distlib` writes the base bundle only, which is all this ran until 4.5.3: after a
# src/wlclient.cyr edit or a version bump, test-all passed locally while CI's wlclient dist gate
# failed. --all (cyrius 6.5.8+) also picks up any profile added later. `make check-build-rules`
# checks this recipe.
#
# --no-default-features (4.6.0): distlib compiles each bundle and writes down the stdlib leaves it
# needs. With mabda's own default features on, samvada and chitra stand beside the bundle, and what
# they include does not count as a need, though a consumer has neither. So wlclient's list was empty,
# and that of the block compressors lacked four leaves of seven. `make check-bundles` proves the lists.
#
# With that flag and no lib/ yet (a fresh clone), distlib fills lib/ without samvada and chitra and takes
# their rows out of cyrius.lock. So `cyrius deps` fills an empty lib/ first.
DIST_FLAGS = --no-default-features
FILL_LIB = @[ -n "$$(ls lib 2> /dev/null)" ] || $(CYRIUS) deps

.PHONY: dist
dist:
	$(FILL_LIB)
	$(CYRIUS) distlib --all $(DIST_FLAGS)

# CI's dist gate, locally: regenerates each bundle into a temporary sibling under dist/,
# byte-compares it (and its .deps sidecar) with the working-tree copy, removes the temporary
# and names any stale bundle. Leaves the tree as it was.
.PHONY: dist-check
dist-check:
	$(FILL_LIB)
	$(CYRIUS) distlib --check $(DIST_FLAGS)

# Every bundle works for somebody who has only that bundle: each compiles alone without a warning, a
# program on dist/mabda-blocks.cyr alone runs on Linux and builds for Windows, and a program whose
# libraries want two different bundles gets one. Reads dist/ as it is, so it runs after `dist`.
# The --self-test runs first.
.PHONY: check-bundles
check-bundles: check-lib-wiring
	@mkdir -p build; \
	CYRIUS="$(CYRIUS)" sh scripts/check-bundles.sh --self-test > /dev/null \
		|| CYRIUS="$(CYRIUS)" sh scripts/check-bundles.sh --self-test || exit 1; \
	CYRIUS="$(CYRIUS)" sh scripts/check-bundles.sh

# Every rule that builds from a programs/*.cyr source lists PROG_DEPS (src/, lib/ less the
# git-dep bundles, cyrius.cyml), `make dist` regenerates every bundle, every prerequisite has a
# rule or a file, and every programs/*.cyr has a build rule. Reads make's rule database
# (`make -pq`, `make -n dist`): builds nothing, needs no compiler. The script's --self-test runs
# first; it also runs the git-dep churn through make on a throwaway tree.
.PHONY: check-build-rules
check-build-rules:
	@sh scripts/check-build-rules.sh --self-test > /dev/null \
		|| sh scripts/check-build-rules.sh --self-test || exit 1; \
	sh scripts/check-build-rules.sh $(firstword $(MAKEFILE_LIST))

# VERSION against the CHANGELOG header, README, the [deps.mabda] tags consumers copy and the
# guides' "Written against" stamps (the list is in the script). The --self-test, which plants
# each drift in a throwaway tree, runs first. CI's Documentation job runs this target.
.PHONY: version-check
version-check:
	@./scripts/version-check.sh --self-test > /dev/null || ./scripts/version-check.sh --self-test || exit 1; \
	./scripts/version-check.sh

# CI's Security Scan, locally: src/ and programs/ start no process (no fork / clone / exec
# syscall in any spelling, no stdlib wrapper or spawning API, no libc spawner looked up by name).
# The --self-test plants each spelling in a throwaway tree first.
.PHONY: check-dangerous-patterns
check-dangerous-patterns:
	@sh scripts/check-dangerous-patterns.sh --self-test > /dev/null \
		|| sh scripts/check-dangerous-patterns.sh --self-test || exit 1; \
	sh scripts/check-dangerous-patterns.sh

# The AMD seat closeout and the soak treat a kernel log they cannot read as a failure, never as
# a clean boot or a reset-free run: runs both scripts in throwaway trees with stub journalctl,
# dmesg, make and git (no GPU, no compiler, ~3 s).
.PHONY: check-kernel-log
check-kernel-log:
	@sh scripts/check-kernel-log.sh

# The docs that describe the current tree (CLAUDE.md, README.md, the guides, the roadmap, the
# toolchain cheat-sheet, ...) and the src/*.cyr comments that ship in dist/ must not repeat a
# claim the code has retired: "errors never abort", a 112-byte test context, ... The list, with
# each reason, is in the script; history files are not scanned. Its --self-test runs first.
.PHONY: check-doc-claims
check-doc-claims:
	@sh scripts/check-doc-claims.sh --self-test > /dev/null \
		|| sh scripts/check-doc-claims.sh --self-test || exit 1; \
	sh scripts/check-doc-claims.sh

# .github/workflows/*.yml: nothing fetched from a branch (the cyrius installer comes from the
# pinned tag), a read-only top-level token (only the release job writes), no persisted checkout
# credentials, no hardcoded cyrius version. Until 4.5.3 both workflows broke the first three.
.PHONY: check-workflows
check-workflows:
	@sh scripts/check-workflows.sh

# The local sweep before a commit: the gates of CI's Build & Test job but the bench (`make bench`)
# and the ELF-magic check, plus the checks of its Documentation and Security Scan jobs (version,
# doc claims, workflow hygiene, dangerous patterns); `dist` regenerates the bundles CI diff-gates.
# Until 4.5.3 it ran no lint warning check, fmt check, vet or DCE smoke build although README
# and CONTRIBUTING said it did, so a green test-all could meet a red CI.
.PHONY: test-all
test-all: version-check check-doc-claims check-workflows check-dangerous-patterns lint fmt-check vet \
          check-buffer-sizing check-stack-array-sizing check-program-write-lengths check-build-rules \
          lint-deferrals dist check-bundles build test build-texture-threads check-count-script \
          check-fuzz-logs check-make-dry-run check-lib-wiring-guard check-kernel-log fuzz check-fixtures \
          check-spirv-sim check-gate-rollups build-gpu-programs example-link

# ---------------------------------------------------------------------------
# GPU integration tests (require wgpu-native + deps/wgpu_main.c shim)
#
# `object;` mode is the one sanctioned direct-cycc invocation (see CLAUDE.md): the
# build/%.o pattern rule below and example-link.
# ---------------------------------------------------------------------------

LOCALIZE_SYMS  = memcpy memset memchr strlen strchr strstr memeq atoi
LOCALIZE_FLAGS = $(foreach s,$(LOCALIZE_SYMS),-L $(s))

# The launcher is built warning-free and must stay that way: until 4.1.3 a -Wall
# warning (a const cast on WGPUInstanceDescriptor.nextInChain) sat in every build log
# unnoticed. -Wextra is on since 4.1.4 (the unused callback parameters are voided).
LAUNCHER_WARNINGS = -Wall -Wextra -Werror

deps/wgpu_main.o: deps/wgpu_main.c
	$(GCC) -c $< -I$(WGPU_DIR)/include $(LAUNCHER_WARNINGS) -o $@

# Build gate for examples/stdlib-consumer — it never RUNS the program (that needs a GPU).
# The example's README recipe went unbuilt from 4.0.2 to 4.1.3, so a missing
# `include "lib/thread_local.cyr"` (the launcher calls thread_local_use_foreign_tls) broke
# every consumer following it and nothing noticed. Steps 1-3 need only cycc + binutils and
# run everywhere, CI included; step 4 needs wgpu-native:
#   1. every `include "lib/X.cyr"` in main.cyr names a module the example's [deps].stdlib
#      or dist/mabda.deps provides (`cyrius deps` fetches nothing else);
#   2. main.cyr compiles in object mode against the committed dist/mabda.cyr plus this
#      tree's resolved lib/, and objcopy -L leaves none of LOCALIZE_SYMS global (the
#      2.4.2 glibc interposition crash);
#   3. the object defines every function deps/wgpu_main.c declares `extern`;
#   4. with $(WGPU_DIR) present: the object links with deps/wgpu_main.o (built with
#      LAUNCHER_WARNINGS) + libwgpu_native.a, and the binary defines mabda_main. Without
#      it the link is reported as SKIPPED, never as passed.
EXAMPLE_DIR = examples/stdlib-consumer
EXAMPLE_OUT = build/example-link

.PHONY: example-link
example-link: check-lib-wiring $(if $(wildcard $(WGPU_DIR)/lib/libwgpu_native.a),deps/wgpu_main.o)
	@out="$(EXAMPLE_OUT)"; \
	mods=" $$(sed -n '/^stdlib = \[/,/\]/p' $(EXAMPLE_DIR)/cyrius.cyml | grep -oE '"[a-z0-9_]+"' | tr -d '"' | tr '\n' ' ')"; \
	mods="$$mods $$(grep -vE '^#|^$$' dist/mabda.deps | tr '\n' ' ') mabda "; \
	for inc in $$(sed -n 's/^include "lib\/\([a-z0-9_]*\)\.cyr".*/\1/p' $(EXAMPLE_DIR)/src/main.cyr); do \
		case "$$mods" in *" $$inc "*) ;; *) \
			echo "example-link: main.cyr includes lib/$$inc.cyr, but no declared dep provides it"; exit 1;; esac; \
	done; \
	rm -rf "$$out" && mkdir -p "$$out/lib" || exit 1; \
	cp -L lib/*.cyr "$$out/lib/" && cp dist/mabda.cyr "$$out/lib/mabda.cyr" || exit 1; \
	(cd "$$out" && printf 'object;\n' | cat - "$(CURDIR)/$(EXAMPLE_DIR)/src/main.cyr" | $(CYCC) > hello_gpu.o) \
		|| { echo "example-link: object compile of $(EXAMPLE_DIR)/src/main.cyr failed"; exit 1; }; \
	objcopy $(LOCALIZE_FLAGS) -L print_num -L println "$$out/hello_gpu.o" || exit 1; \
	if nm "$$out/hello_gpu.o" | grep -E " T ($$(echo $(LOCALIZE_SYMS) | tr ' ' '|'))\$$"; then \
		echo "example-link: the symbols above are still GLOBAL after objcopy -L"; exit 1; \
	fi; \
	externs=$$(sed -n 's/^extern [^(]*[ *]\([A-Za-z_][A-Za-z0-9_]*\)(.*/\1/p' deps/wgpu_main.c); \
	[ -n "$$externs" ] || { echo "example-link: found no extern declarations in deps/wgpu_main.c"; exit 1; }; \
	for sym in $$externs; do \
		nm "$$out/hello_gpu.o" | grep -qE " T $$sym\$$" || { \
			echo "example-link: deps/wgpu_main.c calls $$sym, which $(EXAMPLE_DIR)/src/main.cyr does not define"; exit 1; }; \
	done; \
	if [ ! -f "$(WGPU_DIR)/lib/libwgpu_native.a" ]; then \
		echo "example-link: compiled OK, launcher symbols present; link SKIPPED (no $(WGPU_DIR)/lib/libwgpu_native.a)"; \
		exit 0; \
	fi; \
	$(GCC) deps/wgpu_main.o "$$out/hello_gpu.o" $(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm \
		-o "$$out/hello_gpu" || { echo "example-link: LINK FAILED"; exit 1; }; \
	nm "$$out/hello_gpu" | grep -qE ' T mabda_main$$' || { echo "example-link: no mabda_main in the binary"; exit 1; }; \
	echo "example-link: OK, $$out/hello_gpu linked (not run: it needs a GPU)"

# Pattern rule for all programs/*.cyr GPU programs.
build/%.o: programs/%.cyr $(PROG_DEPS)
	@mkdir -p build
	# Through a temp file (4.3.0, E4): a failed compile must not leave a 0-byte .o
	# newer than its sources, which the next make would take as up to date.
	printf 'object;\n' | cat - $< | $(CYCC) > $@.tmp || { rm -f $@.tmp; exit 1; }
	mv $@.tmp $@
	objcopy $(LOCALIZE_FLAGS) -L print_num -L println $@

build/phase0: build/phase0.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/phase0.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/compute_e2e: build/compute_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/compute_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/render_tier_e2e: build/render_tier_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/render_tier_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/surface_wayland_e2e: build/surface_wayland_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/surface_wayland_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/compute_tier_e2e: build/compute_tier_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/compute_tier_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/target_tier_e2e: build/target_tier_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/target_tier_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/timestamps_e2e: build/timestamps_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/timestamps_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/error_channel_e2e: build/error_channel_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/error_channel_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/launcher_slots_e2e: build/launcher_slots_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/launcher_slots_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/render_e2e: build/render_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/render_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/benchmarks: build/benchmarks.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/benchmarks.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

build/render_graph_e2e: build/render_graph_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/render_graph_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

# v3.2 S.5 — wgpu SPIR-V shader ingestion e2e (SPIR-V vs WGSL cross-source
# identity). Requires wgpu-native + an instance built with ShaderSourceSPIRV
# (deps/wgpu_main.c, S.4).
build/spirv_e2e: build/spirv_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/spirv_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

# v3.2 F.8 — wgpu f64 via WGPUNativeFeature_ShaderF64 (0x0003001D): proves the device has
# the feature and an f64 SPIR-V compute module CREATES through naga's ordinary SPIR-V path
# (gpu_shader_module_create_spirv; no passthrough), and that gpu_caps_wgpu_shader_f64 is
# the ShaderF64 device bit (since 4.3.1, on a launcher with slots 81-82). The passthrough
# step is skipped on every adapter: wgpu-native v29.0.1.1 deleted that device feature. An
# adapter without shaderFloat64 SKIPs (4.5.3). Requires wgpu-native + a GPU.
build/f64_compute_e2e: build/f64_compute_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/f64_compute_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

# v3.2 T.8 — wgpu compressed (BC1) create+upload, verified by byte-exact
# copy-back round-trip. Requires wgpu-native + a BC-capable adapter.
build/compressed_texture_e2e: build/compressed_texture_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/compressed_texture_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

.PHONY: test-compressed-texture-e2e
test-compressed-texture-e2e: build/compressed_texture_e2e
	./build/compressed_texture_e2e

# v3.2 X.7 — wgpu serialized buffer-copy verify: public gpu_buffer_copy
# round-trip on a real wgpu device (the TRANSFER queue aliases the single
# device queue). Requires wgpu-native + deps/wgpu_main.c.
build/wgpu_transfer_copy_e2e: build/wgpu_transfer_copy_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/wgpu_transfer_copy_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

.PHONY: test-wgpu-transfer-copy-e2e
test-wgpu-transfer-copy-e2e: build/wgpu_transfer_copy_e2e
	./build/wgpu_transfer_copy_e2e

# v3.2 TS.5 — wgpu bind+sample render path: create a sampleable texture, bind
# + sample it across a fullscreen quad, verify the RT is the sampled color.
build/wgpu_texture_sample_e2e: build/wgpu_texture_sample_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/wgpu_texture_sample_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

.PHONY: test-wgpu-texture-sample-e2e
test-wgpu-texture-sample-e2e: build/wgpu_texture_sample_e2e
	./build/wgpu_texture_sample_e2e

# 4.5.0 — the sRGB decode on wgpu: RGBA8 / BC1 / BC3 / BC7 sRGB sampled against their UNORM
# twins and the sRGB table; the twin of test-native-srgb-e2e.
build/wgpu_srgb_sample_e2e: build/wgpu_srgb_sample_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/wgpu_srgb_sample_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

.PHONY: test-wgpu-srgb-sample-e2e
test-wgpu-srgb-sample-e2e: build/wgpu_srgb_sample_e2e
	./build/wgpu_srgb_sample_e2e

# v3.4 AA.3b — wgpu 2D-array sample: create an array, upload distinct layers,
# sample a chosen layer via a texture_2d_array WGSL FS, verify the RT.
build/wgpu_array_sample_e2e: build/wgpu_array_sample_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/wgpu_array_sample_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

.PHONY: test-wgpu-array-sample-e2e
test-wgpu-array-sample-e2e: build/wgpu_array_sample_e2e
	./build/wgpu_array_sample_e2e

# 4.6.0 — wgpu 2D arrays with smaller copies: a compute shader reads every texel of every layer and level of
# a 64 x 32 x 3 array with 7 levels, RGBA8 and BC7, after whole writes, parts and generated levels.
build/wgpu_array_mips_e2e: build/wgpu_array_mips_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/wgpu_array_mips_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

.PHONY: test-wgpu-array-mips-e2e
test-wgpu-array-mips-e2e: build/wgpu_array_mips_e2e
	./build/wgpu_array_mips_e2e

# 4.6.0 — 3D textures on wgpu: levels, slices and boxes in three formats, read back and by a shader, a
# repeating sampler on three axes and between levels, generated levels, copies of all slices, files.
build/texture_3d_e2e: build/texture_3d_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/texture_3d_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

.PHONY: test-texture-3d-e2e
test-texture-3d-e2e: build/texture_3d_e2e
	./build/texture_3d_e2e

# v3.4.1 AA.3c — wgpu draw-time layer selection: a FIXED array WGSL reads a
# @binding(2) uniform; gpu_render_pass_bind_texture_layer picks the slice per draw.
build/wgpu_array_layer_select_e2e: build/wgpu_array_layer_select_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/wgpu_array_layer_select_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

.PHONY: test-wgpu-array-layer-select-e2e
test-wgpu-array-layer-select-e2e: build/wgpu_array_layer_select_e2e
	./build/wgpu_array_layer_select_e2e

# v3.4 AA.5c — wgpu cubemap sample: create a cube, upload 6 faces, sample a face
# by direction via a texture_cube WGSL FS, verify the RT.
build/wgpu_cube_sample_e2e: build/wgpu_cube_sample_e2e.o deps/wgpu_main.o
	$(GCC) deps/wgpu_main.o build/wgpu_cube_sample_e2e.o \
		$(WGPU_DIR)/lib/libwgpu_native.a -lpthread -ldl -lm -o $@

.PHONY: test-wgpu-cube-sample-e2e
test-wgpu-cube-sample-e2e: build/wgpu_cube_sample_e2e
	./build/wgpu_cube_sample_e2e

.PHONY: test-phase0
test-phase0: build/phase0
	./build/phase0

.PHONY: test-compute-e2e
test-compute-e2e: build/compute_e2e
	./build/compute_e2e

.PHONY: test-render-e2e
test-render-e2e: build/render_e2e
	./build/render_e2e

# v4.3.0 launcher revision: every new deps/wgpu_main.c slot that runs without a
# window (67 is proven by render_mesh_e2e, 78/79 at MB5).
.PHONY: test-launcher-slots-e2e
test-launcher-slots-e2e: build/launcher_slots_e2e
	./build/launcher_slots_e2e

# v4.3.0 render tier MB1 part B: validation errors return GPU_ERR_* through the
# public tier instead of aborting (soorat P6's fatal cases).
.PHONY: test-error-channel-e2e
test-error-channel-e2e: build/error_channel_e2e
	./build/error_channel_e2e

# v4.3.0 render tier MB1 parts C-E: layouts, groups, samplers, the pipeline
# descriptor and the draw-time calls, rendered and read back.
.PHONY: test-render-tier-e2e test-target-tier-e2e
test-render-tier-e2e: build/render_tier_e2e
	./build/render_tier_e2e

# v4.3.1 — the render tier's MB2 + MB3 on hardware: depth targets and passes, the
# shadow comparison lookup, depth-only and read-only depth passes, RGBA16F / sRGB /
# BGRA8 targets, 4x MSAA with resolve, two colour targets, cube-face and mip-level
# attachment views, wgpu mip generation, texture copies, the refusals, and 1000
# descriptor frames at 0 heap bytes.
test-target-tier-e2e: build/target_tier_e2e
	./build/target_tier_e2e

# v4.3.1 — the render tier's MB4 on hardware: a descriptor compute pipeline with a
# mixed explicit layout, compute passes with dynamic offsets, storage readback,
# the refusals, gpu_compute_dispatch on wgpu (WGSL, SAXPY SPIR-V, f64 SPIR-V
# within 1 ULP), and 160000 passes at 0 heap bytes and flat RSS. Needs the 83-slot
# launcher.
.PHONY: test-compute-tier-e2e
test-compute-tier-e2e: build/compute_tier_e2e
	./build/compute_tier_e2e

# v4.5.8 — render and compute passes timed on the card: the passes of a frame against each
# other and the wall clock, passes left out, a pass wgpu refused, 2048 pairs, nested passes,
# released timestamps, and 2000 timed frames at 0 bytes of memory. SKIPs without
# TIMESTAMP_QUERY.
.PHONY: test-timestamps-e2e
test-timestamps-e2e: build/timestamps_e2e
	./build/timestamps_e2e

# v4.3.1 — the render tier's MB5 on hardware: a Wayland window (libwayland-client
# through the loaded libc's dlopen, xdg-shell tables built in Cyrius), a WGPUSurface
# from it, capabilities, BGRA8 configure, 120 frames, an MSAA resolve into a frame,
# resize, AUTO_VSYNC. Needs a running Wayland compositor (WAYLAND_DISPLAY); prints
# SKIP without one. Not in test-gpu, whose gates run headless.
# It runs from a desktop session, where nobody else sees the terminal, so every
# run writes its whole output — with the date, host, kernel, commit and session —
# to build/logs/surface_wayland_e2e-<timestamp>.log; build/logs/surface_wayland_e2e.log
# is a copy of the latest. The recipe exits with the program's status.
.PHONY: test-surface-wayland-e2e
test-surface-wayland-e2e: build/surface_wayland_e2e
	@mkdir -p build/logs; \
	log=build/logs/surface_wayland_e2e-$$(date +%Y%m%d-%H%M%S).log; \
	{ echo "# surface_wayland_e2e $$(date -Is) host=$$(uname -n) kernel=$$(uname -r)"; \
	  echo "# commit=$$(git rev-parse --short HEAD 2>/dev/null)$$(git diff --quiet 2>/dev/null || echo +dirty)"; \
	  echo "# WAYLAND_DISPLAY=$${WAYLAND_DISPLAY:-unset} desktop=$${XDG_CURRENT_DESKTOP:-unset} session=$${XDG_SESSION_TYPE:-unset}"; } > $$log; \
	./build/surface_wayland_e2e >> $$log 2>&1; rc=$$?; \
	cat $$log; cp $$log build/logs/surface_wayland_e2e.log; \
	echo "log: $$log (exit $$rc)"; exit $$rc

.PHONY: test-spirv-e2e
test-spirv-e2e: build/spirv_e2e
	./build/spirv_e2e

.PHONY: test-f64-compute-e2e
test-f64-compute-e2e: build/f64_compute_e2e
	./build/f64_compute_e2e

.PHONY: test-render-graph-e2e
test-render-graph-e2e: build/render_graph_e2e
	./build/render_graph_e2e

# v3 Phase B.1 — hardware integration. Probes /dev/dri/renderD128 via
# direct syscall(SYS_IOCTL), prints driver name + version. Requires
# DRM hardware on the host; not in CI. Pure Cyrius — no wgpu-native,
# no C launcher, no libdrm linked.
build/native_device_enum: programs/native_device_enum.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_device_enum.cyr $@

.PHONY: test-native-enum
test-native-enum: build/native_device_enum
	./build/native_device_enum

# v4.0 Phase N1 — NVIDIA/nouveau device enum + masterless probe. Opens
# /dev/dri/renderD128, expects driver "nouveau", reads chipset + PCI ids
# via GETPARAM, and probes that VM_INIT is DRM_RENDER_ALLOW (no master).
# Requires nouveau-bound NVIDIA hardware; not in CI. Pure Cyrius.
build/nvidia_device_enum: programs/nvidia_device_enum.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_device_enum.cyr $@

.PHONY: test-nvidia-enum
test-nvidia-enum: build/nvidia_device_enum
	./build/nvidia_device_enum

# v4.0 Phase N2 — NVIDIA/nouveau GEM BO round-trip. Allocates a
# host-visible (GART|MAPPABLE|COHERENT) BO via GEM_NEW, mmaps the
# returned map_handle, writes a pattern, reads it back byte-identical.
# Masterless; no VM_INIT/VM_BIND (pure CPU path). Requires nouveau
# hardware; not in CI. Pure Cyrius.
build/nvidia_mem_roundtrip: programs/nvidia_mem_roundtrip.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_mem_roundtrip.cyr $@

.PHONY: test-nvidia-mem-roundtrip
test-nvidia-mem-roundtrip: build/nvidia_mem_roundtrip
	./build/nvidia_mem_roundtrip

# v4.0 Phase N3 — NVIDIA/nouveau submission setup. Exercises
# VM_INIT -> CHANNEL_ALLOC -> GEM_NEW -> VM_BIND(MAP/UNMAP) -> syncobj
# masterless, then tears down. No GPU work submitted (EXEC is N4).
# Requires nouveau hardware; not in CI. Pure Cyrius.
build/nvidia_channel_setup: programs/nvidia_channel_setup.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_channel_setup.cyr $@

.PHONY: test-nvidia-channel-setup
test-nvidia-channel-setup: build/nvidia_channel_setup
	./build/nvidia_channel_setup

# v4.0 Phase N4 — THE ARC GATE. Pure-Cyrius NVIDIA compute dispatch:
# VM_INIT -> CHANNEL_ALLOC -> NVIF(0xC5C0) -> GEM_NEW/VM_BIND -> build QMD
# + pushbuffer -> EXEC -> verify the GPU wrote 0xDEADBEEF (twice on one
# channel). Requires nouveau hardware; not in CI. Pure Cyrius.
build/nvidia_compute_store: programs/nvidia_compute_store.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_compute_store.cyr $@

.PHONY: test-nvidia-compute-store
test-nvidia-compute-store: build/nvidia_compute_store
	./build/nvidia_compute_store

# v4.0 Phase N4.7 — the same 0xDEADBEEF compute dispatch, but driven through
# the PUBLIC mabda API (gpu_context_new_native_nvidia + gpu_buffer_* +
# gpu_shader_module_* + gpu_compute_dispatch), proving the v0 Backend slots
# are functionally wired. Requires nouveau hardware; not in CI. Pure Cyrius.
build/nvidia_compute_api: programs/nvidia_compute_api.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_compute_api.cyr $@

.PHONY: test-nvidia-compute-api
test-nvidia-compute-api: build/nvidia_compute_api
	./build/nvidia_compute_api

# v4.3.0 — NVIDIA native repairs (issue 2026-11-02 pair): SPIR-V refused at
# create, a two-binding dispatch (the count-prefixed binding array), gpu_buffer_map.
# v4.4.0 (N9) — SPIR-V compiled to SM75 SASS in-tree and run through the public API on the
# TU116: the control-flow kernels lane by lane, with NVIDIA's own expectations where the
# hardware differs. Masterless (render node only), runs over ssh on chew. 4.5.3: then the
# NVIDIA probes (tests/tcyr/spirv_nv_probes.cyr), the SM75 paths the corpus does not reach.
build/nvidia_spirv_compute_e2e: programs/nvidia_spirv_compute_e2e.cyr $(PROG_DEPS) tests/tcyr/spirv_cf_kernels.cyr \
  tests/tcyr/spirv_nv_probes.cyr
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_spirv_compute_e2e.cyr $@

.PHONY: test-nvidia-spirv-compute-e2e
test-nvidia-spirv-compute-e2e: build/nvidia_spirv_compute_e2e
	./build/nvidia_spirv_compute_e2e

build/nvidia_multibind_e2e: programs/nvidia_multibind_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_multibind_e2e.cyr $@

.PHONY: test-nvidia-multibind-e2e
test-nvidia-multibind-e2e: build/nvidia_multibind_e2e
	./build/nvidia_multibind_e2e

# v4.3.0 — the render tier's native NVIDIA subset (descriptor + set_pipeline + draw_vertices).
build/nvidia_render_tier_e2e: programs/nvidia_render_tier_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_render_tier_e2e.cyr $@

.PHONY: test-nvidia-render-tier-e2e
test-nvidia-render-tier-e2e: build/nvidia_render_tier_e2e
	./build/nvidia_render_tier_e2e

# v4.0 Phase N6 — NVIDIA texture create/write/read roundtrip through the
# PUBLIC mabda API (gpu_texture_*). Host-visible linear RGBA8; CPU roundtrip
# (GPU sampling is a later N6 bite). Requires nouveau hardware; not in CI.
build/nvidia_texture_e2e: programs/nvidia_texture_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_texture_e2e.cyr $@

.PHONY: test-nvidia-texture-e2e
test-nvidia-texture-e2e: build/nvidia_texture_e2e
	./build/nvidia_texture_e2e

# v4.0 Phase N6.2c — NVIDIA native GPU texture SAMPLING end-to-end. Binds a
# TIC/TSC descriptor pool, runs a Turing TEX (bound-texture) compute dispatch
# that samples a 1x1 RGBA8 texel and stores the packed result, reads it back.
# Proves the native sampling path (TIC/TSC pools + SET_TEX_*_POOL + TEX SASS).
# Requires nouveau hardware; not in CI.
build/nvidia_texture_sample_e2e: programs/nvidia_texture_sample_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_texture_sample_e2e.cyr $@

.PHONY: test-nvidia-texture-sample-e2e
test-nvidia-texture-sample-e2e: build/nvidia_texture_sample_e2e
	./build/nvidia_texture_sample_e2e

# v4.4.0 — NVIDIA block-linear scanout: the copy engine (TURING_DMA_COPY_A) checks mabda's CPU
# block-linear swizzle both ways on kind-0x06 VRAM BOs, plus a wrong-height control, and times
# the 1080p present swizzle. Masterless (renderD128); the scanout itself is a seat gate
# (test-nvidia-surface-present-e2e).
build/nvidia_blocklinear_e2e: programs/nvidia_blocklinear_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_blocklinear_e2e.cyr $@

.PHONY: test-nvidia-blocklinear-e2e
test-nvidia-blocklinear-e2e: build/nvidia_blocklinear_e2e
	./build/nvidia_blocklinear_e2e

# v4.0 Phase N7.1 — NVIDIA native render-target create/release through the
# PUBLIC mabda API (v2 render slots 120/128). Allocates two live RTs (distinct
# VAs), checks geometry, proves the BO mapping backs memory. The GPU
# draw-into-it (TURING_A 3D pipeline) is N7.2-N7.4. Requires nouveau hardware;
# not in CI.
build/nvidia_render_target: programs/nvidia_render_target.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_render_target.cyr $@

.PHONY: test-nvidia-render-target
test-nvidia-render-target: build/nvidia_render_target
	./build/nvidia_render_target

# v4.0 Phase N7.4 — THE NVIDIA RENDER GATE. Creates the Turing 3D class
# (0xC597), binds a linear RGBA8 color target, runs a vertex-less
# fullscreen-triangle draw (VS from VertexID + solid-color FS, SM75 SPH+SASS),
# and reads the rendered pixel back. Pure-Cyrius clc597 draw, no libdrm/GFX.
# Requires nouveau hardware; not in CI.
build/nvidia_render_e2e: programs/nvidia_render_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_render_e2e.cyr $@

.PHONY: test-nvidia-render-e2e
test-nvidia-render-e2e: build/nvidia_render_e2e
	./build/nvidia_render_e2e

# v4.0 Phase N7.5 — NVIDIA native render through the PUBLIC gpu_render_* API
# (v2 render slots 136..168). Same triangle as the N7.4 gate, but driven via
# gpu_render_pipeline_* / gpu_render_pass_* — the backend-agnostic consumer
# surface. Requires nouveau hardware; not in CI.
build/nvidia_render_api: programs/nvidia_render_api.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_render_api.cyr $@

.PHONY: test-nvidia-render-api
test-nvidia-render-api: build/nvidia_render_api
	./build/nvidia_render_api

# 4.0.7 — NVIDIA multi-size BO allocator gate (the "multi-BO / bigger-BO
# surfaces" roadmap item): 1 MiB buffer roundtrip, GPU STG 512 KiB deep into
# one BO, 512x512 texture + render target through the public API, and a
# mixed-size create/release churn. Requires nouveau hardware; not in CI.
build/nvidia_bigbo_e2e: programs/nvidia_bigbo_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_bigbo_e2e.cyr $@

.PHONY: test-nvidia-bigbo-e2e
test-nvidia-bigbo-e2e: build/nvidia_bigbo_e2e
	./build/nvidia_bigbo_e2e

# v4.0 Phase N8.1 — NVIDIA KMS topology probe. Confirms nouveau exposes
# standard DRM atomic KMS on its card node and walks the display topology
# (connectors / encoders / CRTCs / preferred modes). GETRESOURCES/GETCONNECTOR
# work in any session (no DRM master); needs read perm on /dev/dri/cardN.
build/nvidia_kms_summary: programs/nvidia_kms_summary.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_kms_summary.cyr $@

.PHONY: test-nvidia-kms-summary
test-nvidia-kms-summary: build/nvidia_kms_summary
	@./scripts/seat-gate.sh nvidia_kms_summary ./build/nvidia_kms_summary

# v4.0 Phase N8.2 — nouveau scanout FB. Allocates a linear VRAM BO on the
# render node, PRIME-bridges it onto the KMS card fd, and ADDFB2's an XRGB8888
# scanout framebuffer over it. ADDFB2 needs the card-node open but no DRM
# master. Requires nouveau hardware + card-node read perm; not in CI.
build/nvidia_kms_scanout: programs/nvidia_kms_scanout.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_kms_scanout.cyr $@

.PHONY: test-nvidia-kms-scanout
test-nvidia-kms-scanout: build/nvidia_kms_scanout
	@./scripts/seat-gate.sh nvidia_kms_scanout ./build/nvidia_kms_scanout

# v4.0 Phase N8.3 — nouveau LIVE MODESET. SETCRTC a red scanout FB onto the
# first connected connector — the screen turns red for 3s, then restores.
# **Run from a tty** (Ctrl-Alt-F2): SETCRTC needs DRM master, which the
# compositor holds in a desktop session. Requires nouveau hardware.
build/nvidia_kms_modeset: programs/nvidia_kms_modeset.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_kms_modeset.cyr $@

.PHONY: test-nvidia-kms-modeset
test-nvidia-kms-modeset: build/nvidia_kms_modeset
	@./scripts/seat-gate.sh nvidia_kms_modeset ./build/nvidia_kms_modeset

# v4.0 Phase N8.4 — nouveau ANIMATED PRESENT. Double-buffered, vsync'd
# PAGE_FLIP loop: the screen shows ~2s of a scrolling blue->red gradient, then
# the console is restored (GETCRTC save/restore). **Run from a tty** (needs DRM
# master). Requires nouveau hardware.
build/nvidia_present_e2e: programs/nvidia_present_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_present_e2e.cyr $@

.PHONY: test-nvidia-present-e2e
test-nvidia-present-e2e: build/nvidia_present_e2e
	@./scripts/seat-gate.sh nvidia_present_e2e ./build/nvidia_present_e2e

# v4.0 Phase N8.5 — nouveau ANIMATED PRESENT through the PUBLIC surface API.
# Same on-screen result as N8.4 (scrolling blue->red gradient, ~2s, console
# restored) but driven through gpu_surface_configure_native_kiosk / acquire /
# present / release — the backend-agnostic v3 surface slots a compositor uses.
# **Run from a tty** (needs DRM master). Requires nouveau hardware.
build/nvidia_surface_present_e2e: programs/nvidia_surface_present_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/nvidia_surface_present_e2e.cyr $@

.PHONY: test-nvidia-surface-present-e2e
test-nvidia-surface-present-e2e: build/nvidia_surface_present_e2e
	@./scripts/seat-gate.sh nvidia_surface_present_e2e ./build/nvidia_surface_present_e2e

# v3 Phase B.2 — GEM BO round-trip. Creates a 4 KiB GTT buffer object,
# mmaps it, writes a deterministic pattern, reads it back byte-identical,
# releases. Requires DRM hardware; not in CI.
build/native_gem_roundtrip: programs/native_gem_roundtrip.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_gem_roundtrip.cyr $@

.PHONY: test-native-gem-roundtrip
test-native-gem-roundtrip: build/native_gem_roundtrip
	./build/native_gem_roundtrip

# 4.5.3 (audit RG-25) — a BO create whose mmap fails after GEM_CREATE closes its GEM handle:
# RLIMIT_AS is lowered so a 256 MiB BO's mmap fails, then the next create must take the
# freed handle. Masterless (render node only).
build/native_bo_create_fail_e2e: programs/native_bo_create_fail_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_bo_create_fail_e2e.cyr $@

.PHONY: test-native-bo-create-fail-e2e
test-native-bo-create-fail-e2e: build/native_bo_create_fail_e2e
	./build/native_bo_create_fail_e2e

# v3 Phase B.3.a — submission prerequisites (ctx, BO list, VA map).
# Exercises every setup ioctl without submitting any GPU work.
# Requires DRM hardware; not in CI.
build/native_submit_setup: programs/native_submit_setup.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_submit_setup.cyr $@

.PHONY: test-native-submit-setup
test-native-submit-setup: build/native_submit_setup
	./build/native_submit_setup

# v3 Phase B.3.d — first live compute dispatch. Uploads an s_endpgm
# shader, builds a PM4 stream, submits via DRM_IOCTL_AMDGPU_CS (3-chunk
# inline-BO path), waits on a sync-obj. Exits 0 iff the CP ran the IB
# (WRITE_DATA 0xCAFEBABE in stub[0]) AND the context reports no reset
# (a hung dispatch is completed by a ring reset, which the marker alone
# cannot see).
build/native_compute_spike: programs/native_compute_spike.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_compute_spike.cyr $@

.PHONY: test-native-compute-spike
test-native-compute-spike: build/native_compute_spike
	./build/native_compute_spike

# v3 Phase B.4 — compute shader writes a constant to memory; CPU
# reads back and verifies. First real mabda GPU work with verifiable
# output. Clang-assembled GFX9 ISA; no WGSL compilation pipeline yet
# (that's post-v3.0).
build/native_compute_store: programs/native_compute_store.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_compute_store.cyr $@

.PHONY: test-native-compute-store
test-native-compute-store: build/native_compute_store
	./build/native_compute_store

build/native_f64_fma_e2e: programs/native_f64_fma_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_f64_fma_e2e.cyr $@

.PHONY: test-native-f64-fma-e2e
test-native-f64-fma-e2e: build/native_f64_fma_e2e
	./build/native_f64_fma_e2e

# N.5d: a SPIR-V kernel compiled in-tree (gfx9_compile) and dispatched on the
# AMD GPU — the SPIR-V→GFX9 compiler's hardware bring-up oracle.
build/native_spirv_compute_e2e: programs/native_spirv_compute_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_compute_e2e.cyr $@

.PHONY: test-native-spirv-compute-e2e
test-native-spirv-compute-e2e: build/native_spirv_compute_e2e
	./build/native_spirv_compute_e2e

# N.6: a novel 2-binding SAXPY-shape kernel compiled in-tree + dispatched on the
# GPU (multi-binding dispatch — USER_DATA s0:s1=x, s2:s3=y).
build/native_spirv_saxpy_e2e: programs/native_spirv_saxpy_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_saxpy_e2e.cyr $@

.PHONY: test-native-spirv-saxpy-e2e
test-native-spirv-saxpy-e2e: build/native_spirv_saxpy_e2e
	./build/native_spirv_saxpy_e2e

# v4.4.0 — structured control flow + int-compare OpSelect on silicon: divergent if / else,
# nesting, divergent loops, stale-flag conditions, and the shapes that must be refused. The
# kernels are generated (scripts/gen-spirv-cf-fixtures.py); every lane is checked.
build/native_spirv_control_flow_e2e: programs/native_spirv_control_flow_e2e.cyr $(PROG_DEPS) tests/tcyr/spirv_cf_kernels.cyr
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_control_flow_e2e.cyr $@

.PHONY: test-native-spirv-control-flow-e2e
test-native-spirv-control-flow-e2e: build/native_spirv_control_flow_e2e
	./build/native_spirv_control_flow_e2e

# The generated control-flow fixture must match its SPIR-V sources. Needs spirv-as / spirv-val
# (SPIRV-Tools) even to --check: the generator re-assembles every kernel. CI installs them.
.PHONY: check-cf-fixtures
check-cf-fixtures:
	@./scripts/gen-spirv-cf-fixtures.py --check

# Every generated fixture against its sources, for test-all (4.5.3: CI ran the ranga and f64
# checks but no aggregate did, and nothing ran the control-flow one). Where SPIRV-Tools is not
# installed the control-flow check is reported SKIPPED, never as passed; CI runs it for real.
.PHONY: check-fixtures
check-fixtures: check-ranga-fixtures check-f64-fixtures
	@if command -v spirv-as > /dev/null 2>&1 && command -v spirv-val > /dev/null 2>&1; then \
		./scripts/gen-spirv-cf-fixtures.py --check; \
	else \
		echo "check-cf-fixtures: SKIPPED (spirv-as / spirv-val not on PATH; install SPIRV-Tools)"; \
	fi

# What the two native compilers make of the corpus, of random kernels and of random GLSL, run on a
# simulated GFX9 and a simulated SM75 and compared lane by lane with the right answer
# (scripts/check-spirv-sim.py, no GPU). Its self-test breaks a few right programs first. Run it
# before a card program after any change of a compiler: a wrong loop can hang a GPU. Without llvm-mc,
# SPIRV-Tools or glslang the part that needs them is reported SKIPPED by name; CI (CI=true) fails instead.
build/spirv_batch: programs/diagnostics/spirv_batch.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/diagnostics/spirv_batch.cyr $@

.PHONY: check-spirv-sim
check-spirv-sim: build/spirv_batch
	@./scripts/check-spirv-sim.py --self-test $(if $(CI),--require-tools)
	@./scripts/check-spirv-sim.py $(if $(CI),--require-tools)

# The generated f64 oracle fixture must match its generator (python3 only).
.PHONY: check-f64-fixtures
check-f64-fixtures:
	@./scripts/gen-f64-fixtures.py --check

# v4.4.0 (the fourth N9 follow-on) — the f64 compiler corpus through the public API on either
# native backend, bit-exact against the IEEE oracle in tests/tcyr/f64_cases.cyr. Masterless.
build/f64_kernels_e2e: programs/f64_kernels_e2e.cyr $(PROG_DEPS) tests/tcyr/f64_cases.cyr tests/tcyr/compiler_common.cyr
	@mkdir -p build
	$(CYRIUS) build programs/f64_kernels_e2e.cyr $@

.PHONY: test-native-f64-kernels-e2e
test-native-f64-kernels-e2e: build/f64_kernels_e2e
	./build/f64_kernels_e2e amd

.PHONY: test-nvidia-f64-kernels-e2e
test-nvidia-f64-kernels-e2e: build/f64_kernels_e2e
	./build/f64_kernels_e2e nvidia

# The generated ranga-kernel fixture must match tests/spirv/ranga/*.spv (python3 only).
.PHONY: check-ranga-fixtures
check-ranga-fixtures:
	@./scripts/gen-spirv-ranga-fixtures.py --check

# v4.4.0 (N9.6) — ranga's eleven SPIR-V kernels through the public API, bound and
# parameterised as ranga binds them, on 61x67 seeded pixels. One program for both native
# backends: every output must hash to the same golden on AMD (gfx9_compile) and NVIDIA
# (sm75_compile). Masterless (render node only); the NVIDIA one runs over ssh on chew.
build/ranga_kernels_e2e: programs/ranga_kernels_e2e.cyr $(PROG_DEPS) tests/tcyr/spirv_ranga_kernels.cyr
	@mkdir -p build
	$(CYRIUS) build programs/ranga_kernels_e2e.cyr $@

.PHONY: test-native-ranga-kernels-e2e
test-native-ranga-kernels-e2e: build/ranga_kernels_e2e
	./build/ranga_kernels_e2e amd

.PHONY: test-nvidia-ranga-kernels-e2e
test-nvidia-ranga-kernels-e2e: build/ranga_kernels_e2e
	./build/ranga_kernels_e2e nvidia

# Wall-clock time of ranga's whole-image kernels and four loops, as the native compilers make them, 1024x1024. Run
# it on the tree before and after a compiler change; on AMD also with each GFX9_OPT_* / LOWER_OPT_* constant at 0
# (4.6.0; the program's head lists them). Not a gate. Masterless; the NVIDIA one runs over ssh on chew.
build/compute_bench: programs/compute_bench.cyr $(PROG_DEPS) tests/tcyr/spirv_ranga_kernels.cyr tests/tcyr/spirv_cf_kernels.cyr
	@mkdir -p build
	$(CYRIUS) build programs/compute_bench.cyr $@

.PHONY: bench-native-compute
bench-native-compute: build/compute_bench
	./build/compute_bench amd

.PHONY: bench-nvidia-compute
bench-nvidia-compute: build/compute_bench
	./build/compute_bench nvidia

# v3.2 F.7e — the first COMPILED f64 on silicon: an f64 FMA SPIR-V kernel compiled in-tree
# (gfx9_compile) + dispatched on Cezanne, bit-exact vs the fused-FMA reference.
build/native_spirv_f64_fma_e2e: programs/native_spirv_f64_fma_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_fma_e2e.cyr $@

.PHONY: test-native-spirv-f64-fma-e2e
test-native-spirv-f64-fma-e2e: build/native_spirv_f64_fma_e2e
	./build/native_spirv_f64_fma_e2e

# v3.2 F.7f — compiled f64 arith breadth (FADD/FMUL/FMIN/FMAX) on Cezanne, bit-exact vs an
# in-process f64 reference.
build/native_spirv_f64_arith_e2e: programs/native_spirv_f64_arith_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_arith_e2e.cyr $@

.PHONY: test-native-spirv-f64-arith-e2e
test-native-spirv-f64-arith-e2e: build/native_spirv_f64_arith_e2e
	./build/native_spirv_f64_arith_e2e

build/native_spirv_loop_e2e: programs/native_spirv_loop_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_loop_e2e.cyr $@

.PHONY: test-native-spirv-loop-e2e
test-native-spirv-loop-e2e: build/native_spirv_loop_e2e
	./build/native_spirv_loop_e2e

build/native_spirv_f32_div_e2e: programs/native_spirv_f32_div_e2e.cyr $(PROG_DEPS) tests/tcyr/spirv_audit_kernels.cyr
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f32_div_e2e.cyr $@

.PHONY: test-native-spirv-f32-div-e2e
test-native-spirv-f32-div-e2e: build/native_spirv_f32_div_e2e
	./build/native_spirv_f32_div_e2e

build/native_spirv_f64_div_e2e: programs/native_spirv_f64_div_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_div_e2e.cyr $@

.PHONY: test-native-spirv-f64-div-e2e
test-native-spirv-f64-div-e2e: build/native_spirv_f64_div_e2e
	./build/native_spirv_f64_div_e2e

build/native_spirv_f64_sqrt_e2e: programs/native_spirv_f64_sqrt_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_sqrt_e2e.cyr $@

.PHONY: test-native-spirv-f64-sqrt-e2e
test-native-spirv-f64-sqrt-e2e: build/native_spirv_f64_sqrt_e2e
	./build/native_spirv_f64_sqrt_e2e

# v3.2 F.7f.2 — compiled f32<->f64 CVT round-trip on Cezanne, bit-exact vs an in-process reference.
build/native_spirv_f64_cvt_e2e: programs/native_spirv_f64_cvt_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_cvt_e2e.cyr $@

.PHONY: test-native-spirv-f64-cvt-e2e
test-native-spirv-f64-cvt-e2e: build/native_spirv_f64_cvt_e2e
	./build/native_spirv_f64_cvt_e2e

# N.5g: a 2x2 box-filter downsample compiled in-tree + dispatched on the GPU,
# pixel-matched against a CPU box-filter (the named MVP-exit image kernel; 2
# bindings src/dst, power-of-2 dims so index math is shifts/masks).
build/native_spirv_downsample_e2e: programs/native_spirv_downsample_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_downsample_e2e.cyr $@

.PHONY: test-native-spirv-downsample-e2e
test-native-spirv-downsample-e2e: build/native_spirv_downsample_e2e
	./build/native_spirv_downsample_e2e

# N.6r: a compiled SPIR-V kernel run through the PUBLIC gpu_* API end-to-end —
# gpu_shader_module_create_spirv (native slot compiles + stages the ISA) +
# gpu_compute_dispatch (consumes the compiled RSRC/bindings/LocalSize).
build/native_spirv_public_api_e2e: programs/native_spirv_public_api_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_public_api_e2e.cyr $@

.PHONY: test-native-spirv-public-api-e2e
test-native-spirv-public-api-e2e: build/native_spirv_public_api_e2e
	./build/native_spirv_public_api_e2e

# N.6: a compiled SPIR-V kernel with a 2-D/3-D workgroup grid + 2-D LocalSize via
# gl_GlobalInvocationId.x/.y (TGID_Y + TIDIG_COMP_CNT), HW-verified on Cezanne.
build/native_spirv_2d_dispatch_e2e: programs/native_spirv_2d_dispatch_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_2d_dispatch_e2e.cyr $@

.PHONY: test-native-spirv-2d-dispatch-e2e
test-native-spirv-2d-dispatch-e2e: build/native_spirv_2d_dispatch_e2e
	./build/native_spirv_2d_dispatch_e2e

# N.6: a compiled SPIR-V kernel dispatched on a LOGICAL COMPUTE QUEUE (the queue's
# persistent timeline), waited via gpu_queue_wait_idle. HW-verified on Cezanne.
build/native_spirv_queue_dispatch_e2e: programs/native_spirv_queue_dispatch_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_queue_dispatch_e2e.cyr $@

.PHONY: test-native-spirv-queue-dispatch-e2e
test-native-spirv-queue-dispatch-e2e: build/native_spirv_queue_dispatch_e2e
	./build/native_spirv_queue_dispatch_e2e

# N.7b: a compiled SPIR-V kernel with a UNIFORM `if (wgid.x==0)` — the s_cmp +
# s_cbranch_scc0 path. Grid 2 → workgroup 1 is gated out. HW-verified on Cezanne.
build/native_spirv_uniform_if_e2e: programs/native_spirv_uniform_if_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_uniform_if_e2e.cyr $@

.PHONY: test-native-spirv-uniform-if-e2e
test-native-spirv-uniform-if-e2e: build/native_spirv_uniform_if_e2e
	./build/native_spirv_uniform_if_e2e

# N.7c: a compiled SPIR-V kernel with a DIVERGENT `if (gid.x<4)` — v_cmp → VCC +
# s_and_saveexec_b64 + s_cbranch_execz + s_or_b64 restore. One wave, lanes 4-7 masked
# out of the store (out[4..7] untouched). HW-verified on Cezanne.
build/native_spirv_divergent_if_e2e: programs/native_spirv_divergent_if_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_divergent_if_e2e.cyr $@

.PHONY: test-native-spirv-divergent-if-e2e
test-native-spirv-divergent-if-e2e: build/native_spirv_divergent_if_e2e
	./build/native_spirv_divergent_if_e2e

# N.8a: a compiled SPIR-V kernel multiplying by a NON-INLINE constant (`gid.x*100`) —
# v_mul_lo_u32 (VOP3a) has no literal form, so 100 is materialized via v_mov_b32 into a
# scratch VGPR first. HW-verified on Cezanne (the documented N.6 VOP3-literal carry).
build/native_spirv_mul_literal_e2e: programs/native_spirv_mul_literal_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_mul_literal_e2e.cyr $@

.PHONY: test-native-spirv-mul-literal-e2e
test-native-spirv-mul-literal-e2e: build/native_spirv_mul_literal_e2e
	./build/native_spirv_mul_literal_e2e

# N.8b: a compiled SPIR-V kernel using a GLSL.std.450 OpExtInst (`max(float(gid.x),
# 4.0)`) — the ext-instruction front end → v_max_f32. HW-verified on Cezanne.
build/native_spirv_glsl_max_e2e: programs/native_spirv_glsl_max_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_glsl_max_e2e.cyr $@

.PHONY: test-native-spirv-glsl-max-e2e
test-native-spirv-glsl-max-e2e: build/native_spirv_glsl_max_e2e
	./build/native_spirv_glsl_max_e2e

# N.8b-2: a compiled SPIR-V kernel using a GLSL.std.450 Fma (ternary OpExtInst) →
# v_fma_f32 (VOP3 3-src). `fma(gid,gid,gid)` = gid*gid+gid. HW-verified on Cezanne.
build/native_spirv_fma_e2e: programs/native_spirv_fma_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_fma_e2e.cyr $@

.PHONY: test-native-spirv-fma-e2e
test-native-spirv-fma-e2e: build/native_spirv_fma_e2e
	./build/native_spirv_fma_e2e

# N.8b-3: a compiled SPIR-V kernel using f32 INLINE constants (`fma(gid, 2.0, 1.0)`) —
# 2.0/1.0 pack into the VOP3 source fields (codes 244/242), no literal. HW-verified.
build/native_spirv_fma_const_e2e: programs/native_spirv_fma_const_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_fma_const_e2e.cyr $@

.PHONY: test-native-spirv-fma-const-e2e
test-native-spirv-fma-const-e2e: build/native_spirv_fma_const_e2e
	./build/native_spirv_fma_const_e2e

# N.8b-4: GLSL.std.450 FClamp via v_med3_f32 (median-of-3). clamp(float(gid.x),1.0,4.0).
build/native_spirv_fclamp_e2e: programs/native_spirv_fclamp_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_fclamp_e2e.cyr $@

.PHONY: test-native-spirv-fclamp-e2e
test-native-spirv-fclamp-e2e: build/native_spirv_fclamp_e2e
	./build/native_spirv_fclamp_e2e

# N.8b-4: a SIGNED compare (v_cmp_lt_i32) — `if (int(gid.x)-4 < 0)` selects gid 0..3
# (an unsigned compare would select none). HW-verified on Cezanne.
build/native_spirv_signed_if_e2e: programs/native_spirv_signed_if_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_signed_if_e2e.cyr $@

.PHONY: test-native-spirv-signed-if-e2e
test-native-spirv-signed-if-e2e: build/native_spirv_signed_if_e2e
	./build/native_spirv_signed_if_e2e

# N.8b-5: storing a CONSTANT value (`out[gid.x] = 0xCAFE`) — FLAT store data must be a
# VGPR, so the constant is materialized via v_mov_b32 first. HW-verified on Cezanne.
build/native_spirv_store_const_e2e: programs/native_spirv_store_const_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_store_const_e2e.cyr $@

.PHONY: test-native-spirv-store-const-e2e
test-native-spirv-store-const-e2e: build/native_spirv_store_const_e2e
	./build/native_spirv_store_const_e2e

# N.8b-6: a binary VOP2 op with a constant operand (`float(gid.x) * 2.0`) — the const
# rides src0 (inline float) and the VGPR rides vsrc1. HW-verified on Cezanne.
build/native_spirv_vop2_const_e2e: programs/native_spirv_vop2_const_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_vop2_const_e2e.cyr $@

.PHONY: test-native-spirv-vop2-const-e2e
test-native-spirv-vop2-const-e2e: build/native_spirv_vop2_const_e2e
	./build/native_spirv_vop2_const_e2e

# N.8b-7: GLSL.std.450 FAbs via v_and_b32 0x7FFFFFFF (clear the f32 sign bit).
# `abs(float(gid.x) - 4.0)`. HW-verified on Cezanne.
build/native_spirv_fabs_e2e: programs/native_spirv_fabs_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_fabs_e2e.cyr $@

.PHONY: test-native-spirv-fabs-e2e
test-native-spirv-fabs-e2e: build/native_spirv_fabs_e2e
	./build/native_spirv_fabs_e2e

# N.8b-8: a two-constant op const-folded at compile time (`gid.x + 6*7` → `gid.x + 42`).
# HW-verified on Cezanne.
build/native_spirv_const_fold_e2e: programs/native_spirv_const_fold_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_const_fold_e2e.cyr $@

.PHONY: test-native-spirv-const-fold-e2e
test-native-spirv-const-fold-e2e: build/native_spirv_const_fold_e2e
	./build/native_spirv_const_fold_e2e

# N.9b-2: u32 OpUDiv via the float-reciprocal macro (GFX9 has no integer divide).
# `out[gid] = a[gid] / b[gid]` over an edge matrix incl. b=0. HW-verified on Cezanne.
build/native_spirv_udiv_e2e: programs/native_spirv_udiv_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_udiv_e2e.cyr $@

.PHONY: test-native-spirv-udiv-e2e
test-native-spirv-udiv-e2e: build/native_spirv_udiv_e2e
	./build/native_spirv_udiv_e2e

# N.9c: u32 OpUMod via the udiv core (remainder select). `out[gid] = a[gid] % b[gid]`
# over an edge matrix incl. b=0 (→ N). HW-verified on Cezanne.
build/native_spirv_umod_e2e: programs/native_spirv_umod_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_umod_e2e.cyr $@

.PHONY: test-native-spirv-umod-e2e
test-native-spirv-umod-e2e: build/native_spirv_umod_e2e
	./build/native_spirv_umod_e2e

# N.9d: signed OpSDiv / OpSRem (sign-magnitude over the udiv core). HW-verified on Cezanne.
build/native_spirv_sdiv_e2e: programs/native_spirv_sdiv_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_sdiv_e2e.cyr $@

.PHONY: test-native-spirv-sdiv-e2e
test-native-spirv-sdiv-e2e: build/native_spirv_sdiv_e2e
	./build/native_spirv_sdiv_e2e

build/native_spirv_srem_e2e: programs/native_spirv_srem_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_srem_e2e.cyr $@

.PHONY: test-native-spirv-srem-e2e
test-native-spirv-srem-e2e: build/native_spirv_srem_e2e
	./build/native_spirv_srem_e2e

build/native_spirv_smod_e2e: programs/native_spirv_smod_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_smod_e2e.cyr $@

.PHONY: test-native-spirv-smod-e2e
test-native-spirv-smod-e2e: build/native_spirv_smod_e2e
	./build/native_spirv_smod_e2e

build/native_spirv_vector_add_e2e: programs/native_spirv_vector_add_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_vector_add_e2e.cyr $@

.PHONY: test-native-spirv-vector-add-e2e
test-native-spirv-vector-add-e2e: build/native_spirv_vector_add_e2e
	./build/native_spirv_vector_add_e2e

build/native_spirv_vector_load_store_e2e: programs/native_spirv_vector_load_store_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_vector_load_store_e2e.cyr $@

.PHONY: test-native-spirv-vector-load-store-e2e
test-native-spirv-vector-load-store-e2e: build/native_spirv_vector_load_store_e2e
	./build/native_spirv_vector_load_store_e2e

build/native_spirv_vector_const_e2e: programs/native_spirv_vector_const_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_vector_const_e2e.cyr $@

.PHONY: test-native-spirv-vector-const-e2e
test-native-spirv-vector-const-e2e: build/native_spirv_vector_const_e2e
	./build/native_spirv_vector_const_e2e

# v3.2 T.8 — native block-compressed texture STORAGE round-trip (BC1 + BC7
# write -> read byte-identical on Cezanne; block-aware n guard). HW-gated.
build/native_compressed_store_e2e: programs/native_compressed_store_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_compressed_store_e2e.cyr $@

.PHONY: test-native-compressed-store
test-native-compressed-store: build/native_compressed_store_e2e
	./build/native_compressed_store_e2e

# v3.1 Q.3c — native multi-queue compute: dispatch on a logical COMPUTE
# queue (async, timeline-signalled), wait via gpu_queue_wait_idle, verify
# 0xDEADBEEF; second dispatch proves the persistent timeline (point 1->2).
# HW-gated (requires the AMD render node).
build/native_queue_compute_e2e: programs/native_queue_compute_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_queue_compute_e2e.cyr $@

.PHONY: test-native-queue-compute-e2e
test-native-queue-compute-e2e: build/native_queue_compute_e2e
	./build/native_queue_compute_e2e

# v3.1 Q.4 — cross-ring barrier: compute (COMPUTE ring) -> gpu_queue_barrier
# -> compute on the GRAPHICS queue (GFX ring) whose submit carries an in-CS
# SYNCOBJ_TIMELINE_WAIT on the compute point. Proves the kernel accepts +
# completes a CS with a timeline-wait chunk. HW-gated.
build/native_queue_barrier_e2e: programs/native_queue_barrier_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_queue_barrier_e2e.cyr $@

.PHONY: test-native-queue-barrier-e2e
test-native-queue-barrier-e2e: build/native_queue_barrier_e2e
	./build/native_queue_barrier_e2e

# v3.1 Q.5 — SDMA COPY_LINEAR on the DMA ring (AMDGPU_HW_IP_DMA): copy a
# 4 KiB page src->dst and verify byte-identical. Proves the SDMA packet
# format + DMA-ring submit on Cezanne. HW-gated. (The TRANSFER queue's
# DMA-ring flip + public copy API land in 3.1.2; this is the foundation.)
build/native_sdma_copy_e2e: programs/native_sdma_copy_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_sdma_copy_e2e.cyr $@

.PHONY: test-native-sdma-copy-e2e
test-native-sdma-copy-e2e: build/native_sdma_copy_e2e
	./build/native_sdma_copy_e2e

# v3.1 Q.6 — headline multi-queue demo: compute (COMPUTE ring) -> barrier
# -> graphics (GFX ring) + SDMA consume (DMA ring), all three rings
# timeline-ordered, every result CPU-verified. HW-gated.
build/native_multiqueue_e2e: programs/native_multiqueue_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_multiqueue_e2e.cyr $@

.PHONY: test-native-multiqueue-e2e
test-native-multiqueue-e2e: build/native_multiqueue_e2e
	./build/native_multiqueue_e2e

# 4.5.3 (audit HIGH-1) — IB slice ownership: 40 rounds of 24 COMPUTE + 2 GRAPHICS + 1
# synchronous dispatch + 1 SDMA copy with no wait between submits (the slices wrap, so
# claims wait out live owners), then one gpu_device_wait_idle; every buffer must read
# 0xDEADBEEF. HW-gated (AMD render node). Never run against a pre-4.5.3 tree.
build/native_queue_burst_e2e: programs/native_queue_burst_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_queue_burst_e2e.cyr $@

.PHONY: test-native-queue-burst-e2e
test-native-queue-burst-e2e: build/native_queue_burst_e2e
	./build/native_queue_burst_e2e

# v3.2 TS.5 — native RGBA8 sampling MVP: T#/image_load sample a texture across
# a fullscreen quad, verify RT[x,y]==tex[x,y]. HW-gated (AMD render node).
build/native_texture_sample_e2e: programs/native_texture_sample_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_texture_sample_e2e.cyr $@

.PHONY: test-native-texture-sample-e2e
test-native-texture-sample-e2e: build/native_texture_sample_e2e
	./build/native_texture_sample_e2e

# ⚠ -D MABDA_PNG is REQUIRED: gpu_texture_load_png is opt-in (it pulls
# [deps.chitra] + thread/sankoch), so without the flag it compiles out and this
# gate fails with a bare "FAIL: load_png" that looks like a decoder bug. The flag
# was missing from this recipe from the target's introduction until v4.0.11, when
# `make test-native-all` surfaced the gate as red — it had simply never been run.
build/native_load_png_e2e: programs/native_load_png_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build -D MABDA_PNG programs/native_load_png_e2e.cyr $@

.PHONY: test-native-load-png-e2e
test-native-load-png-e2e: build/native_load_png_e2e
	./build/native_load_png_e2e

build/native_array_store_e2e: programs/native_array_store_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_array_store_e2e.cyr $@

.PHONY: test-native-array-store-e2e
test-native-array-store-e2e: build/native_array_store_e2e
	./build/native_array_store_e2e

build/native_array_sample_e2e: programs/native_array_sample_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_array_sample_e2e.cyr $@

.PHONY: test-native-array-sample-e2e
test-native-array-sample-e2e: build/native_array_sample_e2e
	./build/native_array_sample_e2e

build/native_cube_store_e2e: programs/native_cube_store_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_cube_store_e2e.cyr $@

.PHONY: test-native-cube-store-e2e
test-native-cube-store-e2e: build/native_cube_store_e2e
	./build/native_cube_store_e2e

build/native_cube_sample_e2e: programs/native_cube_sample_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_cube_sample_e2e.cyr $@

.PHONY: test-native-cube-sample-e2e
test-native-cube-sample-e2e: build/native_cube_sample_e2e
	./build/native_cube_sample_e2e

build/native_array_cube_load_e2e: programs/native_array_cube_load_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_array_cube_load_e2e.cyr $@

.PHONY: test-native-array-cube-load-e2e
test-native-array-cube-load-e2e: build/native_array_cube_load_e2e
	./build/native_array_cube_load_e2e

# 4.5.0 — KTX2 zstd / zlib supercompression: four files (tests/assets/sc_*.ktx2, made by
# scripts/gen-ktx2-sc-fixtures.py with the zstd CLI and Python's zlib) load through the public
# API, and every byte of every level and slice in the GPU BO matches the formula they were made
# from. Like a consumer, the program includes sankoch and registers its decoders.
build/native_ktx2_sc_load_e2e: programs/native_ktx2_sc_load_e2e.cyr $(PROG_DEPS) tests/tcyr/ktx2_sc_fixtures.cyr
	@mkdir -p build
	$(CYRIUS) build programs/native_ktx2_sc_load_e2e.cyr $@

.PHONY: test-native-ktx2-sc-load-e2e
test-native-ktx2-sc-load-e2e: build/native_ktx2_sc_load_e2e
	./build/native_ktx2_sc_load_e2e

# 4.6.0 — parts of a texture on native AMD: written through the CPU's mapping, read by the texture unit.
# A padded RGBA8 array after each of 24 parts, a part over a drawn target, and tiled BC7 layers, whose
# parts are either refused and change nothing, or right.
build/native_texture_rect_e2e: programs/native_texture_rect_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_texture_rect_e2e.cyr $@

.PHONY: test-native-texture-rect-e2e
test-native-texture-rect-e2e: build/native_texture_rect_e2e
	./build/native_texture_rect_e2e

# 4.5.0 — BC7 against the Cezanne's texture unit: random blocks of every mode, and the CPU
# encoder's output, sampled and compared texel by texel with mabda's CPU decode.
build/native_bc7_e2e: programs/native_bc7_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_bc7_e2e.cyr $@

.PHONY: test-native-bc7-e2e
test-native-bc7-e2e: build/native_bc7_e2e
	./build/native_bc7_e2e

# 4.5.2 — BC1 / BC3 / BC4 / BC5 against the Cezanne's texture unit: random blocks of each mode,
# and the CPU encoders' output, sampled and compared texel by texel with mabda's CPU decode
# (colour exact; a BC4 value may read 1 lower at a tie, which it counts).
build/native_bcn_e2e: programs/native_bcn_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_bcn_e2e.cyr $@

.PHONY: test-native-bcn-e2e
test-native-bcn-e2e: build/native_bcn_e2e
	./build/native_bcn_e2e

# 4.5.3 (R1-32) — a single-level BC1 DDS and BC7 KTX2 through the public loaders, which since
# 4.5.3 create them sampleable (tiled BC + T#): each read back (T2L detile) against the file's
# blocks, then bound, sampled and compared texel by texel with mabda's CPU decode.
build/native_dds_ktx2_sample_e2e: programs/native_dds_ktx2_sample_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_dds_ktx2_sample_e2e.cyr $@

.PHONY: test-native-dds-ktx2-sample-e2e
test-native-dds-ktx2-sample-e2e: build/native_dds_ktx2_sample_e2e
	./build/native_dds_ktx2_sample_e2e

# 4.5.0 — the native sRGB decode: RGBA8 / BC1 / BC3 / BC7 sRGB sampled on the Cezanne against
# their UNORM twins and the sRGB table (NUM_FORMAT_SRGB in the T#).
build/native_srgb_e2e: programs/native_srgb_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_srgb_e2e.cyr $@

.PHONY: test-native-srgb-e2e
test-native-srgb-e2e: build/native_srgb_e2e
	./build/native_srgb_e2e

# 4.5.0 — render-graph transients sharing one backing allocation on native AMD
# (rg_build_ctx + rg_aliasing): a cross-ring compute chain, two independent nodes on
# different rings whose buffers share bytes (only the reuse wait keeps the reader right),
# and a render-to-texture chain whose third texture reuses the first's bytes.
build/native_rg_alias_e2e: programs/native_rg_alias_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_rg_alias_e2e.cyr $@

.PHONY: test-native-rg-alias-e2e
test-native-rg-alias-e2e: build/native_rg_alias_e2e
	./build/native_rg_alias_e2e

# v3.4.1 AA.4 — native BC1 compressed/tiled array: per-slice L2T + array image_sample.
build/native_bc_array_e2e: programs/native_bc_array_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_bc_array_e2e.cyr $@

.PHONY: test-native-bc-array-e2e
test-native-bc-array-e2e: build/native_bc_array_e2e
	./build/native_bc_array_e2e

# v3.2 TS.6 — SDMA tiling probe: L2T->T2L round-trip proves the SW_64KB_S
# COPY_TILED_SUB_WINDOW path works on Cezanne. HW-gated.
build/native_sdma_tiled_roundtrip: programs/native_sdma_tiled_roundtrip.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_sdma_tiled_roundtrip.cyr $@

.PHONY: test-native-sdma-tiled-roundtrip
test-native-sdma-tiled-roundtrip: build/native_sdma_tiled_roundtrip
	./build/native_sdma_tiled_roundtrip

# v3.2 TS.7c-3 — tiled BC1 texture write(L2T)/read(T2L) round-trip through the
# wired public gpu_texture_* path on a non-block_w-aligned surface. HW-gated.
build/native_tiled_texture_roundtrip: programs/native_tiled_texture_roundtrip.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_tiled_texture_roundtrip.cyr $@

.PHONY: test-native-tiled-texture-roundtrip
test-native-tiled-texture-roundtrip: build/native_tiled_texture_roundtrip
	./build/native_tiled_texture_roundtrip

# v3.2 TS.7c-4 — sample a TILED BC1 texture in an FS and verify the TA decode
# pixel-exact vs a CPU decode (where SDMA tiling meets the texture unit). HW-gated.
build/native_compressed_sample_e2e: programs/native_compressed_sample_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_compressed_sample_e2e.cyr $@

.PHONY: test-native-compressed-sample-e2e
test-native-compressed-sample-e2e: build/native_compressed_sample_e2e
	./build/native_compressed_sample_e2e

# v3.2 TS.8b — observable bilinear: a small texture over a larger RT (scale<1),
# POINT (exact texels) vs BILINEAR (blends). HW-gated.
build/native_bilinear_sample_e2e: programs/native_bilinear_sample_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_bilinear_sample_e2e.cyr $@

.PHONY: test-native-bilinear-sample-e2e
test-native-bilinear-sample-e2e: build/native_bilinear_sample_e2e
	./build/native_bilinear_sample_e2e

# 4.5.3 (audit #290) — LINEAR sampling at widths that are not a multiple of 64 texels
# (36x20, 100x36, 1x1, 3x5, 65x33): the rows padded to 256 bytes, the T# PITCH the padded
# pitch - 1, gpu_texture_write / _read tight and exact, a texel per (x, y) sampled POINT
# onto a 64x64 RT, every pixel compared. Render node only (no master).
build/native_npot_linear_sample_e2e: programs/native_npot_linear_sample_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_npot_linear_sample_e2e.cyr $@

.PHONY: test-native-npot-linear-sample-e2e
test-native-npot-linear-sample-e2e: build/native_npot_linear_sample_e2e
	./build/native_npot_linear_sample_e2e

# 4.5.3 (audit #290) — render targets whose rows are not a multiple of 256 bytes (36x20,
# 50x40, 100x36, 96x64, 2x2, 1366x768, 1260x682; 64x64 and 256x256 as controls): a clear
# and a solid draw, read back with gpu_render_target_read, every pixel and the row padding
# checked; a 36-wide storage texture refused as an attachment. Render node only (no master).
build/native_npot_target_e2e: programs/native_npot_target_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_npot_target_e2e.cyr $@

.PHONY: test-native-npot-target-e2e
test-native-npot-target-e2e: build/native_npot_target_e2e
	./build/native_npot_target_e2e

# v3.2 X.7 — public buffer-copy e2e: gpu_buffer_copy round-trip + compute
# -> barrier -> gpu_queue_transfer_copy consume on the SDMA ring, every
# result CPU-verified. HW-gated (needs an AMD render node).
build/native_transfer_copy_e2e: programs/native_transfer_copy_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_transfer_copy_e2e.cyr $@

.PHONY: test-native-transfer-copy-e2e
test-native-transfer-copy-e2e: build/native_transfer_copy_e2e
	./build/native_transfer_copy_e2e

# v3 rc.2 — radv_capture Phase 2 helper. Builds the same PM4 stream
# that the live compute_store dispatch produces, but writes the
# dword stream to stdout instead of submitting it. CI-safe (no GPU
# access). Pair with programs/diagnostics/radv_capture/Makefile's
# `compare` target to byte-diff against RADV's --dump=ibs output.
build/native_pm4_dump: programs/native_pm4_dump.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_pm4_dump.cyr $@

.PHONY: dump-native-pm4
dump-native-pm4: build/native_pm4_dump
	./build/native_pm4_dump

# The render twin: the clear-triangle PM4 stream, dumped as `offset: dword` lines (CPU only,
# no DRM). programs/diagnostics/radv_capture_triangle/Makefile builds it through this rule
# (`make -C <root> build/dump_render_pm4`) and byte-diffs it against RADV's capture. Until
# 4.5.3 there was no rule: GNU make's built-in `%: %.o` chained build/%.o (object mode) into
# a plain cc link without the C launcher, so _cyrius_init never ran.
build/dump_render_pm4: programs/dump_render_pm4.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/dump_render_pm4.cyr $@

build/native_texture_e2e: programs/native_texture_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_texture_e2e.cyr $@

.PHONY: test-native-texture-e2e
test-native-texture-e2e: build/native_texture_e2e
	./build/native_texture_e2e

# v3.1 M.7 — native mipmap generation e2e. Creates a mipped texture,
# writes level 0, GPU-downsamples the chain, verifies each level against a
# CPU box-filter reference. Requires amdgpu render node; renderD128 only
# (no DRM master), so it runs in any session.
build/native_mipmap_e2e: programs/native_mipmap_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_mipmap_e2e.cyr $@

.PHONY: test-native-mipmap-e2e
test-native-mipmap-e2e: build/native_mipmap_e2e
	./build/native_mipmap_e2e

# v3 Step 6.9(b) — native render end-to-end (mirror of render_e2e
# on the native graphics ring). HW-gated; runs the full 6.x chain
# (shader bytes → PM4 composer → GFX dispatch → CPU readback).
build/native_render_e2e: programs/native_render_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_render_e2e.cyr $@

.PHONY: test-native-render-e2e
test-native-render-e2e: build/native_render_e2e
	./build/native_render_e2e

# v4.3.0 — the render tier's native AMD subset (descriptor + set_pipeline + draw_vertices).
build/native_render_tier_e2e: programs/native_render_tier_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_render_tier_e2e.cyr $@

.PHONY: test-native-render-tier-e2e
test-native-render-tier-e2e: build/native_render_tier_e2e
	./build/native_render_tier_e2e

# v3.4.2 RT allocator regression — odd-window (1260x682) RT exercises the
# 64 KiB va_map rounding, a 2nd live RT exercises the per-context VA bump.
# HW-gated (needs the amdgpu render node; not master-gated).
build/native_rt_alloc_e2e: programs/native_rt_alloc_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_rt_alloc_e2e.cyr $@

.PHONY: test-native-rt-alloc-e2e
test-native-rt-alloc-e2e: build/native_rt_alloc_e2e
	./build/native_rt_alloc_e2e

# v3.4.3 va_map 64 KiB sweep — odd-window (1260x682) texture + non-64KiB buffer +
# mipped chain over the public API; pre-fix these EINVAL'd. HW-gated (amdgpu
# render node; not master-gated).
build/native_texture_alloc_e2e: programs/native_texture_alloc_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_texture_alloc_e2e.cyr $@

.PHONY: test-native-texture-alloc-e2e
test-native-texture-alloc-e2e: build/native_texture_alloc_e2e
	./build/native_texture_alloc_e2e

build/native_render_graph_mq_e2e: programs/native_render_graph_mq_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_render_graph_mq_e2e.cyr $@

.PHONY: test-native-render-graph-mq-e2e
test-native-render-graph-mq-e2e: build/native_render_graph_mq_e2e
	./build/native_render_graph_mq_e2e

# v3 Step 7.1(c) — DRM/KMS topology diagnostic. Needs read-write access to a
# /dev/dri/cardN node (it opens the first of card0..card9 that opens), not DRM
# master: a desktop session's seat ACL, the video group or root gives it. Plus the
# render node, for its PRIME + ADDFB2 smoke. Run via `make test-native-kms-summary`.
build/native_kms_summary: programs/native_kms_summary.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_kms_summary.cyr $@

.PHONY: test-native-kms-summary
test-native-kms-summary: build/native_kms_summary
	./build/native_kms_summary

# v3 Step 7.2(d) — end-to-end modeset live test. Requires DRM
# master — run from a tty (Ctrl-Alt-F2 to drop the running
# compositor's master). Screen turns solid red for 3 seconds
# on success.
build/native_kms_modeset_smoke: programs/native_kms_modeset_smoke.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_kms_modeset_smoke.cyr $@

.PHONY: test-native-kms-modeset
test-native-kms-modeset: build/native_kms_modeset_smoke
	@./scripts/seat-gate.sh native_kms_modeset ./build/native_kms_modeset_smoke

# v3 Step 7.7 — Phase D end-to-end. 120-frame double-buffered
# animated present using the v3 public surface API. Requires DRM
# master — run from a tty (Ctrl-Alt-F2 + stop the compositor)
# (this program uses the kiosk path). The in-session alternative is
# gpu_surface_configure_native_logind: -D MABDA_LOGIND plus an initialized samvada.
build/native_present_e2e: programs/native_present_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_present_e2e.cyr $@

.PHONY: test-native-present-e2e
test-native-present-e2e: build/native_present_e2e
	@./scripts/seat-gate.sh native_present_e2e ./build/native_present_e2e

# v4.4.0 — the seat closeout's samvada live-bus run: DRM master delegated by systemd-logind over
# the system dbus (samvada's pure-Cyrius client), 120 frames, release, take again + 30 frames.
# Built -D MABDA_LOGIND. **Run from a text-console login with the display manager stopped**;
# test-native-all skips it (NATIVE_NEEDS_MASTER) unless seat-closeout-amd empties that list.
build/native_present_logind_e2e: programs/native_present_logind_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build -D MABDA_LOGIND programs/native_present_logind_e2e.cyr $@

.PHONY: test-native-logind-present-e2e
test-native-logind-present-e2e: build/native_present_logind_e2e
	@./scripts/seat-gate.sh native_present_logind_e2e ./build/native_present_logind_e2e amd

# The same run on nouveau (4.4.0: the fix that makes an NVIDIA surface give its logind fd back;
# phase 2 can only take the card again if it did). In seat-closeout-nvidia.
.PHONY: test-nvidia-logind-present-e2e
test-nvidia-logind-present-e2e: build/native_present_logind_e2e
	@./scripts/seat-gate.sh nvidia_present_logind_e2e ./build/native_present_logind_e2e nvidia

# v4.4.0 — the seat-only closeout, one logged run per box (scripts/seat-closeout.sh says what
# each runs). From a TEXT CONSOLE with the display manager stopped: from a desktop session, over
# ssh or with the display manager active the script refuses before any gate (exit 3; 4.5.3,
# SEAT_CLOSEOUT_FORCE=1 overrides). seat-closeout-amd also needs a CLEAN BOOT (reboot first): any
# GPU reset in this boot's kernel log fails it.
.PHONY: seat-closeout-amd seat-closeout-nvidia
seat-closeout-amd: build/native_present_logind_e2e
	@./scripts/seat-closeout.sh amd

seat-closeout-nvidia:
	@./scripts/seat-closeout.sh nvidia

# v3 Phase B (Sessions 11–12) — libdrm_amdgpu reference programs.
# Used to differentiate "is this bug in our direct ioctls?" (spike =
# libdrm-canonical, hangs identically) from "is shader-dispatch the
# fix?" (store_spike = full Mesa preamble + real shader, also hangs).
# Both are diagnostic — shipping mabda doesn't depend on them — and both HANG the GPU
# by design (ECANCELED after ~10 s, then a ring reset), so reboot before trusting any
# render gate afterwards: a MODE2 reset leaves register state that masks render bugs.
build/libdrm_spike: deps/libdrm_spike.c
	@mkdir -p build
	cc -O2 -Wall -o $@ $< -ldrm_amdgpu

build/libdrm_store_spike: deps/libdrm_store_spike.c
	@mkdir -p build
	cc -O2 -Wall -o $@ $< -ldrm_amdgpu

.PHONY: test-libdrm-spike
test-libdrm-spike: build/libdrm_spike
	./build/libdrm_spike

.PHONY: test-libdrm-store-spike
test-libdrm-store-spike: build/libdrm_store_spike
	./build/libdrm_store_spike

# 4.5.3: `gpu-baseline` (Session 13's post-reboot baseline: Mesa cl_probe, then both spikes)
# is gone. It listed build/shader/cl_probe, which no rule makes and whose source
# (build/shader/cl_probe.c) was never tracked, so it stopped at "No rule to make target".
# The session 23-25 scripts that needed cl_probe, and capture-tdr.sh, moved to
# docs/archive/scripts/ (`make check-build-rules` fails on a prerequisite with no rule).

# GPU-backed benchmarks. Parity with Rust v1.0's benches/benchmarks.rs
# (13 benches). Reports human-readable lines plus one `CSV:name,ns` row per
# benchmark. No in-tree script appends those rows to bench-history.csv
# (timestamp,commit,branch,benchmark,estimate_ns): the Rust-era
# scripts/bench-history.sh that appended criterion results to it moved out of the
# tree in 08f6307. (Until 4.1.3 this comment named scripts/bench-record.sh, which
# never existed.)
.PHONY: bench-gpu
bench-gpu: build/benchmarks
	./build/benchmarks

# ---------------------------------------------------------------------------
# GPU gate roll-ups — test-native-all, test-nvidia-all, test-wgpu-all (= test-gpu).
#
# ⛔ WHY THESE EXIST: `test-native-spirv-saxpy-e2e` was RED from 4.0.5 through
# 4.0.10 and nobody noticed, because it is a standalone target belonging to no
# aggregate. Before test-native-all there was no way to ask "does the native HW suite
# pass?" in one command — so the honest answer was always "whichever ones I happened
# to run". Until 4.5.3 that was still the answer for nine wgpu gates (test-gpu ran
# nine of the eighteen headless ones) and for every NVIDIA gate.
#
# Each roll-up runs its gates one by one through scripts/hw-rollup.sh, keeps going
# after a failure (one red gate must not hide the state of the others) and exits
# non-zero if any failed, naming each, after one tally line. The native and NVIDIA
# sets are every target with the prefix, so a new gate joins by its name alone; the
# wgpu gates share no prefix and are listed in WGPU_GATES. `make check-gate-rollups`
# (CI and test-all) fails on any GPU gate target that no roll-up reaches.
#
# They need the hardware (AMD /dev/dri/renderD128, nouveau, or wgpu-native and a GPU).
# CI cannot run them; they are developer gates, which is exactly why each needs to be
# one command. GNU make runs these recipes even under `make -n` / `-t` / `-q` (they
# reference $(MAKE)), where every inner gate would "pass" (-n, -t) or "fail" (-q)
# without running, so each starts with $(RECURSION_GUARD) instead of printing a tally
# of gates that never ran (see RECURSION_GUARD and `make check-make-dry-run`).
NATIVE_GATES = $(filter-out test-native-all,$(shell grep -ohE '^test-native[a-z0-9-]*:' $(MAKEFILE_LIST) | sed 's/://' | sort -u))
NVIDIA_GATES = $(filter-out test-nvidia-all,$(shell grep -ohE '^test-nvidia[a-z0-9-]*:' $(MAKEFILE_LIST) | sed 's/://' | sort -u))

# The headless wgpu gates (each links deps/wgpu_main.o + wgpu-native); test-gpu's original
# nine come first. test-surface-wayland-e2e needs a compositor (GATES_OUTSIDE_ROLLUPS).
WGPU_GATES = test-phase0 test-compute-e2e test-render-e2e test-render-graph-e2e \
             test-launcher-slots-e2e test-error-channel-e2e test-render-tier-e2e \
             test-target-tier-e2e test-compute-tier-e2e test-timestamps-e2e test-spirv-e2e \
             test-f64-compute-e2e \
             test-compressed-texture-e2e test-wgpu-transfer-copy-e2e test-wgpu-texture-sample-e2e \
             test-wgpu-srgb-sample-e2e test-wgpu-array-sample-e2e test-wgpu-array-mips-e2e \
             test-texture-3d-e2e test-wgpu-array-layer-select-e2e \
             test-wgpu-cube-sample-e2e

# Developer gate: every headless wgpu integration program, tallied.
.PHONY: test-gpu
test-gpu: test-wgpu-all

.PHONY: test-wgpu-all
test-wgpu-all:
	@$(RECURSION_GUARD) \
	MAKE="$(MAKE)" sh scripts/hw-rollup.sh wgpu $(firstword $(MAKEFILE_LIST)) "$(WGPU_GATES)" \
		"" "" "" ""

.PHONY: test-native-all
test-native-all:
	@$(RECURSION_GUARD) \
	MAKE="$(MAKE)" sh scripts/hw-rollup.sh native $(firstword $(MAKEFILE_LIST)) "$(NATIVE_GATES)" \
		"$(NATIVE_NEEDS_MASTER)" "needs DRM master" \
		"run from a tty/kiosk session, or wire samvada+logind" "$(NATIVE_KNOWN_FAIL)"

# NVIDIA (nouveau) gates. The masterless ones run over ssh on chew; NVIDIA_NEEDS_SEAT need
# the card node (scripts/seat-gate.sh), which `make seat-closeout-nvidia` runs from a seat.
.PHONY: test-nvidia-all
test-nvidia-all:
	@$(RECURSION_GUARD) \
	MAKE="$(MAKE)" sh scripts/hw-rollup.sh nvidia $(firstword $(MAKEFILE_LIST)) "$(NVIDIA_GATES)" \
		"$(NVIDIA_NEEDS_SEAT)" "needs the card node" \
		"run from a seat: make seat-closeout-nvidia" ""

# Gates that cannot pass in an ordinary desktop session because the compositor
# holds DRM master. NOT hidden — the roll-up prints them as SKIP with the reason,
# because a test you deleted is worse than a skip you can read.
NATIVE_NEEDS_MASTER = test-native-kms-modeset test-native-present-e2e test-native-logind-present-e2e

# Gates failing for a filed, understood reason. Every entry MUST have an issue
# file; this list is not a place to park inconvenient red. It is empty when no
# gate is in that state — keep the variable defined (the roll-up reads it).
#   (test-native-compute-spike was listed here until 4.1.3; repaired, see
#    docs/development/issues/archived/2026-08-19-native-compute-spike-stale.md)
NATIVE_KNOWN_FAIL =

# The NVIDIA gates that open the card node (KMS probe, scanout FB, modeset, present, logind):
# on chew its ACL admits only the seat's session, so over ssh they cannot pass. Skipped, not
# hidden; seat-closeout-nvidia empties the list.
NVIDIA_NEEDS_SEAT = test-nvidia-kms-summary test-nvidia-kms-scanout test-nvidia-kms-modeset \
                    test-nvidia-present-e2e test-nvidia-surface-present-e2e test-nvidia-logind-present-e2e

# GPU gate targets deliberately in no roll-up, each with its reason:
#   test-surface-wayland-e2e   needs a running Wayland compositor (the roll-ups run headless)
#   test-libdrm-spike, test-libdrm-store-spike   libdrm diagnostics EXPECTED to hang the GPU
#                              (see their rules); never part of a pass/fail sweep
GATES_OUTSIDE_ROLLUPS = test-surface-wayland-e2e test-libdrm-spike test-libdrm-store-spike
# `test-*` targets that are not GPU gates: the CPU suite targets and the roll-ups themselves.
TEST_TARGETS_NOT_GATES = test test-raw-include test-all test-gpu test-wgpu-all test-native-all \
                         test-nvidia-all

# Every `test-*` target is a CPU target, a roll-up, in a roll-up, or named in
# GATES_OUTSIDE_ROLLUPS; every name listed there or in WGPU_GATES is a real target; no gate is
# in two roll-ups. Runs the roll-up script's self-test first. No compiler, no GPU; CI runs it.
.PHONY: check-gate-rollups
check-gate-rollups:
	@$(RECURSION_GUARD) \
	MAKE="$(MAKE)" sh scripts/hw-rollup.sh --self-test > /dev/null \
		|| MAKE="$(MAKE)" sh scripts/hw-rollup.sh --self-test || exit 1; \
	all=" $$(grep -ohE '^test(-[a-z0-9-]+)?:' $(MAKEFILE_LIST) | sed 's/://' | sort -u | tr '\n' ' ') "; \
	reach=" $(NATIVE_GATES) $(NVIDIA_GATES) $(WGPU_GATES) $(GATES_OUTSIDE_ROLLUPS) $(TEST_TARGETS_NOT_GATES) "; \
	bad=0; n=0; \
	for t in $$all; do \
		n=$$((n+1)); \
		case "$$reach" in *" $$t "*) ;; *) \
			echo "check-gate-rollups: $$t is in no roll-up (add it to WGPU_GATES, or to GATES_OUTSIDE_ROLLUPS with its reason)"; \
			bad=1;; esac; \
	done; \
	for t in $(WGPU_GATES) $(GATES_OUTSIDE_ROLLUPS) $(TEST_TARGETS_NOT_GATES); do \
		case "$$all" in *" $$t "*) ;; *) echo "check-gate-rollups: $$t is listed, but no such target"; bad=1;; esac; \
	done; \
	dups=$$(echo $(WGPU_GATES) $(NATIVE_GATES) $(NVIDIA_GATES) | tr ' ' '\n' | sort | uniq -d); \
	if [ -n "$$dups" ]; then echo "check-gate-rollups: in two roll-ups:" $$dups; bad=1; fi; \
	if [ $$bad -ne 0 ]; then exit 1; fi; \
	echo "check-gate-rollups: OK, $$n test-* targets; in roll-ups: $(words $(WGPU_GATES)) wgpu,\
 $(words $(NATIVE_GATES)) native, $(words $(NVIDIA_GATES)) nvidia; outside by name: $(words $(GATES_OUTSIDE_ROLLUPS))"

# CI gate: syntax + semantic check every programs/*.cyr without needing
# wgpu-native on the runner (nothing is linked or run). Fails when `cyrius check`
# exits non-zero, or on any cyrius warning/error coming from mabda-owned source
# (programs/ or src/). Warnings whose path begins with `lib/` originate in the
# cyrius stdlib and are filtered out — they are tracked upstream, not here.
# Each program is checked with the -D flags its own build rule in this file passes
# (native_present_logind_e2e needs -D MABDA_LOGIND for samvada_*), so the check
# compiles what the build compiles.
# Closes the Issue-2-class bug (missing includes compiling silently) from
# docs/archive/issues/2026-04-19-phase0-build-broken.md. Until 4.5.3 it was in
# neither CI nor test-all, so it had not run since it was written.
.PHONY: build-gpu-programs
build-gpu-programs: check-program-write-lengths
	@fail=0; n=0; \
	for f in programs/*.cyr; do \
		n=$$((n+1)); \
		defs=$$(grep -F '$$(CYRIUS) build ' $(firstword $(MAKEFILE_LIST)) | grep -F " $$f " \
			| grep -oE -- '-D [A-Za-z_][A-Za-z0-9_]*' | sort -u | tr '\n' ' '); \
		out=$$($(CYRIUS) check $$defs $$f 2>&1); rc=$$?; \
		flagged=$$(echo "$$out" | grep -E '(warning|error):' | grep -vE '(warning|error):lib/' || true); \
		if [ $$rc -ne 0 ] || [ -n "$$flagged" ]; then \
			echo "$$f (cyrius check $$defs: exit $$rc):"; echo "$$out"; fail=1; \
		fi; \
	done; \
	[ $$fail -eq 0 ] || { echo "build-gpu-programs: warnings/errors in programs/"; exit 1; }; \
	echo "build-gpu-programs: $$n programs/*.cyr checked clean"

.PHONY: clean
clean:
	rm -rf build/

# v3.2 F.7f.3 — compiled f64 sub+abs (source-modifier ops) on Cezanne, bit-exact vs in-process ref.
build/native_spirv_f64_subabs_e2e: programs/native_spirv_f64_subabs_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_subabs_e2e.cyr $@

.PHONY: test-native-spirv-f64-subabs-e2e
test-native-spirv-f64-subabs-e2e: build/native_spirv_f64_subabs_e2e
	./build/native_spirv_f64_subabs_e2e

# v3.2 F.7f.4 — compiled array<dvec2> add on Cezanne (verifies the F.7e f64 vec stride/offset).
build/native_spirv_f64_vec_e2e: programs/native_spirv_f64_vec_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_vec_e2e.cyr $@

.PHONY: test-native-spirv-f64-vec-e2e
test-native-spirv-f64-vec-e2e: build/native_spirv_f64_vec_e2e
	./build/native_spirv_f64_vec_e2e

build/native_spirv_f64_i32_cvt_e2e: programs/native_spirv_f64_i32_cvt_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_i32_cvt_e2e.cyr $@

.PHONY: test-native-spirv-f64-i32-cvt-e2e
test-native-spirv-f64-i32-cvt-e2e: build/native_spirv_f64_i32_cvt_e2e
	./build/native_spirv_f64_i32_cvt_e2e

build/native_spirv_f64_const_e2e: programs/native_spirv_f64_const_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_const_e2e.cyr $@

.PHONY: test-native-spirv-f64-const-e2e
test-native-spirv-f64-const-e2e: build/native_spirv_f64_const_e2e
	./build/native_spirv_f64_const_e2e

build/native_spirv_f64_ldexp_e2e: programs/native_spirv_f64_ldexp_e2e.cyr $(PROG_DEPS) tests/tcyr/spirv_audit_kernels.cyr
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_ldexp_e2e.cyr $@

.PHONY: test-native-spirv-f64-ldexp-e2e
test-native-spirv-f64-ldexp-e2e: build/native_spirv_f64_ldexp_e2e
	./build/native_spirv_f64_ldexp_e2e

build/native_spirv_f64_select_e2e: programs/native_spirv_f64_select_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_select_e2e.cyr $@

.PHONY: test-native-spirv-f64-select-e2e
test-native-spirv-f64-select-e2e: build/native_spirv_f64_select_e2e
	./build/native_spirv_f64_select_e2e

build/native_spirv_f64_layernorm_e2e: programs/native_spirv_f64_layernorm_e2e.cyr $(PROG_DEPS)
	@mkdir -p build
	$(CYRIUS) build programs/native_spirv_f64_layernorm_e2e.cyr $@

.PHONY: test-native-spirv-f64-layernorm-e2e
test-native-spirv-f64-layernorm-e2e: build/native_spirv_f64_layernorm_e2e
	./build/native_spirv_f64_layernorm_e2e
