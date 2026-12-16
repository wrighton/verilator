// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  typedef struct packed {
    struct packed {byte a;} x;
    shortint y;
  } pkeys_t;

  // A data type key that matches no part of a nested member does not cover it
  pkeys_t pkeys = '{shortint: 16'h5};

  // A default applies to each enum element of a packed array, so needs a cast
  typedef enum bit {
    ZERO,
    ONE
  } e_t;
  int two = 2;
  e_t [3:1] earr;
  initial earr = '{default: two};

  // Each member of an unpacked structure needs a value
  typedef struct {
    int a;
    byte b;
  } ustruct_t;
  ustruct_t ustruct = '{a: 1};

endmodule
