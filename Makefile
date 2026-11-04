SHELL := /bin/bash
GO ?= go
SERVER_DIR := backend

# The single source of truth for the database. Both the server and the seed
# CLI must point at the SAME file, otherwise `make seed` writes a database the
# server never reads. Paths are relative to $(SERVER_DIR) because every target
# cds into it.
DB_PATH ?= ../data/ludo.db

# Compose file for the dev stack (Mailpit, plus an optional containerised app).
COMPOSE_DEV := docker compose -f deploy/docker-compose.dev.yml

.PHONY: build server seed test fmt vet backup restore clean docker-up docker-down docker-seed help

help:
	@echo "Targets:"
	@echo "  build          - build the server and seed binaries"
	@echo "  server         - run the Go server on the host (dev)"
	@echo "  seed EMAIL=<email> PW=<password> NAME=<name> - run the seed CLI to create the first manager"
	@echo "  test           - go test ./..."
	@echo "  fmt            - go fmt ./..."
	@echo "  vet            - go vet ./..."
	@echo "  backup         - run the host-side backup script (dev)"
	@echo "  restore DATE=YYYY-MM-DD - restore a backup to ./data/ludo.db"
	@echo "  clean          - remove ./data/*.db"
	@echo "  docker-up      - start the dev stack in Docker (Mailpit + containerised app)"
	@echo "  docker-down    - stop the dev stack"
	@echo "  docker-seed EMAIL=<email> PW=<password> NAME=<name> - seed via the containerised seed image"
	@echo ""
	@echo "On Windows use ./make.ps1 <target> instead (no WSL or GNU Make required)."

build:
	cd $(SERVER_DIR) && $(GO) build -o ../bin/server ./cmd/server
	cd $(SERVER_DIR) && $(GO) build -o ../bin/seed   ./cmd/seed

server:
	cd $(SERVER_DIR) && DB_PATH=$(DB_PATH) COOKIE_SECURE=false \
	  SESSION_KEY=$${SESSION_KEY:-$$(head -c 32 /dev/urandom | base64)} \
	  SMTP_HOST=localhost SMTP_PORT=1025 SMTP_FROM=dev@example.com \
	  PUBLIC_URL=http://localhost:8080 \
	  $(GO) run ./cmd/server

seed:
	cd $(SERVER_DIR) && DB_PATH=$(DB_PATH) \
	  $(GO) run ./cmd/seed --email "$(EMAIL)" --password "$(PW)" --name "$(NAME)"

test:
	cd $(SERVER_DIR) && $(GO) test ./...

fmt:
	cd $(SERVER_DIR) && $(GO) fmt ./...

vet:
	cd $(SERVER_DIR) && $(GO) vet ./...

backup:
	bash deploy/scripts/backup.sh

restore:
	cp backups/ludo-$(DATE).db data/ludo.db
	@echo "restored data/ludo.db from backups/ludo-$(DATE).db"

clean:
	rm -f data/*.db data/*.db-shm data/*.db-wal

docker-up:
	$(COMPOSE_DEV) --profile app up -d --build

docker-down:
	$(COMPOSE_DEV) --profile app down

docker-seed:
	$(COMPOSE_DEV) --profile seed run --rm seed \
	  --email "$(EMAIL)" --password "$(PW)" --name "$(NAME)"
