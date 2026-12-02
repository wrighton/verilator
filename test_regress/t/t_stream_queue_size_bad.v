// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  bit [8191:0] src_d[];
  bit dst_q[$];
  initial begin
    // A stream of 2**31 + 8192 bits is more one-bit elements than a queue can hold
    src_d = new[262145];
    dst_q = {<<32'hffff_ffff{src_d}};
    // Read, so the stream is kept; not reached, as the fatal error exits
    `checkd(dst_q.size(), 0);
    `stop;
  end
endmodule
