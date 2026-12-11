// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Events never assigned are never null, and each is equal only to itself (IEEE 1800-2023 6.17,
// 15.5.5.3)

module t;
  event e1;
  event e2;
  event evs[2];

  initial begin
    `checkd(e1 == null, 0);
    `checkd(e1 != null, 1);
    `checkd(null === e1, 0);
    `checkd(e1 ? 1 : 0, 1);
    `checkd(!e1, 0);
    `checkd(e1 && 1'b1, 1);
    `checkd(e1 == e1, 1);
    `checkd(e1 == e2, 0);
    `checkd(e1 !== e2, 1);
    `checkd(evs[0] == evs[1], 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
