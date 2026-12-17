// DESCRIPTION: Verilator: Dotted reference that uses another dotted reference
// as the select expression
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package test_pkg;
  class foo;
    virtual function void visit();
      static int compiled_regex;
      compiled_regex = 1;
    endfunction

    function void end_v();
      visit.compiled_regex = 0;
    endfunction
  endclass

  // A static variable of a function of the package, from a class in it
  function int pf();
    static int pc;
    ++pc;
    return pc;
  endfunction
  class pf_peek;
    static function int peek();
      return pf.pc;
    endfunction
  endclass
endpackage

// A static variable of a function of the compilation unit, referenced from a module
function int unit_func();
  static int cnt;
  ++cnt;
  return cnt;
endfunction

// A name through a function of the instantiating module, in a generate block not built
module dead_sub;
  int r;
  if (0) begin : g
    initial r = mf.mc;
  end
endmodule

module t;
  dead_sub u_dead ();
  int r;
  // A static variable of a function of the module, from a class in it
  function int mf();
    static int mc;
    ++mc;
    return mc;
  endfunction
  class C;
    function int peek();
      return mf.mc;
    endfunction
  endclass
  C c;
  // A static variable of a function in a generate block, from within the block
  if (1) begin : g
    function int gf();
      static int n;
      ++n;
      return n;
    endfunction
    function int gn();
      return gf.n;
    endfunction
  end

  initial begin
    r = unit_func();
    r = unit_func();
    `checkd(unit_func.cnt, 2);
    r = g.gf();
    r = g.gf();
    `checkd(g.gn(), 2);
    c = new;
    r = mf();
    r = mf();
    `checkd(c.peek(), 2);
    r = test_pkg::pf();
    `checkd(test_pkg::pf_peek::peek(), 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
