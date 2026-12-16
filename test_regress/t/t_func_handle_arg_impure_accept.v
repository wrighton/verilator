// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A function writing through a class handle or a hierarchical reference is kept from being
// optimized away, but is accepted where impure code is rejected, as before: in a tolerance
// range, and in the index of a select a forced port's value passes through

class Ctr;
  int n;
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

  task automatic check(string what, int got, int exp);
    if (got != exp) $fatal(1, "%s: got %0d exp %0d", what, got, exp);
  endtask

  initial begin
    h = new;
    x = 13;
    // verilog_format: off  // verible does not support tolerance ranges
    r = 32'((x + 12) inside {[fh(h, x) +/- 2]});
    check("tolerance handle hit", r, 1);
    r = 32'((x + 13) inside {[fh(h, x) +/- 2]});
    check("tolerance handle miss", r, 0);
    r = 32'((x + 12) inside {[fx(x) +/- 2]});
    check("tolerance xref hit", r, 1);
    // verilog_format: on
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
    $info("PASSED");
  end
endmodule
