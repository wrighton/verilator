// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Two input ports forced to one net of an instance the module declares, whose value reads the
// first port: the first collapses with its connection, the second, forced to a value reading
// another forced port, stays separate
interface src_if;
  wire [6:0] data;
endinterface

module leaf (
    input wire [6:0] p1,
    input wire [6:0] p2,
    input logic go
);
  logic sel;
  initial sel = 1'b1;
  src_if src ();
  assign src.data = sel ? 'z : p1;
  initial begin
    wait (go);
    force p1 = src.data;
    force p2 = src.data;
  end
endmodule

module t;
  logic go;
  wire [6:0] n1;
  wire [6:0] n2;
  assign n1 = 7'h7f;
  assign n2 = 7'h7f;
  leaf l (
      .p1(n1),
      .p2(n2),
      .go(go)
  );
  initial begin
    #1 go = 1'b1;
    #2;
    `checkh(n1, 7'bz);
    `checkh(n2, 7'h7f);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
