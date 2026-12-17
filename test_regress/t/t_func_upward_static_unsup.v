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

// Also from an instance of a module that is not the top
module sub2;
  function int g();
    return f.x + st.si;
  endfunction
endmodule

module mid;
  sub2 u ();
  task st(input int si);
  endtask
  function int f();
    static int x = 5;
    begin : b
      static int y = 6;
    end
    return x;
  endfunction
endmodule

module t;
  mid m ();
  sub u ();
  function int f();
    static int x = 3;
    begin : b
      static int y = 4;
    end
    return x;
  endfunction
endmodule
