.PHONY: all help install dev build build-prod preview test lint clean

# Default target
all: help

help:
	@echo "dTVSteams Build & Development System"
	@echo "====================================="
	@echo "Available make targets:"
	@echo "  make dev          Start development server for Web App (http://localhost:8000)"
	@echo "  make build        Build production artifacts into ./dist/"
	@echo "  make build-prod   Alias for make build"
	@echo "  make preview      Preview production web app at http://localhost:5000"
	@echo "  make test         Run test suite with Vitest and coverage"
	@echo "  make lint         Run TypeScript linting and type checking"
	@echo "  make install      Install project dependencies"
	@echo "  make clean        Remove build artifacts and coverage reports"

install:
	npm install

dev:
	npm run dev

build:
	npm run build

build-prod: build

preview:
	npm run preview

test:
	npm test

lint:
	npm run lint

clean:
	node -e "const fs = require('fs'); ['dist', 'coverage'].forEach(d => fs.rmSync(d, { recursive: true, force: true })); console.log('Cleaned dist and coverage');"
