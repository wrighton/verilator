// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  int cyc = 0;
  logic a_high = 1'b1;
  logic a_low = 1'b0;
  wire a_rand = crc[0];
  // Unsampled disable conditions (IEEE 1800-2023 16.12): rst_rand changes in the
  // NBA region of the assertion clock edge, rst_mid only between edges.
  wire rst_rand = crc[5];
  bit rst_mid;
  always @(negedge clk) rst_mid <= crc[5];

  // Per-assertion queues record the simulation cyc on each pass / else fire.
  // For "always [m:n] P" the action runs at cyc=K+n on success and at the
  // detected-violation cyc on failure -- both deterministic given the inputs.
  int high_bounded_pass_q[$];
  int high_degenerate_pass_q[$];
  int low_bounded_fail_q[$];
  int low_degenerate_fail_q[$];
  int rand_bounded_pass_q[$];
  int rand_bounded_fail_q[$];
  int disable_bounded_pass_q[$];
  int disable_bounded_fail_q[$];
  int mid_disable_bounded_pass_q[$];
  int mid_disable_bounded_fail_q[$];

  // Bare always (collapses to immediate P).
  assert property (@(posedge clk) always 1'b1);

  // A zero-lower-bound weak always remains temporal even though it starts at entry.
  assert property (@(posedge clk) (always[0: $] a_low) or 1'b1);
  assert property (@(posedge clk) 1'b1 or(always[0: $] a_low));
  // So does one under an operator its constant or parameter operands decide, which builds as
  // its value
  localparam int I = 2;
  localparam bit [3:0] W = 4'd3;
  localparam bit T = 1'b1;
  localparam bit F = 1'b0;
  int decided_passes = 0, decided_fails = 0;
  // verilator lint_off WIDTHTRUNC
  assert property (@(posedge clk) I or (always[0: $] a_low)) ++decided_passes;
  assert property (@(posedge clk) W or (always[0: $] a_low)) ++decided_passes;
  // verilator lint_on WIDTHTRUNC
  localparam bit [3:0] PV = 4'b0100;
  assert property (@(posedge clk) (T == 1) or (always[0: $] a_low)) ++decided_passes;
  assert property (@(posedge clk) (I != 0) or (always[0: $] a_low)) ++decided_passes;
  assert property (@(posedge clk) (I > 1) or (always[1: $] a_low)) ++decided_passes;
  assert property (@(posedge clk) PV[2] or (always[0: $] a_low)) ++decided_passes;
  assert property (@(posedge clk) (I == 2 ? 1'b1 : 1'b0) or (always[0: $] a_low))
    ++decided_passes;
  assert property (@(posedge clk) !F or (always[0: $] a_low)) ++decided_passes;
  function automatic bit is_one(int x);
    return x == 1;
  endfunction
  assert property (@(posedge clk) is_one(1) or (always[0: $] a_low)) ++decided_passes;
  assert property (@(posedge clk) (I == 2) or (a_high |-> always[0: $] a_low)) ++decided_passes;
  assert property (@(posedge clk) accept_on (1'b1) (always[0: $] a_low)) ++decided_passes;
  assert property (@(posedge clk) (1'b1 or always[0: $] a_low) or (always[0: $] a_low))
    ++decided_passes;
  assert property (@(posedge clk) F and (always[0: $] a_high))
  else ++decided_fails;
  assert property (@(posedge clk) reject_on (1'b1) (always[0: $] a_high))
  else ++decided_fails;
  // Also without a range
  assert property (@(posedge clk) 1'b1 or (not always a_low));
  assert property (@(posedge clk) (always a_low) implies 1'b1);
  assert property (@(posedge clk) T or (always a_low));
  assert property (@(posedge clk) T or (always (a_low |-> a_high)));
  // A whole property `always p` of a property p
  assert property (@(posedge clk) always (a_low |-> a_high));
  assert property (@(posedge clk) is_one(1) or (always (a_low |-> a_high)));
  assert property (@(posedge clk) 1'b1 or (always a_low and a_high));
  assert property (@(posedge clk) (1'b1 or always a_low) or (always a_low));
  assert property (@(posedge clk) 1'b0 and (always a_high))
  else ++decided_fails;
  // A bounded always under not is supported, unlike an unbounded one.
  assert property (@(posedge clk) not always[0: 1] a_low);

  // Bounded weak always over constant-true input.
  assert property (@(posedge clk) always[0: 3] a_high) high_bounded_pass_q.push_back(cyc);

  // Degenerate [0:0]: equivalent to immediate sample.
  assert property (@(posedge clk) always[0: 0] a_high) high_degenerate_pass_q.push_back(cyc);

  // Constant-false: every attempt fails.
  assert property (@(posedge clk) always[0: 3] a_low)
  else low_bounded_fail_q.push_back(cyc);

  assert property (@(posedge clk) always[0: 0] a_low)
  else low_degenerate_fail_q.push_back(cyc);

  // CRC-driven random input: window [cyc..cyc+3] of a_rand.
  assert property (@(posedge clk) always[0: 3] a_rand) rand_bounded_pass_q.push_back(cyc);
  else rand_bounded_fail_q.push_back(cyc);

  // disable iff also aborts pending windows when the disable becomes true. The
  // disable window starts and ends in the Observed region, so it includes the
  // rst_rand update made at the same clock edge.
  assert property (@(posedge clk) disable iff (rst_rand) always[0: 3] a_rand)
    disable_bounded_pass_q.push_back(cyc);
  else disable_bounded_fail_q.push_back(cyc);
  assert property (@(posedge clk) disable iff (rst_mid) always[0: 3] a_rand)
    mid_disable_bounded_pass_q.push_back(cyc);
  else mid_disable_bounded_fail_q.push_back(cyc);

  // Bare always inside named property.
  property p_always_true;
    @(posedge clk) always (1'b1);
  endproperty
  assert property (p_always_true);

  // disable iff inside named property.
  property p_disable_named;
    @(posedge clk) disable iff (rst_rand) always[1: 2] a_high;
  endproperty
  assert property (p_disable_named);

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 19) begin
      // Constant-true window [0:3]: K=0..15 succeed at cyc K+3 = 3..18.
      `checkd(high_bounded_pass_q.size(), 16);
      `checkd(high_bounded_pass_q[0], 3);  // Other sims: 4
      `checkd(high_bounded_pass_q[$], 18);
      // Degenerate [0:0]: K=0..18 succeed at cyc K = 0..18.
      `checkd(decided_passes, 12 * 19);
      `checkd(decided_fails, 3 * 19);
      `checkd(high_degenerate_pass_q.size(), 19);
      `checkd(high_degenerate_pass_q[0], 0);  // Some other sims: 1
      `checkd(high_degenerate_pass_q[$], 18);
      // Constant-false: every attempt fails immediately.
      `checkd(low_bounded_fail_q.size(), 19);
      `checkd(low_degenerate_fail_q.size(), 19);
      // CRC + disable streams
      `checkd(rand_bounded_pass_q.size(), 0);
      `checkd(rand_bounded_fail_q.size(), 19);  // Some other sims: 11
      `checkd(disable_bounded_pass_q.size(), 0);
      `checkd(disable_bounded_fail_q.size(), 4);  // Other sims: 5, 6
      `checkd(mid_disable_bounded_pass_q.size(), 0);
      `checkd(mid_disable_bounded_fail_q.size(), 4);  // Other sims: 4
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
