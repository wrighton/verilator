// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;

  typedef struct {string s;} str_t;
  typedef struct {
    byte hi;
    byte lo;
  } s16_t;
  // Typed formal of an aggregate type holding a string, of another type than the actual
  let H(str_t a) = a.s.len();

  s16_t s16 = '{8'h41, 8'h42};

  initial begin
    if (H(s16) != 2) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
