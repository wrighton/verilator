// DESCRIPTION: Verilator: Dotted reference that uses another dotted reference
// as the select expression
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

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
endpackage

// A static variable of a function of the compilation unit, referenced from a module
function int unit_func();
  static int cnt;
  ++cnt;
  return cnt;
endfunction

module t;
  int r;
  initial begin
    r = unit_func();
    r = unit_func();
    if (unit_func.cnt !== 2) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
