// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// As t_opt_loop_cover_copy, with several copies in one process. The process is checked once, and
// removing one copy doesn't keep another.
module t;
  logic [70:0] d = 71'h5a_12345678_9abcdef0;
  logic [70:0] q = 0;
  logic en = 0;

  // Removed, all three, though the loops read what they wrote
  logic [70:0] a;
  logic [70:0] b;
  logic [70:0] c;
  logic [70:0] a_read;
  logic [70:0] b_read;
  always_comb begin
    a_read = 0;
    b_read = 0;
    a = q;
    for (int i = 0; i < 71; ++i) begin
      a[i] = d[i];
      a_read[i] = a[i];
    end
    b = q + 1;
    for (int i = 0; i < 71; ++i) begin
      b[i] = ~d[i];
      b_read[i] = b[i];
    end
    c = q + 2;
    for (int i = 0; i < 71; ++i) c[i] = d[70-i];
  end

  // Removed: the variable read last is assigned before the branch too
  logic [70:0] e;
  logic [70:0] value;
  logic [70:0] value_read;
  always_comb begin
    value = d;
    e = q;
    for (int i = 0; i < 71; ++i) e[i] = d[i];
    if (en) begin
      value = ~d;
    end
    value_read = value;
  end

  // Kept, both: the process reads what only some runs assign
  logic [70:0] f;
  logic [70:0] g;
  logic [70:0] some;
  logic [70:0] some_read;
  always_comb begin
    f = q;
    for (int i = 0; i < 71; ++i) f[i] = d[i];
    g = q;
    for (int i = 0; i < 71; ++i) g[i] = ~d[i];
    if (en) begin
      some = d;
    end
    some_read = some;
  end

  logic [70:0] reversed;
  always_comb begin
    /*verilator unroll_disable*/
    for (int i = 0; i < 71; ++i) reversed[i] = d[70-i];
  end

  initial begin
    for (int n = 0; n < 6; ++n) begin
      #1;
      q = q + 5;
      #1;
      d = {d[69:0], ~d[70]};
      en = ~n[0];
      #1;
      `checkh(a, d);
      `checkh(a_read, d);
      `checkh(b, ~d);
      `checkh(b_read, ~d);
      `checkh(c, reversed);
      `checkh(e, d);
      `checkh(value_read, en ? ~d : d);
      `checkh(f, d);
      `checkh(g, ~d);
      if (en) `checkh(some_read, d);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
