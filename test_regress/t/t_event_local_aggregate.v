// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Events in an unpacked array and in a struct local to an automatic task
module t;
  typedef struct {
    event e;
    int k;
  } pair_t;

  int n = 0;
  task automatic fire_array();
    event ea[2];
    ->ea[1];
    if (ea[1].triggered) n += 1;
    if (!ea[0].triggered) n += 1;
  endtask

  int m = 0;
  task automatic fire_struct();
    pair_t s;
    // The other members are still reset on each call
    `checkd(s.k, 0);
    s.k = 5;
    ->s.e;
    if (s.e.triggered) m += 1;
  endtask

  initial begin
    repeat (2) begin
      fire_array();
      fire_struct();
    end
    `checkd(n, 4);
    `checkd(m, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
