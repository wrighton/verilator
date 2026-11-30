// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Many events, each resuming its own process, whose writes trigger combinational logic in the
// 'act' region; few of them in each time step
module t;
  localparam int N = 320;

  logic clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  logic [31:0] lfsr = 32'h1;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
  end

  for (genvar i = 0; i < N; ++i) begin : g_ev
    event e;
    int fired = 0;
    int resumed = 0;
    // Combinational logic of what the resumed process writes, in the 'act' region
    int view;
    assign view = resumed * 3 + 1;
    // Fire when this event's LFSR bit is set, in one cycle out of 7
    always @(negedge clk) begin
      if (lfsr[i%32] && (i % 7 == cyc % 7)) begin
        ->e;
        fired = fired + 1;
      end
    end
    initial begin
      forever begin
        @(e);
        resumed = resumed + 1;
      end
    end
    always @(posedge clk) begin
      if (cyc == 400) begin
        `checkh(view, fired * 3 + 1);
        if (fired == 0) $stop;
      end
    end
  end

  always @(posedge clk) begin
    if (cyc == 401) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
