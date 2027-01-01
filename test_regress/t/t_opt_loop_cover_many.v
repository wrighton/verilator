// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Several constants a following loop overwrites in one process, which is to be walked only once
module t;
  logic [70:0] d = 71'h5a_12345678_9abcdef0;

  logic [70:0] a;
  logic [70:0] b;
  logic [70:0] c;
  logic [70:0] e;
  always_comb begin
    a = 0;
    for (int i = 0; i < 71; ++i) a[i] = d[i];
    b = '1;
    for (int i = 0; i < 71; ++i) b[i] = ~d[i];
    c = 5;
    for (int i = 0; i < 71; ++i) c[i] = a[i] ^ b[i];
    e = 7;
    for (int i = 0; i < 71; ++i) e[i] = c[i] & d[i];
  end

  initial begin
    repeat (4) begin
      #1;
      `checkh(a, d);
      `checkh(b, ~d);
      `checkh(c, '1);
      `checkh(e, d);
      d = {d[69:0], ~d[70]};
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
