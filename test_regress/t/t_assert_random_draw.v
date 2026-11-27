// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Random draws in sequences and properties, sampled value functions of a draw also in
// procedural if and case statements, and draws in the iff condition of an event control,
// compile without a side effect warning

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit a = 0;
  always @(posedge clk) begin
    a <= ~a;
    cyc <= cyc + 1;
  end
  int n_cover = 0;
  int n_rose = 0;
  int n_rose_cons = 0;
  int n_past = 0;
  int n_seq = 0;
  int n_next = 0;
  int n_bare = 0;
  cover property (@(posedge clk) ($urandom % 2 == 1) ##1 a) ++n_cover;
  cover property (@(posedge clk) $rose($urandom % 2 == 1)) ++n_rose;
  assert property (@(posedge clk) a |-> $rose($urandom % 2 == 1) || 1) ++n_rose_cons;
  cover property (@(posedge clk) $past($urandom % 2 == 1)) ++n_past;
  cover property (@(posedge clk) ($urandom % 2 == 1) ##1 a) ++n_seq;
  assert property (@(posedge clk) a |=> ($urandom % 2 == 1) || 1) ++n_next;
  cover property (@(posedge clk) $urandom % 2 == 1) ++n_bare;
  int n_if_rose = 0;
  int n_if_past = 0;
  int n_case_stable = 0;
  int n_iff = 0;
  always @(posedge clk iff ($urandom % 2 == 1)) ++n_iff;
  always @(posedge clk) begin
    if ($rose($urandom % 2 == 1)) ++n_if_rose;
    if (cyc > 0) n_if_past += int'($past($urandom % 4 == 1));
    case ($stable($urandom % 2 == 1))
      1'b1: ++n_case_stable;
      default: ;
    endcase
  end
  always @(posedge clk) begin
    if (cyc == 200) begin
      // About half of the attempts of each succeed, as each copy draws its own value
      if (n_cover < 20 || n_cover > 80) $fatal(1, "n_cover=%0d", n_cover);
      if (n_rose < 20 || n_rose > 80) $fatal(1, "n_rose=%0d", n_rose);
      if (n_rose_cons < 80) $fatal(1, "n_rose_cons=%0d", n_rose_cons);
      if (n_past < 60 || n_past > 140) $fatal(1, "n_past=%0d", n_past);
      if (n_seq < 20 || n_seq > 80) $fatal(1, "n_seq=%0d", n_seq);
      if (n_next < 80) $fatal(1, "n_next=%0d", n_next);
      if (n_bare < 60 || n_bare > 140) $fatal(1, "n_bare=%0d", n_bare);
      if (n_if_rose < 20 || n_if_rose > 80) $fatal(1, "n_if_rose=%0d", n_if_rose);
      if (n_if_past < 20 || n_if_past > 80) $fatal(1, "n_if_past=%0d", n_if_past);
      if (n_case_stable < 60 || n_case_stable > 140) $fatal(1, "n_case_stable=%0d", n_case_stable);
      if (n_iff < 60 || n_iff > 140) $fatal(1, "n_iff=%0d", n_iff);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
