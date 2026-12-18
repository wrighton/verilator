// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill an action of one instance calls ends the attempts executing then (IEEE 1800-2023
// 20.11), so also of another instance whose clock the action ticks later in the time step, also
// of instances of one instance each of a module instantiated twice, or by a define, of a
// one-iteration generate block in it

module chk (
    input logic clk,
    input int n,
    input bit kills,
    output logic kick,
    output int f
);
  assert property (@(posedge clk) !(kills && n == 2))
  else begin
    $assertkill;
    $asserton;
    kick = 1;
  end
  // Fails on its next tick, unless a kill ends it before
  assert property (@(posedge clk) !kills && n == 1 |=> 1'b0)
  else ++f;
endmodule

`ifdef NESTED
module mid (
    input logic clk,
    input int n,
    input bit kills,
    output logic kick,
    output int f
);
`ifdef GEN
  for (genvar g = 0; g < 1; ++g) begin : gen
    chk u (.*);
  end
`else
  chk u (.*);
`endif
endmodule
`endif

module t;
  logic ca = 0, cb = 0;
  logic kick_a, kick_b;
  int n = 0;
  int fa, fb;
`ifdef NESTED
  mid u_a (
`else
  chk u_a (
`endif
      .clk(ca),
      .n(n),
      .kills(1'b1),
      .kick(kick_a),
      .f(fa)
  );
`ifdef NESTED
  mid u_b (
`else
  chk u_b (
`endif
      .clk(cb),
      .n(n),
      .kills(1'b0),
      .kick(kick_b),
      .f(fb)
  );
  // The action of u_a ticks the clock of u_b
  always @(posedge kick_a) cb = 1;

  initial begin
    $assertvacuousoff;
    n = 1;
    #5 cb = 1;
    #5 begin
      cb = 0;
      n = 2;
    end
    #5 ca = 1;
    #5 begin
      ca = 0;
      cb = 0;
      n = 3;
    end
    #5 cb = 1;
    #5 cb = 0;
    `checkd(fb, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
