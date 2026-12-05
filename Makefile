# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 buntatoes

LDC2 ?= ldc2
ifeq ($(origin CC),default)
CC := zig cc
endif

OUT_DIR ?= d-out
BUILD_DIR ?= build

CORE_SRCS := \
	src/tonic/com/abi.d \
	src/tonic/tts/phonemes.d \
	src/tonic/tts/synth.d \
	src/tonic/tts/ssml.d \
	src/tonic/asr/mfcc.d \
	src/tonic/asr/srgs.d \
	src/tonic/asr/grammar.d \
	src/tonic/host/bridge.d \
	src/tonic/game_fixes.d \
	src/tonic/sapi/state.d \
	src/tonic/sapi/winmm.d \
	src/tonic/sapi/notify.d \
	src/tonic/sapi/token.d \
	src/tonic/sapi/result.d \
	src/tonic/sapi/recognizer.d \
	src/tonic/sapi/voice.d \
	src/tonic/root.d

SAPI_SRCS := \
	src/tonic/com/abi.d \
	src/tonic/tts/phonemes.d \
	src/tonic/tts/synth.d \
	src/tonic/tts/ssml.d \
	src/tonic/asr/mfcc.d \
	src/tonic/asr/srgs.d \
	src/tonic/asr/grammar.d \
	src/tonic/host/bridge.d \
	src/tonic/sapi/state.d \
	src/tonic/sapi/winmm.d \
	src/tonic/sapi/notify.d \
	src/tonic/sapi/token.d \
	src/tonic/sapi/result.d \
	src/tonic/sapi/recognizer.d \
	src/tonic/sapi/voice.d \
	src/tonic/sapi/dllmain.d

DFLAGS := -betterC -O2 -Isrc -mattr=+sse2
PE_DFLAGS := -betterC -O2 -release -checkaction=halt -Isrc

.PHONY: all pe test clean

all: $(OUT_DIR)/lib/libtonic.so $(OUT_DIR)/bin/tonic pe

$(OUT_DIR)/lib/libtonic.so: $(CORE_SRCS)
	@mkdir -p $(OUT_DIR)/lib $(BUILD_DIR)
	$(LDC2) $(DFLAGS) -relocation-model=pic -c $(CORE_SRCS) -od=$(BUILD_DIR)/libobjs
	$(CC) -target x86_64-linux-gnu.2.31 -shared -s $(BUILD_DIR)/libobjs/*.o -lm -ldl -o $@

$(OUT_DIR)/bin/tonic: $(CORE_SRCS) src/tonic/cli/main.d
	@mkdir -p $(OUT_DIR)/bin $(BUILD_DIR)
	$(LDC2) $(DFLAGS) -c $(CORE_SRCS) src/tonic/cli/main.d -od=$(BUILD_DIR)/cliobjs
	$(CC) -target x86_64-linux-gnu.2.31 -s $(BUILD_DIR)/cliobjs/*.o -lm -ldl -o $@

pe: $(OUT_DIR)/lib/tonic/x86_64-windows/sapi.dll \
    $(OUT_DIR)/lib/tonic/i386-windows/sapi.dll \
    $(OUT_DIR)/lib/tonic/aarch64-windows/sapi.dll

$(OUT_DIR)/lib/tonic/x86_64-windows/sapi.dll: $(SAPI_SRCS) src/tonic/sapi/sapi.def
	@mkdir -p $(OUT_DIR)/lib/tonic/x86_64-windows $(BUILD_DIR)/win64
	$(LDC2) $(PE_DFLAGS) -mtriple=x86_64-pc-windows-gnu -c $(SAPI_SRCS) -od=$(BUILD_DIR)/win64
	$(CC) -target x86_64-windows-gnu -shared -s $(BUILD_DIR)/win64/*.o src/tonic/sapi/sapi.def -Wl,--entry=DllMain -o $@

$(OUT_DIR)/lib/tonic/i386-windows/sapi.dll: $(SAPI_SRCS) src/tonic/sapi/sapi.def
	@mkdir -p $(OUT_DIR)/lib/tonic/i386-windows $(BUILD_DIR)/win32
	$(LDC2) $(PE_DFLAGS) -mtriple=i386-pc-windows-gnu -c $(SAPI_SRCS) -od=$(BUILD_DIR)/win32
	$(CC) -target x86-windows-gnu -shared -s $(BUILD_DIR)/win32/*.o src/tonic/sapi/sapi.def -Wl,--entry=DllMain@12 -o $@

$(OUT_DIR)/lib/tonic/aarch64-windows/sapi.dll: $(SAPI_SRCS) src/tonic/sapi/sapi.def
	@mkdir -p $(OUT_DIR)/lib/tonic/aarch64-windows $(BUILD_DIR)/winarm64
	$(LDC2) $(PE_DFLAGS) -mtriple=aarch64-pc-windows-gnu -c $(SAPI_SRCS) -od=$(BUILD_DIR)/winarm64
	$(CC) -target aarch64-windows-gnu -shared -s $(BUILD_DIR)/winarm64/*.o src/tonic/sapi/sapi.def -Wl,--entry=DllMain -o $@

test: all
	@mkdir -p $(BUILD_DIR)
	$(LDC2) -unittest -main -Isrc $(CORE_SRCS) -of=$(BUILD_DIR)/tonic_unit_tests
	./$(BUILD_DIR)/tonic_unit_tests
	$(CC) -O2 tests/c_abi_test.c $(OUT_DIR)/lib/libtonic.so -Wl,-rpath,'$$ORIGIN/../$(OUT_DIR)/lib' -lm -o $(BUILD_DIR)/c_abi_test
	LD_LIBRARY_PATH=$(OUT_DIR)/lib ./$(BUILD_DIR)/c_abi_test
	./$(OUT_DIR)/bin/tonic info
	./$(OUT_DIR)/bin/tonic speak "attack" --wav $(BUILD_DIR)/smoke.wav
	./$(OUT_DIR)/bin/tonic recognize $(BUILD_DIR)/smoke.wav --phrase "attack" --phrase "retreat"

clean:
	rm -rf $(BUILD_DIR) $(OUT_DIR)
