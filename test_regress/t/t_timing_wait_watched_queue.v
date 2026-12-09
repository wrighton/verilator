// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A monitor process per element of a queue and of a dynamic array of handles, each waiting on a
// value of its own object, is evaluated at every step: memory use must not grow with the square
// of the number of monitors

class Qd;
  bit [2:0] err[2];
endclass

module t;
  localparam int COUNT = 2048;

  Qd qq[$];
  Qd qd[];
  int hits = 0;

  initial begin
    qd = new[COUNT];
    for (int k = 0; k < COUNT; ++k) begin
      automatic Qd obj = new;
      qq.push_back(obj);
      qd[k] = new;
    end
    for (int q = 0; q < COUNT; ++q) begin
      fork
        automatic int qid = q;
        begin
          wait (qq[qid].err[1] == 3'd5);
          ++hits;
        end
        begin
          wait (qd[qid].err[0] == 3'd6);
          ++hits;
        end
      join_none
    end
    #1;
    qq[7].err[1] = 3'd5;
    qd[9].err[0] = 3'd6;
    #1;
    `checkd(hits, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
