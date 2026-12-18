// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Through a named block of the function/task
module leafb;
  initial $display("%0d", $bits(f.b.x));
endmodule

module pb;
  task f();
    begin : b
      logic [6:0] x;
    end
  endtask
  leafb u ();
endmodule

module t;
  pb b ();
endmodule
