OUT = ../build/QCARomeSleepHelper/0.1.0
BIN = $(OUT)/QCARomeSleepHelper
FLAGS = -arch x86_64 -mmacosx-version-min=12.0 -Wall -Wextra -Werror -Wno-unused-parameter -O2

all: $(BIN)

$(OUT):
	mkdir -p $@

$(BIN): main.m policy.h Makefile | $(OUT)
	xcrun clang $(FLAGS) -fobjc-arc -fblocks main.m -framework Foundation -framework CoreGraphics -framework IOKit -o $@
	codesign --force --sign - --identifier com.ath10k.QCARomeSleepHelper $@

.PHONY: all
