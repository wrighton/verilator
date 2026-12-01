// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An implication into 'b throughout s' passes where its antecedent does not hold, vacuously
// (IEEE 1800-2023 16.12.7), or where b holds on every tick of a match of s (16.9.9), also the
// last, once per attempt (16.14.1); the pass statement of a cover runs as the pass action, and its
// coverage counts the nonvacuous passes (16.14.3). Each check is the number of attempts passing
// or failing, with VACUOUS_OFF under $assertvacuousoff.
module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0];
  wire b = crc[4];
  wire c = crc[8];
  wire d = crc[12];
  localparam int END = 200;
  int passes[4], fails[4], covers[2];

  assert property (@(posedge clk) disable iff (cyc > END) d |-> (b throughout c)) passes[0]++;
  else fails[0]++;
  assert property (@(posedge clk) disable iff (cyc > END) d |=> (b throughout c)) passes[1]++;
  else fails[1]++;
  assert property (@(posedge clk) disable iff (cyc > END) d |-> (b throughout (c ##1 a)))
    passes[2]++;
  else fails[2]++;
  assert property (@(posedge clk) disable iff (cyc > END) d |-> ##[0:1] (b throughout c))
    passes[3]++;
  else fails[3]++;
`ifdef VACUOUS_OFF
  initial $assertvacuousoff;
`endif
  cover property (@(posedge clk) disable iff (cyc > END) d |-> (b throughout c)) covers[0]++;
  cover property (@(posedge clk) disable iff (cyc > END) d |=> (b throughout c)) covers[1]++;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 5) begin
`ifdef VACUOUS_OFF
      `checkd(passes[0], 27);
      `checkd(passes[1], 29);
      `checkd(passes[2], 9);
`else
      `checkd(passes[0], 133);
      `checkd(passes[1], 135);
      `checkd(passes[2], 115);
`endif
      `checkd(fails[0], 68);
      `checkd(fails[1], 65);
      `checkd(fails[2], 85);
`ifdef VACUOUS_OFF
      `checkd(passes[3], 45);
`else
      `checkd(passes[3], 151);
`endif
      `checkd(fails[3], 50);
      `checkd(covers[0], passes[0]);
      `checkd(covers[1], passes[1]);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
