// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A function that updates an object through a class handle (an argument or a local) or a
// variable of another module has a side effect, so its calls are evaluated even where the
// result does not matter (IEEE 1800-2023 11.3.5)

class Ctr;
  int n;
  int arr[4];
endclass

module sub;
  int cnt;
endmodule

module t;
  sub u ();
  Ctr h;
  int r;
  int x;
  int b;
  logic [7:0] y;
  logic [7:0] a;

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

  // Reads through the handle only, so it stays pure and its calls may be folded
  function automatic int fp(Ctr c, input int v);
    return c.n + v;
  endfunction

  task automatic check(string what, int got, int exp);
    if (got != exp) $fatal(1, "%s: got %0d exp %0d", what, got, exp);
  endtask

  initial begin
    h = new;
    x = 5;
    a = 8'ha5;
    b = 0;
    r = fc(h, x) * 0;
    check("mul0", h.n, 1);
    r = fc(h, x) & 0;
    check("and0", h.n, 2);
    r = (fc(h, x) == fc(h, x)) ? 1 : 0;
    check("eq r", r, 1);
    check("eq", h.n, 4);
    r = fc(h, x) - fc(h, x);
    check("sub", h.n, 6);
    r = (fc(h, x) != 0) ? 7 : 7;
    check("cond", h.n, 7);
    r = 32'((fc(h, x) != 0) && 0);
    check("land", h.n, 8);
    r = 32'(0 && (fc(h, x) != 0));
    check("land short", h.n, 8);
    r = (b != 0) ? fc(h, x) : 3;
    check("cond arm", h.n, 8);
    y = 8'(((16'(fc8(h, a)) << 8) | 16'(x)) & 16'h00ff);
    check("masked or y", 32'(y), 5);
    check("masked or", h.n, 9);
    r = fn(h, x) * 0;
    check("nested", h.n, 10);
    r = fl(x) * 0;
    check("local", h.n, 11);
    r = fa(h, x) * 0;
    check("element", h.arr[1], 1);
    r = fx(x) * 0;
    check("xref", u.cnt, 1);
    r = fp(h, x) * 0;
    check("pure", r, 0);
    $info("PASSED");
  end
endmodule
