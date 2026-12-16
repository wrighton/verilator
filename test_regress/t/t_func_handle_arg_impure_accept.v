// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A function writing through a class handle or a hierarchical reference is kept from being
// optimized away, but is accepted where impure code is rejected, and evaluated where a value
// must be constant, as before: in a tolerance range, in the index of a select a forced port's
// value passes through, in a sampled value function or a property local variable assignment,
// in a stream slice width, in a parameter or a generate condition, and in the step of a wide
// enum method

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

// The value of a forced inout port passes through a select whose index calls the function
module fsel (
    inout wire [3:0] io,
    output wire o
);
  Ctr h = new;
  function automatic int hw(Ctr c, int v);
    c.n++;
    return v;
  endfunction
  assign o = io[hw(h, 1)];
endmodule

module fpass (
    input wire i,
    output wire o
);
  assign o = i;
endmodule

module t;
  sub u ();
  Ctr h;
  Ctr hp = new;
  int x;
  int r;
  wire [3:0] n;
  wire o1;
  wire x2;
  wire o2;

  function automatic int fh(Ctr c, int v);
    c.n++;
    return v + 10;
  endfunction

  function automatic int fx(int v);
    u.cnt++;
    return v + 10;
  endfunction

  function automatic int hw2(Ctr c, int v);
    c.n++;
    return v;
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

  assign n = 4'b0010;
  fsel s (
      .io(n),
      .o(o1)
  );
  // An instance whose forced port reads a select whose index calls the function
  assign x2 = n[hw2(hp, 1)];
  fpass p (
      .i(x2),
      .o(o2)
  );

  bit clk;
  int cyc;
  int past_passes;
  Ctr g = new;
  initial repeat (12) #5 clk = !clk;
  always @(posedge clk) cyc <= cyc + 1;
  assert property (@(posedge clk) ##1 ($past(fh(g, cyc)) == cyc + 9)) past_passes++;
  int lv_passes;
  Ctr gl = new;
  // verilog_format: off  // verible splits a sequence match item over lines
  property p_local;
    int v;
    @(posedge clk) (1, v = fh(gl, cyc)) |-> ##1 (v == cyc + 9);
  endproperty
  // verilog_format: on
  assert property (p_local) lv_passes++;

  task automatic check(string what, int got, int exp);
    if (got != exp) $fatal(1, "%s: got %0d exp %0d", what, got, exp);
  endtask

  initial begin
    int q[$];
    bit [63:0] sl;
    wide_e e;
    Ctr hs;
    h = new;
    hs = new;
    x = 13;
    // verilog_format: off  // verible does not support tolerance ranges or stream slices
    r = 32'((x + 12) inside {[fh(h, x) +/- 2]});
    check("tolerance handle hit", r, 1);
    r = 32'((x + 13) inside {[fh(h, x) +/- 2]});
    check("tolerance handle miss", r, 0);
    r = 32'((x + 12) inside {[fx(x) +/- 2]});
    check("tolerance xref hit", r, 1);
    q = '{1, 2, 3, 4, 5, 6, 7, 8};
    sl = {>>{q with [3 -: hw2(hs, 2)]}};
    check("stream slice", 32'(sl == {32'd3, 32'd4}), 1);
    // verilog_format: on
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
    #1;
    check("select before", 32'(o1), 1);
    check("pass before", 32'(o2), 1);
    force s.io = 4'b0100;
    force p.i = 1'b0;
    #1;
    check("select forced", 32'(o1), 0);
    check("pass forced", 32'(o2), 0);
    release s.io;
    release p.i;
    #1;
    check("select released", 32'(o1), 1);
    check("pass released", 32'(o2), 1);
    repeat (4) @(negedge clk);
    check("past passes", 32'(past_passes != 0), 1);
    check("local variable passes", 32'(lv_passes != 0), 1);
    $info("PASSED");
  end
endmodule
