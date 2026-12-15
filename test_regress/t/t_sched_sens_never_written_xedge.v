// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// With --x-initial-edge, the transition from X at time 0 of variables never written is an edge

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  logic clk = 0;
  logic en = 1;
  logic x_neg;
  logic x_pos;
  logic x_iff;
  logic [3:0] x_change;
  logic x_mixed;
  int n_neg = 0;
  int n_pos = 0;
  int n_iff = 0;
  int n_change = 0;
  int n_mixed = 0;
  always @(negedge x_neg) n_neg++;
  always @(posedge x_pos) n_pos++;
  always @(negedge x_iff iff en) n_iff++;
  always @(x_change) n_change++;
  always @(posedge clk or negedge x_mixed) n_mixed++;
  logic x_draw;
  int n_draw = 0;
  // verilator lint_off SIDEEFFECT
  always @(negedge x_draw iff ($urandom_range(1) == 1)) n_draw++;
  // verilator lint_on SIDEEFFECT
  // Never written, with qualifiers with side effects on the edge --x-initial-edge does not make
  logic x_pop;
  int q_pop[$] = '{1, 0};
  int n_pop = 0;
  logic x_inject;
  int injected = 0;
  int n_inject = 0;
  logic x_fmt;
  int q_fmt[$] = '{1, 0};
  int n_fmt = 0;
  logic x_ff;
  int q_ff[$] = '{1, 0};
  int n_ff = 0;
  logic x_cb;
  int q_cb[$] = '{1, 0};
  int n_cb = 0;
  // verilator lint_off SIDEEFFECT
  always @(posedge x_pop iff (q_pop.pop_front() == 1)) n_pop++;
  always @(posedge x_inject iff $value$plusargs("X_INJECT=%d", injected)) n_inject++;
  always @(posedge x_fmt iff ($sformatf("%0d", q_fmt.pop_front()) == "1")) n_fmt++;
  always_ff @(posedge x_ff iff (q_ff.pop_front() == 1)) n_ff <= n_ff + 1;
  clocking cb_x @(posedge x_cb iff (q_cb.pop_front() == 1));
  endclocking
  // verilator lint_on SIDEEFFECT
  initial
    forever begin
      @(cb_x);
      n_cb++;
    end

  initial begin
    #1;
    `checkd(n_neg, 1);
    `checkd(n_pos, 0);
    `checkd(n_iff, 1);
    `checkd(n_change, 1);
    `checkd(n_mixed, 1);
    if (n_draw > 1) `stop;
    `checkd(q_pop.size(), 2);
    `checkd(n_pop, 0);
    `checkd(injected, 0);
    `checkd(n_inject, 0);
    `checkd(q_fmt.size(), 2);
    `checkd(n_fmt, 0);
    `checkd(q_ff.size(), 2);
    `checkd(n_ff, 0);
    `checkd(q_cb.size(), 2);
    `checkd(n_cb, 0);
    clk = 1;
    #1;
    `checkd(n_neg, 1);
    `checkd(n_mixed, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
