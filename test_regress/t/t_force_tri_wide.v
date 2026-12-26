// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A net of a module of more than 64 bits, with bits unused in its last word, forced by name

module sub;
  tri1 [66:0] n;
  logic on = 1'b1;
  logic [66:0] v = 67'h11;
  assign n = on ? v : 67'bz;
endmodule

module t;
  sub u_sub ();

  initial begin
    #1;
    `checkh(u_sub.n, 67'h11);
    `checkh($countones(u_sub.n), 2);
    force u_sub.n = 67'h5;
    #1;
    `checkh(u_sub.n, 67'h5);
    `checkh($countones(u_sub.n), 2);
    release u_sub.n;
    #1;
    `checkh(u_sub.n, 67'h11);
    `checkh($countones(u_sub.n), 2);
    // Pulled up, as nothing drives it
    u_sub.on = 1'b0;
    #1;
    `checkh(u_sub.n, {67{1'b1}});
    `checkh($countones(u_sub.n), 67);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
