// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An interface with an upwards reference resolving differently in each instance, so specialized
// for each, giving its typedefs as type parameters of an interface it instantiates

interface child_if #(
    type addr_t = bit,
    type data_t = bit
);
  localparam int ADDR_BITS = $bits(addr_t);
  localparam int DATA_BITS = $bits(data_t);
endinterface

interface parent_if #(
    int WIDTH = 1,
    int DEPTH = 2
);
  typedef bit [$clog2(DEPTH)-1:0] addr_t;
  typedef bit [WIDTH-1:0] data_t;
  child_if #(
      .addr_t(addr_t),
      .data_t(data_t)
  ) c ();
  task automatic write(addr_t addr, data_t data);
    u_ram.mem[addr] = data;
  endtask
endinterface

module ram #(
    int WIDTH = 1,
    int DEPTH = 2
);
  bit [WIDTH-1:0] mem[DEPTH];
endmodule

module mem_a #(
    int WIDTH = 1,
    int DEPTH = 2
);
  ram #(
      .WIDTH(WIDTH),
      .DEPTH(DEPTH)
  ) u_ram ();
  parent_if #(
      .WIDTH(WIDTH),
      .DEPTH(DEPTH)
  ) p ();
endmodule

module mem_b #(
    int WIDTH = 1,
    int DEPTH = 2
);
  ram #(
      .WIDTH(WIDTH),
      .DEPTH(DEPTH)
  ) u_ram ();
  parent_if #(
      .WIDTH(WIDTH),
      .DEPTH(DEPTH)
  ) p ();
endmodule

module t;
  mem_a #(
      .WIDTH(13),
      .DEPTH(16)
  ) ua ();
  mem_b #(
      .WIDTH(20),
      .DEPTH(32)
  ) ub ();
  initial begin
    ua.p.write(3, 13'h1abc);
    ub.p.write(5, 20'h9abcd);
    `checkd(ua.u_ram.mem[3], 13'h1abc);
    `checkd(ub.u_ram.mem[5], 20'h9abcd);
    `checkd(ua.p.c.ADDR_BITS, 4);
    `checkd(ua.p.c.DATA_BITS, 13);
    `checkd(ub.p.c.ADDR_BITS, 5);
    `checkd(ub.p.c.DATA_BITS, 20);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
