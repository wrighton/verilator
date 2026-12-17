// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub;
  function int g();
    return f.x + f.b.y;
  endfunction
endmodule

module t;
  sub u ();
  function int f();
    static int x = 3;
    begin : b
      static int y = 4;
    end
    return x;
  endfunction
endmodule
