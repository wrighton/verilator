// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Statements reading through an argument passed by reference and writing the variable it refers
// to under its own name keep their order when conditionals are merged (IEEE 1800-2023 13.5.2)
module t;
  int ua[4];
  int g;
  int i0;
  int i1;
  int obs;
  int obs2;
  bit c;
  int pad;
  class C;
    // Conditional reads either side of a store to the variable under its own name
    static function void cond(const ref int a);
      if (c) obs = a;
      g = 7;
      if (c) obs2 = a;
    endfunction
    // A store through the argument, then a read of the element it refers to
    static function void store(ref int a);
      ua[i1] = 3;
      a = 5;
      obs = ua[i1];
    endfunction
    // Conditionals on a variable either side of a write to it through the argument
    static function void condVar(ref bit r);
      if (c) obs = 1;
      r = 1'b0;
      if (c) obs2 = 1;
    endfunction
    // Conditionals on the argument either side of a write to the variable it refers to
    static function void condRef(const ref bit a);
      if (a) obs = 1;
      c = 1'b0;
      if (a) obs2 = 1;
    endfunction
    // Conditional reads through a later argument passed by const reference either side of a
    // write through the first, both referring to the same variable
    static function void condConstRef(ref int w, const ref int r, input bit k, output int o1,
                                      output int o2);
      if (k) o1 = r;
      w = 5;
      if (k) o2 = r;
    endfunction
    // Conditionals on a later argument passed by const reference either side of a write to the
    // variable it refers to under its own name
    static function void condLaterRef(ref int w, const ref bit r2, output int o1, output int o2);
      if (r2) o1 = 1;
      c = 1'b0;
      if (r2) o2 = 1;
    endfunction
    // Conditionals either side of a write through the argument, in a function large enough to
    // be split into parts with --output-split-cfuncs
    static function void condLarge(ref bit r, input bit k);
      pad = pad + 1;
      pad = pad + 2;
      pad = pad + 3;
      pad = pad + 4;
      pad = pad + 5;
      pad = pad + 6;
      pad = pad + 7;
      pad = pad + 8;
      pad = pad + 9;
      pad = pad + 10;
      if (k) begin
        if (c) obs = 1;
        r = 1'b0;
        if (c) obs2 = 1;
      end
      pad = pad + 1;
      pad = pad + 2;
      pad = pad + 3;
      pad = pad + 4;
      pad = pad + 5;
      pad = pad + 6;
      pad = pad + 7;
      pad = pad + 8;
      pad = pad + 9;
      pad = pad + 10;
    endfunction
    // The same in a method of an object
    function void elemMethod(const ref int a1[4]);
      obs = a1[i1];
      ua[i0] = 9;
      obs2 = a1[i1];
    endfunction
  endclass
  initial begin
    C o;
    i0 = 2;
    i1 = 2;
    c = 1'b1;
    g = 3;
    C::cond(g);
    `checkd(obs, 3);
    `checkd(obs2, 7);
    ua = '{0, 0, 0, 0};
    C::store(ua[2]);
    `checkd(obs, 5);
    c = 1'b1;
    obs = 0;
    obs2 = 0;
    C::condVar(c);
    `checkd(obs, 1);
    `checkd(obs2, 0);
    c = 1'b1;
    obs = 0;
    obs2 = 0;
    C::condRef(c);
    `checkd(obs, 1);
    `checkd(obs2, 0);
    g = 3;
    C::condConstRef(g, g, 1'b1, obs, obs2);
    `checkd(obs, 3);
    `checkd(obs2, 5);
    c = 1'b1;
    obs = 0;
    obs2 = 0;
    C::condLaterRef(g, c, obs, obs2);
    `checkd(obs, 1);
    `checkd(obs2, 0);
    c = 1'b1;
    obs = 0;
    obs2 = 0;
    C::condLarge(c, 1'b1);
    `checkd(obs, 1);
    `checkd(obs2, 0);
    `checkd(pad, 110);
    o = new;
    ua = '{0, 0, 4, 0};
    o.elemMethod(ua);
    `checkd(obs, 4);
    `checkd(obs2, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
