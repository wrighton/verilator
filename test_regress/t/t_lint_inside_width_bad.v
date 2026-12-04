// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int calls = 0;
  function automatic bit [3:0] next_value(input bit [3:0] value);
    ++calls;
    return value;
  endfunction

  bit [3:0] v;
  bit signed [3:0] s;
  shortint h;
  bit r1, r2, r3, r4, r5, r6, r7;
  initial begin
    r1 = v inside {9'd300, 2'd1};
    r2 = v inside {[2'd0 : 9'd300]};
    r3 = s inside {[-8'sd3 : 3'sd2], 5'd7};
    r4 = next_value(v) inside {9'd300};
    // Operators of items warn once, of the common type
    r5 = h inside {-4'sd7, 3'd2 + 3'd1};
    r6 = s inside {~3'd1, [-5'sd2 : $]};
    // '$' takes the expression's type
    r7 = s inside {[$ : 3'sd1], 5'd7};
  end
endmodule
