COMPOSE := docker compose -f compose.base.yaml
DEV := $(COMPOSE) -f compose.dev.yaml run --rm --build publisher
RUNTIME := $(COMPOSE) -f compose.runtime.yaml run --rm --build publisher

.PHONY: help dev runtime test lint

help:
	@echo "make dev      開発用のPublisherを起動"
	@echo "make runtime  実行用のPublisherを起動"
	@echo "make test     開発用コンテナでpytestを実行"
	@echo "make lint     開発用コンテナでRuffの静的解析を実行"

dev:
	$(DEV)

runtime:
	$(RUNTIME)

test:
	$(DEV) pytest services/publisher/tests

lint:
	$(DEV) ruff check services/publisher
