// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  typedef struct {
    logic [7:0] big[4096];
    logic [7:0] m;
  } big_t;

  // Reads of a large structure with one forced element
  big_t s;
  big_t c;
  int i;
  initial begin
    for (int k = 0; k < 4096; ++k) s.big[k] = 8'(k);
    i = 3;
    force s.big[3] = 8'hee;
    #1;
    c = s;
    `checkh({c.big[2], c.big[3], c.big[4095]}, {8'h02, 8'hee, 8'hff});
    `checkh({s.big[3], s.big[i], s.big[i + 1]}, {8'hee, 8'hee, 8'h04});
    i = 4095;
    c = s;
    `checkh({c.big[3], s.big[i]}, {8'hee, 8'hff});
    release s.big[3];
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
