// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ps

// Nonblocking updates of a variable written under several clocks are kept when another of its
// clocks rises in a later pass of the active region of the same time step, as the blocks of the
// later clocks do not write then (IEEE 1800-2023 4.4, 10.4.2)

interface ifc;
  logic mb = 0;
  logic b = 0;
  logic c = 0;
  logic [1:0] v = 0;
  logic [15:0] p = 0;
  logic [7:0] w = 0;
  logic [1:0] t = 0;
  logic [7:0] q = 0;
endinterface

// The later clocks, copied from another clock by blocking assignments
module copier (
    ifc i
);
  always @(posedge i.mb) i.b = 1;
  always @(negedge i.mb) i.b = 0;
  always @(posedge i.b) i.c = 1;
  always @(negedge i.b) i.c = 0;
endmodule

module writer (
    ifc i
);
  bit sel;  // Never set, unknown when verilating
  int n = 0;
  logic rc = 0;
  logic d = 0;
  initial sel = $test$plusargs("never_given");
  // Toggled at the same times as i.mb
  initial begin
    realtime t0;
    longint k;
    t0 = $realtime;
    k = 0;
    repeat (200) begin
      ++k;
      #(t0 + k * 0.125ns - $realtime);
      rc = ~rc;
    end
  end
  always @(posedge rc) begin
    ++n;
    i.v[0] <= 1'b1;
    i.v[1] <= 1'b1;
    i.p[7:0] <= 8'(n);
    i.w <= 8'(n);
    i.t <= 2'b11;
    i.q <= 8'(n);
    d = ~d;
  end
  always @(posedge i.b) begin
    if (sel) begin
      i.v[0] <= 1'b0;
      i.p[15:8] <= 8'hff;
      i.w <= 8'h00;
    end
  end
  always @(posedge i.c) if (sel) i.t[1] <= 1'b0;
  // Also written on any change of a variable the other block writes
  always @(d) if (sel) i.q <= 8'h00;
endmodule

module t;
  ifc i ();
  writer w (i);
  copier c (i);
  int checks = 0;
  initial begin
    realtime t0;
    longint k;
    t0 = $realtime;
    k = 0;
    repeat (200) begin
      ++k;
      #(t0 + k * 0.125ns - $realtime);
      i.mb = ~i.mb;
    end
  end
  always @(negedge w.rc)
    if (w.n > 0) begin
      ++checks;
      `checkh(i.v, 2'b11);
      `checkh(i.p, {8'h00, 8'(w.n)});
      `checkh(i.w, 8'(w.n));
      `checkh(i.t, 2'b11);
      `checkh(i.q, 8'(w.n));
    end
  initial begin
    #30;
    `checkh(checks, 100);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
