// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A pop in an argument that the function does not read still happens, also if the call has no other
// effect that lasts
module t (
    input clk
);

  int cyc = 0;
  int q_plain[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  int q_void[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  int q_seen[$] = '{1, 2, 3, 4, 5, 6, 7, 8};
  int x_plain;
  int size_seen;

  function automatic int unused_arg(input int unused);
    return 5;
  endfunction

  always @(posedge clk) if (cyc < 3) x_plain = unused_arg(q_plain.pop_front());
  always @(posedge clk) if (cyc < 3) void'(unused_arg(q_void.pop_front()));
  always @(posedge clk) if (cyc < 3) void'(unused_arg(q_seen.pop_front()));
  always_comb size_seen = q_seen.size();

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 5) begin
      `checkd(q_plain.size(), 5);
      `checkd(q_void.size(), 5);
      `checkd(size_seen, 5);
      `checkd(x_plain, 5);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
