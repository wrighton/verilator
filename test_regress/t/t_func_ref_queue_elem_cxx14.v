// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Elements of queues and dynamic arrays only read by a const ref, without timing

module t;
  function automatic int peek(const ref int e);
    return e;
  endfunction
  function automatic int forward(const ref int aq[int][$], const ref int ad[int][]);
    return peek(aq[42][0]) + peek(aq[42][$]) + peek(aq[42][5]) + peek(ad[42][1]);
  endfunction
  int aq[int][$];
  int ad[int][];
  initial begin
    aq[42] = '{11, 31};
    ad[42] = '{7, 9};
    `checkd(forward(aq, ad), 51);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
