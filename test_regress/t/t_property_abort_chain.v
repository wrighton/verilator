// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An abort of a boolean through a named property or the clock of its procedure: its condition
// on the tick of the attempt fails it, of a reject_on, or passes it, of an accept_on (IEEE
// 1800-2023 16.12.14), against a model
module t (
    input clk
);
  int cyc = 0;
  bit [31:0] crc = 32'h1;
  bit b, r;
  int passes[5], fails[5];
  int expPasses[2], expFails[2];
  property p_reject;
    sync_reject_on (r) b;
  endproperty
  property p_reject_wrap;
    p_reject;
  endproperty
  property p_accept;
    sync_accept_on (r) b;
  endproperty
  property p_accept_wrap;
    p_accept;
  endproperty
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    b <= crc[0] | crc[2];
    r <= crc[5] & crc[7];
    if (!r && b) ++expPasses[0];
    else ++expFails[0];
    if (r || b) ++expPasses[1];
    else ++expFails[1];
  end
  // After the tick, once the action blocks of its attempts have run
  always @(negedge clk) begin
    if (cyc == 100) begin
      for (int i = 0; i < 5; ++i) begin
        `checkd(passes[i], expPasses[i == 2 || i == 3 ? 1 : 0]);
        `checkd(fails[i], expFails[i == 2 || i == 3 ? 1 : 0]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  assert property (@(posedge clk) p_reject_wrap) ++passes[0];
  else ++fails[0];
  always @(posedge clk) assert property (sync_reject_on (r) b) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) p_accept_wrap) ++passes[2];
  else ++fails[2];
  always @(posedge clk) assert property (sync_accept_on (r) b) ++passes[3];
  else ++fails[3];
  always @(posedge clk) assert property (p_reject) ++passes[4];
  else ++fails[4];
endmodule
