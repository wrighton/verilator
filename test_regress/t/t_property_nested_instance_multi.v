// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int cyc;
  reg [63:0] crc;

  // Non-adjacent CRC bits to avoid LFSR shift correlation
  wire a = crc[0];
  wire b = crc[4];
  wire c = crc[8];

  property p_b;
    b;
  endproperty

  // Test 16-30: multi-cycle bodies of nested instances, each vs its inline body
  int count_fail16 = 0;
  int count_fail17 = 0;
  int count_fail18 = 0;
  int count_fail19 = 0;
  int count_fail20 = 0;
  int count_fail21 = 0;
  int count_fail22 = 0;
  int count_fail23 = 0;
  int count_fail24 = 0;
  int count_fail25 = 0;
  int count_fail26 = 0;
  int count_fail27 = 0;
  int count_fail28 = 0;
  int count_fail29 = 0;
  int count_fail30 = 0;

  // The passes of the property a cover of t_property_nested_instance counts too
  int count_pass_inline = 0;
  assert property (@(posedge clk) disable iff (cyc < 2) a |-> b)
    count_pass_inline <= count_pass_inline + 1;
  else;

  property p_seq;
    b ##1 c;
  endproperty

  sequence s_bc;
    b ##1 c;
  endsequence

  // Body is only a named sequence instance
  property p_sref;
    s_bc;
  endproperty

  property p_ovl(logic x, logic y);
    x |=> y;
  endproperty

  property p_rep;
    b [* 2];
  endproperty

  assert property (@(posedge clk) disable iff (cyc < 2) a |-> p_seq)
  else count_fail16 <= count_fail16 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) a |-> p_sref)
  else count_fail17 <= count_fail17 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) a |-> (b ##1 c))
  else count_fail18 <= count_fail18 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) not p_seq)
  else count_fail19 <= count_fail19 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) not (b ##1 c))
  else count_fail20 <= count_fail20 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) a |-> p_ovl(b, c))
  else count_fail21 <= count_fail21 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) a |-> (b |=> c))
  else count_fail22 <= count_fail22 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) c |-> p_rep)
  else count_fail23 <= count_fail23 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) c |-> b [* 2])
  else count_fail24 <= count_fail24 + 1;

  // Under property if and if/else
  assert property (@(posedge clk) disable iff (cyc < 2) if (a) p_seq)
  else count_fail25 <= count_fail25 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) if (a) (b ##1 c))
  else count_fail26 <= count_fail26 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) if (a) p_seq else p_b)
  else count_fail27 <= count_fail27 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) if (a) (b ##1 c) else b)
  else count_fail28 <= count_fail28 + 1;

  // Body is only an instance whose multi-cycle body uses a formal as a range bound
  property p_rng(r);
    a |-> ##[1:r] b;
  endproperty

  property p_rng_outer(r);
    p_rng(r);
  endproperty

  assert property (@(posedge clk) disable iff (cyc < 2) p_rng_outer(2))
  else count_fail29 <= count_fail29 + 1;

  assert property (@(posedge clk) disable iff (cyc < 2) a |-> ##[1:2] b)
  else count_fail30 <= count_fail30 + 1;

  // Test 29-32: the whole body of a clocked property is a property instance, directly
  // or through a chain, compared with the flat property and a reference model.
  // Sum of failing cycles checks when each failure is reported, not just how many.
  int fail_cycs29 = 0;
  int fail_cycs30 = 0;
  int fail_cycs31 = 0;
  int fail_cycs32 = 0;
  int ref_fail_cycs29 = 0;
  int ref_fail_cycs31 = 0;
  // Nonvacuous attempts do not overlap, so each cycle has at most one failure
  wire a4 = a & (cyc[1:0] == 0);

  property p_imp_seq;
    a4 |-> b ##1 c;
  endproperty

  property p_clk_seq;
    @(posedge clk) disable iff (cyc < 2) p_imp_seq;
  endproperty

  property p_imp_rep;
    @(posedge clk) disable iff (cyc < 2) a4 |=> b [* 2];
  endproperty

  property p_via_rep;
    p_imp_rep;
  endproperty

  property p_clk_via_rep;
    p_via_rep;
  endproperty

  assert property (p_clk_seq)
  else fail_cycs29 += cyc;

  assert property (@(posedge clk) disable iff (cyc < 2) a4 |-> b ##1 c)
  else fail_cycs30 += cyc;

  assert property (p_clk_via_rep)
  else fail_cycs31 += cyc;

  assert property (@(posedge clk) disable iff (cyc < 2) a4 |=> b [* 2])
  else fail_cycs32 += cyc;

  always @(posedge clk) begin
    if (cyc >= 2 && a4 && !b) ref_fail_cycs29 += cyc;
    if (cyc >= 3 && $past(a4) && $past(b) && !c) ref_fail_cycs29 += cyc;
    if (cyc >= 3 && $past(a4) && !b) ref_fail_cycs31 += cyc;
    if (cyc >= 4 && $past(a4, 2) && $past(b) && !b) ref_fail_cycs31 += cyc;
  end

  // Stimulus on negedge so properties sample stable values (see #7545)
  always @(negedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 0) begin
      crc <= 64'h5aef0c8d_d70a4497;
    end
    else if (cyc == 99) begin
      `checkh(crc, 64'hc77bb9b3784ea091);
      `checkd(count_pass_inline, 78);
      `checkd(count_fail16, 27);
      `checkd(count_fail17, 27);
      `checkd(count_fail18, 27);
      `checkd(count_fail19, 26);
      `checkd(count_fail20, 26);
      `checkd(count_fail21, 11);
      `checkd(count_fail22, 11);
      `checkd(count_fail23, 30);
      `checkd(count_fail24, 30);
      `checkd(count_fail25, 27);
      `checkd(count_fail26, 27);
      `checkd(count_fail27, 52);
      `checkd(count_fail28, 52);
      `checkd(count_fail29, 9);
      `checkd(count_fail30, 9);
      `checkd(ref_fail_cycs29, 438);
      `checkd(ref_fail_cycs31, 462);
      `checkd(fail_cycs29, ref_fail_cycs29);
      `checkd(fail_cycs30, ref_fail_cycs29);
      `checkd(fail_cycs31, ref_fail_cycs31);
      `checkd(fail_cycs32, ref_fail_cycs31);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
