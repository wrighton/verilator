// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An attempt of accept_on (r) p passes once, where p matches or where r holds while it is
// pending (IEEE 1800-2023 16.12.14), running the pass action once for each attempt passing
// on a tick (16.14.1). Each check is the number of attempts passing or failing, for p a plain
// sequence, also with r holding on the tick an attempt starts. The asynchronous aborts are of
// signals changing only at the clock ticks.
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
  int passes[12], fails[12];
  assert property (@(posedge clk) disable iff (cyc > END) accept_on (d) (a ##1 b)) passes[0]++;
  else fails[0]++;
  assert property (@(posedge clk) disable iff (cyc > END) accept_on (d) (a ##2 c)) passes[1]++;
  else fails[1]++;
  assert property (@(posedge clk) disable iff (cyc > END) accept_on (c) (d ##1 a)) passes[2]++;
  else fails[2]++;
  assert property (@(posedge clk) disable iff (cyc > END) accept_on (d) (b ##[1:2] a))
    passes[3]++;
  else fails[3]++;
  assert property (@(posedge clk) disable iff (cyc > END)
                   accept_on (d) ((a ##1 b) and (c ##2 b)))
    passes[4]++;
  else fails[4]++;
  assert property (@(posedge clk) disable iff (cyc > END)
                   accept_on (d) (accept_on (c) (a ##2 b)))
    passes[5]++;
  else fails[5]++;
  assert property (@(posedge clk) disable iff (cyc > END)
                   reject_on (c) (accept_on (d) (a ##2 b)))
    passes[6]++;
  else fails[6]++;

  // A property 'or' with an accept_on operand under another abort
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (accept_on (d) (reject_on (c) (b ##1 a))))
    passes[8]++;
  else fails[8]++;
  assert property (@(posedge clk) disable iff (cyc > END)
                   (sync_reject_on (d) (sync_accept_on (c) (b ##2 a))) or a)
    passes[9]++;
  else fails[9]++;
  // Also in a nest of three aborts
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (reject_on (d) (reject_on (c) (accept_on (b) (b ##1 a)))))
    passes[10]++;
  else fails[10]++;
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (reject_on (d) (accept_on (b) (reject_on (c) (c ##2 b)))))
    passes[11]++;
  else fails[11]++;
  // An attempt the abort accepts succeeds vacuously (IEEE 1800-2023 16.14.8), so without a pass
  // action under $assertvacuousoff
  av :
  assert property (@(posedge clk) disable iff (cyc > END) accept_on (d) (a ##1 b)) passes[7]++;
  else fails[7]++;
  initial $assertvacuousoff(0, av);

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 5) begin
      `checkd(passes[0], 133);
      `checkd(fails[0], 68);
      `checkd(passes[1], 138);
      `checkd(fails[1], 63);
      `checkd(passes[2], 131);
      `checkd(fails[2], 70);
      `checkd(passes[3], 146);
      `checkd(fails[3], 55);
      `checkd(passes[4], 114);
      `checkd(fails[4], 87);
      `checkd(passes[5], 172);
      `checkd(fails[5], 29);
      `checkd(passes[6], 55);
      `checkd(fails[6], 146);
      `checkd(passes[7], 15);
      `checkd(fails[7], 68);
      `checkd(passes[8], 156);
      `checkd(fails[8], 45);
      `checkd(passes[9], 128);
      `checkd(fails[9], 73);
      `checkd(passes[10], 114);
      `checkd(fails[10], 87);
      `checkd(passes[11], 125);
      `checkd(fails[11], 76);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
