// DESCRIPTION: Verilator: Verilog Test module
//
// Disables of a named block, a task and a named fork after a class declared in their module,
// in one of two instances: only that instance's are disabled
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub (
    input int id,
    output logic [2:0] survived
);
  class C;
  endclass
  task tk();
    #10 survived[1] = 1;
  endtask
  initial begin
    survived = 0;
    begin : nb
      #10 survived[0] = 1;
    end
  end
  initial begin
    fork
      tk();
    join_none
    fork : fk
      #10 survived[2] = 1;
    join_none
  end
  initial begin
    #1;
    if (id == 0) begin
      disable nb;
      disable tk;
      disable fk;
    end
  end
endmodule

module t;
  logic [2:0] s0, s1;
  sub u0 (
      0,
      s0
  );
  sub u1 (
      1,
      s1
  );
  initial begin
    #20;
    `checkh(s0, 3'b000);
    `checkh(s1, 3'b111);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
