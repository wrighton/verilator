// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct {
  logic [7:0] f = 8'h05;
  logic [7:0] g = 8'h06;
} inner_t;
typedef struct {
  logic [7:0] h = 8'h09;
  inner_t m = '{f: 8'h77, g: 8'h66};
  logic [7:0] arr[2] = '{8'h11, 8'h22};
} outer_t;

class Cls;
  logic [7:0] v = 8'h05;
endclass

module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;

  function automatic logic [3:0] get8();
    return 4'd8 + 4'($c32("0"));
  endfunction
  static logic [3:0] b = get8();
  static logic [7:0] arr[2] = '{8'h11, 8'h22};
  outer_t o;
  logic unknown;  // Never set
  Cls c;
  function Cls getc();
    return c;
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      // An unknown constant in an index does not make it unknown
      `checkh($past(arr[b==?4'b1xx0]), 8'h22);
      `checkh($past(arr[b==8?1'd1 : 1'bx]), 8'h22);
      `checkh($past(arr[b inside {4'b1xx0}]), 8'h22);
      // The initial value of the outer member (IEEE 1800-2023 7.2.2)
      `checkh($past(o.m.f), 8'h77);
      `checkh($past(o.m.g[3:0]), 4'h6);
      `checkh($past(o.h), 8'h09);
      `checkh($past(o.arr[1]), 8'h22);
      // An element an unknown index selects (IEEE 1800-2023 7.4.6)
      `checkh($past(o.arr[unknown]), 8'h00);
      // A member of a null handle
      `checkh($past(getc().v), 8'h00);
      c = new;
    end
    if (cyc == 3) begin
      `checkh($past(getc().v), 8'h05);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  assert property (@(posedge clk) $stable(arr[b==?4'b1xx0]));
endmodule
