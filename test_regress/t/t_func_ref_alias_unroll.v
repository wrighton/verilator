// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A write through an argument passed by reference changes what it aliases, also in a loop
// that is unrolled (IEEE 1800-2023 13.5.2)
module t (
    output logic [6:0] o
);
  logic [6:0] g;
  logic [6:0] obs;
  logic [6:0] obs2;
  logic [6:0] lv;
  logic [6:0] vec;
  int cnt;
  class C;
    static logic [6:0] s0;
    // Two arguments aliasing the same variable
    static function void two(ref logic [6:0] a0, ref logic [6:0] a1);
      for (int k = 0; k < 1; k++) begin
        a0 = 7'h65;
        a1 = a1 + 7'h3f;
        obs = a0;
      end
    endfunction
    // An argument aliasing a variable also accessed by name
    static function void named(ref logic [6:0] a0);
      for (int k = 0; k < 2; k++) begin
        s0 = 7'h5;
        a0 = a0 + 7'h1;
        obs2 = s0;
      end
    endfunction
    // A write of a select through an argument
    static function void sel(ref logic [6:0] a0, ref logic [6:0] a1);
      for (int k = 0; k < 1; k++) begin
        a0 = 7'h10;
        a1[0] = 1'b1;
        obs = a0;
      end
    endfunction
    // An argument assigned before the loop
    static function void pre(ref logic [6:0] a0, ref logic [6:0] a1);
      a0 = 7'h10;
      for (int k = 0; k < 1; k++) begin
        a1 = 7'h22;
        obs = a0;
      end
    endfunction
    // A variable written by name, then through an argument, before the loop
    static function void prename(ref logic [6:0] a0);
      s0 = 7'h5;
      a0 = 7'h9;
      for (int k = 0; k < 1; k++) obs = s0;
    endfunction
    // The same in the bound of the loop
    static function void bound(ref logic [6:0] a0);
      s0 = 7'h5;
      a0 = 7'h1;
      cnt = 0;
      for (int k = 0; k < s0; k++) cnt = cnt + 1;
    endfunction
    // The same in the loop variable
    static function void loopvar(ref logic [6:0] a0);
      cnt = 0;
      lv = 7'h0;
      a0 = 7'h2;
      for (; lv < 7'h3; lv++) cnt = cnt + 1;
    endfunction
    // The same in a count of set bits
    static function void bits(ref logic [6:0] a0);
      s0 = 7'h0;
      a0 = 7'h8;
      for (int k = 0; k < 7; k++) if (vec[k]) s0 = s0 + 7'h1;
    endfunction
    // An output or inout argument is copied out on return, so aliases nothing in the call
    // (IEEE 1800-2023 13.5.1)
    static function void out(output logic [6:0] o);
      s0 = 7'h5;
      for (int k = 0; k < 1; k++) begin
        o = 7'h9;
        obs = s0;
      end
    endfunction
    static function void inout_(inout logic [6:0] o);
      s0 = 7'h5;
      for (int k = 0; k < 1; k++) begin
        o = o + 7'h1;
        obs = s0;
      end
    endfunction
    // A ref argument of another width aliases none of them, so the loops are still unrolled
    static int n;
    static function void width(ref bit r);
      n = 3;
      r = 1'b1;
      cnt = 0;
      for (int k = 0; k < n; k++) cnt = cnt + 1;
      for (n = 0; n < 2; n++) begin
        r = 1'b0;
        cnt = cnt + 1;
      end
    endfunction
  endclass
  bit flag;
  // A write of a port, not an argument, keeps what is known of others
  always_comb begin
    o = 0;
    for (int n = 0; n < 2; ++n) o = o + 1;
  end
  initial begin
    g = 1;
    C::two(g, g);
    `checkh(obs, 7'h24);
    `checkh(g, 7'h24);
    C::s0 = 1;
    C::two(C::s0, C::s0);
    `checkh(obs, 7'h24);
    `checkh(C::s0, 7'h24);
    C::named(C::s0);
    `checkh(obs2, 7'h6);
    `checkh(C::s0, 7'h6);
    C::sel(g, g);
    `checkh(obs, 7'h11);
    C::pre(g, g);
    `checkh(obs, 7'h22);
    C::prename(C::s0);
    `checkh(obs, 7'h9);
    C::bound(C::s0);
    `checkh(cnt, 1);
    C::loopvar(lv);
    `checkh(cnt, 1);
    vec = 7'b0010011;
    C::bits(C::s0);
    `checkh(C::s0, 7'hb);
    C::out(C::s0);
    `checkh(obs, 7'h5);
    `checkh(C::s0, 7'h9);
    C::inout_(C::s0);
    `checkh(obs, 7'h5);
    `checkh(C::s0, 7'ha);
    C::width(flag);
    `checkh(cnt, 5);
    `checkh(C::n, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
