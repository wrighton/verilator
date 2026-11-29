// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A bound interface with an upward reference by instance name, whose module also has instances
// in generate branches not taken, used through virtual interfaces: passed to a task and to a
// class constructor, stored in an array, and compared

interface ifc;
  task automatic wr(int idx, int v);
    u_mem_wrapper_x.u_ram.mem[idx] = v;
  endtask
  function automatic int rd(int idx);
    return u_mem_wrapper_x.u_ram.mem[idx];
  endfunction
endinterface

module ram;
  int mem[4];
endmodule

module wrapper;
  ram u_ram ();
endmodule

bind wrapper ifc ifc_i ();

module holder #(
    parameter int D = 16
);
  if (D > 16) begin : g_ram
    wrapper u_mem_wrapper_x ();
  end
endmodule

class Holder;
  virtual ifc v;
  function new(virtual ifc x);
    v = x;
  endfunction
endclass

module t;
  holder #(.D(8)) u_h ();
  holder #(.D(4)) u_h2 ();
  wrapper u_mem_wrapper_x ();
  virtual ifc vq[2];

  task automatic put(virtual ifc x, int idx, int v);
    x.wr(idx, v);
  endtask

  initial begin
    automatic Holder c = new(u_mem_wrapper_x.ifc_i);
    vq[0] = u_mem_wrapper_x.ifc_i;
    vq[1] = c.v;
    put(u_mem_wrapper_x.ifc_i, 2, 7);
    `checkd(c.v.rd(2), 7);
    `checkd(vq[0] == c.v, 1'b1);
    `checkd(vq[0] == vq[1], 1'b1);
    c.v.wr(3, 9);
    `checkd(vq[1].rd(3), 9);
    `checkd(u_mem_wrapper_x.u_ram.mem[3], 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
