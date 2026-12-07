BINARY := clurz
PREFIX := /usr/local/bin
UDEV_RULE := /etc/udev/rules.d/90-clurz-backlight.rules

.PHONY: all build run install uninstall clean

all: build

build:
	cargo build --release

run:
	cargo run --release

install:
	install -Dm755 target/release/$(BINARY) $(PREFIX)/$(BINARY)
	@if [ -d /etc/udev/rules.d ]; then \
		printf 'ACTION=="add", SUBSYSTEM=="backlight", RUN+="/bin/chmod a+rw /sys/class/backlight/%%k/brightness"\n' > $(UDEV_RULE); \
		chmod a+rw /sys/class/backlight/*/brightness 2>/dev/null || true; \
		udevadm control --reload-rules 2>/dev/null || true; \
	fi

uninstall:
	rm -f $(PREFIX)/$(BINARY) $(UDEV_RULE)

clean:
	cargo clean
