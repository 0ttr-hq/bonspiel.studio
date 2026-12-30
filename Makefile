.PHONY: check lint test

SHELL := /usr/bin/env bash

check: lint test

lint:
	crystal tool format --check
	test -x ./bin/ameba || (mkdir -p bin && crystal build lib/ameba/bin/ameba.cr -o bin/ameba)
	./bin/ameba

test:
	LUCKY_ENV=test crystal spec
