# AgriMind developer entry points.
# Everything runs from a fresh clone on any Linux computer or Raspberry Pi.

VENV_HUB     := .venv-laptop
VENV_BACKEND := .venv-backend
PY_HUB       := $(VENV_HUB)/bin/python
PY_BACKEND   := $(VENV_BACKEND)/bin/python

.PHONY: help setup setup-hub setup-backend test test-hub test-pi test-backend test-flutter \
        analyze run-hub run-backend slate check clean

help:
	@echo "AgriMind targets:"
	@echo "  make setup          Create both virtualenvs and install pinned deps"
	@echo "  make test           Run every Python suite (hub + Pi + backend)"
	@echo "  make test-flutter   Run the Flutter unit/widget suite"
	@echo "  make run-hub        Start the laptop/edge hub (auto-bootstraps on first run)"
	@echo "  make run-backend    Start the FastAPI backend on 0.0.0.0:8000"
	@echo "  make slate          Rebuild the Zoho Catalyst Slate bundle"
	@echo "  make check          Lint/compile checks + credential guard"

setup: setup-hub setup-backend

setup-hub:
	python3 -m venv $(VENV_HUB)
	$(PY_HUB) -m pip install --upgrade pip
	$(PY_HUB) -m pip install -r laptop_hub/requirements-dev.txt

setup-backend:
	python3 -m venv $(VENV_BACKEND)
	$(PY_BACKEND) -m pip install --upgrade pip
	$(PY_BACKEND) -m pip install -r backend/requirements-dev.txt

test: test-hub test-pi test-backend

test-hub:
	PYTHONPATH=Pi_Backend:laptop_hub $(PY_HUB) -m pytest -q laptop_hub

test-pi:
	cd Pi_Backend && ../$(PY_HUB) -m pytest -q

test-backend:
	PYTHONPATH=backend $(PY_BACKEND) -m pytest -q backend/tests tests

test-flutter:
	flutter test --reporter compact

analyze:
	flutter analyze --no-fatal-infos

run-hub:
	./laptop_hub/start_laptop_hub.sh

run-backend:
	$(VENV_BACKEND)/bin/uvicorn main:app --app-dir backend --host 0.0.0.0 --port 8000

slate:
	$(PY_HUB) laptop_hub/build_slate_bundle.py

check:
	$(PY_HUB) -m compileall -q backend laptop_hub Pi_Backend pi-hosted
	node --check laptop_hub/wa_qr_bridge/bridge.mjs
	bash -n laptop_hub/start_laptop_hub.sh
	bash -n scripts/build_release.sh
	sh -n Pi_Backend/deploy/install.sh
	@! grep -rn "3RhmDj7pMAdSRyeFiwquF6EfFp1" --include=*.py --include=*.dart --include=*.mjs --include=*.html \
		--exclude=test_*.py --exclude=*_test.py --exclude=*_test.dart . \
		|| (echo "ERROR: legacy backdoor token present" && exit 1)
	@! grep -rn "/home/neeshant" --include=*.py --include=*.sh --include=*.mjs --include=*.ino \
		--exclude=test_*.py --exclude=*_test.py --exclude=*_test.dart . \
		|| (echo "ERROR: developer-specific absolute path present" && exit 1)
	@echo "Checks passed."

clean:
	rm -rf .pytest_cache **/__pycache__ agrimind-slate-app.zip
