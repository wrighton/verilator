// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Bit-stream casts to a queue whose source is sized only at run time: an error when the source
// is not a whole number of the queue's elements (IEEE 1800-2023 6.24.3), whose result is not
// checked, also when it is never read, and none otherwise

module t;
  typedef byte byte_q_t[$];

  initial begin
    byte dq[$];
    bit [11:0] s12[$];
    s12 = {12'habc};
    // Not a whole number of bytes
    dq = byte_q_t'({>>{s12}});
    `checkh(dq.size(), 2);
    `checkh(dq[0], 8'hab);
    `checkh(dq[1], 8'hc0);
    dq = byte_q_t'({<<4{s12}});
    // A whole number
    s12 = {12'habc, 12'hdef};
    dq = byte_q_t'({>>{s12}});
    `checkh(dq.size(), 3);
    `checkh(dq[2], 8'hef);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
