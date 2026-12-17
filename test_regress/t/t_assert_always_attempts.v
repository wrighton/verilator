// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An attempt of a whole property 'always p' starts on every tick and fails on the first tick
// where an evaluation of p started on or after its start fails (IEEE 1800-2023 16.12.11), each
// failing attempt running the fail statements (16.14.1). Each check is the number of attempts
// that fail, for p a sequence 'or' of fixed-length sequences.
module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  // Mostly true, so the attempts live long
  wire a = crc[0] | crc[3] | crc[7];
  wire b = crc[5] | crc[9] | crc[11];
  wire c = crc[13] | crc[17] | crc[19];
  wire d = crc[21] | crc[25] | crc[27];
  // False only on tick 1 and on tick 2
  wire da = cyc != 1;
  wire db = cyc != 2;
  localparam int END = 200;
  int fails[6];
  // 2 failures, as attempts fail: the evaluation started on tick 0 fails on tick 2, but the
  // attempts started on ticks 0 and 1 already failed on tick 1, and the later ones do not fail
  assert property (@(posedge clk) disable iff (cyc > END) always (da ##2 db))
  else ++fails[0];
  // 185 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) always (a ##2 b))
  else ++fails[1];
  // 186 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) always ((a ##1 b) or (c ##1 d)))
  else ++fails[2];
  // 186 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END)
                   always ((a ##1 b ##1 c) or (b ##2 d)))
  else ++fails[3];
  // 165 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END || cyc % 37 == 5) always (a ##1 b ##1 c))
  else ++fails[4];
  // Known limit: 52 failures, one per failing evaluation of the operand, where 182 attempts fail.
  // An operand of more than 32 ticks is not tracked per attempt.
  assert property (@(posedge clk) disable iff (cyc > END) always (a ##40 b))
  else ++fails[5];

  // An $assertkill ends the attempts in flight (IEEE 1800-2023 20.11), and attempts start
  // while the assertion is on. A kill by a procedure on the clock event comes after its
  // evaluation, so ends the attempts on the next one: on a kill and an on of tick 30, the
  // attempts of ka from ticks 28 to 30 fail there, and none later; on a kill on tick 60 and an
  // on on tick 61, the attempts of a and b in flight end on tick 61, and start again on 62
  wire ka = cyc == 28 || cyc == 29 || cyc >= 33;
  wire kb = !(cyc == 31 || cyc == 32);
  int kfails[4][END + 8];
  k_seq :
  assert property (@(posedge clk) disable iff (cyc > END) always (ka ##3 kb))
  else ++kfails[0][$sampled(cyc)];
  k_bool :
  assert property (@(posedge clk) disable iff (cyc > END) always ka)
  else ++kfails[1][$sampled(cyc)];
  k_crc :
  assert property (@(posedge clk) disable iff (cyc > END) always (a ##2 b))
  else ++kfails[2][$sampled(cyc)];
  k_crc_bool :
  assert property (@(posedge clk) disable iff (cyc > END) always a)
  else ++kfails[3][$sampled(cyc)];
  always @(posedge clk) begin
    if (cyc == 30) begin
      $assertkill(0, k_seq, k_bool);
      $asserton(0, k_seq, k_bool);
    end
    if (cyc == 60) $assertkill(0, k_crc, k_crc_bool);
    if (cyc == 61) $asserton(0, k_crc, k_crc_bool);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 5) begin
      `checkd(fails[0], 2);
      `checkd(fails[1], 185);
      `checkd(fails[2], 186);
      `checkd(fails[3], 186);
      `checkd(fails[4], 165);
      `checkd(fails[5], 52);
      // The failures from tick 28 on, by tick
      for (int t = 28; t < 70; ++t) begin
        automatic int expFails[4] = '{default: 0};
        if (t == 30) expFails[0] = 3;
        if (t == 31) expFails[0] = 1;
        if (t == 32) expFails[0] = 1;
        if (t == 31) expFails[1] = 1;
        if (t == 32) expFails[1] = 1;
        if (t == 29) expFails[2] = 3;
        if (t == 32) expFails[2] = 3;
        if (t == 48) expFails[2] = 14;
        if (t == 63) expFails[2] = 2;
        if (t == 67) expFails[2] = 4;
        if (t == 29) expFails[3] = 3;
        if (t == 32) expFails[3] = 3;
        if (t == 63) expFails[3] = 2;
        if (t == 67) expFails[3] = 4;
        for (int k = 0; k < 4; ++k) `checkd(kfails[k][t], expFails[k]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
