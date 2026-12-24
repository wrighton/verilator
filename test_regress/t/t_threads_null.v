// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An error at run time after which the process cannot go on, in one of the mtasks

module t (
    input clk
);
  class Cls;
    int value;
  endclass

  int cyc = 0;
  int procs = 0;  // Processes to fail, a bit for each
  initial void'($value$plusargs("procs=%d", procs));

  always_ff @(posedge clk) cyc <= cyc + 1;

  for (genvar i = 0; i < 4; ++i) begin : gen_proc
    Cls obj;
    int value;
    logic [31:0] state[32];
    initial foreach (state[j]) state[j] = i + j;
    for (genvar j = 0; j < 32; ++j) begin : gen_state
      always @(posedge clk) state[j] <= state[(j+1)%32] * 32'd1664525 + state[(j+7)%32];
    end
    always_ff @(posedge clk) begin
      if (cyc == 5 && procs[i]) begin
        $display("Process %0d fails", i);
        value <= obj.value + state[0];
      end
    end
    always_ff @(posedge clk) if (cyc == 9) $display("%0d %0d", i, value);
  end
endmodule
