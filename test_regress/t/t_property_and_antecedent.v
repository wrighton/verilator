// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  localparam int END = 90;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  wire e = crc[29] | crc[33];

  // An antecedent 'and' of fixed-length operands has the attempts, and so the actions on each
  // tick, of the sequence conjoining them (IEEE 1800-2023 16.9.5)
  int pass1[END + 4], fail1[END + 4], pass2[END + 4], fail2[END + 4];
  int pass3[END + 4], fail3[END + 4], pass4[END + 4], fail4[END + 4];
  int pass5[END + 4], fail5[END + 4], pass6[END + 4], fail6[END + 4];
  int pass7[END + 4], fail7[END + 4], pass8[END + 4], fail8[END + 4];
  int pass9[END + 4], fail9[END + 4], pass10[END + 4], fail10[END + 4];
  int pass11[END + 4], fail11[END + 4];
  assert property (@(posedge clk) disable iff (cyc > END) (a and (b ##1 d)) |-> c) ++pass1[cyc];
  else ++fail1[cyc];
  assert property (@(posedge clk) disable iff (cyc > END) ((a && b) ##1 d) |-> c) ++pass2[cyc];
  else ++fail2[cyc];
  // Also inside a sequence of the antecedent
  assert property (@(posedge clk) disable iff (cyc > END) ((a and (b ##1 d)) ##1 e) |=> c)
    ++pass3[cyc];
  else ++fail3[cyc];
  assert property (@(posedge clk) disable iff (cyc > END) ((a && b) ##1 d ##1 e) |=> c)
    ++pass4[cyc];
  else ++fail4[cyc];
  // An 'and' of fixed-length operands under one with an operand of variable length
  assert property (@(posedge clk) disable iff (cyc > END) ((a and (b ##1 d)) and (e [*1:2])) |=> c)
    ++pass5[cyc];
  else ++fail5[cyc];
  assert property (@(posedge clk) disable iff (cyc > END) (e [*1:2] and (a and (b ##1 d))) |=> c)
    ++pass6[cyc];
  else ++fail6[cyc];
  assert property (@(posedge clk) disable iff (cyc > END) (((a && b) ##1 d) and (e [*1:2])) |=> c)
    ++pass7[cyc];
  else ++fail7[cyc];
  // An 'and' of fixed-length operands under an operand of another operator of one
  assert property (@(posedge clk) disable iff (cyc > END) ((b ##1 (a and (c ##1 d))) and d) |-> e)
    ++pass8[cyc];
  else ++fail8[cyc];
  assert property (@(posedge clk) disable iff (cyc > END) ((b && d) ##1 (a && c) ##1 d) |-> e)
    ++pass9[cyc];
  else ++fail9[cyc];
  assert property (@(posedge clk) disable iff (cyc > END)
                   (((a ##1 b) and (c ##1 d)) [*2] and (e ##3 a)) |-> b)
    ++pass10[cyc];
  else ++fail10[cyc];
  assert property (@(posedge clk) disable iff (cyc > END)
                   ((a && c && e) ##1 (b && d) ##1 (a && c) ##1 (b && d && a)) |-> b)
    ++pass11[cyc];
  else ++fail11[cyc];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 3) begin
      for (int k = 0; k <= END + 2; ++k) begin
        `checkd(pass1[k], pass2[k]);
        `checkd(fail1[k], fail2[k]);
        `checkd(pass3[k], pass4[k]);
        `checkd(fail3[k], fail4[k]);
        `checkd(pass5[k], pass7[k]);
        `checkd(fail5[k], fail7[k]);
        `checkd(pass6[k], pass7[k]);
        `checkd(fail6[k], fail7[k]);
        `checkd(pass8[k], pass9[k]);
        `checkd(fail8[k], fail9[k]);
        `checkd(pass10[k], pass11[k]);
        `checkd(fail10[k], fail11[k]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
