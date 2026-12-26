CXX ?= c++
CXXFLAGS ?= -std=c++17 -O2 -Wall -Wextra -Werror
INCLUDES := -I.. -I../third_party/nlohmann_json/include
BUILD_DIR := build
BIN := $(BUILD_DIR)/mts_core_tests

SRCS := main.cpp ../third_party/mts_esp/libMTSMaster.cpp ../third_party/mts_esp/libMTSClient.cpp

.PHONY: all test clean

all: $(BIN)

$(BIN): $(SRCS) ../MtsCore/*.hpp | $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $(INCLUDES) $(SRCS) -o $(BIN)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

test: $(BIN)
	./$(BIN)

clean:
	rm -rf $(BUILD_DIR)
