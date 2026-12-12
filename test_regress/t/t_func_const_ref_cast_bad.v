// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int s;
  int w;
  function automatic int f(const ref int x);
    return x;
  endfunction
  function automatic int fstr(const ref string x);
    return x.len();
  endfunction
  class C;
    int v;
    static int sv;
  endclass
  C c;
  typedef struct {C c;} cs_t;
  cs_t cs;
  initial begin
    s = f(C'(c).v);  // Ok: a property of an object is a variable
    s = f(cs_t'(cs).c.v);  // Ok: a property of an object is a variable
    s = f(C'(c).sv);  // Ok: a static property is a variable
    s = f(int'(s));
    s = f(type(s)'(s));
    s = fstr(int'(s));  // Bad: cast type is not the argument's type
    s = f(w'(s));  // Bad: cast size is not constant, also not copied
  end
endmodule
