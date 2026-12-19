// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A function that updates an object through a class handle (an argument or a local) or a
// variable of another module has a side effect, so its calls are evaluated even where the
// result does not matter (IEEE 1800-2023 11.3.5)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Ctr;
  int n;
  int arr[4];
endclass

// Non-virtual methods, one writing through a handle argument and one pure
class Util;
  function int wr(Ctr c, int v);
    c.n++;
    return v;
  endfunction
  function int rd(int v);
    return v + 1;
  endfunction
  function int wr0(Ctr c, int v);
    return wr(c, v) * 0;
  endfunction
endclass

module sub;
  int cnt;
endmodule

module t;
  sub u ();
  Ctr h;
  Util ut;
  int r;
  int x;
  int b;
  logic [7:0] r8;
  logic [7:0] x8;
  int unused_r;
  wire [31:0] z = 0;

  function automatic int fc(Ctr c, input int v);
    c.n++;
    return v;
  endfunction

  function automatic logic [7:0] fc8(Ctr c, input logic [7:0] v);
    c.n++;
    return v;
  endfunction

  function automatic int fa(Ctr c, input int v);
    c.arr[1]++;
    return v;
  endfunction

  function automatic int fl(input int v);
    Ctr c;
    c = h;
    c.n++;
    return v;
  endfunction

  function automatic int fn(Ctr c, input int v);
    return fc(c, v);
  endfunction

  function automatic int fx(input int v);
    u.cnt++;
    return v;
  endfunction

  function automatic int fc0(Ctr c, input int v);
    return fc(c, v) * 0;
  endfunction

  task automatic tc0(Ctr c);
    int q;
    q = fc(c, 1) & 0;
  endtask

  // Reads through the handle only, so it stays pure and its calls may be folded
  function automatic int fp(Ctr c, input int v);
    return c.n + v;
  endfunction

  initial begin
    h = new;
    x = 5;
    x8 = 8'h5a;
    b = 0;
    r = fc(h, x) * 0;
    `checkd(h.n, 1);
    r = fc(h, x) & 0;
    `checkd(h.n, 2);
    r = (fc(h, x) == fc(h, x)) ? 1 : 0;
    `checkd(r, 1);
    `checkd(h.n, 4);
    r = fc(h, x) - fc(h, x);
    `checkd(h.n, 6);
    r = (fc(h, x) != 0) ? 7 : 7;
    `checkd(h.n, 7);
    r = 32'((fc(h, x) != 0) && 0);
    `checkd(h.n, 8);
    r = 32'(0 && (fc(h, x) != 0));
    `checkd(h.n, 8);
    r = (b != 0) ? fc(h, x) : 3;
    `checkd(h.n, 8);
    r8 = ((fc8(h, x8) << 8) | x8) & 8'hff;
    `checkd(r8, 8'h5a);
    `checkd(h.n, 9);
    r = fn(h, x) * 0;
    `checkd(h.n, 10);
    r = fl(x) * 0;
    `checkd(h.n, 11);
    unused_r = fc(h, x);
    `checkd(h.n, 12);
    r = fa(h, x) * 0;
    `checkd(h.arr[1], 1);
    r = fx(x) * 0;
    `checkd(u.cnt, 1);
    r = fp(h, x) * 0;
    `checkd(r, 0);
    ut = new;
    r = ut.wr(h, x) * 0;
    `checkd(h.n, 13);
    r = ut.rd(x) * 0;
    `checkd(r, 0);
    r = ut.wr0(h, x);
    `checkd(h.n, 14);
    r = fc0(h, x);
    `checkd(h.n, 15);
    tc0(h);
    `checkd(h.n, 16);
    if (fc(h, x) == fc(h, x)) r = 1;
    `checkd(h.n, 18);
    case (fc(h, x) * 0)
      0: r = 2;
      default: r = 3;
    endcase
    `checkd(r, 2);
    `checkd(h.n, 19);
    #1;
    r = fc(h, x) * z;
    `checkd(h.n, 20);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
