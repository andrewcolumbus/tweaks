# Builds the daemon for this Mac, for the tests. Usage: gmake -f host.mk OUT=<folder>
OUT ?= /tmp/6scale-host
HERE := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
MBED := $(HERE)/vendor/mbedtls
WG := $(HERE)/vendor/wireguard-lwip
CFLAGS += -std=gnu11 -g -O1 -I$(MBED)/include -DMBEDTLS_CONFIG_FILE='"$(HERE)/vendor/mbedtls_config.h"'
OWN := $(filter-out %/plat_ios.c %/main.c,$(wildcard $(HERE)/daemon/*.c))
OWN_O := $(patsubst $(HERE)/daemon/%.c,$(OUT)/own/%.o,$(OWN))
OTHERS_O := $(patsubst $(HERE)/vendor/%.c,$(OUT)/vendor/%.o,$(wildcard $(MBED)/library/*.c) $(HERE)/vendor/cjson/cJSON.c \
	$(WG)/crypto.c $(wildcard $(WG)/crypto/refc/*.c))
STRICT := -Wall -Wextra -Werror -Wshadow
HEADERS := $(wildcard $(HERE)/daemon/*.h) $(HERE)/vendor/mbedtls_config.h

all: $(OUT)/6scaled $(OUT)/unit
$(OUT)/6scaled: $(OUT)/own/main.o $(OUT)/tests/6scale_plat_test.o $(OWN_O) $(OTHERS_O)
	$(CC) $(CFLAGS) $(SAN) $^ -o $@
$(OUT)/unit: $(OUT)/tests/6scale_unit.o $(OUT)/tests/6scale_plat_test.o $(OWN_O) $(OTHERS_O)
	$(CC) $(CFLAGS) $(SAN) $^ -o $@
$(OUT)/own/%.o: $(HERE)/daemon/%.c $(HEADERS)
	@mkdir -p $(@D)
	$(CC) $(CFLAGS) $(SAN) $(STRICT) -c $< -o $@
$(OUT)/tests/%.o: $(HERE)/../tests/%.c $(HEADERS)
	@mkdir -p $(@D)
	$(CC) $(CFLAGS) $(SAN) $(STRICT) -c $< -o $@
$(OUT)/vendor/%.o: $(HERE)/vendor/%.c $(HERE)/vendor/mbedtls_config.h
	@mkdir -p $(@D)
	$(CC) $(CFLAGS) $(SAN) -w -c $< -o $@
