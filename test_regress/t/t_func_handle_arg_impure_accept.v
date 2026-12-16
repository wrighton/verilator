// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A function writing through a class handle or a hierarchical reference is kept from being
// optimized away, but is accepted where impure code is rejected, and evaluated where a value
// must be constant, as before: in a sampled value function, whose operand is copied, in a
// parameter or a generate condition, and in the step of a wide enum method

class Ctr;
  int n;
  // Constant function writing through a handle only for a negative value
  static function int fs(int v);
    Ctr c;
    if (v < 0) c.n++;
    return v;
  endfunction
endclass

module sub;
  int cnt;
endmodule

module t;
  sub u ();
  Ctr g = new;
  bit clk;
  int cyc;
  int past_passes;
  int xpast_passes;

  function automatic int fh(Ctr c, int v);
    c.n++;
    return v + 10;
  endfunction

  function automatic int fx(int v);
    u.cnt++;
    return v + 10;
  endfunction

  // Functions with a write that is not executed
  function automatic int fd(int v);
    Ctr c;
    if (v < 0) c.n++;
    return v;
  endfunction

  function automatic int unsigned fdx(int unsigned v);
    if (v > 100) u.cnt++;
    return v;
  endfunction

  localparam bit P_IN = fd(5) inside {5, 6};
  localparam bit P_OUT = fd(5) inside {10, 11};
  localparam bit P_STATIC = Ctr::fs(5) inside {5, 6};
  if (fd(2) inside {2, 3}) begin : gen_if
    localparam int G = 5;
  end
  else begin : gen_if
    localparam int G = 6;
  end
  for (genvar i = 0; i < ((fd(2) inside {2, 3}) ? 2 : 1); i++) begin : gen_for
    localparam int G = i;
  end

  typedef enum logic [69:0] {
    E_A = 70'h1,
    E_B = 70'h2,
    E_C = 70'h4
  } wide_e;

  initial repeat (12) #5 clk = !clk;
  always @(posedge clk) cyc <= cyc + 1;
  assert property (@(posedge clk) ##1 ($past(fh(g, cyc)) == cyc + 9)) past_passes++;
  assert property (@(posedge clk) ##1 ($past(fx(cyc)) == cyc + 9)) xpast_passes++;

  task automatic check(string what, int got, int exp);
    if (got != exp) $fatal(1, "%s: got %0d exp %0d", what, got, exp);
  endtask

  initial begin
    wide_e e;
    check("parameter inside", 32'(P_IN), 1);
    check("parameter not inside", 32'(P_OUT), 0);
    check("parameter static method", 32'(P_STATIC), 1);
    check("generate if", gen_if.G, 5);
    check("generate for", gen_for[1].G, 1);
    e = E_C;
    e = e.prev(fdx(1));
    check("wide enum prev", 32'(e == E_B), 1);
    e = E_A;
    e = e.next(fd(2));
    check("wide enum next", 32'(e == E_C), 1);
    repeat (4) @(negedge clk);
    check("past passes", 32'(past_passes != 0), 1);
    check("xref past passes", 32'(xpast_passes != 0), 1);
    $info("PASSED");
  end
endmodule
