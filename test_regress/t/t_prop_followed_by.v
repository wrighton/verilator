// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  integer cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0];
  wire b = crc[1];
  wire c = crc[9];
  wire wide = crc[2] | crc[3] | crc[4] | crc[5] | crc[6];

  integer ovl_f = 0;
  integer novl_f = 0;
  integer impl_f = 0;
  integer nimp_f = 0;
  integer wide_f = 0;
  integer action_hits = 0;
  integer novb_p = 0, novb_f = 0, nnovb_p = 0, nnovb_f = 0;
  integer novs_pt = 0, novs_ft = 0, nnovs_pt = 0, nnovs_ft = 0;
  integer cov_ovb = 0, cov_novs_t = 0;
  integer nnab_p = 0, nnab_f = 0, nab_p = 0, nab_f = 0, anb_p = 0, anb_f = 0;
  bit novs_p, novs_f, nnovs_p, nnovs_f, cov_novs;

  // Smoke: trivially-true forms must compile and never fail.
  assert property (@(posedge clk) 1'b1 #-# 1'b1);
  assert property (@(posedge clk) 1'b1 #-# 1'b1) action_hits++;
  assert property (@(posedge clk) 0 |-> (0 #-# 0));
  assert property (@(posedge clk) 0 |-> (0 #=# 0));

  // Duality: #-# / #=# non-vacuously fail on antecedent miss; |-> / |=> vacuously
  // pass. Counters expose the asymmetry: ovl / novl include both antecedent-miss
  // and consequent-miss; impl / nimp count consequent-miss only.
  assert property (@(posedge clk) a #-# b)
  else ovl_f = ovl_f + 1;
  assert property (@(posedge clk) a #=# b)
  else novl_f = novl_f + 1;
  assert property (@(posedge clk) a |-> b)
  else impl_f = impl_f + 1;
  assert property (@(posedge clk) a |=> b)
  else nimp_f = nimp_f + 1;

  // A negated consequent: an antecedent miss still fails (IEEE 1800-2023 16.12.9)
  assert property (@(posedge clk) a #-# !c) novb_p++;
  else novb_f++;
  assert property (@(posedge clk) a #=# !c) nnovb_p++;
  else nnovb_f++;
  // Converging attempts may share one action, so count the ticks with each action
  assert property (@(posedge clk) a #-# not (c ##1 wide)) novs_p = 1;
  else novs_f = 1;
  assert property (@(posedge clk) a #=# not (c ##1 wide)) nnovs_p = 1;
  else nnovs_f = 1;
  // Negated operands, the antecedent's miss failing as any other
  assert property (@(posedge clk) (!a) #=# (!a)) nnab_p++;
  else nnab_f++;
  assert property (@(posedge clk) (!a) #-# (!a)) nab_p++;
  else nab_f++;
  assert property (@(posedge clk) a #=# !b) anb_p++;
  else anb_f++;
  cover property (@(posedge clk) a #-# c) cov_ovb++;
  cover property (@(posedge clk) a #-# not (c ##1 wide)) cov_novs = 1;
  always @(negedge clk) begin
    cov_novs_t += int'(cov_novs);
    cov_novs = 0;
    novs_pt += int'(novs_p);
    novs_ft += int'(novs_f);
    nnovs_pt += int'(nnovs_p);
    nnovs_ft += int'(nnovs_f);
    {novs_p, novs_f, nnovs_p, nnovs_f} = '0;
  end

  // Antecedent-implies-self consequent: never fails on any cycle.
  assert property (@(posedge clk) wide |-> (wide #-# wide))
  else wide_f = wide_f + 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 32) begin
      // ovl/novl deltas vs Verilator are 1-cycle preponed-sampling differences.
      $display("ovl=%0d novl=%0d impl=%0d nimp=%0d wide=%0d", ovl_f, novl_f, impl_f, nimp_f,
               wide_f);
      `checkd(ovl_f, 28);  // One other sim: 5
      `checkd(novl_f, 19);
      `checkd(impl_f, 9);
      `checkd(nimp_f, 0);
      `checkd(wide_f, 0);
      `checkd(novb_p, 8);
      `checkd(novb_f, 24);
      `checkd(nnovb_p, 9);
      `checkd(nnovb_f, 22);
      `checkd(novs_pt, 9);
      `checkd(novs_ft, 21);
      `checkd(nnovs_pt, 9);
      `checkd(nnovs_ft, 20);
      `checkd(nnab_p, 10);
      `checkd(nnab_f, 22);
      `checkd(nab_p, 19);
      `checkd(nab_f, 13);
      `checkd(anb_p, 0);
      `checkd(anb_f, 31);
      `checkd(cov_ovb, 5);
      `checkd(cov_novs_t, 9);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
