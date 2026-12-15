// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An iff condition that reads through a class handle or a virtual interface is evaluated only for
// a process waiting on its event control (IEEE 1800-2023 9.4.2.3), so the handle may be null at
// events while no process waits on it.

interface ifc;
  logic en = 1'b1;
endinterface

module t;
  class Holder;
    bit v = 1'b1;
  endclass

  logic clk = 1'b0;
  logic go = 1'b0;
  Holder holder = new;
  ifc i ();
  virtual ifc vi = i;
  int held = 0;
  int viewed = 0;

  initial begin
    forever begin
      @(posedge clk iff holder.v);
      held = held + 1;
      if (held == 2) begin
        holder = null;
        @(posedge go);
        holder = new;
      end
    end
  end
  initial begin
    repeat (2) @(posedge clk iff (vi.en == 1'b1));
    viewed = 2;
    vi = null;
  end

  initial begin
    repeat (4) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    #1 go = 1'b1;
    repeat (2) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    #1;
    `checkd(held, 4);
    `checkd(viewed, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
