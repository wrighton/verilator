// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// One process waiting on one element of a large array of an interface, while other elements
// change at every step: memory use must not grow with the size of the array

interface m_if;
  logic [31:0] mem[1048576];
endinterface

class Mon;
  virtual m_if vif;
  int hits;
  task run();
    fork
      automatic int qid = 3;
      forever begin
        wait (vif.mem[qid] == 32'hdeadbeef);
        ++hits;
        wait (vif.mem[qid] != 32'hdeadbeef);
      end
    join_none
  endtask
endclass

module t;
  m_if i ();
  Mon m;

  initial begin
    i.mem[3] = '0;
    m = new;
    m.vif = i;
    m.run();
    for (int c = 0; c < 2000; ++c) begin
      #1 i.mem[(c*7)%1000+4] = c;
    end
    #1;
    `checkd(m.hits, 0);
    i.mem[3] = 32'hdeadbeef;
    #1;
    `checkd(m.hits, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
