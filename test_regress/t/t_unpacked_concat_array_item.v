// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A fixed-size array item of an unpacked array concatenation whose element type is a queue is
// one element, not spliced into several (IEEE 1800-2023 10.10)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class B;
  int id;
  function new(int i);
    id = i;
  endfunction
endclass

module t;
  typedef int iq_t[$];
  typedef B bq_t[$];

  initial begin
    begin : int_queue_of_queues
      // Scenario: one fixed-size array of int as the only item
      iq_t qq[$];
      int fa[2];
      fa = '{4, 5};
      qq = {fa};
      `checkd(qq.size(), 1);
      `checkd(qq[0].size(), 2);
      `checkd(qq[0][0], 4);
      `checkd(qq[0][1], 5);
      // Scenario: beside a queue item
      qq = {fa, qq[0]};
      `checkd(qq.size(), 2);
      `checkd(qq[1][1], 5);
    end
    begin : class_queue_of_queues
      // Scenario: one fixed-size array of class handles as the only item
      bq_t qq[$];
      B bfa[2];
      bfa[0] = new(1);
      bfa[1] = new(2);
      qq = {bfa};
      `checkd(qq.size(), 1);
      `checkd(qq[0].size(), 2);
      `checkd(qq[0][1].id, 2);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
