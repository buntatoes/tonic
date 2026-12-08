# SPDX-License-Identifier: BSD-3-Clause
# Copyright (c) 2026 buntatoes

HLC ?= hlc
ifeq ($(origin CC),default)
CC := zig cc
endif

OUT_DIR ?= h-out
BUILD_DIR ?= build

CORE_SRCS := \
	src/tonic/c_rt.hln \
	src/tonic/com/abi.hln \
	src/tonic/tts/phonemes.hln \
	src/tonic/tts/synth.hln \
	src/tonic/tts/ssml.hln \
	src/tonic/asr/mfcc.hln \
	src/tonic/asr/srgs.hln \
	src/tonic/asr/grammar.hln \
	src/tonic/host/bridge.hln \
	src/tonic/games/types.hln \
	src/tonic/engines/generic.hln \
	src/tonic/engines/unity.hln \
	src/tonic/engines/ue4.hln \
	src/tonic/engines/ue5.hln \
	src/tonic/engines/sdl_love.hln \
	src/tonic/engines/registry.hln \
	src/tonic/games/g2784470_9kings.hln \
	src/tonic/games/g2379780_balatro.hln \
	src/tonic/games/g548430_drg.hln \
	src/tonic/games/g739630_phasmophobia.hln \
	src/tonic/games/g374320_ds3.hln \
	src/tonic/games/registry.hln \
	src/tonic/game_fixes.hln \
	src/tonic/sapi/state.hln \
	src/tonic/sapi/winmm.hln \
	src/tonic/sapi/notify.hln \
	src/tonic/sapi/token.hln \
	src/tonic/sapi/result.hln \
	src/tonic/sapi/recognizer.hln \
	src/tonic/sapi/voice.hln \
	src/tonic/root.hln

SAPI_SRCS := \
	src/tonic/c_rt.hln \
	src/tonic/com/abi.hln \
	src/tonic/tts/phonemes.hln \
	src/tonic/tts/synth.hln \
	src/tonic/tts/ssml.hln \
	src/tonic/asr/mfcc.hln \
	src/tonic/asr/srgs.hln \
	src/tonic/asr/grammar.hln \
	src/tonic/host/bridge.hln \
	src/tonic/sapi/state.hln \
	src/tonic/sapi/winmm.hln \
	src/tonic/sapi/notify.hln \
	src/tonic/sapi/token.hln \
	src/tonic/sapi/result.hln \
	src/tonic/sapi/recognizer.hln \
	src/tonic/sapi/voice.hln \
	src/tonic/sapi/dllmain.hln

HFLAGS := --no-gc -c --shared -O2 -I src

.PHONY: all pe test clean

all: $(OUT_DIR)/lib/libtonic.so $(OUT_DIR)/bin/tonic pe

$(OUT_DIR)/lib/libtonic.so: $(CORE_SRCS)
	@mkdir -p $(OUT_DIR)/lib $(BUILD_DIR)
	$(HLC) $(HFLAGS) --pic --visibility hidden --cpu x86-64-v2 src/tonic/root.hln -o $(BUILD_DIR)/libtonic.o
	$(CC) -target x86_64-linux-gnu.2.31 -shared -s $(BUILD_DIR)/libtonic.o -lm -ldl -o $@

$(OUT_DIR)/bin/tonic: $(CORE_SRCS) src/tonic/cli/main.hln
	@mkdir -p $(OUT_DIR)/bin $(BUILD_DIR)
	$(HLC) $(HFLAGS) --cpu x86-64-v2 src/tonic/cli/main.hln -o $(BUILD_DIR)/tonic_cli.o
	$(CC) -target x86_64-linux-gnu.2.31 -s $(BUILD_DIR)/tonic_cli.o -lm -ldl -o $@

pe: $(OUT_DIR)/lib/tonic/x86_64-windows/sapi.dll \
    $(OUT_DIR)/lib/tonic/i386-windows/sapi.dll \
    $(OUT_DIR)/lib/tonic/aarch64-windows/sapi.dll

$(OUT_DIR)/lib/tonic/x86_64-windows/sapi.dll: $(SAPI_SRCS) src/tonic/sapi/sapi.def
	@mkdir -p $(OUT_DIR)/lib/tonic/x86_64-windows $(BUILD_DIR)/win64
	$(HLC) $(HFLAGS) --target x86_64-pc-windows-gnu --cpu x86-64-v2 src/tonic/sapi/dllmain.hln -o $(BUILD_DIR)/win64/sapi.o
	$(CC) -target x86_64-windows-gnu -shared -s $(BUILD_DIR)/win64/sapi.o src/tonic/sapi/sapi.def -Wl,--entry=DllMain -o $@

$(OUT_DIR)/lib/tonic/i386-windows/sapi.dll: $(SAPI_SRCS) src/tonic/sapi/sapi.def
	@mkdir -p $(OUT_DIR)/lib/tonic/i386-windows $(BUILD_DIR)/win32
	$(HLC) $(HFLAGS) --target i386-pc-windows-gnu src/tonic/sapi/dllmain.hln -o $(BUILD_DIR)/win32/sapi.o
	$(CC) -target x86-windows-gnu -shared -s $(BUILD_DIR)/win32/sapi.o src/tonic/sapi/sapi.def -Wl,--entry=DllMain@12 -o $@

$(OUT_DIR)/lib/tonic/aarch64-windows/sapi.dll: $(SAPI_SRCS) src/tonic/sapi/sapi.def
	@mkdir -p $(OUT_DIR)/lib/tonic/aarch64-windows $(BUILD_DIR)/winarm64
	$(HLC) $(HFLAGS) --target aarch64-pc-windows-gnu src/tonic/sapi/dllmain.hln -o $(BUILD_DIR)/winarm64/sapi.o
	$(CC) -target aarch64-windows-gnu -shared -s $(BUILD_DIR)/winarm64/sapi.o src/tonic/sapi/sapi.def -Wl,--entry=DllMain -o $@

test: all
	@mkdir -p $(BUILD_DIR)
	$(HLC) test -I src tests/tonic_test.hln
	$(CC) -O2 tests/c_abi_test.c $(OUT_DIR)/lib/libtonic.so -Wl,-rpath,'$$ORIGIN/../$(OUT_DIR)/lib' -lm -o $(BUILD_DIR)/c_abi_test
	LD_LIBRARY_PATH=$(OUT_DIR)/lib ./$(BUILD_DIR)/c_abi_test
	./$(OUT_DIR)/bin/tonic info
	./$(OUT_DIR)/bin/tonic speak "attack" --wav $(BUILD_DIR)/smoke.wav
	./$(OUT_DIR)/bin/tonic recognize $(BUILD_DIR)/smoke.wav --phrase "attack" --phrase "retreat"

clean:
	rm -rf $(BUILD_DIR) $(OUT_DIR)
