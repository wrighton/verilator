// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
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

  // Derive signals from non-adjacent CRC bits (avoid shift correlation)
  wire a = crc[0];
  wire b = crc[4];
  wire c = crc[8];
  wire d = crc[12];

  int count_fail1 = 0;
  int count_fail2 = 0;
  int count_fail3 = 0;
  int count_fail4 = 0;
  int count_fail5 = 0;
  int count_fail6 = 0;

  // Test: first_match with simple boolean
  assert property (@(posedge clk) first_match(a) |-> a)
    else count_fail1 <= count_fail1 + 1;

  // Test: first_match with boolean OR
  assert property (@(posedge clk) first_match(a or b) |-> (a | b))
    else count_fail2 <= count_fail2 + 1;

  // Test: first_match with boolean AND
  assert property (@(posedge clk) first_match(a and b) |-> (a & b))
    else count_fail3 <= count_fail3 + 1;

  // Test: nested first_match
  assert property (@(posedge clk) first_match(first_match(a)) |-> a)
    else count_fail4 <= count_fail4 + 1;

  // Test: first_match with boolean intersect
  assert property (@(posedge clk) first_match(a intersect b) |-> (a & b))
    else count_fail5 <= count_fail5 + 1;

  // Test: first_match in named sequence
  sequence s_fm;
    first_match(a and c);
  endsequence
  assert property (@(posedge clk) s_fm |-> (a & c))
    else count_fail6 <= count_fail6 + 1;

  // Test: first_match of a boolean is that boolean (IEEE 1800-2023 16.9.8), also as the operand
  // of an always, in a property instance, in a negation, and of a named sequence or a let. Each
  // attempt fails once, at its first failing tick (16.12.7), checked against a model of each
  // attempt
  property p_fm_b;
    first_match(b);
  endproperty
  // A named sequence of a boolean is a boolean, also with a boolean actual argument
  sequence s_fm_b;
    b;
  endsequence
  sequence s_fm_arg(x);
    x;
  endsequence
  // As is a let of a boolean, also of another let
  let l_fm_b = b;
  let l_fm_bb = l_fm_b && l_fm_b;
  int fails_inst = 0, fails_always = 0, fails_s_always = 0, fails_not = 0;
  int fails_seq = 0, fails_seq_arg = 0, fails_let = 0, fails_let_let = 0;
  assert property (@(posedge clk) a |-> p_fm_b)
    else ++fails_inst;
  assert property (@(posedge clk) a |-> always [0:2] first_match(b))
    else ++fails_always;
  assert property (@(posedge clk) a |-> s_always [0:2] p_fm_b)
    else ++fails_s_always;
  assert property (@(posedge clk) a |-> not first_match(b))
    else ++fails_not;
  assert property (@(posedge clk) a |-> always [0:2] first_match(s_fm_b))
    else ++fails_seq;
  assert property (@(posedge clk) a |-> always [0:2] first_match(s_fm_arg(b)))
    else ++fails_seq_arg;
  assert property (@(posedge clk) a |-> always [0:2] first_match(l_fm_b))
    else ++fails_let;
  assert property (@(posedge clk) a |-> always [0:2] first_match(l_fm_bb))
    else ++fails_let_let;
  bit ha[100], hb[100];

  always @(posedge clk) begin
`ifdef TEST_VERBOSE
    $write("[%0t] cyc==%0d crc=%x a=%b b=%b c=%b d=%b\n",
           $time, cyc, crc, a, b, c, d);
`endif
    ha[cyc] = a;
    hb[cyc] = b;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 0) begin
      crc <= 64'h5aef0c8d_d70a4497;
    end
    else if (cyc == 99) begin
      `checkh(crc, 64'hc77bb9b3784ea091);
      // All assertions are true by construction: antecedent implies consequent
      `checkd(count_fail1, 0);
      `checkd(count_fail2, 0);
      `checkd(count_fail3, 0);
      `checkd(count_fail4, 0);
      `checkd(count_fail5, 0);
      `checkd(count_fail6, 0);
      begin
        // The failures reported before this tick
        automatic int exp_inst = 0, exp_always = 0, exp_not = 0;
        for (int t = 0; t < cyc; ++t) begin
          if (ha[t] && !hb[t]) ++exp_inst;
          if (ha[t] && hb[t]) ++exp_not;
          for (int k = 0; k <= 2 && t + k < cyc; ++k) begin
            if (ha[t] && !hb[t + k]) begin
              ++exp_always;
              break;
            end
          end
        end
        `checkd(fails_inst, exp_inst);
        `checkd(fails_always, exp_always);
        `checkd(fails_s_always, exp_always);
        `checkd(fails_seq, exp_always);
        `checkd(fails_seq_arg, exp_always);
        `checkd(fails_let, exp_always);
        `checkd(fails_let_let, exp_always);
        `checkd(fails_not, exp_not);
        if (exp_inst == 0 || exp_always == exp_inst || exp_not == 0) `stop;
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
