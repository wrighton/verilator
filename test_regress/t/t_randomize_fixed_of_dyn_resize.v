// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The arrays of a fixed-size array resized after new() are solved with their current
// elements (IEEE 1800-2023 18.4)

class Resized;
  rand bit [7:0] m[2][];
  rand bit [7:0] q[2][$];
  rand bit [7:0] am[2][int];
  constraint c {
    m[0][1] == 8'h5a;
    m[1][0] == 8'h33;
    q[1][2] == 8'h44;
    am[0][5] == 8'h66;
  }
  function new();
    m[0] = new[2];
    m[1] = new[1];
    q[1] = '{8'd0, 8'd0, 8'd0};
    am[0][5] = 8'd0;
  endfunction
endclass

// Likewise, the arrays that are members of the structs of a fixed-size array

typedef struct {
  rand bit [6:0] d[];
  rand bit [14:0] q[$];
} md_t;

class MemberResized;
  rand md_t s[3:1];
  constraint c {
    foreach (s[i]) {
      foreach (s[i].d[j]) s[i].d[j] inside {[7'd10 : 7'd19]};
      foreach (s[i].q[j]) s[i].q[j] == 15'(i * 16 + j);
    }
  }
endclass

module t;
  initial begin
    automatic MemberResized o = new;
    automatic int ok;
    o.s[1].d = new[2];
    o.s[3].q = '{15'd0, 15'd0, 15'd0};
    repeat (3) begin
      ok = o.randomize();
      `checkh(ok, 1);
      `checkh(o.s[1].d.size(), 2);
      foreach (o.s[1].d[j]) `checkh(o.s[1].d[j] inside {[7'd10 : 7'd19]}, 1'b1);
      `checkh(o.s[3].q.size(), 3);
      foreach (o.s[3].q[j]) `checkh(o.s[3].q[j], 15'(3 * 16 + j));
    end
  end

  initial begin
    automatic Resized o = new;
    automatic int ok;
    ok = o.randomize();
    `checkh(ok, 1);
    `checkh(o.m[0][1], 8'h5a);
    o.m[0] = new[4];
    o.m[1] = new[3];
    o.q[1] = '{8'd1, 8'd2, 8'd3, 8'd4};
    o.am[0][9] = 8'd0;
    repeat (3) begin
      ok = o.randomize();
      `checkh(ok, 1);
      `checkh(o.m[0].size(), 4);
      `checkh(o.m[0][1], 8'h5a);
      `checkh(o.m[1][0], 8'h33);
      `checkh(o.q[1][2], 8'h44);
      `checkh(o.am[0][5], 8'h66);
      `checkh(o.am[0].size(), 2);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
