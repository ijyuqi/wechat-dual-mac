SHELL := /bin/bash

CURDIR := $(shell pwd)
SDK ?= $(shell xcrun --show-sdk-path)
SWIFTC ?= xcrun swiftc
SWIFTFLAGS := -sdk $(SDK) \
	-module-cache-path $(CURDIR)/build/swift-module-cache \
	-Xcc -fmodules-cache-path=$(CURDIR)/build/clang-module-cache \
	-swift-version 5 -O

CORE := $(wildcard Sources/Core/*.swift)
CLI := Sources/CLI/main.swift
APP_SOURCES := $(wildcard Sources/App/*.swift)
APP := dist/微信双开助手.app

.PHONY: all build build-cli build-app bundle icon icon-from-png test test-full install run clean help

all: build

help:
	@echo "make build       编译 CLI 和控制器 App"
	@echo "make bundle      生成 dist/微信双开助手.app"
	@echo "make test        快速冒烟测试（不构建 1GB 副本）"
	@echo "make test-full   完整测试：构建并校验一份测试副本"
	@echo "make install     安装控制器到 ~/Applications"
	@echo "make run         打开控制器"
	@echo "make icon        从当前微信图标重新生成带“双”角标的图标"
	@echo "make clean       清理 build/ 和 dist/"

build: build-cli bundle

build-cli: build/wechat-dual

build-app: build/WeChatDual

build/wechat-dual: $(CORE) $(CLI)
	@mkdir -p build/tmp build/swift-module-cache build/clang-module-cache
	TMPDIR="$(CURDIR)/build/tmp" $(SWIFTC) $(SWIFTFLAGS) $(CORE) $(CLI) -o build/wechat-dual

build/WeChatDual: $(CORE) $(APP_SOURCES)
	@mkdir -p build/tmp build/swift-module-cache build/clang-module-cache
	TMPDIR="$(CURDIR)/build/tmp" $(SWIFTC) $(SWIFTFLAGS) -framework Cocoa $(CORE) $(APP_SOURCES) -o build/WeChatDual

bundle: build/WeChatDual Resources/Info.plist Resources/CloneIcon.icns
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp build/WeChatDual "$(APP)/Contents/MacOS/WeChatDual"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	cp Resources/CloneIcon.icns "$(APP)/Contents/Resources/AppIcon.icns"
	cp Resources/CloneIcon.icns "$(APP)/Contents/Resources/CloneIcon.icns"
	printf 'APPL????' > "$(APP)/Contents/PkgInfo"
	codesign --force --deep --sign - "$(APP)"
	codesign --verify --deep --strict "$(APP)"

icon:
	./tools/make_icon.sh

icon-from-png:
	@if [ -z "$(PNG)" ]; then echo "用法: make icon-from-png PNG=/path/to/icon.png"; exit 1; fi
	./tools/icon_from_png.sh "$(PNG)"

test: build-cli
	Tests/smoke.sh

test-full: build-cli
	SMOKE_FULL=1 Tests/smoke.sh

install: bundle
	mkdir -p "$(HOME)/Applications"
	rm -rf "$(HOME)/Applications/微信双开助手.app"
	ditto "$(APP)" "$(HOME)/Applications/微信双开助手.app"
	codesign --force --deep --sign - "$(HOME)/Applications/微信双开助手.app"
	@echo "已安装：$(HOME)/Applications/微信双开助手.app"

run: bundle
	open "$(APP)"

clean:
	rm -rf build dist

.PHONY: all build build-cli build-app bundle icon icon-from-png test test-full install run clean help
