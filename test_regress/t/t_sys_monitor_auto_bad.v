// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  task automatic tauto(input int z);
    $monitor("z=%0d", z);  // Bad
  endtask
  task automatic twrite(input int w);
    $monitor("w=%0d", w);  // Bad
    w = w + 1;
  endtask
  task automatic tincrement(input int i);
    $monitor("i=%0d", i);  // Bad
    i++;
  endtask
  // verilator lint_off STATICREF
  task static tref(const ref int y);
    $monitor("y=%0d", y);  // Bad
    $strobe("y=%0d", y);  // Bad
  endtask
  task static tstatic(input int s);
    $monitor("s=%0d", s);  // Legal
  endtask
  // verilator lint_on STATICREF
  class C;
    int v;
    static function void fmethod(int x);
      $monitor("x=%0d", x);  // Bad
    endfunction
  endclass
  task automatic thandle(input C h);
    $monitor("v=%0d", h.v);  // Bad: the object may change
  endtask
  // verilator lint_off STATICREF
  task static tmember(ref C c);
    $strobe("v=%0d", c.v);  // Bad: c may refer to another object at the end of the time step
  endtask
  task automatic tstrobe(ref int s);
    $strobe("s=%0d", s);
  endtask
  task automatic tforward(ref int f);
    tstrobe(f);
  endtask
  task static tcaller(ref int e);
    int own;
    tforward(e);  // Bad: the value when called would be displayed
    tstrobe(own);
  endtask
  // verilator lint_on STATICREF
  initial begin
    int local1;
    C object1;
    tauto(8);
    twrite(8);
    tincrement(8);
    tref(local1);
    tstatic(8);
    C::fmethod(9);
    thandle(object1);
    tmember(object1);
    tcaller(local1);
  end
endmodule
