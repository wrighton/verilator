// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A parameterized class within a class that extends a specialization
class Base #(
    int Z = 3
);
endclass
class Outer extends Base #(4);
  class Inner #(
      int W = 8
  );
    typedef bit [W-1:0] t;
    static function int f();
      return W;
    endfunction
  endclass
endclass

package Pkg;
  class Base #(
      int Z = 3
  );
  endclass
  class Outer extends Base #(4);
    class Inner #(
        int W = 8
    );
      typedef bit [W-1:0] t;
      static function int f();
        return W;
      endfunction
    endclass
  endclass
endpackage

module t;
  Outer::Inner #(3)::t v3;
  Pkg::Outer::Inner #(6)::t v6;
  initial begin
    `checkd($bits(v3), 3);
    `checkd(Outer::Inner#(5)::f(), 5);
    `checkd($bits(v6), 6);
    `checkd(Pkg::Outer::Inner#(7)::f(), 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
