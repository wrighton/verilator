// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A port declared without a kind, connected to a wired-and or wired-or net (IEEE 1800-2023
// 23.3.3.7: the external net type is used), with a driver of the net that is high impedance.
// Drivers of equal strength and unlike values resolve by the wired logic (28.12.1, 28.12.4).

module pad_k (
    inout x,
    input wire d
);
  buf (pull1, pull0) g (x, d);
endmodule

module t;
  logic a = 1'b1;
  logic d = 1'b0;
  logic e = 1'b0;

  wand n_wa;
  assign n_wa = e ? a : 1'bz;
  assign (pull1, pull0) n_wa = a;
  pad_k u_wa (
      n_wa,
      d
  );

  wor n_wo;
  assign n_wo = e ? a : 1'bz;
  assign (pull1, pull0) n_wo = a;
  pad_k u_wo (
      n_wo,
      d
  );

  initial begin
    #1;
    // pull1 and pull0
    `checkh(n_wa, 1'b0);
    `checkh(n_wo, 1'b1);
    a = 1'b0;
    d = 1'b1;
    #1;
    // pull0 and pull1
    `checkh(n_wa, 1'b0);
    `checkh(n_wo, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
