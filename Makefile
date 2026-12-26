# Build only. Nothing here mounts a disk, installs a job or edits OpenCore.
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
export PYTHONDONTWRITEBYTECODE = 1
BT = QCA6174Bluetooth
WIFI = AirportQCA6174
APP = QCASleepHelper
SDKZIP = Lilu-1.7.2-DEBUG.zip
.PHONY: all wifi bluetooth app
all: wifi bluetooth app

dist/LICENSES.txt: LICENSES.txt
	mkdir -p dist
	cp $< $@

wifi: dist/LICENSES.txt
	$(MAKE) -C $(WIFI)/kext QCA_SCAN_TEST=ath10k-join
	mkdir -p dist/Kexts
	ditto $(WIFI)/build/$(WIFI).kext dist/Kexts/$(WIFI).kext

Dependencies/$(SDKZIP):
	mkdir -p Dependencies
	curl -fLsS https://github.com/acidanthera/Lilu/releases/download/1.7.2/$(SDKZIP) -o "$@.part"
	echo "e95df95d82e8b151047abf359ecd9c853755c59293e19dfcc3907da8fbd8cf89  $@.part" | shasum -a 256 -c -
	mv "$@.part" "$@"

bluetooth: Dependencies/$(SDKZIP) dist/LICENSES.txt
	mkdir -p $(BT)/build/deps
	cp Dependencies/$(SDKZIP) $(BT)/build/deps/
	./$(BT)/kext/$(BT)/build.sh
	mkdir -p dist/Kexts
	ditto $(BT)/build/experimental/$(BT)/0.3.0/$(BT).kext dist/Kexts/$(BT).kext

app:
	$(MAKE) -C $(APP)/Worker
	./$(APP)/Menu/build.sh
	mkdir -p dist
	ditto $(APP)/build/QCARomeMenu/0.3.1/$(APP).app dist/$(APP).app
	codesign --verify --deep --strict dist/$(APP).app
