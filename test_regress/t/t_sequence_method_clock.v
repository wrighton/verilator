// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A sequence method of an unclocked sequence takes the clock of its context, as a sampled value
// function does (IEEE 1800-2023 16.13.6, 16.9.3)

module sub (
  input clk,
  input logic a,
  input logic b,
  input logic c
);
  default clocking @(posedge clk);
  endclocking
  sequence s_dflt;
    a ##1 b;
  endsequence
  // No clock in the context, so the default clocking
  int n_wait = 0;
  initial forever begin
    wait (s_dflt.triggered);
    ++n_wait;
    @(posedge clk);
  end
  // An unclocked property, so the default clocking
  int n_prop = 0, ref_prop = 0;
  property p_dflt;
    c |-> s_dflt.triggered;
  endproperty
  assert property (p_dflt)
  else ++n_prop;
  assert property (c |-> $past(a) && b)
  else ++ref_prop;
  // An unclocked property instanced under a clock other than the default clocking
  int n_neg = 0, ref_neg = 0;
  property p_neg;
    c |-> s_dflt.triggered;
  endproperty
  assert property (@(negedge clk) p_neg)
  else ++n_neg;
  assert property (@(negedge clk) c |-> $past(a) && b)
  else ++ref_neg;
endmodule

module t (
  input clk
);
  int unsigned crc = 32'h1;
  int cyc = 0;
  logic a = 0, b = 0, c = 0, clk2 = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    a <= crc[0];
    b <= crc[5];
    c <= crc[9];
    if (cyc == 99) $finish;
  end
  always @(negedge clk) clk2 <= (cyc % 3 == 0);

  sequence s;
    a ##1 b;
  endsequence
  sequence s_args(x, y);
    x ##1 y;
  endsequence

  // The clock of the assertion
  int n_cons = 0, ref_cons = 0;
  assert property (@(posedge clk) c |-> s.triggered)
  else ++n_cons;
  assert property (@(posedge clk) c |-> $past(a) && b)
  else ++ref_cons;

  int n_ante = 0, ref_ante = 0;
  assert property (@(posedge clk) s_args(a, b).triggered |-> c)
  else ++n_ante;
  assert property (@(posedge clk) $past(a) && b |-> c)
  else ++ref_ante;

  // The same sequence on another clock gets its own end points
  int n_clk2 = 0, ref_clk2 = 0;
  assert property (@(posedge clk2) c |-> s.triggered)
  else ++n_clk2;
  assert property (@(posedge clk2) c |-> $past(a) && b)
  else ++ref_clk2;

  // The clocking event of a property declaration
  int n_decl = 0;
  property p_clk2;
    @(posedge clk2) c |-> s.triggered;
  endproperty
  assert property (p_clk2)
  else ++n_decl;

  // The clocking event of a sequence declaration
  int n_seq_decl = 0, ref_seq_decl = 0;
  sequence s_on_clk;
    @(posedge clk) c ##1 s.triggered;
  endsequence
  cover property (s_on_clk) ++n_seq_decl;
  cover property (@(posedge clk) c ##1 $past(a) && b) ++ref_seq_decl;

  // An unclocked property instanced under two clocks, each the clock of its instance
  int n_inst_clk = 0, n_inst_clk2 = 0;
  property p_unclocked;
    c |-> s.triggered;
  endproperty
  assert property (@(posedge clk) p_unclocked)
  else ++n_inst_clk;
  assert property (@(posedge clk2) p_unclocked)
  else ++n_inst_clk2;

  // An unclocked sequence instanced under a clock
  int n_inst_seq = 0;
  sequence s_unclocked;
    c ##1 s.triggered;
  endsequence
  cover property (@(posedge clk) s_unclocked) ++n_inst_seq;

  // 'matched' in an unclocked property instanced under a clock
  int n_inst_matched = 0;
  property p_unclocked_matched;
    c |-> s.matched;
  endproperty
  assert property (@(posedge clk) p_unclocked_matched)
  else ++n_inst_matched;

  // 'matched' on the inferred clock holds one tick after the end point (IEEE 1800-2023 F.6.1)
  int n_matched = 0, ref_matched = 0;
  assert property (@(posedge clk) c |-> s.matched)
  else ++n_matched;
  assert property (@(posedge clk) c |-> $past(a, 2) && $past(b))
  else ++ref_matched;

  // The clock inferred for the procedure; the read sees the end point in its time step, the known
  // limit of 'triggered' on the clock of the sequence
  int n_proc = 0, ref_proc = 0;
  logic prev_a = 0;
  always @(posedge clk) begin
    if (s.triggered) ++n_proc;
    if (prev_a && b) ++ref_proc;
    prev_a = a;
  end

  sub u_sub (.*);

  // Counts read in final (Postponed) to avoid same-timestep races.
  final begin
    `checkd(n_cons, ref_cons);
    `checkd(n_ante, ref_ante);
    `checkd(n_clk2, ref_clk2);
    `checkd(n_decl, ref_clk2);
    `checkd(n_seq_decl, ref_seq_decl);
    `checkd(n_inst_clk, ref_cons);
    `checkd(n_inst_clk2, ref_clk2);
    `checkd(n_inst_seq, ref_seq_decl);
    `checkd(n_inst_matched, ref_matched);
    `checkd(u_sub.n_neg, u_sub.ref_neg);
    `checkd(n_matched, ref_matched);
    `checkd(n_proc, ref_proc);
    `checkd(u_sub.n_wait, ref_proc);
    `checkd(u_sub.n_prop, u_sub.ref_prop);
    $write("*-* All Finished *-*\n");
  end
endmodule
