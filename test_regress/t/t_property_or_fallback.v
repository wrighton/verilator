// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Asserted 'or' forms that keep the merge vertex of their operands, which does not report an
// attempt in which every operand fails (IEEE 1800-2023 16.9.7, 16.12.4), and whose passes are
// not counted per attempt: those with an operand of unbounded length or a property operand, as
// one of sequences of bounded length that cannot be tracked is unsupported. The checks pin the
// current counts, and each comment gives the counts per attempt.

module t (
    input clk
);
  localparam int END = 200;
  localparam int NPROP = 18;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire live = cyc < END - 30;
  wire a = (crc[0] | crc[3]) && live;
  wire b = (crc[5] | crc[9]) && live;
  wire c = (crc[13] | crc[17]) && live;
  wire d = (crc[21] | crc[25]) && live;
  wire e = (crc[29] & crc[33]) && live;
  int passes[NPROP];
  int fails[NPROP];
  // Known limit: 175 passes and 6 failures, where attempts pass 195 times and fail 6 times:
  // passes of attempts of different lengths ending together count once
  assert property (@(posedge clk) disable iff (cyc > END) a |-> (##[1:2] b) or (##3 c))
    ++passes[0];
  else ++fails[0];
  // Known limit: 177 passes and 14 failures, where attempts pass 187 times and fail 14 times
  assert property (@(posedge clk) disable iff (cyc > END) a |-> (b [*1:2]) or (c ##1 a))
    ++passes[1];
  else ++fails[1];
  // Known limit: 175 passes and 15 failures, where attempts pass 186 times and fail 15 times:
  // passes of attempts ending together count once
  assert property (@(posedge clk) disable iff (cyc > END)
      a |-> ##[1:2] (##1 ((b ##1 c) or (c ##1 b))))
    ++passes[2];
  else ++fails[2];
  // Known limit: 126 passes and no failure, where attempts pass 194 times and fail 7 times
  assert property (@(posedge clk) disable iff (cyc > END) (a |-> ##1 b) or (b |-> ##1 c))
    ++passes[3];
  else ++fails[3];
  // Known limit: 130 passes and no failure, where attempts pass 186 times and fail 15 times
  assert property (@(posedge clk) disable iff (cyc > END) (a |-> ##1 b) or (c ##1 a))
    ++passes[4];
  else ++fails[4];
  // Known limit: 201 passes and no failure, where attempts pass 123 times and fail 78 times
  assert property (@(posedge clk) disable iff (cyc > END) (always [0:$] a) or b)
    ++passes[5];
  else ++fails[5];
  // Known limit: 126 passes and no failure, where attempts pass 197 times and fail 4 times
  assert property (@(posedge clk) disable iff (cyc > END) b or (a |-> ##[1:2] c))
    ++passes[6];
  else ++fails[6];
  // Known limit: 139 passes and 65 failures, where attempts pass 181 times and fail 20 times
  assert property (@(posedge clk) disable iff (cyc > END) c or (a |-> always [0:2] b))
    ++passes[7];
  else ++fails[7];
  // Known limit: 82 passes and 104 failures, where attempts pass 82 times and fail 119 times
  assert property (@(posedge clk) disable iff (cyc > END) not ((a ##1 b) or (a ##[2:3] c)))
    ++passes[8];
  else ++fails[8];
  // Known limit: no failure, where attempts fail 30 times. With a pass action or a disable
  // condition, the 'not' is reported as needing default clocking.
  assert property (@(posedge clk) c or not (a ##1 b))
  else ++fails[9];
  // Known limit: no failure, where attempts fail 38 times. With a pass action or a disable
  // condition, the 'not' is reported as needing default clocking.
  assert property (@(posedge clk) c or not (a ##[1:2] b))
  else ++fails[10];
  // Known limit: 150 passes and no failure, where attempts pass 156 times and fail 45 times
  assert property (@(posedge clk) disable iff (cyc > END) d or (accept_on(e) a ##1 b))
    ++passes[11];
  else ++fails[11];
  // Known limit: 172 passes and no failure, where attempts pass 172 times and fail 29 times
  assert property (@(posedge clk) disable iff (cyc > END) d or not (a [*2]))
    ++passes[12];
  else ++fails[12];
  // Known limit: 147 passes and 39 failures, where attempts pass 188 times and fail 13 times
  assert property (@(posedge clk) disable iff (cyc > END) d or (b |-> (always [0:2] c) or e))
    ++passes[13];
  else ++fails[13];
  // Known limit: 141 passes and 64 failures, where attempts pass 174 times and fail 27 times
  assert property (@(posedge clk) disable iff (cyc > END) d or (reject_on(e) (a |-> ##1 b)))
    ++passes[14];
  else ++fails[14];
  // Known limit: 160 passes and 67 failures, where attempts pass 160 times and fail 41 times
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (reject_on(e) (reject_on(d) (c |-> b))))
    ++passes[15];
  else ++fails[15];
  // Known limit: 160 passes and 67 failures, where attempts pass 160 times and fail 41 times
  assert property (@(posedge clk) disable iff (cyc > END)
                   (reject_on(e) (sync_reject_on(d) (c |-> b))) or a)
    ++passes[16];
  else ++fails[16];
  // Known limit: 154 passes and 52 failures, where attempts pass 154 times and fail 47 times
  assert property (@(posedge clk) disable iff (cyc > END)
                   b or (reject_on(e) (sync_reject_on(d) (reject_on(a) (c |-> b)))))
    ++passes[17];
  else ++fails[17];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 2) begin
      `checkd(passes[0], 175);
      `checkd(fails[0], 6);
      `checkd(passes[1], 177);
      `checkd(fails[1], 14);
      `checkd(passes[2], 175);
      `checkd(fails[2], 15);
      `checkd(passes[3], 126);
      `checkd(fails[3], 0);
      `checkd(passes[4], 130);
      `checkd(fails[4], 0);
      `checkd(passes[5], 201);
      `checkd(fails[5], 0);
      `checkd(passes[6], 126);
      `checkd(fails[6], 0);
      `checkd(passes[7], 139);
      `checkd(fails[7], 65);
      `checkd(passes[8], 82);
      `checkd(fails[8], 104);
      `checkd(fails[9], 0);
      `checkd(fails[10], 0);
      `checkd(passes[11], 150);
      `checkd(fails[11], 0);
      `checkd(passes[12], 172);
      `checkd(fails[12], 0);
      `checkd(passes[13], 147);
      `checkd(fails[13], 39);
      `checkd(passes[14], 141);
      `checkd(fails[14], 64);
      `checkd(passes[15], 160);
      `checkd(fails[15], 67);
      `checkd(passes[16], 160);
      `checkd(fails[16], 67);
      `checkd(passes[17], 154);
      `checkd(fails[17], 52);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
